this.bgp_autopilot_tactics <- ::inherit("scripts/ai/tactical/behavior", {
    m = { Skill = null, TargetTile = null, Failed = null, Round = -1 },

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
        foreach (opponent in this.getAgent().getKnownOpponents()) {
            local unit = opponent.Actor;
            if (::MSU.isNull(unit) || !unit.isAlive() || unit.isDying() || !unit.isPlacedOnMap() || !unit.isAttackable()
                || unit.isAlliedWith(actor) || unit.isHiddenToPlayer() || !unit.getTile().IsVisibleForPlayer) continue;
            c.Enemies.push(unit.getTile());
        }
        foreach (unit in this.getAgent().getKnownAllies()) {
            if (!::MSU.isNull(unit) && unit.isAlive() && !unit.isDying() && unit.isPlacedOnMap() && unit.isAlliedWith(actor))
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
                if (tile.IsVisibleForPlayer && ::BGP.Necro.getCorpse(tile) != null) tiles.push(tile);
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
            foreach (tile in ::std.Tile.iterAdjacent(c.Origin)) if (tile.IsEmpty) tiles.push(tile);
        } else {
            tiles.push(c.Origin);
        }
        c.Cache[type] <- tiles;
        return tiles;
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
        if (actor.getMoraleState() == ::Const.MoraleState.Fleeing || !::Autopilot.isUnderAIControl(actor)) return 0;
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
                if (!this.validTarget(skill, tile)) continue;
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
        return best * ::Const.AI.Behavior.Score.Attack * this.getProperties().BehaviorMult[this.m.ID];
    }

    function onExecute( actor )
    {
        local skill = this.m.Skill, tile = this.m.TargetTile;
        this.m.Skill = null;
        this.m.TargetTile = null;
        if (skill != null) {
            local executed = false;
            if (tile != null && this.canUse(skill, tile)) {
                local preAP = actor.getActionPoints();
                local preFat = actor.getFatigue();
                local used = skill.use(tile);
                // Attack skills return false on a missed roll even after legitimately spending AP/Fatigue.
                local spent = !::MSU.isNull(actor) && actor.isAlive()
                    && (actor.getActionPoints() < preAP || actor.getFatigue() > preFat);
                executed = used || spent;
            }
            if (!executed)
                this.m.Failed[skill.getID()] <- true;
            else if (!::MSU.isNull(actor) && actor.isAlive()) {
                if (!actor.isHiddenToPlayer()) this.getAgent().declareAction();
                if (skill.getDelay() != 0) this.getAgent().declareEvaluationDelay(skill.getDelay());
            }
        }
        return true;
    }
});
