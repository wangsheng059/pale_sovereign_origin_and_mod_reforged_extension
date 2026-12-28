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
    return h != null && this.operating(h,0) && this.batCount()<4 && this.activeCount()<64 && this.summonTiles(a).len()>0;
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
        if (count >= budget || this.activeCount() >= 64) break;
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
F.bestSkill <- function( a, opponents )
{
    local self = a.getTile(), sk = a.getSkills(), best = null, points = 0;
    foreach (id in ["actives.pale_fh_marshal_rally","actives.pale_fh_vizier_decree"])
    {
        local order=sk.getSkillByID(id);
        if(order==null || !order.isUsable() || !order.isAffordable() || opponents.len()==0) continue;
        local n=order.allies(a).len();
        if(n>=2 || n==1 && a.getHitpointsPct()<0.5) return {Skill=order,Target=self,Score=220+10*n};
    }
    foreach (id in ["pale_court_mist","pale_bat_tide","pale_dark_swarm","pale_giant_spider_bite","pale_giant_spider_web"])
    {
        local skill = sk.getSkillByID("actives." + id);
        if (skill == null || !skill.isUsable() || !skill.isAffordable()) continue;
        if (id == "pale_court_mist")
        {
            local count = 0, atRisk = 0;
            foreach (ally in ::Tactical.Entities.getInstancesOfFaction(a.getFaction()))
            {
                if (!this.mistAlly(a,ally) || ally.getID() == a.getID()) continue;
                ++count;
                foreach (row in opponents)
                {
                    local other = row.Actor;
                    if (other == null || ::MSU.isNull(other) || !other.isAlive() || !other.isPlacedOnMap() || !M.isMounted(other)) continue;
                    if (other.getSkills().hasSkill(M.ChargeID) && ally.getTile().getDistanceTo(other.getTile()) <= 6) { ++atRisk; break; }
                }
            }
            if (count>=4 || atRisk>=2) return { Skill=skill, Target=self, Score=265 };
            continue;
        }
        if (id == "pale_bat_tide" && opponents.len()>0) return { Skill=skill, Target=self, Score=240 };
        foreach (row in opponents)
        {
            local target = row.Actor;
            if (target == null || ::MSU.isNull(target) || !target.isAlive() || !target.isPlacedOnMap() || a.isAlliedWith(target)) continue;
            local tile = target.getTile(), distance = self.getDistanceTo(tile);
            if (distance<skill.getMinRange() || distance>skill.getMaxRange() || !skill.onVerifyTarget(self,tile)) continue;
            local score = 100;
            if (id == "pale_dark_swarm")
            {
                foreach (v in opponents)
                    if (v.Actor != null && !::MSU.isNull(v.Actor) && v.Actor.isAlive() && v.Actor.isPlacedOnMap()
                        && !S.isUndeadTarget(v.Actor) && v.Actor.getTile().getDistanceTo(tile)<=1) score += 42;
            }
            if (id == "pale_giant_spider_bite") score=175+(target.getHitpoints()<50 ? 45 : 0);
            if (id == "pale_giant_spider_web") score=121+(S.Flight.isAirborne(target) ? 85 : 0)+(M.isMounted(target) ? 35 : 0);
            if (score > points) { best = { Skill=skill, Target=tile, Score=score }; points=score; }
        }
    }
    return best;
};
