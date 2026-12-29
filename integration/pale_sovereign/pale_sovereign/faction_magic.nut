local S = ::PaleSovereign, F = S.FH, M = S.Mounts;
F.batCount <- function()
{
    local ids = [];
    if (this.Active == null) return 0;
    foreach (a in this.Active.BatActors)
        if (a != null && !a.isNull() && a.get().isAlive() && !a.get().isDying()) ids.push(a);
    this.Active.BatActors = ids;
    return ids.len();
};
F.summonTiles <- function( a )
{
    local list = [], tile = a.getTile(), used = {};
    for (local i=0;i<6;++i)
    {
        if (!tile.hasNextTile(i)) continue;
        local near = tile.getNextTile(i);
        for (local j=-1;j<6;++j)
        {
            if (j>=0 && !near.hasNextTile(j)) continue;
            local candidate = j == -1 ? near : near.getNextTile(j);
            if (candidate.ID in used || !this.openTile(candidate) || !S.Flight.canHoverAt(candidate)) continue;
            used[candidate.ID] <- true;
            list.push(candidate);
        }
    }
    return list;
};
F.mistAlly <- function( a, ally )
{
    return ally != null && !::MSU.isNull(ally) && ally.isAlive() && !ally.isDying() && ally.isPlacedOnMap()
        && a.getFaction() == ally.getFaction() && !S.isUndeadTarget(ally) && a.getTile().getDistanceTo(ally.getTile()) <= 3
        && (ally.getFlags().has("goblin") || ally.getSkills().hasSkill("racial.rf_goblin") || ::isKindOf(ally,"goblin"));
};
F.syncMist <- function()
{
    if (!::Tactical.isActive()) return;
    local list = ::Tactical.Entities.getAllInstancesAsArray(), sources = [];
    foreach (a in list)
        if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap() && a.getSkills().hasSkill("effects.pale_court_mist")) sources.push(a);
    foreach (ally in list)
    {
        if (ally == null || ::MSU.isNull(ally) || !ally.isAlive()) continue;
        local yes = false;
        foreach (a in sources)
            if (this.mistAlly(a,ally)) { yes = true; break; }
        local sk = ally.getSkills(), present = sk.hasSkill("effects.pale_mist_aura");
        if (yes && !present) sk.add(::new("scripts/skills/effects/pale_mist_aura_effect"));
        if (!yes && present) sk.removeByID("effects.pale_mist_aura");
        if (yes != present) ally.setDirty(true);
    }
};
F.canInvoke <- function( a, key )
{
    if (key == "court_mist") return !a.getSkills().hasSkill("effects.pale_court_mist");
    if (key != "bat_tide") return true;
    local b = this.Active;
    if (b == null || b.Completed || this.brokenObjective("brood") || b.BatUsed >= b.BatReserve || !S.Flight.isEnabled() || a.getFlags().get("FH_NoBats") == true) return false;
    local h = this.getHub(b.Hub);
    return h != null && this.operating(h,0) && this.batCount()<4 && this.optionalSeat() && this.summonTiles(a).len()>0;
};
F.invoke <- function( a, key, tile )
{
    if (!this.canInvoke(a,key)) return false;
    if (key == "dark_swarm") return S.fhSwarm(a,tile) > 0;
    if (key == "court_mist")
    {
        if (!S.fhApplyStatus(a,"pale_court_mist",2)) return false;
        if (this.Active != null) this.Active.Mist = true;
        this.syncMist();
        this.effect("mist",a.getTile(),a);
        return true;
    }
    local b = this.Active, count = 0, budget = ::Math.min(2,::Math.min(4-this.batCount(),b.BatReserve-b.BatUsed));
    foreach (t in this.summonTiles(a))
    {
        if (count >= budget || !this.optionalSeat()) break;
        if (!this.openTile(t)) continue;
        local bat = ::Tactical.spawnEntity("scripts/entity/tactical/enemies/fh_temporary_bat",t.Coords.X,t.Coords.Y);
        if (bat == null) continue;
        bat.setFaction(a.getFaction());
        bat.getSkills().onCombatStarted();
        if (!S.Flight.isAirborne(bat)) S.Flight.enterAirborne(bat,{ Instant = true, Reason = "bat_tide" });
        if (!S.Flight.isAirborne(bat)) { bat.removeFromMap(); continue; }
        bat.setActionPoints(0);
        bat.setDirty(true);
        this.effect("bats",t,a);
        b.BatActors.push(::WeakTableRef(bat));
        ++b.BatUsed;
        ++count;
    }
    return count > 0;
};
if (!("FH_Special" in ::Const.AI.Behavior.ID))
    ::MSU.AI.addBehavior("FH_Special","Pale.FHSpecial",::Const.AI.Behavior.Order.AttackDefault-1,165);
F.addBehavior <- function( a )
{
    local agent = a.getAIAgent();
    if (agent != null && !::MSU.isNull(agent) && agent.getBehavior(::Const.AI.Behavior.ID.FH_Special) == null)
        agent.addBehavior(::new("scripts/ai/tactical/behaviors/ai_fh_special"));
};
// Evaluate only currently seen opponents. Reuse a short per-evaluation
// snapshot for order coverage, melee pressure and swarm footprints.
F.bossThreats <- function(a,opponents)
{
    local foes=[],seen={}, here=a.getTile();
    foreach(row in opponents)
    {
        local foe=M.AI.unwrap(row.Actor);
        if (!M.AI.isEntityValid(foe) || a.isAlliedWith(foe) || foe.getID() in seen) continue;
        local tile=foe.getTile();
        if (!M.AI.isTileVisibleForAI(a,tile)) continue;
        seen[foe.getID()] <- true;
        local d=here.getDistanceTo(tile), prop=foe.getCurrentProperties();
        local active=!prop.IsStunned && foe.getMoraleState()!=::Const.MoraleState.Fleeing;
        foes.push({Actor=foe,Tile=tile,Dist=d,AliveTarget=!S.isUndeadTarget(foe),
            Ready=active && !foe.isTurnDone(),Danger=active,Back=M.AI.isHighValueBackliner(foe),
            Air=S.Flight.isAirborne(foe), Mounted=M.isMounted(foe)});
    }
    return foes;
};
F.orderScore <- function(a,order,foes,north)
{
    local useful=0, weight=0, urgent=0;
    local status=north?"effects.pale_fh_marshal_rally":"effects.pale_fh_vizier_decree";
    foreach(ally in order.allies(a))
    {
        if (ally.getCurrentProperties().IsStunned || ally.getSkills().hasSkill(status)) continue;
        local shaken=ally.getMoraleState()!=::Const.MoraleState.Ignore && ally.getMoraleState()<::Const.MoraleState.Steady;
        if (!north && (ally.isArmedWithRangedWeapon() || ally.getMoraleState()==::Const.MoraleState.Fleeing)) continue;
        local frontline=false, imminent=false;
        foreach(f in foes)
        {
            if (!f.Danger) continue;
            local d=ally.getTile().getDistanceTo(f.Tile);
            if (d<=2 || d<=4 && (north?f.Mounted:M.isMounted(ally))) frontline=true;
            if (d<=2 && (north?f.Ready:!ally.isTurnDone())) { imminent=true; break; }
        }
        if (!frontline && !(north && shaken)) continue;
        ++useful;
        if (north && shaken) ++urgent;
        weight+=imminent?37:19;
        if (north && ally.getHitpointsPct()<0.4) weight+=12;
    }
    if (!urgent && useful<2) return 0;
    return 102+::Math.min(152,weight)+::Math.min(75,urgent*35);
};
F.bestSkill <- function(a,opponents,foes=null)
{
    if (foes==null) foes=this.bossThreats(a,opponents);
    if (!foes.len()) return null;
    local here=a.getTile(), sk=a.getSkills(), best=null, nearest=999, engaged=0;
    foreach(f in foes) if(f.Danger)
    {
        nearest=::Math.min(nearest,f.Dist);
        if(f.Dist==1 && f.Air==S.Flight.isAirborne(a)) ++engaged;
    }
    local offer=function(skill,tile,score)
    {
        if (score<=0 || best!=null && best.Score>=score) return;
        best={Skill=skill,Target=tile,Score=score,TargetID=tile.IsOccupiedByActor?tile.getEntity().getID():-1};
    };
    foreach (key in ["fh_marshal_rally","fh_vizier_decree","court_mist","bat_tide","dark_swarm","giant_spider_bite","giant_spider_web"])
    {
        local skill=sk.getSkillByID("actives.pale_"+key);
        if (skill==null || !skill.isUsable() || !skill.isAffordable()) continue;
        if (key=="fh_marshal_rally" || key=="fh_vizier_decree")
        {
            local score=this.orderScore(a,skill,foes,key=="fh_marshal_rally");
            if (engaged>0 && a.getActionPoints()-skill.getActionPointCost()<4) score-=48;
            offer(skill,here,score);
            continue;
        }
        if (key=="court_mist")
        {
            local pressure=0;
            foreach (ally in ::Tactical.Entities.getInstancesOfFaction(a.getFaction()))
            {
                if (!this.mistAlly(a,ally) || ally.getSkills().hasSkill("effects.pale_mist_aura")) continue;
                local risk=0;
                foreach(f in foes)
                {
                    if (!f.Danger) continue;
                    local d=ally.getTile().getDistanceTo(f.Tile);
                    if (d<=2 || f.Mounted && d<=5 || f.Back && d<=6)
                        risk=::Math.max(risk,(f.Ready?35:21)+(d==1?12:0));
                }
                pressure+=risk;
                if (pressure>=160) break;
            }
            if (pressure>=55 || engaged>0 && a.getHitpointsPct()<0.45) offer(skill,here,120+::Math.min(160,pressure));
            continue;
        }
        if (key=="bat_tide")
        {
            if (nearest>7 || engaged>=2) continue;
            local count=::Math.min(this.summonTiles(a).len(),::Math.min(2,::Math.min(4-this.batCount(),this.Active.BatReserve-this.Active.BatUsed)));
            if(count>0) offer(skill,here,102+count*48+(nearest>=3?16:0)-engaged*48);
            continue;
        }
        foreach(f in foes)
        {
            if (f.Dist<skill.getMinRange() || f.Dist>skill.getMaxRange() || !skill.isUsableOn(f.Tile)) continue;
            if (key=="dark_swarm")
            {
                if (!f.AliveTarget) continue;
                local value=0;
                foreach(v in foes)
                {
                    if (!v.AliveTarget || !v.Danger || v.Tile.getDistanceTo(f.Tile)>1 ||
                        v.Actor.getSkills().hasSkill("effects.pale_arch_swarm")) continue;
                    value+=(v.Ready?61:32)+(v.Back || v.Mounted?17:0)+(v.Dist<=2?19:0);
                }
                if (value>0) offer(skill,f.Tile,74+value);
            }
            else if (key=="giant_spider_bite") offer(skill,f.Tile,175+(f.Actor.getHitpoints()<50?45:0));
            else if (!f.Actor.getCurrentProperties().IsRooted) offer(skill,f.Tile,121+(f.Air?85:0)+(f.Mounted?35:0));
        }
    }
    return best;
};
F.commandPlan <- function(a,opponents)
{
    local foes=this.bossThreats(a,opponents);
    if (!foes.len()) return null;
    if (a.getFlags().has("FH_ProfileApplied") || a.getSkills().hasSkill("actives.pale_mount_mammoth_sweep") || a.getFlags().has("FH_KinActions"))
    {
        local action=this.frontierAI(a,foes);
        if (action!=null || a.getFlags().has("FH_ProfileApplied")) return action;
    }
    local skill=a.getActionPoints()>=4?this.bestSkill(a,opponents,foes):null;
    local swap=this.planBossSwap(a,foes);
    if (swap!=null && (skill==null || swap.Score>skill.Score)) return swap;
    if (skill==null || !a.getFlags().has("FH_Boss")) return skill;
    // Do not spend the last attack on an optional order when a legal
    // weapon strike can remove an immediate threat.
    local swing=M.AI.previewSwing(a);
    if (swing!=null && swing.isUsable() && swing.isAffordable() &&
        a.getActionPoints()<swing.getActionPointCost()+skill.Skill.getActionPointCost())
        foreach(f in foes)
            if (f.Danger && f.Dist<=swing.getMaxRange() && f.Actor.getHitpoints()<=65 &&
                swing.isUsableOn(f.Tile) && M.AI.getKillChance(a,swing,f.Actor)>=0.55) return null;
    return skill;
};
