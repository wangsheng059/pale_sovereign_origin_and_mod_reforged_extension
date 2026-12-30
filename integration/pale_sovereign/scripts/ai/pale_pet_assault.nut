// Keep the native vampire agent, including curse and weapon behaviors.
// A flight is only worth booking if an actual strike fits after landing.
this.pale_pet_assault <- ::inherit("scripts/ai/tactical/behavior", {
    m = { Round=-1, Spent=false, Plan=null, Follow=null, FollowAP=0 },

    function create()
    {
        this.m.ID=::Const.AI.Behavior.ID.PalePetAssault;
        this.m.Order=::Const.AI.Behavior.Order.PalePetAssault;
        this.behavior.create();
    }

    function refresh()
    {
        // Waiting and resuming an activation must not permit a second jump.
        if (this.m.Round==::Time.getRound()) return;
        this.m.Round=::Time.getRound();
        this.m.Spent=false;
        this.m.Plan=null;
        this.m.Follow=null;
        this.m.FollowAP=0;
    }

    function inControl(a)
    {
        return ::BGP.Autopilot.Frontline.isLivePlacedActor(a) && ::PaleSovereign.isChampionWeaponAI(a)
            && !::Tactical.State.isAutoRetreat() && !::PaleSovereign.Mounts.isMounted(a)
            && a.getMoraleState()!=::Const.MoraleState.Fleeing && !a.getCurrentProperties().IsStunned
            && !a.getSkills().hasSkill("effects.sleeping");
    }

    function ready(a,sk)
    {
        if (sk==null || ::MSU.isNull(sk) || sk.isGarbage() || !sk.isActive() || sk.isHidden()) return false;
        local sc=sk.getContainer();
        return sc!=null && !::MSU.isNull(sc) && ::MSU.isEqual(sc.getActor(),a)
            && sk.isUsable() && sk.isAffordable() && ::PaleSovereign.Mounts.getSkillBlock(sk)==null;
    }

    function validFoe(a,e)
    {
        return ::BGP.Autopilot.Frontline.isLivePlacedActor(e) && !e.isAlliedWith(a) && e.isAttackable()
            && !e.isNonCombatant() && !e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer;
    }

    function reaches(a,hit,t,from)
    {
        if (!t.IsOccupiedByActor || !this.validFoe(a,t.getEntity())) return false;
        local d=from.getDistanceTo(t);
        return d>=hit.getMinRange() && d<=hit.getMaxRange() && hit.isUsableOn(t,from);
    }

    function canPay(a,flight,hit)
    {
        return a.getActionPoints()>=flight.getActionPointCost()+hit.getActionPointCost()
            && a.getFatigueMax()-a.getFatigue()>=flight.getFatigueCost()+hit.getFatigueCost();
    }

    function landing(a,flight,dest)
    {
        if (dest==null || !dest.IsEmpty || !dest.IsVisibleForPlayer || !dest.IsVisibleForEntity
            || a.getCurrentProperties().IsRooted) return false;
        local d=a.getTile().getDistanceTo(dest);
        return d>=2 && d<=flight.getMaxRange() && !::PaleSovereign.Mounts.AI.hasNegativeTile(this,dest,a)
            && flight.isUsableOn(dest);
    }

    function followReady(a,p)
    {
        return p!=null && a.getTile().ID==p.End.ID && a.getActionPoints()==this.m.FollowAP
            && p.Tile.IsOccupiedByActor && p.Tile.getEntity().getID()==p.Enemy
            && this.ready(a,p.Hit) && this.reaches(a,p.Hit,p.Tile,a.getTile());
    }

    function onEvaluate(a)
    {
        this.refresh();
        this.m.Plan=null;
        if (!this.inControl(a)) return 0;
        if (this.m.Spent)
        {
            if (!this.followReady(a,this.m.Follow)) {this.m.Follow=null;return 0;}
            this.m.Plan=this.m.Follow;
            return 1450.0;
        }
        local flight=a.getSkills().getSkillByID("actives.darkflight");
        if (!this.ready(a,flight) || a.getCurrentProperties().IsRooted) return 0;
        local s=::PaleSovereign, f=::BGP.Autopilot.Frontline, ai=s.Mounts.AI;
        local origin=a.getTile(), hits=[], foes=f.collectEnemies(a,this.getAgent());
        if (foes.len()==0) return 0;
        local def=this.getAgent().getBehavior(::Const.AI.Behavior.ID.AttackDefault);
        foreach (sk in a.getSkills().m.Skills)
        {
            if (sk==null || sk.isGarbage() || !sk.isAttack() || sk.isRanged() || !sk.isTargeted()
                || sk.m.IsAOE || sk.isHidden() || !sk.isActive()) continue;
            local id=sk.getID(), item=sk.getItem();
            if (item==null && id!="actives.rf_vampire_bite" && id!="actives.vampire_bite") continue;
            if (item!=null && !::MSU.isEqual(item,a.getMainhandItem())) continue;
            if (!(id in s.PetWeaponIDs && s.PetWeaponIDs[id]!=1)
                && id!="actives.rf_vampire_bite" && id!="actives.vampire_bite"
                && (def==null || def.m.PossibleSkills.find(id)==null)) continue;
            if (!this.ready(a,sk)) continue;
            foreach (e in foes)
                if (this.validFoe(a,e) && this.reaches(a,sk,e.getTile(),origin)) return 0;
            if (this.canPay(a,flight,sk)) hits.push(sk);
        }
        if (hits.len()==0) return 0;

        local allies=ai.collectAllies(a), best=0.0, safety={};
        local fragile=a.getHitpointsPct()<0.48;
        foreach (e in foes)
        {
            if (!this.validFoe(a,e)) continue;
            local tile=e.getTile(), dist=origin.getDistanceTo(tile);
            if (dist>flight.getMaxRange()+2 || dist<=1) continue;
            local lanes=[], seen={};
            foreach (n in ::std.Tile.iterAdjacent(tile)) { lanes.push(n);seen[n.ID] <- true; }
            local tier=lanes.len();
            local valuable=e.isArmedWithRangedWeapon() || e.getSkills().hasSkill("actives.raise_undead")
                || e.getSkills().hasSkill("actives.orc_shaman_skull_crack") || e.getSkills().hasSkill("actives.root")
                || e.getSkills().hasSkill("actives.orc_scar_bone_shard") || e.getSkills().hasSkill("actives.horror");
            foreach (hit in hits)
            {
                if (dist>flight.getMaxRange()+hit.getMaxRange()) continue;
                if (hit.getMaxRange()>=2 && lanes.len()==tier)
                    for(local i=0;i<tier;++i)
                        foreach (n in ::std.Tile.iterAdjacent(lanes[i]))
                            if (!(n.ID in seen)) { seen[n.ID] <- true; lanes.push(n); }
                foreach (t in lanes)
                {
                    if (t.ID in safety && safety[t.ID]==null) continue;
                    if (!(t.ID in safety))
                    {
                        if (!this.landing(a,flight,t)) { safety[t.ID] <- null; continue; }
                        local danger=0, near=0, backed=0, shoulder=0, lanesOpen=0;
                        foreach (u in foes)
                        {
                            if (!this.validFoe(a,u) || u.getCurrentProperties().IsStunned || u.getMoraleState()==::Const.MoraleState.Fleeing) continue;
                            local gap=u.getTile().getDistanceTo(t);
                            if (gap==1)
                            {
                                ++near;
                                danger+=u.isTurnDone()?6:(u.isArmedWithMeleeWeapon()?24:10);
                            }
                            else if (!u.isTurnDone() && gap<=7)
                            {
                                // An empty hex can be the end of a charge lane.
                                // Prefer the protected shoulder of our line.
                                if ((s.Mounts.isMounted(u) || s.Flight.isAirborne(u)) && ai.PlanA.readyCharge(u,t)
                                    || gap<=4 && f.readyFrontierRush(u,t))
                                {
                                    ++lanesOpen;
                                    danger+=48;
                                }
                                else if (gap<=3 && u.isArmedWithMeleeWeapon() && !u.isEngagedInMelee())
                                    danger+=gap==2?21:10;
                            }
                        }
                        foreach (u in allies)
                        {
                            local d=u.getTile().getDistanceTo(t);
                            if (d>2 || u.getCurrentProperties().IsStunned || u.getMoraleState()==::Const.MoraleState.Fleeing) continue;
                            ++backed;
                            if (d==1) ++shoulder;
                        }
                        if (near>=4 || (near+lanesOpen>=2 || fragile) && backed==0 || fragile && near+lanesOpen>1)
                        { safety[t.ID] <- null;continue; }
                        safety[t.ID] <- (backed>0?::Math.min(3,backed)*9:-15)+::Math.min(2,shoulder)*9
                            - danger*(fragile?1.4:0.85) - 1.5*origin.getDistanceTo(t)
                            + ::Math.max(-2,::Math.min(2,t.Level-origin.Level))*5;
                    }
                    if (!this.reaches(a,hit,tile,t)) continue;
                    local v=f.computeSkillExpectedDamage(a,hit,e,t);
                    if (v.Hit<21 || v.ExpVal<=0) continue;
                    local val=v.ExpVal+v.PKill*56+safety[t.ID]+(valuable?24:0)+s.undeadTargetPriority(a,e,false)*16;
                    if (e.getMoraleState()==::Const.MoraleState.Fleeing) val*=0.55;
                    if (val<=best || val<12) continue;
                    best=val;
                    this.m.Plan={From=origin.ID,End=t,Flight=flight,Hit=hit,Tile=tile,Enemy=e.getID()};
                }
            }
        }
        return this.m.Plan==null ? 0 : ::Math.minf(1150.0,335+best*4.1);
    }

    function onExecute(a)
    {
        this.refresh();
        local p=this.m.Plan, follow=this.m.Spent;
        local valid=p!=null && this.inControl(a) && (follow?this.followReady(a,p):
            a.getTile().ID==p.From && this.ready(a,p.Flight) && this.ready(a,p.Hit)
            && this.canPay(a,p.Flight,p.Hit) && this.landing(a,p.Flight,p.End) && p.Tile.IsOccupiedByActor
            && p.Tile.getEntity().getID()==p.Enemy && this.reaches(a,p.Hit,p.Tile,p.End));
        if (valid && this.m.IsFirstExecuted)
        {
            this.m.IsFirstExecuted=false;
            this.getAgent().adjustCameraToTarget(follow?p.Tile:p.End);
            return false;
        }
        this.m.Plan=null;
        this.m.Spent=true;
        this.m.Follow=null;
        if (!valid) return true;
        local sk=follow?p.Hit:p.Flight, dest=follow?p.Tile:p.End;
        local ap=a.getActionPoints(), used=sk.use(dest);
        if (!::BGP.Autopilot.Frontline.isLivePlacedActor(a)) return true;
        if (used || a.getActionPoints()<ap)
        {
            if (!follow && a.getActionPoints()<ap)
            {
                this.m.Follow=p;
                this.m.FollowAP=a.getActionPoints();
            }
            this.getAgent().declareAction();
            if (sk!=null && !::MSU.isNull(sk) && !sk.isGarbage() && sk.getDelay()>0)
                this.getAgent().declareEvaluationDelay(sk.getDelay());
        }
        return true;
    }
});
