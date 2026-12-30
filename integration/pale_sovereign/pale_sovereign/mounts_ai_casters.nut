// A staff or mace is not a cavalry role. Infer the role from actual spells
// after equipment changes and only while this actor is riding.
local S=::PaleSovereign, M=S.Mounts, AI=M.AI;
AI.Casters <- {};
local C=AI.Casters;

C.school <- function(a)
{
    if (a.isPlayerControlled() || (AI.isPlayerAlliedFaction(a) && a.getFaction()!=::Const.Faction.PlayerAnimals))
        return null;
    local sc=a.getSkills();
    if (sc.hasSkill("actives.orc_shaman_skull_crack") || sc.hasSkill("actives.orc_shaman_totem_gaze")) return "orc";
    if (sc.hasSkill("actives.root") || sc.hasSkill("actives.insects") && sc.hasSkill("actives.grant_night_vision")) return "goblin";
    if (sc.hasSkill("actives.rf_ancestral_summons")) return "barrow";
    if (sc.hasSkill("actives.horror") || sc.hasSkill("actives.miasma")
        || sc.hasSkill("actives.raise_undead") || sc.hasSkill("actives.possess_undead")) return "undead";
    if (sc.hasSkill("actives.orc_scar_bone_shard") || sc.hasSkill("actives.orc_scar_bloodboil")
        || sc.hasSkill("actives.fh_vizier_decree") || sc.hasSkill("actives.pale_crusader_sanctify")
        || sc.hasSkill("actives.pale_crusader_redemption") || sc.hasSkill("actives.charm")) return "support";
    return null;
};

C.spell <- function(id)
{
    return id!=null && (id.find("actives.orc_shaman_")==0 || id.find("actives.orc_scar_")==0
        || id=="actives.insects" || id=="actives.root" || id=="actives.grant_night_vision"
        || id=="actives.rf_ancestral_summons" || id=="actives.raise_undead" || id=="actives.possess_undead"
        || id=="actives.horror" || id=="actives.miasma" || id=="actives.fh_vizier_decree"
        || id=="actives.pale_crusader_redemption" || id=="actives.pale_crusader_sanctify" || id=="actives.charm");
};

// Only isolated, reliably lethal runs or a safer escape can justify contact.
// Use the same layer, visibility, bracing and damage estimate as the charge.
C.acceptCharge <- function(a,plan,outcome,adjacent)
{
    if (outcome.BraceInfo.CanBrace || adjacent>1 || plan.Hazard>0) return false;
    local target=plan.Target, dest=plan.Landing;
    if (!AI.isEntityValid(target) || !AI.isTileVisibleForAI(a,target.getTile())) return false;
    local finish=outcome.RamKills || outcome.LethalChance>=0.80;
    local pressured=M.countAdjacentEnemies(a)>=2 || AI.hasNegativeTile(null,a.getTile(),a);
    if (!finish && !pressured) return false;
    local cover=AI.countAlliesNear(a,dest,2);
    if (pressured && adjacent==0 && cover>0) return true;
    if (!finish || a.getHitpointsPct()<0.38) return false;
    local seen=AI.cacheFor(a), threats=0;
    if (seen!=null)
        foreach (e in seen.Enemies)
            if (AI.isEntityValid(e) && e.getID()!=target.getID() && e.getTile().getDistanceTo(dest)<=2
                && !e.getCurrentProperties().IsStunned && e.getMoraleState()!=::Const.MoraleState.Fleeing
                && AI.isTileVisibleForAI(a,e.getTile())) ++threats;
    return threats==0 || (threats==1 && cover>=2 && outcome.RamKills);
};

C.nearest <- function(a,t,foes)
{
    local gap=99;
    foreach (e in foes)
    {
        if (!AI.isEntityValid(e) || e.isAlliedWith(a) || !e.isAttackable() || !AI.isTileVisibleForAI(a,e.getTile())
            || e.getMoraleState()==::Const.MoraleState.Fleeing) continue;
        gap=::Math.min(gap,t.getDistanceTo(e.getTile()));
    }
    return gap;
};

C.screen <- function(behavior,a,role,foes,failed)
{
    if (role.Caster==null || S.Flight.isAirborne(a) || a.getCurrentProperties().IsRooted
        || a.getActionPoints()<2 || a.getTile().hasZoneOfControlOtherThan(a.getAlliedFactions())) return null;
    local origin=a.getTile(), here=this.nearest(a,origin,foes);
    local fire=AI.hasNegativeTile(behavior,origin,a);
    if (here==99 || !fire && here>=4 && here<=6) return null;
    local far=here>6, top=0.0, pick=null;
    local friends=AI.collectAllies(a);
    if (friends.len()==0 && role.Caster=="barrow" && !fire) return null;
    local budget=a.getActionPoints();
    if (far && budget>=8) budget-=role.Caster=="orc"?5:6;
    foreach (r in AI.collectReachable(behavior,a,far?3:2,null,budget))
    {
        local t=r.Tile, key="move_only:spell_cover:"+t.ID;
        if (failed!=null && key in failed || !AI.isTileVisibleForAI(a,t) || t.IsOccupiedByActor) continue;
        local gap=this.nearest(a,t,foes);
        if (gap==99 || gap<2 || far && gap<4) continue;
        if (!fire && (far?gap>=here:gap<=here)) continue;
        local support=0;
        foreach(u in friends)
        {
            if (u.getCurrentProperties().IsStunned || u.getMoraleState()==::Const.MoraleState.Fleeing
                || u.getTile().getDistanceTo(t)>2) continue;
            if (++support==2) break;
        }
        local val=10*(::Math.abs(here-5)-::Math.abs(gap-5))+support*3+(t.Level-origin.Level)*2-r.AP;
        if (fire) val+=80;
        if (val<=top) continue;
        top=val;
        pick={Mode="move_only",Key=key,Skill=null,SkillID="move_caster_screen",Target=null,TargetID=-1,
            TargetTile=t,StepTile=t,LandingTile=t,Plan=null,Score=fire?940.0:(far?90.0:155.0)+val,
            Priority=fire?"caster_emergency":"normal",PaidAP=r.AP};
    }
    return pick;
};

// Leave voluntary flight when it prevents a ground spell. Reserve the cost of
// both actions. Forced landing, fire and wing injuries have their own priority.
C.landToCast <- function(behavior,a,role,foes,failed,forced=false)
{
    local f=S.Flight, origin=a.getTile();
    if (role.Caster==null || !f.canActiveLand(a) || AI.hasNegativeTile(behavior,origin,a)) return null;
    local land=a.getSkills().getSkillByID(f.LandID), key="land:spell:"+origin.ID;
    if (land==null || land.isHidden() || !land.isUsable() || !land.isAffordable() || !land.isUsableOn(origin)
        || (failed!=null && key in failed)) return null;
    local gap=this.nearest(a,origin,foes);
    if (gap<3) return null;
    if (!forced)
    {
        local root=a.getSkills().getSkillByID("actives.root");
        if (root==null || gap>root.getMaxRange() || a.getActionPoints()<land.getActionPointCost()+root.getActionPointCost()
            || a.getFatigueMax()-a.getFatigue()<land.getFatigueCost()+root.getFatigueCost()) return null;
        local possible=false;
        foreach(e in foes)
        {
            if (!AI.isEntityValid(e) || !AI.isTileVisibleForAI(a,e.getTile()) || f.isAirborne(e)
                || !e.isAttackable() || e.isAlliedWith(a) || e.getCurrentProperties().IsRooted
                || e.getMoraleState()==::Const.MoraleState.Fleeing) continue;
            if (origin.getDistanceTo(e.getTile())<=root.getMaxRange()) {possible=true;break;}
        }
        if (!possible) return null;
    }
    return {Mode="land",Key=key,Skill=land,SkillID=f.LandID,Target=null,TargetID=-1,TargetTile=origin,
        StepTile=null,LandingTile=origin,Plan=null,Score=forced?940.0:350.0,
        Priority=forced?"anti_forced_landing":"caster_land",PaidAP=land.getActionPointCost()};
};

// Mounted agents still have their native casting evaluators. Let those
// evaluators nominate a spell before the generic melee/rider arbitration.
C.Native <- {};
foreach(k in ::split("ai_root ai_swarm_of_insects ai_grant_night_vision ai_horror ai_miasma ai_raise_undead ai_possess_undead ai_charm ai_pale_crusader_sanctify ai_pale_crusader_redemption"," ")) C.Native[k] <- true;

C.resolve <- function(agent,a,mounted)
{
    if (this.school(a)==null || a.getCurrentProperties().IsStunned || a.getMoraleState()==::Const.MoraleState.Fleeing
        || ::Tactical.State.isAutoRetreat() || (mounted.m.Score>0 && mounted.m.Priority=="anti_forced_landing")) return false;
    local leader=null, defense=null, blockMelee=false, peak=0.0;
    local engaged=M.countAdjacentEnemies(a)>0, unsafe=AI.hasNegativeTile(null,a.getTile(),a);
    if (mounted.m.Score>0)
    {
        if (mounted.m.Priority=="caster_emergency") defense=mounted;
        else if (this.spell(mounted.m.SkillID)) leader=mounted;
        else if (mounted.m.Priority=="caster_land" || mounted.m.SkillID=="move_caster_screen") defense=mounted;
    }
    foreach (b in agent.m.Behaviors)
    {
        if (b==null || b.m.Score<=0) continue;
        local cls=b.ClassName;
        if (cls=="ai_flee" || cls=="ai_break_free" || cls=="ai_retreat" && b.m.Score>=300) return false;
        if (cls in this.Native && (leader==null || b.m.Score>leader.m.Score)) leader=b;
        if (cls.find("ai_attack")==0 || b==mounted && (b.m.Mode=="strike" || b.m.Mode=="charge" || b.m.Mode=="wheel_about"))
            peak=::Math.maxf(peak,b.m.Score);
    }
    if (unsafe && defense==null) return false;
    if (engaged && (leader==null || peak>leader.m.Score*1.20)) return false;
    local pick=unsafe?defense:(leader!=null?leader:defense);
    if (pick!=null)
    {
        if (pick==defense && !unsafe && peak>pick.m.Score) return false;
        foreach (b in agent.m.Behaviors)
            if (b!=null && b!=pick && b.m.Score>0 && b.ClassName!="ai_idle") b.m.Score=0;
        return true;
    }
    if (engaged || AI.collectAllies(a).len()==0) return false;
    foreach (b in agent.m.Behaviors)
    {
        if (b==null || b.m.Score<=0) continue;
        if (b.ClassName=="ai_engage_melee" || b.ClassName=="ai_charge")
        {
            b.m.Score=0;
            blockMelee=true;
        }
    }
    return blockMelee;
};
