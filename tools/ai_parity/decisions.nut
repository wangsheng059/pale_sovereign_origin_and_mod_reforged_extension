// Candidate-only recording at the native planning boundary. Commit a sample
// only after the game has accepted the skill or completed a voluntary walk.
    /*OFFLINE_SERIALIZERS*/
    sheetReader.installPlanBActivity(mod);
    local traceTravel=/*TRAVEL*/false;
    local sampleSeq=0, samples={}, frameLimit=/*PER_ACTOR*/5, playerSide=/*PLAYER_SIDE*/false;
    local function traceKeep(actor)
    {
        if (!bench.Active || actor==null || ::MSU.isNull(actor) || !T.isOnField(actor) || ::Time.getRound()>6) return false;
        local id=actor.getID();
        if (!(id in bench.Units) || bench.Units[id]!=playerSide) return false;
        if (id in samples && samples[id].count>=frameLimit) return false;
        local current=::Tactical.TurnSequenceBar.getActiveEntity();
        return current!=null && !::MSU.isNull(current) && current.getID()==id;
    }
    local function observe(actor,behavior)
    {
        local id=actor.getID(), round=::Time.getRound(), tile=actor.getTile(), ap=actor.getActionPoints();
        if (!(id in samples)) samples[id] <- {count=0,pending=null};
        // A wait can leave AP, position and round unchanged while everyone
        // else has moved. Never reuse a board on the basis of those three.
        samples[id].pending=null;
        local observer=playerSide?actor:null;
        if (!playerSide) foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (T.isOnField(u) && u.getID() in bench.Units && bench.Units[u.getID()]) {observer=u;break;}
        }
        if (observer==null || actor.isHiddenToPlayer() && !playerSide) return;
        local wire=PF.serializePublicLiveJsonStr(observer,observer.getAIAgent(),false,63);
        if (wire==null || wire.len()==0) return;
        local active=actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active), available="";
        foreach (sk in active)
        {
            if (sk==null || ::MSU.isNull(sk) || sk.isGarbage()) continue;
            try {if (sk.isUsable() && sk.isAffordable()) available+=sk.getID()+",";} catch(e) {}
        }
        samples[id].pending={
            wire=wire,start=tile.ID,r=round,before=ap,behavior=behavior,available=available.len()==0?"-":available,
            cls=actor.ClassName,fromX=tile.SquareCoords.X,fromY=tile.SquareCoords.Y,turn=bench.Score.seed,
            actor=id,beforeFat=actor.getFatigue(),beforeAmmo=0
        };
    }
    local function takeFrame(actor)
    {
        if (!traceKeep(actor)) return null;
        local id=actor.getID();
        if (!F.ownsMapTile(actor)) return null;
        local prior=id in samples?samples[id].pending:null;
        local label=prior!=null && prior.r==::Time.getRound() && prior.before==actor.getActionPoints()
            && prior.start==actor.getTile().ID?prior.behavior:"direct";
        observe(actor,label);
        if (samples[id].pending==null) return null;
        local p=samples[id].pending;
        samples[id].pending=null;
        return p.r==::Time.getRound() && p.before==actor.getActionPoints() && p.start==actor.getTile().ID ? p:null;
    }
    // The native skill returns before its scheduled charge finishes.
    // Bind each receipt to the exact pending charge, not just the rider.
    local pendingCharges = {};
    M.on("charge.end", function(ctx) {
        local ch = ctx.Charge;
        if (!bench.Active || ::MSU.isNull(ch.Rider)) return;
        local a = ch.Rider, id = a.getID();
        if (!(id in pendingCharges) || pendingCharges[id].ch != ch) return;
        local idx = pendingCharges[id].idx;
        delete pendingCharges[id];
        T.logPair("charge_receipt",{
            n=idx, actor=id, target=ch.TargetID, turn=bench.Score.seed,
            mode=ch.ChargeMode, rolled=ch.WeaponRolled?1:0, ram=ch.Ram!=null?1:0,
            killed=ch.Killed?1:0, weaponFat=ch.PaidWeaponFat, quote=ch.PaidRiderFat,
            settledAP=T.isOnField(a)?a.getActionPoints():-1,
            settledFat=T.isOnField(a)?a.getFatigue():-1
        });
    });
    local function recordFrame(actor,p,skill,targetID,toX,toY)
    {
        if (p==null || p.turn!=bench.Score.seed) return;
        local wire=p.wire;
        delete p.wire;
        local idx=sampleSeq++;
        ++samples[p.actor].count;
        p.n <- idx; p.skill <- skill; p.target <- targetID; p.toX <- toX;p.toY <- toY;
        p.after <- T.isOnField(actor)?actor.getActionPoints():-1;
        p.afterFat <- T.isOnField(actor)?actor.getFatigue():-1;
        if (skill == M.ChargeID && M.Battle.Charge != null && M.Battle.Charge.Rider.getID() == p.actor)
            pendingCharges[p.actor] <- {ch=M.Battle.Charge, idx=idx};
        if ("travel" in p)
        {
            local plan=p.travel;
            delete p.travel;
            plan.n <- idx;
            plan.actor <- p.actor;
            plan.turn <- p.turn;
            T.logPair("walk_plan",plan);
        }
        T.logPair("observed",p);
        local chunk="", seq=0;
        for (local i=0;i<wire.len();++i)
        {
            local ch=wire.slice(i,i+1);
            chunk+=ch==" "?"%20":ch=="%"?"%25":ch;
            if (chunk.len()>=440 || i+1==wire.len())
            {
                T.logPair("sample_"+idx,{seq=seq++,wire=chunk});
                chunk="";
            }
        }
    }
    mod.hook("scripts/ai/tactical/agent",function(q)
    {
        q.sortBehaviors = @(__original) function()
        {
            local result=__original();
            if (!bench.Active) return result;
            local actor=AI.unwrap(this.getActor());
            if (!traceKeep(actor) || !F.ownsMapTile(actor)) return result;
            local best=null,score=0;
            foreach (behavior in this.m.Behaviors)
                if (behavior.m.Score>score) {score=behavior.m.Score;best=behavior;}
            local name=best==null?"idle":best.ClassName;
            if (name=="ai_fh_special" && best.m.Plan!=null) name="fh."+("Swap" in best.m.Plan?"swap":best.m.Plan.Skill.getID());
            if (name=="ai_pale_mounted_charge") name="mount."+best.m.Mode+"."+best.m.SkillID;
            observe(actor,name);
            local id=actor.getID();
            if (traceTravel && id in samples && samples[id].pending!=null)
            {
                // Read the winning behavior only after evaluation. Keep these
                // labels outside the public board and never run evaluation again.
                local info={mode="-",skill="-",goal="-",threats=0,score=score,route="-"};
                if (best!=null)
                {
                    try {if (typeof best.m.Mode=="string") info.mode=best.m.Mode;} catch(e) {}
                    try {if (best.m.Skill!=null) info.skill=best.m.Skill.getID();} catch(e) {}
                    try {if (best.m.SkillID!=null && typeof best.m.SkillID=="string") info.skill=best.m.SkillID;} catch(e) {}
                    try
                    {
                        local goal=best.m.TargetTile;
                        if (goal!=null) info.goal=goal.SquareCoords.X+","+goal.SquareCoords.Y;
                    }
                    catch(e) {}
                }
                info.threats=actor.getTile().getZoneOfControlCountOtherThan(actor.getAlliedFactions());
                samples[id].pending.travel <- info;
            }
            return result;
        };
    });
    local walks={};
    mod.hook("scripts/entity/tactical/actor",function(q)
    {
        q.onMovementStart = @(__original) function(_tile,_numTiles)
        {
            local a=this.getID();
            if (bench.Active && a in samples && samples[a].pending!=null && samples[a].pending.start==_tile.ID
                && samples[a].pending.r==::Time.getRound() && samples[a].pending.turn==bench.Score.seed)
            {
                local active=::Tactical.TurnSequenceBar.getActiveEntity();
                if (active!=null && !::MSU.isNull(active) && active.getID()==a)
                {
                    walks[a] <- samples[a].pending;
                    if ("travel" in walks[a])
                    {
                        local info=walks[a].travel;
                        info.planned <- _numTiles;
                        info.ap <- this.getActionPoints();
                        info.fat <- this.getFatigue();
                    }
                    samples[a].pending=null;
                }
            }
            return __original(_tile,_numTiles);
        };
        if (traceTravel) q.onMovementStep = @(__original) function(_tile,_levelDifference)
        {
            local id=this.getID();
            // Some paths debit their steps before onMovementStart, others
            // continue while the navigator is already travelling.
            local pending=id in walks ? walks[id] : (id in samples ? samples[id].pending : null);
            if (!bench.Active || pending==null || !("travel" in pending) || pending.turn!=bench.Score.seed
                || pending.r!=::Time.getRound())
                return __original(_tile,_levelDifference);
            local info=pending.travel, ap=this.getActionPoints(), fat=this.getFatigue();
            local ok=__original(_tile,_levelDifference);
            local step=_tile.SquareCoords.X+","+_tile.SquareCoords.Y+","+_levelDifference+","
                +ap+","+this.getActionPoints()+","+fat+","+this.getFatigue()+","+(ok?1:0);
            info.route=(info.route=="-"?"":info.route+"|")+step;
            return ok;
        };
        q.onMovementFinish = @(__original) function(_tile)
        {
            local a=this.getID(), r=__original(_tile);
            if (a in walks)
            {
                local entry=walks[a];
                delete walks[a];
                if (bench.Active && T.isOnField(this) && this.getActionPoints()<entry.before && _tile.ID!=entry.start)
                {
                    if ("travel" in entry) entry.travel.endThreats <- _tile.getZoneOfControlCountOtherThan(this.getAlliedFactions());
                    recordFrame(this,entry,"move",-1,_tile.SquareCoords.X,_tile.SquareCoords.Y);
                }
            }
            return r;
        };
    });
