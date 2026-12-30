this.bgp_autopilot_tactics <- ::inherit("scripts/ai/tactical/behavior", {
    m = { Skill = null, TargetTile = null, Choice = null, Failed = null, Round = -1 },

    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.BGP_Tactics;
        this.m.Order = ::Const.AI.Behavior.Order.BGP_Tactics;
        this.behavior.create();
        this.m.Failed = {};
    }

    function makeContext( actor )
    {
        local c = { Actor = actor, Behavior = this, Origin = actor.getTile(), Enemies = [], Allies = [], Cache = {} };
        local seen={};
        foreach (opponent in this.getAgent().getKnownOpponents()) {
            local unit = opponent.Actor;
            if (unit==null || ::MSU.isNull(unit) || !unit.isAlive() || unit.isDying() || !unit.isPlacedOnMap() || !unit.isAttackable()
                || unit.isAlliedWith(actor) || unit.isHiddenToPlayer() || !unit.getTile().IsVisibleForPlayer) continue;
            if (unit.getID() in seen) continue;
            seen[unit.getID()] <- true;
            c.Enemies.push(unit.getTile());
        }
        foreach (unit in this.getAgent().getKnownAllies()) {
            if (unit==null || ::MSU.isNull(unit) || !unit.isAlive() || unit.isDying() || !unit.isPlacedOnMap()
                || !unit.isAlliedWith(actor) || unit.getID() in seen) continue;
            seen[unit.getID()] <- true;
            c.Allies.push(unit.getTile());
        }
        c.Engaged <- ::BGP.Autopilot.zone(actor, c.Origin) > 0;
        return c;
    }

    function targets( c, type )
    {
        if (type == "Enemies") return c.Enemies;
        if (type == "Allies") return c.Allies;
        if (type in c.Cache) return c.Cache[type];
        local tiles = [];
        if (type == "Corpses") {
            foreach (tile in ::Tactical.Entities.getCorpses())
                if (tile!=null && tile.IsVisibleForPlayer && ::BGP.Necro.getCorpse(tile) != null) tiles.push(tile);
        } else if (type == "Centers") {
            local seen = {};
            foreach (enemy in c.Enemies) {
                if (!(enemy.ID in seen)) { seen[enemy.ID] <- true; tiles.push(enemy); }
                foreach (tile in ::std.Tile.iterAdjacent(enemy)) {
                    if (tile.ID in seen || !tile.IsVisibleForPlayer) continue;
                    seen[tile.ID] <- true;
                    tiles.push(tile);
                }
            }
        } else if (type == "Adjacent") {
            foreach (tile in ::std.Tile.iterAdjacent(c.Origin)) if (tile.IsVisibleForPlayer && tile.IsEmpty) tiles.push(tile);
        } else {
            tiles.push(c.Origin);
        }
        c.Cache[type] <- tiles;
        return tiles;
    }

    // One decision may be separated from its execution by camera movement, a
    // death callback or a change of control. Keep the visible target's identity.
    function rememberTarget(actor,skill,tile)
    {
        local id=skill.getID(), actions=::BGP.Autopilot.Actions;
        local kind=id in actions?actions[id].Targets:"Self";
        local record={ID=id,Group=kind,Origin=actor.getTile().ID,Target=-1,Corpse=null};
        if (kind=="Corpses") record.Corpse=::BGP.Necro.getCorpse(tile);
        if (id=="actives.bgp_necro_flesh_reforge")
        {
            local source=::BGP.Champion.findGraftTile(tile);
            if (source!=null) record.Corpse=::BGP.Necro.getCorpse(source);
        }
        if (tile.IsOccupiedByActor && tile.IsVisibleForPlayer)
        {
            local unit=tile.getEntity();
            if (unit!=null && !::MSU.isNull(unit) && !unit.isHiddenToPlayer()) record.Target=unit.getID();
        }
        return record;
    }

    function stillValid(actor,skill,tile,saved)
    {
        if (saved==null || tile==null || actor==null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying()
            || !actor.isPlacedOnMap() || actor.getTile().ID!=saved.Origin || !::Autopilot.isUnderAIControl(actor)
            || actor.getCurrentProperties().IsStunned || actor.getMoraleState()==::Const.MoraleState.Fleeing
            || skill==null || ::MSU.isNull(skill) || skill.isGarbage() || skill.getID()!=saved.ID) return false;
        local container=skill.getContainer();
        if (container==null || ::MSU.isNull(container)) return false;
        local owner=container.getActor();
        if (owner==null || ::MSU.isNull(owner) || owner.getID()!=actor.getID()) return false;
        if (saved.ID=="actives.bgp_necro_bind" && !::Autopilot.conf("bgpAutoBind")) return false;
        if (saved.ID=="actives.pale_soul_chain" && !::Autopilot.conf("paleAutoChain")) return false;
        local kind=saved.Group;
        if (kind=="Enemies" || kind=="Allies")
        {
            if (!tile.IsOccupiedByActor || !tile.IsVisibleForPlayer) return false;
            local t=tile.getEntity();
            if (t==null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || !t.isPlacedOnMap()
                || t.getID()!=saved.Target || t.isAlliedWith(actor)!=(kind=="Allies")) return false;
            if (kind=="Enemies" && (!t.isAttackable() || t.isHiddenToPlayer())) return false;
        }
        else if (kind=="Corpses")
        {
            if (!tile.IsVisibleForPlayer || saved.Corpse==null || ::BGP.Necro.getCorpse(tile)!=saved.Corpse) return false;
        }
        else if (kind=="Adjacent" && (!tile.IsEmpty || !tile.IsVisibleForPlayer)) return false;
        else if (kind=="Centers" && !tile.IsVisibleForPlayer) return false;
        if (!this.canUse(skill,tile)) return false;
        if (saved.ID=="actives.bgp_necro_flesh_reforge")
        {
            local source=::BGP.Champion.findGraftTile(tile);
            if (source==null || saved.Corpse==null || ::BGP.Necro.getCorpse(source)!=saved.Corpse) return false;
        }
        // A legal tile can still be empty of enemies. Recheck the footprint
        // and resource options only for the winning action.
        if (kind=="Centers" || kind=="Adjacent" || saved.ID=="actives.pale_corpse_shot"
            || saved.ID=="actives.bgp_corpse_explosion" || saved.ID=="actives.pale_soul_chain")
            return ::BGP.Autopilot.Actions[saved.ID].Score(this.makeContext(actor),skill,tile)>0;
        return true;
    }

    // Do not blacklist a spell on every legal target just because one tile
    // changed. Keep a round-local cap even if many replacement targets appear.
    function rejectTarget(id,tile)
    {
        local fails=this.m.Failed;
        if (tile==null) { fails[id] <- true; return; }
        local key=id+"@"+tile.ID, count=id+"#";
        if (key in fails) return;
        fails[key] <- true;
        if (!(count in fails)) fails[count] <- 0;
        if (++fails[count]>=3) fails[id] <- true;
    }

    function validTarget( skill, tile )
    {
        local mechTargeted = true;
        try { mechTargeted = skill.m.IsTargeted; } catch (e) { mechTargeted = skill.isTargeted(); }
        if (!mechTargeted) return true;
        if (skill.ClassName == "bgp_necro_possess_skill" && (!tile.IsOccupiedByActor
            || tile.getEntity().getSkills().hasSkill("effects.possessed_undead")
            || (skill.m.BGPAutoPossessTargets != null && skill.m.BGPAutoPossessRound == ::Time.getRound()
                && tile.getEntity().getID() in skill.m.BGPAutoPossessTargets))) return false;
        return skill.isInRange(tile) && skill.isUsableOn(tile);
    }

    function canUse( skill, tile )
    {
        return skill != null && !skill.isHidden() && skill.isUsable() && skill.isAffordable()
            && this.validTarget(skill, tile);
    }

    function onEvaluate( actor )
    {
        this.m.Skill = null;
        this.m.TargetTile = null;
        this.m.Choice = null;
        if (actor==null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying()
            || !actor.isPlacedOnMap() || actor.getCurrentProperties().IsStunned || actor.getMoraleState() == ::Const.MoraleState.Fleeing || !::Autopilot.isUnderAIControl(actor)) return 0;
        if (this.m.Round != ::Time.getRound()) {
            this.m.Round = ::Time.getRound();
            this.m.Failed.clear();
        }
        local actions = ::BGP.Autopilot.Actions;
        local skills = actor.getSkills().getSkillsByFunction(@(s) s.getID() in actions && !s.isHidden() && s.isUsable() && s.isAffordable());
        local F = ::BGP.Autopilot.Frontline;
        local isChiefG75 = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isChief(actor);
        local canTryG75Rec = ::Autopilot.conf("bgpSmartFrontline") && F.FeatureSwitches.G75MentorSmartRecover
            && isChiefG75 && actor.getActionPoints() >= actor.getActionPointsMax()
            && actor.getFatigueMax() > 0 && actor.getFatigue().tofloat() >= actor.getFatigueMax().tofloat() * 0.72
            && !("actives.recover" in this.m.Failed);
        if (skills.len() == 0 && !canTryG75Rec) return 0;
        local c = this.makeContext(actor);
        local best = 0.0;
        foreach (skill in skills) {
            if (skill.getID() in this.m.Failed) continue;
            local action = actions[skill.getID()];
            foreach (tile in this.targets(c, action.Targets)) {
                if ((skill.getID()+"@"+tile.ID) in this.m.Failed || !this.validTarget(skill, tile)) continue;
                local value = action.Score(c, skill, tile);
                // Gen 54 Champion endgame Shield-Turtle melt: when <= 3 active enemies remain (or <= 5 from round 11+, or <= 6 from round 17+)
                // and 4+ undead already pin them, lift non-Scourge `pale_weaken` above throttled Raise Dead so Mentor melts Shieldwall holdouts!
                if (value > 0.0 && skill.getID() == "actives.pale_weaken" && ::Autopilot.conf("bgpSmartFrontline") && !("Scourge" in skill.m && skill.m.Scourge))
                {
                    local liveEn = 0;
                    foreach (et in c.Enemies)
                        if (et.getEntity().getMoraleState() != ::Const.MoraleState.Fleeing) ++liveEn;
                    local aliveUd = 0;
                    foreach (at in c.Allies)
                    {
                        local u = at.getEntity();
                        if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead")) ++aliveUd;
                    }
                    if (aliveUd >= 4 && (liveEn <= 3 || (liveEn <= 5 && ::Time.getRound() >= 11) || (liveEn <= 6 && ::Time.getRound() >= 17)))
                        value = ::Math.minf(13.0, value + 3.8);
                }
                if (value > best) {
                    this.m.Skill = skill;
                    this.m.TargetTile = tile;
                    best = value;
                }
            }
        }
        // Gen 75 (`G75MentorSmartRecover`, 1:1 with `g75_zero_action_recover = 4.0`):
        // When safe Mentor (`zoc==0`, full AP, `fat >= 72%`, non-crisis) has no high-value spell (only None or non-lethal `pale_weaken < 10.5`),
        // cast `actives.recover` (score `10.6 * 130 = 1378`, strictly below `backline_kite 1750`) to break 20-round stamina lock!
        if (canTryG75Rec && !c.Engaged)
        {
            local recSk = actor.getSkills().getSkillByID("actives.recover");
            if (recSk != null && !recSk.isHidden() && recSk.isUsable() && recSk.isAffordable())
            {
                local recOk = (this.m.Skill == null) || (this.m.Skill.getID() == "actives.pale_weaken" && best < 10.5);
                if (recOk)
                {
                    local liveEnR = 0;
                    local minMeleeR = 99;
                    local minShootR = 99;
                    foreach (etR in c.Enemies)
                    {
                        local feR = etR.getEntity();
                        if (feR.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        ++liveEnR;
                        local dR = c.Origin.getDistanceTo(etR);
                        if (feR.isArmedWithRangedWeapon())
                        {
                            if (dR < minShootR) minShootR = dR;
                        }
                        else if (dR < minMeleeR)
                        {
                            minMeleeR = dR;
                        }
                    }
                    local aliveUdR = 0;
                    foreach (atR in c.Allies)
                    {
                        local uR = atR.getEntity();
                        if (uR != null && uR.getFaction() == ::Const.Faction.PlayerAnimals && uR.getFlags().has("undead")) ++aliveUdR;
                    }
                    local anyCrisisR = (minMeleeR <= 2)
                        || (actor.getHitpointsPct() < 0.65 && (minMeleeR <= 4 || minShootR <= 8))
                        || (::Time.getRound() >= 4 && aliveUdR <= 3);
                    if (liveEnR >= 2 && !anyCrisisR)
                    {
                        this.m.Skill = recSk;
                        this.m.TargetTile = c.Origin;
                        best = 10.6;
                        ++F.Perf.G75MentorRec;
                    }
                }
            }
        }
        if (this.m.Skill!=null && this.m.TargetTile!=null)
            this.m.Choice=this.rememberTarget(actor,this.m.Skill,this.m.TargetTile);
        return best * ::Const.AI.Behavior.Score.Attack * this.getProperties().BehaviorMult[this.m.ID];
    }

    function onExecute( actor )
    {
        local skill=this.m.Skill, tile=this.m.TargetTile, saved=this.m.Choice;
        this.m.Skill=null; this.m.TargetTile=null; this.m.Choice=null;
        if (saved==null) return true;
        if (!this.stillValid(actor,skill,tile,saved))
        {
            this.rejectTarget(saved.ID,tile);
            return true;
        }
        local ap=actor.getActionPoints(), fat=actor.getFatigue(), delay=skill.getDelay();
        local used=skill.use(tile);
        if (::MSU.isNull(actor) || !actor.isAlive() || actor.isDying() || !actor.isPlacedOnMap()) return true;
        // A paid miss is a completed attack. A free action may affect multiple
        // targets, but it must not be repeated on one tile indefinitely.
        local spent=actor.getActionPoints()<ap || actor.getFatigue()>fat;
        if (!used && !spent) this.rejectTarget(saved.ID,tile);
        else
        {
            if (!spent) this.m.Failed[saved.ID+"@"+tile.ID] <- true;
            if (!actor.isHiddenToPlayer()) this.getAgent().declareAction();
            if (delay!=0) this.getAgent().declareEvaluationDelay(delay);
        }
        return true;
    }
});
