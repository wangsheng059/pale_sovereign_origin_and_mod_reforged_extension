// Modern Hooks on support cries/curses, melee/ranged attack valuation, AoE execution, Rotation, and player AI initialization.
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Return true when at least one living non-self ally within `_maxRange` hexes benefits from Rally (Sleeping or < Steady non-undead morale).
F.hasRallyBeneficiaryInRange <- function( _actor, _maxRange = 4 )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    local myT = null;
    try { myT = _actor.getTile(); } catch (eRT) { myT = null; }
    if (myT == null)
        return false;
    local allies = null;
    try { allies = ::Tactical.Entities.getInstancesOfFaction(_actor.getFaction()); } catch (eRA) { return false; }
    if (allies == null)
        return false;
    foreach (a in allies)
    {
        if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || a.getID() == _actor.getID()) continue;
        local at = null;
        try { at = a.getTile(); } catch (eAT) { at = null; }
        if (at == null || myT.getDistanceTo(at) > _maxRange) continue;
        try {
            if (a.getSkills().hasSkill("effects.sleeping"))
                return true;
        } catch (eSlp) {}
        try {
            if (a.getFlags().has("undead")) continue;
            local ms = a.getMoraleState();
            if (ms != ::Const.MoraleState.Ignore && ms < ::Const.MoraleState.Steady)
                return true;
        } catch (eMor) {}
    }
    return false;
};

// Gen 38: Tactical timing hooks for Bannerman Rally, Orc Warlord Warcry, Ancient Priest Miasma & Horror, and Polearm Hook (ai_drag).
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rally", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local fleeing = 0, breaking = 0, wavering = 0, sleeping = 0;
        if (smart)
        {
            local myT = _entity.getTile();
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(_entity.getFaction()))
            {
                if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || a.getID() == _entity.getID()) continue;
                if (myT.getDistanceTo(a.getTile()) > 4) continue;
                try { if (a.getSkills().hasSkill("effects.sleeping")) ++sleeping; } catch (eSlp2) {}
                if (a.getFlags().has("undead")) continue;
                local ms = a.getMoraleState();
                if (ms == ::Const.MoraleState.Fleeing) ++fleeing;
                else if (ms == ::Const.MoraleState.Breaking) ++breaking;
                else if (ms == ::Const.MoraleState.Wavering) ++wavering;
            }
            if (fleeing == 0 && breaking == 0 && wavering == 0 && sleeping == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0)
        {
            if (fleeing >= 1 || breaking >= 2 || (breaking >= 1 && wavering >= 1))
                this.m.Score = ::Math.maxf(this.m.Score * 1.85, 980.0);
            else if (fleeing == 0 && breaking == 0 && wavering == 1)
            {
                local info = F.assessBattle(_entity, this.getAgent());
                if (F.canKillActiveTargetNow(_entity, info))
                    this.m.Score *= 0.45;
            }
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_warcry", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local nearLiving4 = 0, nearLiving5 = 0, fatiguedAllies = 0, lowMoraleAllies = 0;
        if (smart)
        {
            local myT = _entity.getTile();
            local info = F.assessBattle(_entity, this.getAgent());
            foreach (foe in info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getFlags().has("undead")) continue;
                local d = myT.getDistanceTo(foe.getTile());
                if (d <= 4) ++nearLiving4;
                if (d <= 5) ++nearLiving5;
            }
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(_entity.getFaction()))
            {
                if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap()) continue;
                if (a.getFatigue() >= 20) ++fatiguedAllies;
                local ms = a.getMoraleState();
                if (!a.getFlags().has("undead") && ms != ::Const.MoraleState.Ignore && ms < ::Const.MoraleState.Steady)
                    ++lowMoraleAllies;
            }
            // Hold Warcry on R1-R2 while enemies are still far away (> 5 tiles) AND our warband has barely built fatigue,
            // so we save the massive army-wide -20 Fatigue refresh + close-range morale shock for the real melee clash!
            if (::Time.getRound() <= 2 && nearLiving5 == 0 && fatiguedAllies < 3 && lowMoraleAllies == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0)
        {
            if (nearLiving4 >= 3 || fatiguedAllies >= 4 || lowMoraleAllies >= 2)
                this.m.Score = ::Math.maxf(this.m.Score * 1.45, 520.0);
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_miasma", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local info = null;
        if (smart)
        {
            info = F.assessBattle(_entity, this.getAgent());
            local livingEnemies = 0;
            foreach (foe in info.Enemies)
                if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && !foe.getFlags().has("undead")) ++livingEnemies;
            // Miasma deals ZERO damage to Undead -> never waste AP casting it against pure-undead armies!
            if (livingEnemies == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0 && ("TargetTile" in this.m) && this.m.TargetTile != null)
        {
            try {
                local ct = this.m.TargetTile;
                local livE = 0, livA = 0;
                local tiles = [ct];
                for (local d = 0; d < 6; ++d)
                    if (ct.hasNextTile(d)) tiles.push(ct.getNextTile(d));
                foreach (t in tiles)
                {
                    if (!t.IsOccupiedByActor) continue;
                    local occ = t.getEntity();
                    if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.getFlags().has("undead")) continue;
                    if (occ.isAlliedWith(_entity)) ++livA;
                    else if (occ.getMoraleState() != ::Const.MoraleState.Fleeing) ++livE;
                }
                if (livE == 0 || livA > livE)
                    this.m.Score = 0;
                else if (livE >= 2 && livA == 0)
                    this.m.Score *= 1.45;
            } catch (e) {}
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_horror", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        if (smart)
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local livingEnemies = 0;
            foreach (foe in info.Enemies)
                if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && !foe.getFlags().has("undead")) ++livingEnemies;
            if (livingEnemies == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0 && ("TargetTile" in this.m) && this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor)
        {
            try {
                local tgt = this.m.TargetTile.getEntity();
                if (tgt == null || ::MSU.isNull(tgt) || tgt.getFlags().has("undead") || tgt.getMoraleState() == ::Const.MoraleState.Ignore)
                {
                    this.m.Score = 0;
                }
                else
                {
                    local st = F.enemyLiveStats(tgt);
                    if (st.CanActThisRound && (F.isHeavyMeleeThreat(tgt) || tgt.getSkills().hasSkill("racial.champion")))
                        this.m.Score *= 1.40;
                }
            } catch (e) {}
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_drag", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (done && this.m.Score > 0 && ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            try {
                local tgt = ("TargetActor" in this.m) ? this.m.TargetActor : null;
                local dest = ("TargetTile" in this.m) ? this.m.TargetTile : null;
                if (tgt != null && !::MSU.isNull(tgt) && tgt.isAlive())
                {
                    local ts = tgt.getSkills();
                    local tt = tgt.getTile();
                    local myT = _entity.getTile();
                    local breaksDef = ts.hasSkill("effects.shieldwall") || ts.hasSkill("effects.spearwall") || ts.hasSkill("effects.riposte");
                    local isBacklineHVT = tgt.isArmedWithRangedWeapon() || tgt.getIdealRange() >= 2
                        || ts.hasSkill("actives.raise_undead") || ts.hasSkill("actives.horror")
                        || ts.hasSkill("actives.miasma") || ts.hasSkill("actives.rally_the_troops");
                    local dropsHeight = (dest != null && dest.Level < tt.Level) || (tt.Level > myT.Level);
                    // Veto pulling heavy melee killers adjacent to our Mentor or fragile ranged backline!
                    if (dest != null && F.isHeavyMeleeThreat(tgt))
                    {
                        foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
                        {
                            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap()) continue;
                            if ((F.isCasterRole(bro) || F.isRangedRole(bro)) && dest.getDistanceTo(bro.getTile()) <= 1)
                            {
                                this.m.Score = 0;
                                return done;
                            }
                        }
                    }
                    if (breaksDef || isBacklineHVT || dropsHeight)
                    {
                        this.m.Score *= 1.45;
                    }
                    else
                    {
                        // Avoid burning 4 AP + 18 Fat pulling an enemy already engaged by >= 2 of our melee allies!
                        local adjAllies = 0;
                        for (local d = 0; d < 6; ++d)
                        {
                            if (!tt.hasNextTile(d)) continue;
                            local nt = tt.getNextTile(d);
                            if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_entity)) ++adjAllies;
                        }
                        if (adjAllies >= 2 || tgt.getMoraleState() == ::Const.MoraleState.Fleeing)
                            this.m.Score *= 0.25;
                    }
                }
            } catch (e) {}
        }
        return done;
    };
});

// Yield melee attacks ONLY when our ironclad safe Phase-1 tactical combo wait (wait_combo_inzoc / wait_buff_expire) triggers,
// so fast Cleaver/Sword/Polearm DPS waits for slower Hammer/2H Mace/Tank allies to strip armor & surround before bursting in Phase 2!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_default", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local wPlan = F.evaluateTacticalWait(_entity, info, this.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/autopilot_attack_alternate", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local wPlan = F.evaluateTacticalWait(_entity, info, this.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

// Gen 35: Zero-friendly-fire & timing optimization for Polearm Reap, 2H Hammer Shatter / Swings, Line Splits, 360 Thresh/Round Swing,
// Cleaver Decapitate (both player brothers & Lich King / PlayerAnimals), and Mace Strike Down / Knock Out!
// Note: when empty-tile shift aiming is selected to avoid friendly fire, onExecute safely invokes skill.use(TargetTile) directly.
local function isAlliedBeastAoEActor( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return false;
    try {
        if (_entity.getFaction() == ::Const.Faction.PlayerAnimals)
        {
            local sk = _entity.getSkills();
            if (sk != null && (sk.hasSkill("actives.sweep") || sk.hasSkill("actives.uproot")))
                return true;
        }
    } catch (e) {}
    return false;
}

local function safeEmptyTileAoEExecute( _behavior, _entity )
{
    local sk = null;
    try { sk = _behavior.m.Skill; } catch (eAoESk) { sk = null; }
    if (((::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
            || isAlliedBeastAoEActor(_entity))
        && _behavior.m.TargetTile != null && !_behavior.m.TargetTile.IsOccupiedByActor
        && sk != null)
    {
        local tt = _behavior.m.TargetTile;
        _behavior.m.TargetTile = null;
        try { _behavior.m.Skill = null; } catch (eAoEClr) {}
        if (sk.isUsable() && sk.isAffordable() && sk.isUsableOn(tt, _entity.getTile()))
        {
            _behavior.getAgent().adjustCameraToTarget(tt);
            if (sk.use(tt))
            {
                if (!_entity.isHiddenToPlayer())
                    _behavior.getAgent().declareAction();
                if (sk.getDelay() != 0)
                    _behavior.getAgent().declareEvaluationDelay(sk.getDelay());
            }
        }
        return true;
    }
    return false;
}

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_reap", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.isLivePlacedActor(_entity) ? F.evaluateSmartMeleeAoE(this, _entity, 0.0, "reap") : ::Const.AI.Behavior.Score.Zero;
            return true;
        }
        return __original(_entity);
    };
    q.onExecute = @(__original) function( _entity ) {
        if (safeEmptyTileAoEExecute(this, _entity))
            return true;
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_swing", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if ((::Autopilot.conf("bgpSmartFrontline")
                && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
            || isAlliedBeastAoEActor(_entity))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.isLivePlacedActor(_entity) ? F.evaluateSmartMeleeAoE(this, _entity, 0.0, "swing") : ::Const.AI.Behavior.Score.Zero;
            return true;
        }
        return __original(_entity);
    };
    q.onExecute = @(__original) function( _entity ) {
        if (safeEmptyTileAoEExecute(this, _entity))
            return true;
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_split", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if ((::Autopilot.conf("bgpSmartFrontline")
                && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
            || isAlliedBeastAoEActor(_entity))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.isLivePlacedActor(_entity) ? F.evaluateSmartMeleeAoE(this, _entity, 0.0, "split") : ::Const.AI.Behavior.Score.Zero;
            return true;
        }
        return __original(_entity);
    };
    q.onExecute = @(__original) function( _entity ) {
        if (safeEmptyTileAoEExecute(this, _entity))
            return true;
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_thresh", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.isLivePlacedActor(_entity) ? F.evaluateSmartMeleeAoE(this, _entity, 0.0, "thresh") : ::Const.AI.Behavior.Score.Zero;
            return true;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_decapitate", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.isLivePlacedActor(_entity) ? F.evaluateSmartDecapitate(this, _entity, 0.0) : ::Const.AI.Behavior.Score.Zero;
            return true;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_knock_out", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (done && ::Autopilot.conf("bgpSmartFrontline") && ::Autopilot.isUnderAIControl(_entity))
            this.m.Score = F.evaluateSmartKnockOut(this, _entity, this.m.Score);
        return done;
    };
});

// Track last round player-side Curse of Ages was cast for 2-round AI pacing cooldown.
::BGP.HooksMod.hook("scripts/skills/actives/bgp_necro_curse_of_ages_skill", function(q) {
    q.onUse = @(__original) function( _user, _targetTile ) {
        local ret = __original(_user, _targetTile);
        if (ret && _user != null && !::MSU.isNull(_user) && _user.getFaction() == ::Const.Faction.Player)
            F.battleState().LastCurseRound = ::Time.getRound();
        return ret;
    };
});

// Gate Reforged RF_CoverAlly (costs 4 AP, 20 Fatigue, and debuffs caster's own MSk/MDef!):
// never let player brothers burn 4 AP & self-debuff to "cover" disposable undead summons or healthy melee tanks;
// restrict strictly to rescuing Mentor, a ranged backliner, or a critically wounded unshielded brother (<= 40% HP)!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rf_cover_ally", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0)
            return score;
        if (::Autopilot.conf("bgpSmartFrontline") && ::Autopilot.isUnderAIControl(_entity))
        {
            local ally = this.m.TargetAlly;
            if (ally == null || ::MSU.isNull(ally) || ally.getFaction() != ::Const.Faction.Player)
                return ::Const.AI.Behavior.Score.Zero;
            local isEmergencyAlly = F.isCasterRole(ally) || F.isRangedRole(ally)
                || (!::BGP.hasShield(ally) && ally.getHitpointsPct() <= 0.40);
            if (F.FeatureSwitches.G82LivingTactics)
            {
                if (_entity.getHitpointsPct() < 0.55 || ally.isTurnDone()
                    || ally.getCurrentProperties().IsStunned || ally.getCurrentProperties().IsRooted
                    || ally.getMoraleState() == ::Const.MoraleState.Fleeing
                    || ally.getSkills().hasSkill("effects.rf_covered_by_ally"))
                    return ::Const.AI.Behavior.Score.Zero;
                local covFat = 20;
                local covSk = _entity.getSkills().getSkillByID("actives.rf_cover_ally");
                if (covSk != null) covFat = covSk.getFatigueCost();
                if (_entity.getFatigueMax() - _entity.getFatigue() < covFat + 15)
                    return ::Const.AI.Behavior.Score.Zero;
                local fwSk = ally.getSkills().getSkillByID("actives.footwork");
                if (fwSk != null && !fwSk.isHidden() && fwSk.isUsable() && fwSk.isAffordable())
                    return ::Const.AI.Behavior.Score.Zero;
                local alTile = ally.getTile();
                local allyAP = ally.getActionPoints();
                local allyFatLeft = ally.getFatigueMax() - ally.getFatigue();
                local canEscape = false;
                for (local dE = 0; dE < 6; ++dE)
                {
                    if (!alTile.hasNextTile(dE)) continue;
                    local escT = alTile.getNextTile(dE);
                    if (!escT.IsEmpty || ::Math.abs(escT.Level - alTile.Level) > 1) continue;
                    if (escT.getZoneOfControlCountOtherThan(ally.getAlliedFactions()) > 0) continue;
                    if (this.hasNegativeTileEffect(escT, ally)) continue;
                    local apReq = ally.getActionPointCosts()[escT.Type] + ally.getActionPointCosts()[alTile.Type];
                    local fatReq = ally.getFatigueCosts()[escT.Type] + ally.getFatigueCosts()[alTile.Type];
                    if (apReq <= allyAP && fatReq <= allyFatLeft)
                    {
                        canEscape = true;
                        break;
                    }
                }
                if (!canEscape)
                    return ::Const.AI.Behavior.Score.Zero;
                local shield = ::BGP.hasShield(ally);
                local armorMax = ::Math.max(1, ally.getArmorMax(::Const.BodyPart.Body));
                local alZoc = alTile.getZoneOfControlCountOtherThan(ally.getAlliedFactions());
                isEmergencyAlly = isEmergencyAlly || (shield && ally.getHitpointsPct() <= 0.28 && alZoc >= 2)
                    || (!shield && ally.getHitpointsPct() <= 0.55 && ally.getArmor(::Const.BodyPart.Body) < armorMax * 0.35);
                if (!isEmergencyAlly)
                    return ::Const.AI.Behavior.Score.Zero;
                // Opportunity-cost check: skip Cover Ally if caster can kill an adjacent threat or stun the sole threat!
                local myTileC = _entity.getTile();
                local priC = F.cheapestMeleeSkill(_entity);
                local stunC = _entity.getSkills().getSkillByID("actives.knock_out");
                if (stunC == null) stunC = _entity.getSkills().getSkillByID("actives.strike_down");
                local zocEnemies = [];
                for (local dZ = 0; dZ < 6; ++dZ)
                {
                    if (!alTile.hasNextTile(dZ)) continue;
                    local zt = alTile.getNextTile(dZ);
                    if (!zt.IsOccupiedByActor || ::Math.abs(zt.Level - alTile.Level) > 1) continue;
                    local ze = zt.getEntity();
                    if (ze != null && !::MSU.isNull(ze) && ze.isAlive() && !ze.isAlliedWith(ally)
                        && ze.getMoraleState() != ::Const.MoraleState.Fleeing && !ze.getCurrentProperties().IsStunned)
                        zocEnemies.push(ze);
                }
                local hasLiveThreat = zocEnemies.len() >= 2;
                foreach (ze in zocEnemies)
                {
                    if (!ze.isTurnDone()) hasLiveThreat = true;
                    local zt = ze.isPlacedOnMap() ? ze.getTile() : null;
                    if (myTileC != null && zt != null && myTileC.getDistanceTo(zt) == 1 && ::Math.abs(myTileC.Level - zt.Level) <= 1)
                    {
                        if (priC != null && priC.isUsable() && priC.isAffordable() && priC.getHitchance(ze) >= 50)
                        {
                            local edC = priC.getExpectedDamage(ze);
                            if ((edC.HitpointDamage + edC.DirectDamage) * 1.10 >= ze.getHitpoints())
                                return ::Const.AI.Behavior.Score.Zero;
                        }
                        if (zocEnemies.len() == 1 && stunC != null && !stunC.isHidden() && stunC.isUsable() && stunC.isAffordable()
                            && !ze.getCurrentProperties().IsImmuneToStun && !ze.getSkills().hasSkill("effects.indomitable")
                            && stunC.getHitchance(ze) >= 55)
                            return ::Const.AI.Behavior.Score.Zero;
                    }
                }
                if (!hasLiveThreat)
                    return ::Const.AI.Behavior.Score.Zero;
            }
            if (!isEmergencyAlly || _entity.getHitpointsPct() < 0.50)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Track per-round Infusion casts so Mentor never casts Infusion twice on the same undead target in one turn.
::BGP.HooksMod.hook("scripts/skills/actives/bgp_necro_infusion_skill", function(q) {
    q.m.BGPAutoInfuseRound <- -1;
    q.m.BGPAutoInfuseTargets <- null;
    q.onCombatStarted = @(__original) function() {
        __original();
        this.m.BGPAutoInfuseRound = -1;
        this.m.BGPAutoInfuseTargets = null;
    };
    q.onUse = @(__original) function(user, tile) {
        local ent = tile != null && tile.IsOccupiedByActor ? tile.getEntity() : null;
        local id = ent != null ? ent.getID() : -1;
        local result = __original(user, tile);
        if (result && id != -1) {
            if (this.m.BGPAutoInfuseRound != ::Time.getRound()) {
                this.m.BGPAutoInfuseRound = ::Time.getRound();
                this.m.BGPAutoInfuseTargets = {};
            }
            this.m.BGPAutoInfuseTargets[id] <- true;
        }
        return result;
    };
});

// Keep per-target history on the skill so toggling Autopilot cannot reset it mid-round.
::BGP.HooksMod.hook("scripts/skills/actives/bgp_necro_possess_skill", function(q) {
    q.m.BGPAutoPossessRound <- -1;
    q.m.BGPAutoPossessTargets <- null;
    q.onCombatStarted = @(__original) function() {
        __original();
        this.m.BGPAutoPossessRound = -1;
        this.m.BGPAutoPossessTargets = null;
    };
    q.onUse = @(__original) function(user, tile) {
        local id = tile.getEntity().getID();
        local result = __original(user, tile);
        if (result) {
            if (this.m.BGPAutoPossessRound != ::Time.getRound()) {
                this.m.BGPAutoPossessRound = ::Time.getRound();
                this.m.BGPAutoPossessTargets = {};
            }
            this.m.BGPAutoPossessTargets[id] <- true;
        }
        return result;
    };
});

// Gen 55 + Gen 62: Crossbow `effects.rf_take_aim` zero-cover/zero-FF evaluation parity + Top-3 Ranged Target Rollout (`g62_ranged_rollout`)!
// The native bow behavior has already selected a legal target. Compare
// the two real attacks on that same hex, including AP, fatigue and arrows.
F.bowShots <- function(actor,skill)
{
    if (skill==null || skill.getID()!="actives.quick_shot" || !skill.isUsable() || !skill.isAffordable()) return 1;
    local ammo=actor.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
    if (ammo==null || ammo.getAmmo()<2 || !A.canSequence(actor,skill,skill)) return 1;
    return 2;
};

F.chooseBowShot <- function(actor,selected,tile)
{
    if (selected==null || ::MSU.isNull(selected) || selected.isGarbage()
        || selected.getID()!="actives.aimed_shot" || tile==null || !tile.IsOccupiedByActor || !tile.IsVisibleForPlayer)
        return selected;
    local foe=tile.getEntity(), qs=actor.getSkills().getSkillByID("actives.quick_shot");
    if (!this.isLivePlacedActor(foe) || foe.isHiddenToPlayer() || !foe.isAttackable() || foe.isAlliedWith(actor)
        || qs==null || qs.isGarbage() || qs.isHidden() || !qs.isUsable() || !qs.isAffordable()
        || !qs.isInRange(tile) || !qs.isUsableOn(tile) || this.bowShots(actor,qs)<2) return selected;
    // A second projectile is not worth increasing the risk to an adjacent ally.
    if (actor.getTile().getDistanceTo(tile)>=::Const.Combat.DiversionMinDist)
        foreach (near in ::std.Tile.iterAdjacent(tile))
            if (near.IsOccupiedByActor && near.getEntity().isAlliedWith(actor)) return selected;
    local fast=this.computeSkillExpectedDamage(actor,qs,foe);
    if (fast.Hit<38 || fast.ExpVal<=0.0) return selected;
    local aimed=this.computeSkillExpectedDamage(actor,selected,foe);
    local twoKills=1.0-(1.0-fast.PKill)*(1.0-fast.PKill);
    if (aimed.PKill>0.55 && twoKills<aimed.PKill) return selected;
    local pair=fast.ExpVal*(1.0+0.92*(1.0-fast.PKill))+twoKills*20;
    local one=aimed.ExpVal+aimed.PKill*20;
    return pair>one*1.15 && fast.Hit+24>=aimed.Hit?qs:selected;
};

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_bow", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        if (smart && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
        {
            local infoW = F.assessBattle(_entity, this.getAgent());
            local wPlan = F.evaluateTacticalWait(_entity, infoW, this.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
            {
                try { this.m.TargetTile = null; } catch (eTT) {}
                try { this.m.Skill = null; } catch (eSk) {}
                try { this.m.SelectedSkill = null; } catch (eSSk) {}
                this.m.Score = 0;
                return true;
            }
        }
        local w = _entity.getMainhandItem();
        local isXbow = false;
        try { isXbow = w != null && w.isWeaponType(::Const.Items.WeaponType.Crossbow); } catch (e) {}
        local aimXbow = smart && isXbow && _entity.getSkills().hasSkill("effects.rf_take_aim");
        local done = false;
        if (aimXbow)
        {
            local props = this.getProperties();
            local saved = props.TargetPriorityHittingAlliesMult;
            props.TargetPriorityHittingAlliesMult = 1.0;
            try { done = __original(_entity); }
            catch (err) { props.TargetPriorityHittingAlliesMult = saved; throw err; }
            props.TargetPriorityHittingAlliesMult = saved;
        }
        else
        {
            done = __original(_entity);
        }

        if (done && this.m.Score > 0 && smart && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion"))
        {
            try {
                local sk = null;
                try { sk = this.m.Skill; } catch (eSk0) { try { sk = this.m.SelectedSkill; } catch (eSk0b) {} }
                local curTT = this.m.TargetTile;
                if (sk != null && curTT != null && curTT.IsOccupiedByActor && sk.isRanged() && !sk.m.IsAOE)
                {
                    local myT = _entity.getTile();
                    local minR = sk.getMinRange();
                    local maxR = sk.getMaxRange() + myT.Level;
                    local enemies = F.collectEnemies(_entity, this.getAgent());
                    local props = this.getProperties();
                    local saved2 = props.TargetPriorityHittingAlliesMult;
                    if (aimXbow) props.TargetPriorityHittingAlliesMult = 1.0;
                    local cands = [];
                    try {
                        foreach (foe in enemies)
                        {
                            if (myT == null || !F.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ft = foe.getTile();
                            if (ft == null) continue;
                            local d = myT.getDistanceTo(ft);
                            if (d < minR || d > maxR) continue;
                            local usable = false;
                            try { usable = sk.isUsableOn(ft, myT); } catch (e2) { usable = false; }
                            if (!usable) continue;
                            local tv = ("scoreRangedTarget" in this)
                                ? this.scoreRangedTarget(_entity, foe, sk)
                                : (this.queryTargetValue(_entity, foe, sk) * (sk.getHitchance(foe) * 0.01));
                            if (tv > 0.0)
                                cands.push({ Target = foe, Tile = ft, TV = tv });
                        }
                    } catch (e3) {}
                    if (aimXbow) props.TargetPriorityHittingAlliesMult = saved2;

                    if (cands.len() >= 2)
                    {
                        cands.sort(@(a, b) b.TV <=> a.TV);
                        local maxKB = F.isStepOverBudget65(_entity) ? 2 : 3;
                        local top3 = [];
                        local best2H = null;
                        local bestRng = null;
                        foreach (c in cands)
                        {
                            if (c.TV >= cands[0].TV * 0.55)
                            {
                                local cp = F.getUnitDynamicProfile(c.Target);
                                if (best2H == null && !cp.HasShield && (cp.Has2HMelee || cp.MaxMeleeReach >= 2))
                                    best2H = c;
                                if (bestRng == null && (c.Target.isArmedWithRangedWeapon() || cp.HasProjectileRanged || cp.IsCaster))
                                    bestRng = c;
                            }
                            if (top3.len() < maxKB && c.TV >= cands[0].TV * 0.85)
                                top3.push(c);
                        }
                        foreach (hvtC in [best2H, bestRng])
                        {
                            if (hvtC == null) continue;
                            local dupH = false;
                            foreach (t0 in top3) if (t0.Target.getID() == hvtC.Target.getID()) { dupH = true; break; }
                            if (!dupH)
                            {
                                if (top3.len() < maxKB) top3.push(hvtC);
                                else if (top3.len() > 1) top3[top3.len() - 1] = hvtC;
                            }
                        }
                        if (top3.len() >= 2)
                        {
                            local nShots=F.bowShots(_entity,sk);
                            local evs = [];
                            local sumEV = 0.0;
                            foreach (c in top3)
                            {
                                local ev = F.evaluateMicroRollout(_entity, myT, c.Target, sk, nShots);
                                evs.push(ev);
                                sumEV += ev;
                            }
                            local meanEV = sumEV / top3.len().tofloat();
                            local useAsymB = F.FeatureSwitches.AsymRiskScore;
                            local tauB = ::Math.maxf(4.0, F.FeatureSwitches.AsymTau);
                            local bestTile = top3[0].Tile;
                            local bestTot = -99999.0;
                            for (local i = 0; i < top3.len(); ++i)
                            {
                                local roDeltaB = evs[i] - meanEV;
                                local tot = top3[i].TV;
                                if (useAsymB && top3[i].TV > 0.0)
                                {
                                    local zB = F.tanhApprox(roDeltaB / tauB);
                                    tot = top3[i].TV * ::Math.exp(0.14 * ::Math.maxf(zB, 0.0) + 0.28 * ::Math.minf(zB, 0.0));
                                }
                                else
                                {
                                    tot = top3[i].TV * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDeltaB * 0.0055)));
                                }
                                if (tot > bestTot) { bestTot = tot; bestTile = top3[i].Tile; }
                            }
                            this.m.TargetTile = bestTile;
                        }
                    }
                }
            } catch (e) {}
        }
        local petArcher=_entity.getFaction()==::Const.Faction.PlayerAnimals && "PaleSovereign" in ::getroottable()
            && "isChampionWeaponAI" in ::PaleSovereign && ::PaleSovereign.isChampionWeaponAI(_entity)
            && ::Autopilot.conf("bgpSmartFrontline");
        if (done && (smart || petArcher) && this.m.Score>0 && w!=null && w.isWeaponType(::Const.Items.WeaponType.Bow))
        {
            local selected=null, slot="Skill";
            try { selected=this.m.Skill; } catch (absent) {}
            if (selected==null)
            {
                slot="SelectedSkill";
                try { selected=this.m.SelectedSkill; } catch (absent) {}
            }
            if (selected!=null && !::MSU.isNull(selected))
            {
                local choice=F.chooseBowShot(_entity,selected,this.m.TargetTile);
                if (choice!=selected) this.m[slot]=selected instanceof ::WeakTableRef?::MSU.asWeakTableRef(choice):choice;
            }
        }
        return done;
    };
});

// Gen 56 (`smart_lash_crush`): Precision Stamina, Body-Armor & Steel-Brow EV Discipline for Crush/Demolish Armor & Flail/Poleflail Lash!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_crush_armor", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return done;
        if (!::Autopilot.isUnderAIControl(_entity) && _entity.getFaction() != ::Const.Faction.PlayerAnimals)
            return done;
        try {
            local sk = null;
            try { sk = this.m.Skill; } catch (eSk1) { sk = null; }
            local tt = null;
            try { tt = this.m.TargetTile; } catch (eTt1) { tt = null; }
            local foe = (tt != null && tt.IsOccupiedByActor) ? tt.getEntity() : null;
            if (foe == null && ("BestTarget" in this.m) && this.m.BestTarget != null)
                foe = (typeof this.m.BestTarget == "table" && ("Target" in this.m.BestTarget)) ? this.m.BestTarget.Target : this.m.BestTarget;
            if (sk != null && foe != null)
            {
                local bArm = foe.getArmor(::Const.BodyPart.Body);
                local hp = foe.getHitpoints();
                local availFat = _entity.getFlags().has("undead") ? 999 : (_entity.getFatigueMax() - _entity.getFatigue());
                local skFat = sk.getFatigueCost();
                local prim = F.cheapestMeleeSkill(_entity);
                local primKills = false;
                if (prim != null)
                {
                    try {
                        local d = prim.getExpectedDamage(foe);
                        if (d.HitpointDamage + d.DirectDamage >= hp * 0.70) primKills = true;
                    } catch (e2) {}
                }
                // Gen 62 Critical Bugfix: 2H Hammer `actives.smite` ALREADY deals 200% armor damage + full HP / 50% direct damage + Stagger,
                // whereas `actives.demolish_armor` caps HP damage at 10! NEVER waste 6 AP on Demolish Armor when Smite is available!
                local has2HSmite = (sk.getID() == "actives.demolish_armor" && _entity.getSkills().hasSkill("actives.smite"));
                if (has2HSmite || bArm < 185 || hp <= 45 || availFat < skFat + 22 || primKills)
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
                else if (bArm >= 210 && hp >= 75)
                {
                    this.m.Score *= 1.28;
                }
            }
        } catch (e) {}
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_lash", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return done;
        if (!::Autopilot.isUnderAIControl(_entity) && _entity.getFaction() != ::Const.Faction.PlayerAnimals)
            return done;
        try {
            local sk = null;
            try { sk = this.m.Skill; } catch (eSk2) { sk = null; }
            local tt = null;
            try { tt = this.m.TargetTile; } catch (eTt2) { tt = null; }
            local foe = (tt != null && tt.IsOccupiedByActor) ? tt.getEntity() : null;
            if (foe == null && ("BestTarget" in this.m) && this.m.BestTarget != null)
                foe = (typeof this.m.BestTarget == "table" && ("Target" in this.m.BestTarget)) ? this.m.BestTarget.Target : this.m.BestTarget;
            if (sk != null && foe != null)
            {
                local bArm = foe.getArmor(::Const.BodyPart.Body);
                local hArm = foe.getArmor(::Const.BodyPart.Head);
                local hp = foe.getHitpoints();
                local availFat = _entity.getFlags().has("undead") ? 999 : (_entity.getFatigueMax() - _entity.getFatigue());
                local skFat = sk.getFatigueCost();
                local prim = F.cheapestMeleeSkill(_entity);
                local primKills = false;
                if (prim != null)
                {
                    try {
                        local d = prim.getExpectedDamage(foe);
                        if (d.HitpointDamage + d.DirectDamage >= hp * 0.85) primKills = true;
                    } catch (e2) {}
                }
                if (foe.getSkills().hasSkill("perk.steel_brow") || hArm >= 95 || availFat < skFat + 18 || primKills
                    || (bArm < hArm + 35 && !(hArm == 0 && bArm >= 50)))
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
                else if (hArm <= 60 && bArm >= 120)
                {
                    this.m.Score *= 1.38;
                }
            }
        } catch (e) {}
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_splitshield", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return done;
        if (!::Autopilot.isUnderAIControl(_entity) && _entity.getFaction() != ::Const.Faction.PlayerAnimals)
            return done;
        try {
            local mh = _entity.getMainhandItem();
            local tt = ("TargetTile" in this.m) ? this.m.TargetTile : null;
            local foe = (tt != null && tt.IsOccupiedByActor) ? tt.getEntity() : (("TargetActor" in this.m) ? this.m.TargetActor : null);
            local sh = foe != null ? foe.getOffhandItem() : null;
            if (mh != null && foe != null && sh != null)
            {
                local rawSDmg = mh.getShieldDamage();
                if (_entity.getSkills().hasSkill("perk.mastery.axe"))
                    rawSDmg = ::Math.floor(rawSDmg * 1.5);
                local effSDmg = foe.getSkills().hasSkill("perk.shield_expert") ? ::Math.max(1, ::Math.floor(rawSDmg * 0.5)) : rawSDmg;
                local sCond = sh.getCondition();
                local atk = F.cheapestMeleeSkill(_entity);
                local hit = 55;
                local primKills = false;
                if (atk != null)
                {
                    try {
                        hit = atk.getHitchance(foe);
                        local d = atk.getExpectedDamage(foe);
                        if (hit >= 52 && d.HitpointDamage + d.DirectDamage >= foe.getHitpoints() * 0.85)
                            primKills = true;
                    } catch (e2) {}
                }
                local hasSW = foe.getSkills().hasSkill("effects.shieldwall");
                local worthSplit = foe.getFlags().has("skeleton");
                // Gen 63 (`g63_s4_ancient_breaker`): Exact `effSDmg` accounting for Axe Mastery (`1.5x`) and foe `perk.shield_expert` (`0.5x`)!
                // - 1-hit shatter (`effSDmg >= sCond`) beats Attack.Default (~1000) on worthSplit or <=45%-hit shields unless a high-hit normal strike already kills `foe`!
                // - 2-hit shatter (`sCond <= effSDmg * 2`) cracks worthSplit Shieldwall / Skeleton / Heavy-Armor turtles (`<=48%` hit)!
                if (primKills)
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
                else if (effSDmg >= sCond && (worthSplit || hit <= 45) && (hasSW || hit <= 64 || foe.getHitpoints() >= 40))
                {
                    this.m.Score = ::Math.maxf(this.m.Score * 2.2, 1350.0);
                }
                else if (worthSplit && sCond <= effSDmg * 2 && effSDmg >= 16 && (hasSW || hit <= 48) && foe.getHitpoints() >= 35)
                {
                    this.m.Score = ::Math.maxf(this.m.Score * 1.75, 1180.0);
                }
                else if (sCond > effSDmg * 2 && hit >= 28)
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
            }
        } catch (e) {}
        return done;
    };
});

// Gen 58 (`fix_rotation_polearm_safe`): Prevent Vanilla `ai_defend_rotation` (generator — MUST hook `evaluate()`) from swapping
// Row-2 2-tile Polearms / Archers / Mentor into frontline enemy ZoC!
// - Autopilot player brothers (`Faction.Player`) use `bgp_autopilot_frontline` (`rotate_rescue`) exclusively.
// - `PlayerAnimals` (summoned skeletons, etc.) may only rotate a `Faction.Player` ally into a strictly safer tile (`myZone < allyZone`)
//   and NEVER put a 2-tile Polearm, Ranged, or Caster brother into `myZone > 0`!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_rotation", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline"))
        {
            if (::Autopilot.isUnderAIControl(_entity))
            {
                this.m.Thread = null;
                this.m.TargetTile = null;
                this.m.Score = 0;
                return true;
            }
            if (_entity.getFaction() == ::Const.Faction.PlayerAnimals)
            {
                // Formation undead (Lich King & Bound Triarius) use `PaleChampionRotation` (`Order = 20`) exclusively;
                // other raised undead never rotate away an active `perk.rf_exploit_opening` counter-window!
                local isFormRot = false;
                try { isFormRot = ("PaleSovereign" in ::getroottable()) && (::PaleSovereign.isChampionAI(_entity) || ::PaleSovereign.isFormationUndead(_entity)); } catch (eFR) {}
                local expRot = _entity.getSkills().getSkillByID("perk.rf_exploit_opening");
                if (isFormRot || (expRot != null && !expRot.isHidden()))
                {
                    this.m.Thread = null;
                    this.m.TargetTile = null;
                    this.m.Score = 0;
                    return true;
                }
                local done = __original(_entity);
                if (done && this.m.Score > 0 && this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor)
                {
                    local ally = this.m.TargetTile.getEntity();
                    if (ally != null && !::MSU.isNull(ally) && ally.getFaction() == ::Const.Faction.Player)
                    {
                        local myZone = _entity.getTile().getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                        local allyZone = this.m.TargetTile.getZoneOfControlCountOtherThan(ally.getAlliedFactions());
                        local allyReach2 = !::BGP.hasShield(ally) && ally.getIdealRange() >= 2;
                        local allyWantsZeroZoC = allyReach2 || F.isRangedRole(ally) || F.isCasterRole(ally);
                        if (myZone >= allyZone || (allyWantsZeroZoC && myZone > 0 && !(F.isCasterRole(ally) && myZone < allyZone)))
                        {
                            this.m.TargetTile = null;
                            this.m.Score = 0;
                        }
                    }
                }
                return done;
            }
        }
        return __original(_entity);
    };
});

::BGP.Autopilot.Frontline.applyRoleAndBagParity <- function( _actor, _agent, _allowAddBehaviors = false )
{
    if (_actor == null || _agent == null || !::Autopilot.conf("bgpSmartFrontline"))
        return;
    local skills = _actor.getSkills();
    local weights = "autopilot_mults" in _agent ? _agent.autopilot_mults : _agent.m.Properties.BehaviorMult;
    local isRanged = this.isRangedRole(_actor);
    local isCaster = this.isCasterRole(_actor);
    local hasShield = ::BGP.hasShield(_actor);

    // 1. Parity Fix: Unshielded 2H / Polearm / Duelist / Fencer DPS must NOT run `ai_protect` (walking backward to bodyguard Banner/Marshal),
    // and use headless-tuned flanking & formation weights (except armor-shredding Hammers which stay in line to crack heavy-armor Knights/Footmen!).
    if (!hasShield && !isRanged && !isCaster)
    {
        if (::Const.AI.Behavior.ID.Protect < weights.len())
            weights[::Const.AI.Behavior.ID.Protect] = 0.0;
        if (::Const.AI.Behavior.ID.Protect < _agent.m.Properties.BehaviorMult.len())
            _agent.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Protect] = 0.0;
        if (this.isArmorShredder(_actor))
        {
            _agent.m.Properties.EngageFlankingMult = 1.05;
            _agent.m.Properties.OverallFormationMult = 1.15;
        }
        else
        {
            _agent.m.Properties.EngageFlankingMult = 1.95;
            _agent.m.Properties.OverallFormationMult = 0.85;
        }
        _agent.m.Properties.EngageTargetMultipleOpponentsMult = 1.25;
    }

    // 2. Gen 55/60 Ranged Friendly-Fire & Bullseye/TTR Algebra Calibration:
    // - `perk.rf_through_the_ranks` (0% friendly fire): `0.42`
    // - `perk.bullseye` (Bowman `p16` reduced cover penalty): `0.40`
    // - Un-aimed Crossbow / other without TTR/Bullseye: `0.25`
    if (isRanged)
    {
        _agent.m.Properties.TargetPriorityHittingAlliesMult = skills.hasSkill("perk.rf_through_the_ranks")
            ? 0.42
            : (skills.hasSkill("perk.bullseye") ? 0.40 : 0.25);
        if (!skills.hasSkill("actives.footwork") && !skills.hasSkill("actives.rf_move_under_cover")
            && this.findBestBagMeleeWeapon(_actor) != null)
        {
            weights[::Const.AI.Behavior.ID.Disengage] = 0.35;
            if (::Const.AI.Behavior.ID.SwitchToMelee < weights.len())
                weights[::Const.AI.Behavior.ID.SwitchToMelee] = 3.0;
        }
    }

    // 3. Parity Fix: Attach missing Backpack (`ItemSlot.Bag`) weapon behaviors on `enableAIControl()` before behavior sorting!
    if (_allowAddBehaviors)
    {
        local bag = _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag);
        local hasBagMelee = false, hasBagRanged = false, hasBagBowOrXbow = false, hasBagShield = false;
        foreach (it in bag)
        {
            if (it == null) continue;
            try {
                if (it.isItemType(::Const.Items.ItemType.MeleeWeapon)) hasBagMelee = true;
                if (it.isItemType(::Const.Items.ItemType.RangedWeapon))
                {
                    hasBagRanged = true;
                    if (!it.isItemType(::Const.Items.ItemType.Ammo))
                        hasBagBowOrXbow = true;
                }
                if (it.isItemType(::Const.Items.ItemType.Shield)) hasBagShield = true;
            } catch (e) {}
        }
        local ensureBeh = function( idKey, scriptPath ) {
            if (!(idKey in ::Const.AI.Behavior.ID)) return;
            local bid = ::Const.AI.Behavior.ID[idKey];
            if (_agent.getBehavior(bid) == null)
            {
                try { _agent.addBehavior(::new(scriptPath)); } catch (e) {}
            }
        };
        if (hasBagMelee)
        {
            ensureBeh("EngageMelee", "scripts/ai/tactical/behaviors/ai_engage_melee");
            ensureBeh("AttackDefault", "scripts/ai/tactical/behaviors/ai_attack_default");
            ensureBeh("CrushArmor", "scripts/ai/tactical/behaviors/ai_attack_crush_armor");
            ensureBeh("Decapitate", "scripts/ai/tactical/behaviors/ai_attack_decapitate");
            ensureBeh("KnockOut", "scripts/ai/tactical/behaviors/ai_attack_knock_out");
            ensureBeh("Puncture", "scripts/ai/tactical/behaviors/ai_attack_puncture");
            ensureBeh("Split", "scripts/ai/tactical/behaviors/ai_attack_split");
            ensureBeh("SplitShield", "scripts/ai/tactical/behaviors/ai_attack_splitshield");
            ensureBeh("Swing", "scripts/ai/tactical/behaviors/ai_attack_swing");
            ensureBeh("Reap", "scripts/ai/tactical/behaviors/ai_attack_reap");
            ensureBeh("Thresh", "scripts/ai/tactical/behaviors/ai_attack_thresh");
            ensureBeh("Gash", "scripts/ai/tactical/behaviors/ai_attack_gash");
            ensureBeh("Lash", "scripts/ai/tactical/behaviors/ai_attack_lash");
            ensureBeh("Riposte", "scripts/ai/tactical/behaviors/ai_defend_riposte");
            ensureBeh("Spearwall", "scripts/ai/tactical/behaviors/ai_defend_spearwall");
        }
        if (hasBagShield)
        {
            ensureBeh("Shieldwall", "scripts/ai/tactical/behaviors/ai_defend_shieldwall");
            ensureBeh("KnockBack", "scripts/ai/tactical/behaviors/ai_defend_knock_back");
        }
        if (hasBagRanged)
        {
            if (hasBagBowOrXbow)
                ensureBeh("EngageRanged", "scripts/ai/tactical/behaviors/ai_engage_ranged");
            ensureBeh("AttackBow", "scripts/ai/tactical/behaviors/ai_attack_bow");
            ensureBeh("AttackHandgonne", "scripts/ai/tactical/behaviors/ai_attack_handgonne");
            ensureBeh("Reload", "scripts/ai/tactical/behaviors/ai_reload");
            ensureBeh("SwitchToRanged", "scripts/ai/tactical/behaviors/ai_switchto_ranged");
        }
    }
};

::BGP.HooksMod.hook("scripts/entity/tactical/player", function(q) {
    q.enableAIControl = @(__original) function() {
        __original();
        local agent = this.getAIAgent();
        agent.addBehavior(::new("scripts/ai/bgp_autopilot_frontline"));
        local skills = this.getSkills();
        local weights = "autopilot_mults" in agent ? agent.autopilot_mults : agent.m.Properties.BehaviorMult;

        F.applyRoleAndBagParity(this, agent, true);

        local eligible = skills.getSkillsByFunction(@(s) s.getID() in A.Actions
            && (s.getID() != "actives.possess_undead" || s.ClassName == "bgp_necro_possess_skill")
            && s.getID() != "actives.unleash_companion");
        if (eligible.len() > 0) {
            agent.addBehavior(::new("scripts/ai/bgp_autopilot_tactics"));
            local possess = skills.getSkillByID("actives.possess_undead");
            if (possess != null && possess.ClassName == "bgp_necro_possess_skill")
                agent.removeBehavior(::Const.AI.Behavior.ID.PossessUndead);
            if (skills.hasSkill("actives.bgp_necro_raise")) {
                if (agent.getBehavior(::Const.AI.Behavior.ID.EngageRanged) == null)
                    agent.addBehavior(::new("scripts/ai/tactical/behaviors/ai_engage_ranged"));
                agent.removeBehavior(::Const.AI.Behavior.ID.Protect);
                weights[::Const.AI.Behavior.ID.EngageMelee] = ::Autopilot.conf("bgpSmartFrontline") ? 0.0 : 0.18;
                weights[::Const.AI.Behavior.ID.Disengage] = ::Autopilot.conf("bgpSmartFrontline") ? 3.0 : 2.0;
            }
        }
        agent.finalizeBehaviors();
    };
});

// Gen 65 Real-Game Whole-Step & Net-Incremental Latency Profiler (`::Time.getRealTimeF()`, zero overhead when not under Autopilot):
::BGP.HooksMod.hook("scripts/ai/tactical/agent", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (_entity != null && !::MSU.isNull(_entity) && ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            F.syncStepTimer(_entity);
            local tWhole0 = ::Time.getExactTime();
            local ret = __original(_entity);
            local dtWholeMs = (::Time.getExactTime() - tWhole0) * 1000.0;
            if (dtWholeMs >= 0.0 && F.Perf.WholeStepSamplesMs.len() < 4096)
                F.Perf.WholeStepSamplesMs.push(dtWholeMs);
            return ret;
        }
        return __original(_entity);
    };
});
