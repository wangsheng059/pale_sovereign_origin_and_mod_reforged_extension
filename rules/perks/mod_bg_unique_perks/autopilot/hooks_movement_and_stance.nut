// Modern Hooks on movement, defensive stances, nets, weapon switching, and step-and-hit.
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Smart pet unleash timing for Autopilot (replaces vanilla Round 1 "Playing with dog" / suicidal "Bullying with dog").
::BGP.HooksMod.hook("scripts/ai/autopilot_unleash_dog", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return __original(_entity);
        // Never interfere with Pale Sovereign Mentor's Lich King (handled by pale_sovereign/autopilot.nut).
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isChief(_entity) && ::PaleSovereign.mainPet() != null)
            return ::Const.AI.Behavior.Score.Zero;
        this.m.Skill = null;
        this.m.TargetTile = null;
        if (_entity.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP)
            return ::Const.AI.Behavior.Score.Zero;
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing || ::Tactical.State.isAutoRetreat())
            return ::Const.AI.Behavior.Score.Zero;
        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return ::Const.AI.Behavior.Score.Zero;
        local plan = F.evaluateSmartPetUnleash(this, _entity, this.m.Skill);
        if (plan.Tile == null || plan.Score <= 0.0)
        {
            this.m.Skill = null;
            return ::Const.AI.Behavior.Score.Zero;
        }
        this.m.TargetTile = plan.Tile;
        return plan.Score;
    };
});

// Prevent shieldbearers with Reforged Line Breaker from breaking Phalanx cohesion or diving into surrounds,
// and stop wounded / unshielded 2H brothers from using actives.rf_pummel to push forward into lethal surrounds!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_line_breaker", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || _entity == null || ::MSU.isNull(_entity))
            return score;

        // Allied PlayerAnimals Unhold fling_back safety (always active regardless of Autopilot settings):
        // never target any allied unit, and never fling a dangerous melee enemy directly onto an unengaged Player caster/ranged brother behind the Unhold.
        if (_entity.getFaction() == ::Const.Faction.PlayerAnimals || _entity.isAlliedWithPlayer())
        {
            if (this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor)
            {
                local lbTgt = this.m.TargetTile.getEntity();
                if (lbTgt == null || ::MSU.isNull(lbTgt) || lbTgt.isAlliedWith(_entity))
                {
                    this.m.TargetTile = null;
                    return ::Const.AI.Behavior.Score.Zero;
                }
                if (this.m.Skill != null && this.m.Skill.getID() == "actives.fling_back" && F.isHeavyMeleeThreat(lbTgt))
                {
                    local myTile = _entity.getTile();
                    if (myTile != null)
                    {
                        local d0 = myTile.getDirectionTo(this.m.TargetTile);
                        local dBack = (d0 + 3) % 6;
                        local landTile = null;
                        foreach (cd in [dBack, (dBack + 1) % 6, (dBack + 5) % 6])
                        {
                            if (!myTile.hasNextTile(cd)) continue;
                            local cand = myTile.getNextTile(cd);
                            if (cand != null && cand.IsEmpty && ::Math.abs(cand.Level - myTile.Level) <= 1)
                            {
                                landTile = cand;
                                break;
                            }
                        }
                        if (landTile != null)
                        {
                            foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
                            {
                                if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap()) continue;
                                local bt = bro.getTile();
                                if (bt != null && (F.isCasterRole(bro) || F.isRangedRole(bro))
                                    && landTile.getDistanceTo(bt) <= 1
                                    && bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions()) == 0)
                                {
                                    this.m.TargetTile = null;
                                    return ::Const.AI.Behavior.Score.Zero;
                                }
                            }
                        }
                    }
                }
            }
        }

        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        if (::BGP.hasShield(_entity))
        {
            // Never push out of an active Shieldwall/Spearwall or dive solo into 3+ enemies.
            if (_entity.getSkills().hasSkill("effects.shieldwall") || _entity.getSkills().hasSkill("effects.spearwall"))
                return ::Const.AI.Behavior.Score.Zero;
            if (this.m.TargetTile != null)
            {
                local destZones = this.m.TargetTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                if (destZones >= 3 || _entity.getSkills().hasSkill("perk.rf_phalanx"))
                    return ::Const.AI.Behavior.Score.Zero;
            }
        }
        else if (this.m.TargetTile != null)
        {
            // Gen 45 & 46: Unshielded 2H Hammer/Mace (actives.rf_pummel) steps into TargetTile on hit!
            // Never push forward when wounded (< 65% HP), into 2+ enemy ZoC, or onto an isolated dAllies == 0 flank tile (use normal Smite instead!).
            local hpPct = _entity.getHitpointsPct();
            local destZones = this.m.TargetTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
            if (hpPct < 0.65 || destZones >= 2)
                return ::Const.AI.Behavior.Score.Zero;
            local info = F.assessBattle(_entity, this.getAgent());
            local expLB = F.evaluateTileExposure(_entity, this.m.TargetTile, info);
            if (expLB.AdjAllies == 0)
                return ::Const.AI.Behavior.Score.Zero;
            local skAP = (this.m.Skill != null) ? this.m.Skill.getActionPointCost() : 6;
            if (F.isSuicidalDiveV2(_entity, this.m.TargetTile, info, ::Math.max(0, _entity.getActionPoints() - skAP)))
                return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Allied Unhold unstoppable_charge safety: never land an Unstoppable Charge adjacent to any allied unit
// (brothers, Mentor, or resurrected PlayerAnimals zombies/pets) where the landing shockwave could stun/shove allies;
// re-aim to a clean 0-ally enemy-adjacent landing tile when available, or yield to normal melee walk + sweep.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_charge", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || _entity == null || ::MSU.isNull(_entity))
            return score;
        if (!(_entity.getFaction() == ::Const.Faction.PlayerAnimals || _entity.isAlliedWithPlayer()))
            return score;
        local sk = null;
        try { sk = this.m.Skill; } catch (eChSk) { sk = null; }
        if (sk == null || sk.getID() != "actives.unstoppable_charge" || this.m.TargetTile == null)
            return score;

        local countAdj = function( _tile )
        {
            local allies = 0, enemies = 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!_tile.hasNextTile(d)) continue;
                local nt = _tile.getNextTile(d);
                if (nt == null || !nt.IsOccupiedByActor || ::Math.abs(nt.Level - _tile.Level) > 1) continue;
                local occ = nt.getEntity();
                if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.getID() == _entity.getID()) continue;
                if (occ.isAlliedWith(_entity)) ++allies;
                else ++enemies;
            }
            return { Allies = allies, Enemies = enemies };
        };

        local cur = countAdj(this.m.TargetTile);
        if (cur.Allies == 0 && cur.Enemies >= 1)
            return score;

        local myTile = _entity.getTile();
        if (myTile != null)
        {
            local maxR = sk.getMaxRange();
            local cands = F.tilesInRange(myTile, 1, maxR);
            local bestTile = null;
            local bestEnemies = 0;
            foreach (cand in cands)
            {
                if (cand == null || !cand.IsEmpty) continue;
                local usable = false;
                try { usable = sk.isUsableOn(cand, myTile); } catch (eUs) { usable = false; }
                if (!usable) continue;
                local adj = countAdj(cand);
                if (adj.Allies == 0 && adj.Enemies > bestEnemies)
                {
                    bestEnemies = adj.Enemies;
                    bestTile = cand;
                }
            }
            if (bestTile != null)
            {
                this.m.TargetTile = bestTile;
                return score;
            }
        }

        this.m.TargetTile = null;
        return ::Const.AI.Behavior.Score.Zero;
    };
});

// Gen 45 + Gen 78 Phase 2 (`G78ShieldBashUnban`):
// Keep stamina-lock guard on low-fatigue living tanks, while unbanning `actives.rf_shield_bash` (+25% hitchance,
// 4 AP / 15 Fat Daze) for undead/zombie shieldbearers (zero stamina-lock risk) and living shieldbearers with
// >= 45 Fatigue headroom facing unstunned/undazed/unnetted heavy 2H or high-threat elite foes!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_distract", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || !::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        if (::BGP.hasShield(_entity) && this.m.Skill != null && this.m.Skill.getID() == "actives.rf_shield_bash")
        {
            if (F.FeatureSwitches.G78ShieldBashUnban && this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor)
            {
                local tgt = this.m.TargetTile.getEntity();
                if (tgt != null && !::MSU.isNull(tgt) && tgt.isAlive() && tgt.getMoraleState() != ::Const.MoraleState.Fleeing)
                {
                    local tSk = tgt.getSkills();
                    local tCp = tgt.getCurrentProperties();
                    local alreadyCC = tCp.IsStunned || tSk.hasSkill("effects.dazed") || tSk.hasSkill("effects.net");
                    local immDaze = false;
                    try { immDaze = tCp.IsImmuneToDaze; } catch (eID) {}
                    if (!alreadyCC && !immDaze)
                    {
                        local isUndeadTank = _entity.getFlags().has("undead");
                        local fatLeft = _entity.getFatigueMax() - _entity.getFatigue();
                        local sbCost = 15;
                        try { sbCost = this.m.Skill.getFatigueCost().tointeger(); } catch (eSBC) {}
                        local tMh = tgt.getMainhandItem();
                        local isHeavy2H = (tMh != null && tMh.isItemType(::Const.Items.ItemType.TwoHanded));
                        local isHighThreat = F.isHighThreat(tgt) || isHeavy2H || tSk.hasSkill("racial.champion");
                        local weakAttack = false;
                        local myZocSB = _entity.getTile().getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                        if (F.FeatureSwitches.G82LivingTactics && isHighThreat && myZocSB == 1 && fatLeft >= sbCost && !tgt.isTurnDone())
                        {
                            local strike = F.cheapestMeleeSkill(_entity);
                            if (strike != null)
                            {
                                local prediction = strike.getExpectedDamage(tgt);
                                weakAttack = (prediction.HitpointDamage + prediction.DirectDamage)
                                    * strike.getHitchance(tgt) * 0.01 < 11;
                            }
                        }
                        if (isUndeadTank
                            || (isHighThreat && (fatLeft >= 20 || (!tgt.isTurnDone() && fatLeft >= sbCost)))
                            || fatLeft >= (sbCost + 12)
                            || weakAttack)
                        {
                            ++F.Perf.G78ShieldBash;
                            return score;
                        }
                    }
                }
            }
            return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Focus-fire target scoring for Autopilot-controlled player brothers.
::BGP.HooksMod.hook("scripts/ai/tactical/behavior", function(q) {
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null ) {
        return F.scoreFocusTarget(__original(_entity, _target, _skill), _entity, _target, _skill);
    };
});

// Gen 74 (`G74SmartBreakFree`, 1:1 with `g73_smart_break_free = 3.0`):
// Defer `ai_break_free` (score 2.0 > Idle 1.0, < spells/attacks/Shieldwall >= 10) for:
//   (A) safe casters at zoc==0 (cast Summon/Curse/CE/Weaken first, break free on leftover AP >= 4),
//   (B) safe ranged units at zoc==0 with usable ammo and visible target in range (shoot first),
//   (C) engaged melee (`Player` + `PlayerAnimals` undead) at zoc>=1 when attacking/killing/Shieldwall
//       outperforms burning 4 AP on Shaman roots/nets (especially 7-AP undead, low-MDef units, lethal hits, or pure vines).
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_break_free", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        local isFriendly = ::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals;
        if (!isFriendly)
            return score;
        local myTile = _entity.getTile();
        if (myTile == null)
            return score;
        local myZoc = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());

        if (F.FeatureSwitches.G74SmartBreakFree)
        {
            if (F.isCasterRole(_entity) && myZoc == 0)
            {
                ++F.Perf.G74BFDefer;
                return 2.0;
            }
            if (_entity.isArmedWithRangedWeapon() && myZoc == 0)
            {
                local mh = _entity.getMainhandItem();
                if (mh != null && F.hasUsableRangedAmmo(_entity, mh))
                {
                    local rMin = 2;
                    local rMax = 0;
                    foreach (skR in _entity.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                    {
                        if (skR == null || skR.isHidden() || !skR.isAttack() || !skR.isRanged()) continue;
                        local srMax = skR.getMaxRange();
                        if (srMax > rMax)
                        {
                            rMax = srMax;
                            rMin = skR.getMinRange();
                        }
                    }
                    if (rMax <= 0)
                    {
                        try { rMax = mh.getRangeMax(); } catch (eR) { rMax = 0; }
                    }
                    if (rMax > 0)
                    {
                        local enemiesR = F.collectEnemies(_entity, this.getAgent());
                        foreach (foeR in enemiesR)
                        {
                            if (foeR.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ftR = foeR.getTile();
                            local dR = myTile.getDistanceTo(ftR);
                            if (dR >= rMin && dR <= rMax + ::Math.max(0, myTile.Level - ftR.Level))
                            {
                                ++F.Perf.G74BFDefer;
                                return 2.0;
                            }
                        }
                    }
                }
            }
            if (myZoc >= 1 && !_entity.isArmedWithRangedWeapon())
            {
                local priSk = F.cheapestMeleeSkill(_entity);
                if (priSk != null)
                {
                    local apP = priSk.getActionPointCost();
                    local fatP = priSk.getFatigueCost();
                    local curAP = _entity.getActionPoints();
                    local isUd = _entity.getFlags().has("undead");
                    local curFatRem = _entity.getFatigueMax() - _entity.getFatigue();
                    if (curAP >= apP && (isUd || curFatRem >= fatP))
                    {
                        local enemiesM = F.collectEnemies(_entity, this.getAgent());
                        local hasAdj = false;
                        local canKillAdj = false;
                        local bestTH = 0;
                        local minR = priSk.getMinRange();
                        local maxR = priSk.getMaxRange();
                        local maxLvl = 1;
                        try { maxLvl = priSk.getMaxLevelDifference(); } catch (eML) { maxLvl = 1; }
                        foreach (foeM in enemiesM)
                        {
                            if (foeM.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ftM = foeM.getTile();
                            local dM = myTile.getDistanceTo(ftM);
                            if (dM < minR || dM > maxR || ::Math.abs(myTile.Level - ftM.Level) > maxLvl) continue;
                            hasAdj = true;
                            local edM = F.computeSkillExpectedDamage(_entity, priSk, foeM, myTile);
                            local thM = (edM.HitF * 100.0).tointeger();
                            if (thM > bestTH) bestTH = thM;
                            if (thM >= 45 && edM.OnHitRawHP * 1.10 >= foeM.getHitpoints())
                            {
                                canKillAdj = true;
                                break;
                            }
                        }
                        if (hasAdj)
                        {
                            local baseMDef = 0;
                            try { baseMDef = _entity.getBaseProperties().MeleeDefense; } catch (e) {}
                            local effMSk = 55;
                            try { effMSk = _entity.getCurrentProperties().getMeleeSkill(); } catch (e) {}
                            local lowDef = baseMDef <= 18;
                            local cannotBoth = curAP < (4 + apP);
                            local onlyVines = _entity.getSkills().hasSkill("effects.rooted") && !_entity.getSkills().hasSkill("effects.net");
                            if ((cannotBoth && (isUd || lowDef || effMSk < 65 || canKillAdj))
                                || canKillAdj
                                || (isUd && lowDef)
                                || (onlyVines && bestTH >= 50))
                            {
                                ++F.Perf.G74BFDefer;
                                return 2.0;
                            }
                        }
                    }
                }
            }
            return score;
        }

        // Legacy fallback when G74SmartBreakFree is toggled off (`--gen70-control`)
        if (::Autopilot.isUnderAIControl(_entity) && (F.isRangedRole(_entity) || F.isCasterRole(_entity)) && myZoc == 0)
        {
            local enemies = F.collectEnemies(_entity, this.getAgent());
            local liveDist = F.nearestLiveBacklineThreatDist(_entity, enemies);
            local onlyVines = _entity.getSkills().hasSkill("effects.rooted") && !_entity.getSkills().hasSkill("effects.net");
            if (liveDist > (onlyVines ? 1 : 2))
                return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Track offensive hits from player side and invalidate AssessCache on damage, death, or map placement.
::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo ) {
        local ret = __original(_attacker, _skill, _hitInfo);
        F.invalidateAssessCache();
        if (_attacker != null && !::MSU.isNull(_attacker) && (_attacker.getFaction() == ::Const.Faction.Player || _attacker.getFaction() == ::Const.Faction.PlayerAnimals)
            && !this.isAlliedWith(_attacker))
        {
            F.battleState().LastOffenseRound = ::Time.getRound();
        }
        return ret;
    };
    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType ) {
        F.invalidateAssessCache();
        return __original(_killer, _skill, _tile, _fatalityType);
    };
    q.onPlacedOnMap = @(__original) function() {
        local ret = __original();
        F.invalidateAssessCache();
        return ret;
    };
});

// Gen 36 Smart Defend.KnockBack discipline (covers BOTH Autopilot players & PlayerAnimals like Lich King!):
// Prevent healthy high-DPS units (e.g. 16-AP Lich King) from wasting 4 AP shoving enemies out of allied surrounds
// only to spend 2-4 more AP chasing them! Keep Knock Back strictly for breaking Shieldwall/Spearwall/Riposte,
// peeling enemies off Mentor / ranged / critically wounded allies, or emergency self-survival when low HP.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_knock_back", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (done && this.m.Score > 0 && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local isFriendly = ::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals;
            if (isFriendly)
            {
                local foe = null;
                try { if (this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor) foe = this.m.TargetTile.getEntity(); } catch (e) {}
                try { if (foe == null && this.m.TargetActor != null) foe = this.m.TargetActor; } catch (e) {}
                if (foe != null && !::MSU.isNull(foe) && foe.isAlive() && !foe.isAlliedWith(_entity))
                {
                    local fs = foe.getSkills();
                    local breaksStance = fs.hasSkill("effects.shieldwall") || fs.hasSkill("effects.spearwall") || fs.hasSkill("effects.riposte");
                    local peelsFragile = false;
                    local adjAllies = 0;
                    local ft = foe.getTile();
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!ft.hasNextTile(d)) continue;
                        local nt = ft.getNextTile(d);
                        if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - ft.Level) > 1) continue;
                        local a = nt.getEntity();
                        if (a != null && !::MSU.isNull(a) && a.isAlive() && a.isAlliedWith(_entity))
                        {
                            ++adjAllies;
                            if (a.getID() != _entity.getID()
                                && (F.isCasterRole(a) || F.isRangedRole(a) || a.getHitpointsPct() <= 0.45))
                                peelsFragile = true;
                        }
                    }
                    local myTile = _entity.getTile();
                    local myZoc = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    local myHpPct = _entity.getHitpointsPct();
                    local emergencySelf = (myHpPct <= 0.40) || (myZoc >= 3 && myHpPct <= 0.62);
                    local isHighDpsKiller = (_entity.getFaction() == ::Const.Faction.PlayerAnimals && _entity.getActionPoints() >= 4)
                        || (_entity.getActionPoints() >= 4 && !::BGP.hasShield(_entity));
                    local cliffDrop = 0;
                    try {
                        local dirPush = myTile.getDirectionTo(ft);
                        if (ft.hasNextTile(dirPush))
                        {
                            local btPush = ft.getNextTile(dirPush);
                            if (btPush.IsEmpty && (ft.Level - btPush.Level) >= 2)
                                cliffDrop = ft.Level - btPush.Level;
                        }
                    } catch (e) {}
                    local activeEnemiesKB = 99;
                    try {
                        local allE = F.collectEnemies(_entity, this.getAgent());
                        activeEnemiesKB = 0;
                        foreach (ekb in allE) if (ekb.getMoraleState() != ::Const.MoraleState.Fleeing) ++activeEnemiesKB;
                    } catch (e) { activeEnemiesKB = 99; }
                    local weakAttackControl = false;
                    local fatLeftKB = _entity.getFatigueMax() - _entity.getFatigue();
                    local fCp = foe.getCurrentProperties();
                    if (F.FeatureSwitches.G82LivingTactics && ::BGP.hasShield(_entity)
                        && !_entity.getFlags().has("undead") && myZoc == 1 && fatLeftKB >= 42
                        && !foe.isTurnDone() && !fCp.IsImmuneToKnockBackAndGrab && !fCp.IsRooted
                        && !fs.hasSkill("effects.indomitable") && adjAllies <= 1
                        && (F.isHeavyMeleeThreat(foe) || ft.Level > myTile.Level))
                    {
                        local strike = F.cheapestMeleeSkill(_entity);
                        if (strike != null)
                        {
                            local expected = strike.getExpectedDamage(foe);
                            weakAttackControl = (expected.HitpointDamage + expected.DirectDamage)
                                * strike.getHitchance(foe) * 0.01 < 11;
                        }
                    }
                    local killFirstVeto = false;
                    if (!peelsFragile && !emergencySelf)
                    {
                        local atkKB = null;
                        try { atkKB = F.cheapestMeleeSkill(_entity, true); } catch (eAtkKB) {}
                        if (atkKB != null && !atkKB.isHidden() && atkKB.isUsable() && atkKB.isAffordable()
                            && _entity.getActionPoints() >= atkKB.getActionPointCost()
                            && fatLeftKB >= atkKB.getFatigueCost())
                        {
                            local edKB = 0.0;
                            try {
                                if ("computeSkillExpectedDamage" in F)
                                    edKB = F.computeSkillExpectedDamage(_entity, atkKB, foe, myTile).OnHitRawHP;
                                else
                                {
                                    local dKB = atkKB.getExpectedDamage(foe);
                                    edKB = dKB.HitpointDamage + dKB.DirectDamage;
                                }
                            } catch (eEdKB) {
                                try {
                                    local dKB2 = atkKB.getExpectedDamage(foe);
                                    edKB = dKB2.HitpointDamage + dKB2.DirectDamage;
                                } catch (eEdKB2) {}
                            }
                            if (foe.getHitpoints() <= 28 || edKB >= foe.getHitpoints() * 0.85)
                                killFirstVeto = true;
                        }
                    }
                    local highGroundDislodge = false;
                    if (!killFirstVeto && ft.Level > myTile.Level && ::BGP.hasShield(_entity) && adjAllies <= 1)
                    {
                        try {
                            local infoKB = F.assessBattle(_entity, this.getAgent());
                            local disRes = F.canShieldDislodgeAndSeizeHighGround(_entity, myTile, ft, foe, infoKB);
                            if (disRes.CanDislodge && (disRes.SelfClimb || disRes.AllySeize))
                                highGroundDislodge = true;
                        } catch (eDisKB) {}
                    }
                    local vetoKB = false;
                    if (killFirstVeto)
                    {
                        vetoKB = true;
                    }
                    else if (highGroundDislodge)
                    {
                        this.m.Score *= 1.45;
                    }
                    else if (cliffDrop >= 2 || weakAttackControl)
                    {
                        this.m.Score *= 1.35;
                    }
                    else if (!breaksStance && !peelsFragile && !emergencySelf)
                    {
                        if (adjAllies >= 2 || activeEnemiesKB <= 3 || isHighDpsKiller || myHpPct >= 0.55)
                            vetoKB = true;
                    }
                    else if (breaksStance && !peelsFragile && !emergencySelf && (adjAllies >= 2 || activeEnemiesKB <= 3) && myHpPct >= 0.55)
                    {
                        // Gen 61: Extend anti-surround-break Knock Back veto to BOTH Player Shieldbearers AND PlayerAnimals!
                        local atk = F.cheapestMeleeSkill(_entity);
                        local hit = 60;
                        if (atk != null) { try { hit = atk.getHitchance(foe); } catch (e) {} }
                        if (hit >= 42)
                            vetoKB = true;
                    }
                    if (vetoKB)
                    {
                        try { this.m.TargetTile = null; } catch (e) {}
                        try { this.m.TargetActor = null; } catch (e) {}
                        try { this.m.Skill = null; } catch (e) {}
                        this.m.Score = 0;
                    }
                }
            }
        }
        return done;
    };
});

// Gate ai_engage_melee during hold-line, shieldbearer yield, or suicidal unshielded dives into 3+ enemy surrounds.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_engage_melee", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (F.shouldSuppressEngageMelee(_entity, this.getAgent()))
        {
            this.m.Thread = null;
            this.m.TargetTile = null;
            this.m.TargetActor = null;
            this.m.Score = 0;
            return true;
        }
        local done = __original(_entity);
        if (done && this.m.Score > 0 && ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && this.m.TargetTile != null && !this.m.IsWaitingBeforeMove)
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local myTile = _entity.getTile();
            local ap = _entity.getActionPoints();
            local availFatOrig = _entity.getFatigueMax() - _entity.getFatigue();
            local approxApAfter = ap;
            local approxFatAfter = availFatOrig;
            local effAtkAP = null;
            local atkEM = F.cheapestMeleeSkill(_entity, true);
            local moveCost = null;
            // Gen 52 Critical Fix: `this.m.TargetTile` in Vanilla `ai_engage_melee` is the multi-turn GOAL tile next to the enemy!
            // Always evaluate safety/exposure on `stopTile` (`cost.End` — the actual tile where `_entity` stops THIS TURN!),
            // never vetoing multi-turn approaches because the distant enemy formation currently surrounds the goal tile!
            local origTargetTileID = this.m.TargetTile.ID;
            local stopTile = this.m.TargetTile;
            try {
                local nav = ::Tactical.getNavigator();
                local st = F.navSettings(_entity, nav);
                if (nav.findPath(myTile, this.m.TargetTile, st, 0))
                {
                    local cost = nav.getCostForPath(_entity, st, ap, availFatOrig);
                    moveCost = cost;
                    if (cost.Tiles > 0)
                    {
                        if (cost.End != null)
                            stopTile = cost.End;
                        approxApAfter = ap - cost.ActionPointsRequired;
                        approxFatAfter = availFatOrig - cost.FatigueRequired;
                        if (atkEM != null)
                            effAtkAP = F.previewSkillCostsAfterMove(_entity, atkEM, cost).AP;
                    }
                }
                else
                {
                    local stepCost = _entity.getActionPointCosts()[this.m.TargetTile.Type];
                    if (stepCost < 2) stepCost = 2;
                    approxApAfter = ap - myTile.getDistanceTo(this.m.TargetTile) * stepCost;
                }
            } catch (e) {
                local stepCost = this.m.TargetTile.IsBadTerrain ? 3 : 2;
                approxApAfter = ap - myTile.getDistanceTo(this.m.TargetTile) * stepCost;
            }
            local stopContestedHG = F.isContestedForwardHighGroundForTank(_entity, stopTile, myTile);
            local veto = F.isSuicidalDiveV2(_entity, stopTile, info, approxApAfter, effAtkAP);
            // Never chase a fleeing enemy while active enemies remain, and abort mathematically unreachable map-edge pursuit in endgame!
            // Vanilla ai_engage_melee often leaves TargetActor == null while setting TargetTile, so inspect adjacent hostiles around TargetTile too.
            if (!veto)
            {
                if (this.m.TargetActor != null && !::MSU.isNull(this.m.TargetActor) && this.m.TargetActor.isAlive() && this.m.TargetActor.isPlacedOnMap())
                {
                    local tgtM = this.m.TargetActor;
                    local dTgtM = myTile.getDistanceTo(tgtM.getTile());
                    if (info.ActiveEnemies > 0 && tgtM.getMoraleState() == ::Const.MoraleState.Fleeing && dTgtM > 1)
                        veto = true;
                    else if (F.isUnreachableFleeingTarget(_entity, tgtM, info))
                        veto = true;
                }
                else if (this.m.TargetTile != null)
                {
                    local adjHostiles = [];
                    for (local dh = 0; dh < 6; ++dh)
                    {
                        if (!this.m.TargetTile.hasNextTile(dh)) continue;
                        local nth = this.m.TargetTile.getNextTile(dh);
                        if (!nth.IsOccupiedByActor || ::Math.abs(nth.Level - this.m.TargetTile.Level) > 1) continue;
                        local ho = nth.getEntity();
                        if (ho != null && !::MSU.isNull(ho) && ho.isAlive() && !ho.isDying() && !ho.isAlliedWith(_entity))
                            adjHostiles.push(ho);
                    }
                    if (adjHostiles.len() > 0)
                    {
                        local allAdjVetoed = true;
                        foreach (h in adjHostiles)
                        {
                            local hDist = myTile.getDistanceTo(h.getTile());
                            local hVeto = (info.ActiveEnemies > 0 && h.getMoraleState() == ::Const.MoraleState.Fleeing && hDist > 1)
                                || F.isUnreachableFleeingTarget(_entity, h, info);
                            if (!hVeto)
                            {
                                allAdjVetoed = false;
                                break;
                            }
                        }
                        if (allAdjVetoed)
                            veto = true;
                    }
                }
            }
            // Against melee-only enemies with NO ranged weapons and NO Miasma/Horror priests,
            // never walk into enemy melee strike range THIS TURN without AP left to strike first!
            if (!veto && F.isGivingMeleeFirstStrike(_entity, stopTile, info, approxApAfter, effAtkAP))
            {
                veto = true;
            }
            // Gen 41.2: High-ground point & refused-flank discipline on Rounds 1-2 `[hills]` (exempt shield tank contested high-ground seizure).
            if (!veto && !stopContestedHG && F.isBadOpeningProtrusionOrDescent(_entity, stopTile, this.m.TargetActor, info))
            {
                veto = true;
            }
            // Late-game Bannerman / Inspiring Presence (+3 AP) anti-wander guard: when already within weapon range,
            // veto `ai_engage_melee` orbit moves that cannot strike this turn without improving +3 AP ally contact or that drop contact.
            if (!veto && stopTile.ID != myTile.ID && !F.isRangedRole(_entity) && !F.isCasterRole(_entity)
                && F.isBannermanOrInspirer(_entity) && myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
            {
                local curMinDBan = 99;
                foreach (feB in info.Enemies)
                {
                    if (info.ActiveEnemies > 0 && feB.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local dB = myTile.getDistanceTo(feB.getTile());
                    if (dB < curMinDBan) curMinDBan = dB;
                }
                if (curMinDBan <= _entity.getIdealRange())
                {
                    local curInspE = F.evaluateBannerInspiringPocket(_entity, myTile, info);
                    local dstInspE = F.evaluateBannerInspiringPocket(_entity, stopTile, info);
                    local atkNeedAP = effAtkAP != null ? effAtkAP : (atkEM != null ? atkEM.getActionPointCost() : 5);
                    if ((approxApAfter < atkNeedAP && dstInspE.Inspired <= curInspE.Inspired)
                        || dstInspE.Inspired < curInspE.Inspired)
                    {
                        veto = true;
                    }
                }
            }
            // Prevent living brothers from ending their turn inside Miasma / Fire / negative tile hazards unless finishing a dying target or peeling Mentor!
            if (!veto && stopTile.ID != myTile.ID && this.hasNegativeTileEffect(stopTile, _entity))
            {
                local tgt = this.m.TargetActor;
                local lethalOrFleeing = tgt != null && !::MSU.isNull(tgt)
                    && (tgt.getMoraleState() == ::Const.MoraleState.Fleeing || tgt.getHitpoints() <= 28);
                local peelingChief = false;
                if (tgt != null && !::MSU.isNull(tgt))
                {
                    local tt = tgt.getTile();
                    foreach (bro in info.Brothers)
                    {
                        if (F.isCasterRole(bro) && tt.getDistanceTo(bro.getTile()) <= 2)
                        {
                            peelingChief = true;
                            break;
                        }
                    }
                }
                if (!lethalOrFleeing && !peelingChief)
                {
                    local reqAP = effAtkAP != null ? effAtkAP : 4;
                    if (!::BGP.hasShield(_entity) || _entity.getHitpointsPct() <= 0.65 || approxApAfter < reqAP)
                        veto = true;
                    else
                        this.m.Score *= 0.30;
                }
            }
            // Keep critically wounded unshielded melee bros (free of ZoC) from undoing wounded_retreat via EngageMelee!
            if (!veto && F.shouldWoundedRetreat(_entity, info)
                && myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0
                && stopTile.ID != myTile.ID
                && (this.m.TargetActor == null || ::MSU.isNull(this.m.TargetActor) || this.m.TargetActor.getMoraleState() != ::Const.MoraleState.Fleeing))
            {
                veto = true;
            }
            // Gen 54.1 (`outnum_tank_sync`): On R1-R2 Phase 1 (`!_entity.isWaitActionSpent()`) when outnumbered and our brothers haven't engaged yet,
            // prevent unshielded 1-tile melee without post-move attack AP from lunging ahead of our Shieldbearer / Lich King vanguard into <= 4-tile enemy charge range
            // (never vetoing Phase 2 where slow Ini=4 tanks act AFTER faster melee!).
            if (!veto && ::Time.getRound() <= 2 && !_entity.isWaitActionSpent() && info.EngagedBrothers == 0 && !::BGP.hasShield(_entity)
                && !F.isRangedRole(_entity) && !F.isCasterRole(_entity) && _entity.getIdealRange() == 1
                && stopTile.ID != myTile.ID && info.Brothers.len() <= info.ActiveEnemies * 0.70)
            {
                local reqAtkAP = effAtkAP != null ? effAtkAP : 4;
                if (approxApAfter < reqAtkAP && !F.hasBacklineBreach(info))
                {
                    local tankFrontDist = 99;
                    foreach (bro in info.Brothers)
                    {
                        if (!::BGP.hasShield(bro)) continue;
                        local bt = bro.getTile();
                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local d = bt.getDistanceTo(foe.getTile());
                            if (d < tankFrontDist) tankFrontDist = d;
                        }
                    }
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                    {
                        if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || u.getHitpointsMax() < 150) continue;
                        local ut = u.getTile();
                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local d = ut.getDistanceTo(foe.getTile());
                            if (d < tankFrontDist) tankFrontDist = d;
                        }
                    }
                    if (tankFrontDist < 99)
                    {
                        local myCurDist = 99;
                        local myStopDist = 99;
                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ft = foe.getTile();
                            local cd = myTile.getDistanceTo(ft);
                            local sd = stopTile.getDistanceTo(ft);
                            if (cd < myCurDist) myCurDist = cd;
                            if (sd < myStopDist) myStopDist = sd;
                        }
                        if (myStopDist < myCurDist && myStopDist <= 4 && myStopDist < tankFrontDist)
                            veto = true;
                    }
                }
            }
            // Turn-order & Row-2 guard for unshielded Reach-2 Polearms & Bannermen:
            // Never let vanilla `ai_engage_melee` walk them into dist-1 melee ZoC or unscreened dist-2 in front of an unacted enemy melee!
            if (!veto && !::BGP.hasShield(_entity) && !F.isRangedRole(_entity) && !F.isCasterRole(_entity)
                && _entity.getIdealRange() >= 2 && stopTile.ID != myTile.ID)
            {
                local tgtR2 = this.m.TargetActor;
                local finishingDying = (tgtR2 != null && !::MSU.isNull(tgtR2) && tgtR2.getHitpoints() <= 25);
                if (!finishingDying)
                {
                    local stopZocR2 = stopTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    if (stopZocR2 > 0)
                    {
                        veto = true;
                    }
                    else
                    {
                        local reqAtkAPR2 = effAtkAP != null ? effAtkAP : 5;
                        if (approxApAfter < reqAtkAPR2 || (::Time.getRound() <= 3 && info.EngagedBrothers == 0))
                        {
                            foreach (efR2 in info.Enemies)
                            {
                                if (efR2.getMoraleState() == ::Const.MoraleState.Fleeing || efR2.isTurnDone()) continue;
                                if (!F.isDangerousMeleeEnemy(efR2)) continue;
                                local eftR2 = efR2.getTile();
                                if (eftR2.getZoneOfControlCountOtherThan(efR2.getAlliedFactions()) > 0) continue;
                                if (stopTile.getDistanceTo(eftR2) == 2 && ::Math.abs(stopTile.Level - eftR2.Level) <= 1
                                    && F.countScreenBlockersBetween(stopTile, _entity, eftR2).Blockers == 0)
                                {
                                    veto = true;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            // Yield 0-attack multi-turn detour walks (e.g. circling behind allied walls) when an immediate standing strike
            // or non-retreating 1-step Reach-2 strike is available against a ZoC-pinned fleeing roadblock enemy.
            if (!veto && stopTile.ID != myTile.ID && !F.isRangedRole(_entity) && !F.isCasterRole(_entity))
            {
                local atkChk = F.cheapestMeleeSkill(_entity, true);
                if (atkChk != null)
                {
                    local reqAPChk = effAtkAP != null ? effAtkAP : atkChk.getActionPointCost();
                    local canHitActiveAfterMove = false;
                    local curMinActiveD = 99;
                    foreach (feAct in info.Enemies)
                    {
                        if (feAct.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        local ftAct = feAct.getTile();
                        local dAct = myTile.getDistanceTo(ftAct);
                        if (dAct < curMinActiveD) curMinActiveD = dAct;
                        if (approxApAfter >= reqAPChk && atkChk.isUsableOn(ftAct, stopTile))
                            canHitActiveAfterMove = true;
                    }
                    if (!canHitActiveAfterMove)
                    {
                        local isUnshReach2Pin = !::BGP.hasShield(_entity) && _entity.getIdealRange() >= 2;
                        foreach (fePin in info.Enemies)
                        {
                            if (fePin.getMoraleState() != ::Const.MoraleState.Fleeing) continue;
                            local ftPin = fePin.getTile();
                            if (ftPin.getZoneOfControlCountOtherThan(fePin.getAlliedFactions()) <= 0) continue;
                            if (fePin.getSkills().hasSkill("effects.riposte")) continue;
                            if (atkChk.isAffordable() && atkChk.isUsableOn(ftPin, myTile))
                            {
                                veto = true;
                                break;
                            }
                            if (isUnshReach2Pin && myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
                            {
                                local spPin = F.findSameTurnStrikePlan(_entity, [fePin]);
                                if (spPin != null && spPin.Tile != null
                                    && myTile.getDistanceTo(spPin.Tile) <= 1
                                    && spPin.Tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
                                {
                                    local dstMinActiveD = 99;
                                    foreach (feAct2 in info.Enemies)
                                    {
                                        if (feAct2.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                                        local dAct2 = spPin.Tile.getDistanceTo(feAct2.getTile());
                                        if (dAct2 < dstMinActiveD) dstMinActiveD = dAct2;
                                    }
                                    if (dstMinActiveD <= curMinActiveD)
                                    {
                                        veto = true;
                                        break;
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // High-ground discipline on `stopTile` (never step onto a low tile directly adjacent to an elevated melee enemy!).
            if (!veto && stopTile.ID != myTile.ID && !F.isRangedRole(_entity) && !F.isCasterRole(_entity))
            {
                local tgt = this.m.TargetActor;
                local tgtFleeing = tgt != null && !::MSU.isNull(tgt) && tgt.getMoraleState() == ::Const.MoraleState.Fleeing;
                local tgtDying = tgt != null && !::MSU.isNull(tgt) && tgt.getHitpoints() <= 24;
                if (!tgtFleeing && !tgtDying)
                {
                    local uphill = F.isUphillMeleeTrap(stopTile, _entity, info);
                    local reqAP = effAtkAP != null ? effAtkAP : 4;
                    if (uphill.IsTrap)
                    {
                        veto = true;
                    }
                    else if (uphill.PolearmTrap && (approxApAfter < reqAP || ::BGP.hasShield(_entity)))
                    {
                        veto = true;
                    }
                }
            }
            // Stop shieldbearers from landing THIS TURN in 3+ isolated enemy surrounds without Shieldwall AP!
            if (!veto && ::BGP.hasShield(_entity) && stopTile.ID != myTile.ID)
            {
                local exp = F.evaluateTileExposure(_entity, stopTile, info);
                local sw = _entity.getSkills().getSkillByID("actives.shieldwall");
                local swAP = (sw != null && !sw.isHidden() && sw.isUsable()) ? sw.getActionPointCost() : 4;
                if (exp.AdjEnemies >= 3 && (exp.AdjAllies == 0 || (approxApAfter < swAP && _entity.getCurrentProperties().getMeleeDefense() < 40)))
                    veto = true;
                else if (!stopContestedHG && exp.AdjAllies == 0 && exp.NearAllies2 == 0 && approxApAfter < swAP && exp.AdjEnemies >= 2)
                    veto = true;
            }
            if (veto)
            {
                this.m.TargetTile = null;
                this.m.TargetActor = null;
                this.m.Score = 0;
            }
            else if (stopTile.ID != myTile.ID && stopTile.ID == origTargetTileID
                && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion")
                && !F.isRangedRole(_entity) && !F.isCasterRole(_entity) && _entity.getIdealRange() == 1)
            {
                // Gen 62 Universal 1-Tile Melee Engagement Rollout (`g62_universal_rollout`):
                // When stepping directly into 1-tile melee engagement this turn, compare Top-4 safe reachable engagement tiles
                try {
                    local atkSk = atkEM != null ? atkEM : F.cheapestMeleeSkill(_entity, true);
                    if (atkSk != null && atkSk.getMaxRange() == 1)
                    {
                        local nav = ::Tactical.getNavigator();
                        local st = F.navSettings(_entity, nav);
                        local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                        local flankM = this.getProperties().EngageFlankingMult;
                        local formM = this.getProperties().OverallFormationMult;
                        local multiM = ::Math.maxf(0.5, this.getProperties().EngageTargetMultipleOpponentsMult);
                        local seenTiles = {};
                        local engCands = [];

                        local scoreEngTile = function( beh, dest, cPath, effAp, effFat ) {
                            local costAp = cPath.ActionPointsRequired;
                            local costFat = cPath.FatigueRequired;
                            local dZoc = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                            if (!::BGP.hasShield(_entity) && dZoc > 2) return null;
                            local bestFoe = null;
                            local bestTV = -9999.0;
                            local bestSw = 0;
                            local bestSurr = 0;
                            for (local d0 = 0; d0 < 6; ++d0)
                            {
                                if (!dest.hasNextTile(d0)) continue;
                                local nt = dest.getNextTile(d0);
                                if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - dest.Level) > 1) continue;
                                local occ = nt.getEntity();
                                if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.isAlliedWith(_entity)) continue;
                                if (occ.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                                local tv = beh.queryTargetValue(_entity, occ, atkSk) * 28.0;
                                local surrCnt = 0;
                                for (local d1 = 0; d1 < 6; ++d1)
                                {
                                    if (!nt.hasNextTile(d1)) continue;
                                    local aT = nt.getNextTile(d1);
                                    if (aT.ID == dest.ID || (aT.IsOccupiedByActor && aT.getEntity().isAlliedWith(_entity)))
                                        ++surrCnt;
                                }
                                tv += ::Math.max(0, surrCnt - 1) * 8.5 * flankM;
                                local nSwHere = (ap - costAp >= effAp && availFat - costFat >= effFat) ? ::Math.min(2, ::Math.max(1, (ap - costAp) / ::Math.max(1, effAp))) : 0;
                                if (nSwHere >= 1) tv *= 1.42;
                                if (tv > bestTV) { bestTV = tv; bestFoe = occ; bestSw = nSwHere; bestSurr = surrCnt; }
                            }
                            if (bestFoe == null) return null;
                            local adjAllies = 0;
                            local spwPen = 0.0;
                            for (local d2 = 0; d2 < 6; ++d2)
                            {
                                if (!dest.hasNextTile(d2)) continue;
                                local nb = dest.getNextTile(d2);
                                if (!nb.IsOccupiedByActor) continue;
                                local nbE = nb.getEntity();
                                if (nbE.isAlliedWith(_entity)) ++adjAllies;
                                else if (nbE.getSkills().hasSkill("effects.spearwall")) spwPen += (::BGP.hasShield(_entity) ? 22.0 : 48.0);
                            }
                            local zocPen = ::Math.max(0, dZoc - 1) * (16.0 / multiM);
                            local coordPen = 0.0;
                            local hasEternalChampD = false;
                            foreach (broD in info.Brothers)
                            {
                                if (broD.getSkills().hasSkill("perk.bgp_pale_champion"))
                                {
                                    hasEternalChampD = true;
                                    break;
                                }
                            }
                            // Gen 63 Anti-`Throw Dirt` (`Nomad20`, non-Champion squads): in Rounds 1-3 before striking (`bestSw == 0`), unshielded 1-tile DPS avoids parking
                            // within 2 hexes of unengaged Nomads holding `actives.throw_dirt` unless an allied Shieldbearer/Undead already screens!
                            if (!hasEternalChampD && bestSw == 0 && ::Time.getRound() <= 3 && !::BGP.hasShield(_entity) && _entity.getIdealRange() == 1)
                            {
                                local dirtThreats = 0;
                                local hasShieldScreen = false;
                                for (local ds = 0; ds < 6; ++ds)
                                {
                                    if (!dest.hasNextTile(ds)) continue;
                                    local nbs = dest.getNextTile(ds);
                                    if (nbs.IsOccupiedByActor && nbs.getEntity().isAlliedWith(_entity)
                                        && (::BGP.hasShield(nbs.getEntity()) || nbs.getEntity().getFaction() == ::Const.Faction.PlayerAnimals))
                                        hasShieldScreen = true;
                                }
                                if (!hasShieldScreen)
                                {
                                    foreach (ef in info.Enemies)
                                    {
                                        if (ef.getMoraleState() == ::Const.MoraleState.Fleeing || ef.getCurrentProperties().IsStunned || ef.getCurrentProperties().IsRooted)
                                            continue;
                                        local eft = ef.getTile();
                                        if (dest.getDistanceTo(eft) <= 2 && eft.getZoneOfControlCountOtherThan(ef.getAlliedFactions()) == 0
                                            && ef.getSkills().hasSkill("actives.throw_dirt"))
                                            ++dirtThreats;
                                    }
                                    coordPen += ::Math.min(2, dirtThreats) * 20.0;
                                }
                            }
                            if (F.FeatureSwitches.FoWParticles && !::BGP.hasShield(_entity))
                                coordPen += 10.0 * F.fogMeleeExposureAt(_entity, dest, info);
                            local swSyn = F.evaluateTileSpearwallAndTankSynergy(_entity, dest, myTile, info, ap - costAp, availFat - costFat, cPath, atkSk, bestFoe);
                            if (swSyn.KillZone) coordPen += 120.0;
                            if (swSyn.ForwardScreen && !swSyn.HasAdjacentLethal) coordPen += 65.0;
                            if (swSyn.FunnelPinOnly) coordPen += 65.0;
                            local hgBonus = swSyn.ContestedHG ? 38.0 : 0.0;
                            local descentPen = 0.0;
                            local bfDisarmed = false;
                            try { bfDisarmed = bestFoe.isDisarmed() || bestFoe.getSkills().hasSkill("effects.disarmed"); } catch (eBfDis) {}
                            if (dest.Level < myTile.Level && myTile.getDistanceTo(bestFoe.getTile()) <= 4
                                && bestSurr <= 1 && bestFoe.getHitpoints() > 28 && bestFoe.getHitpointsPct() > 0.55
                                && !bestFoe.isArmedWithRangedWeapon() && !bfDisarmed)
                            {
                                local myMskD = 60, myMdefD = 10, foeMskD = 60, foeMdefD = 10;
                                try {
                                    local mpD = _entity.getCurrentProperties();
                                    myMskD = mpD.getMeleeSkill();
                                    myMdefD = mpD.getMeleeDefense();
                                } catch (eMyD) {}
                                try {
                                    local fpD = bestFoe.getCurrentProperties();
                                    foeMskD = fpD.getMeleeSkill();
                                    foeMdefD = fpD.getMeleeDefense();
                                } catch (eFoeD) {}
                                local allySurrD = ::Math.max(0, bestSurr - 1);
                                local hcUsUp = ::Math.max(5, ::Math.min(95, myMskD + allySurrD * 5 - 10 - foeMdefD));
                                local hcFoeDown = ::Math.max(5, ::Math.min(95, foeMskD + 10 - myMdefD));
                                if (!((hcUsUp >= 68 && hcFoeDown <= 28) || (hcUsUp - hcFoeDown >= 35)))
                                    descentPen = 16.0;
                            }
                            local sc = bestTV + hgBonus + dest.Level * 7.5 + adjAllies * 4.5 * formM - zocPen - spwPen - coordPen - descentPen - costAp * 1.1 - (dest.IsBadTerrain ? 14.0 : 0.0);
                            return { Tile = dest, Target = bestFoe, Swings = bestSw, Score = sc, ContestedHG = swSyn.ContestedHG, KillZone = swSyn.KillZone, RescuingCrit = swSyn.RescuingCrit };
                        };

                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ft = foe.getTile();
                            if (myTile.getDistanceTo(ft) > 4) continue;
                            for (local dir = 0; dir < 6; ++dir)
                            {
                                if (!ft.hasNextTile(dir)) continue;
                                local dest = ft.getNextTile(dir);
                                if (!dest.IsEmpty || dest.ID == myTile.ID || (dest.ID in seenTiles)) continue;
                                seenTiles[dest.ID] <- true;
                                if (::Math.abs(dest.Level - ft.Level) > 1) continue;
                                if (this.hasNegativeTileEffect(dest, _entity)) continue;
                                if (!nav.findPath(myTile, dest, st, 0)) continue;
                                local cPath = nav.getCostForPath(_entity, st, ap, availFat);
                                if (!cPath.IsComplete || cPath.End == null || cPath.End.ID != dest.ID) continue;
                                local dApAfter = ap - cPath.ActionPointsRequired;
                                local dEff = F.previewSkillCostsAfterMove(_entity, atkSk, cPath);
                                local isContestedHGDest = F.isContestedForwardHighGroundForTank(_entity, dest, myTile);
                                if (dest.ID != stopTile.ID)
                                {
                                    if (F.isSuicidalDiveV2(_entity, dest, info, dApAfter, dEff.AP)) continue;
                                    if (F.isGivingMeleeFirstStrike(_entity, dest, info, dApAfter, dEff.AP)) continue;
                                    if (!isContestedHGDest && F.isBadOpeningProtrusionOrDescent(_entity, dest, foe, info)) continue;
                                    if (F.isUphillMeleeTrap(dest, _entity, info).IsTrap) continue;
                                }
                                local candObj = scoreEngTile(this, dest, cPath, dEff.AP, dEff.Fat);
                                if (candObj != null && !(candObj.KillZone && !candObj.RescuingCrit))
                                    engCands.push(candObj);
                            }
                        }
                        if (engCands.len() >= 1)
                        {
                            engCands.sort(@(a, b) b.Score <=> a.Score);
                            local topSw = engCands[0].Swings;
                            local maxKE = F.isStepOverBudget65(_entity) ? 2 : 4;
                            local top4 = [];
                            foreach (cp in engCands)
                            {
                                if (top4.len() >= maxKE) break;
                                if (cp.Score >= engCands[0].Score - 10.0 && (topSw == 0 || cp.Swings >= 1 || cp.ContestedHG))
                                    top4.push(cp);
                            }
                            if (top4.len() >= 2)
                            {
                                local evs = [];
                                local sumEV = 0.0;
                                foreach (cp in top4)
                                {
                                    local ev = F.evaluateMicroRollout(_entity, cp.Tile, cp.Target, atkSk, cp.Swings);
                                    evs.push(ev);
                                    sumEV += ev;
                                }
                                local meanEV = sumEV / top4.len().tofloat();
                                local useAsymM = F.FeatureSwitches.AsymRiskScore;
                                local tauM = ::Math.maxf(4.0, F.FeatureSwitches.AsymTau);
                                local wPosM = F.FeatureSwitches.AsymMovePos;
                                local wNegM = F.FeatureSwitches.AsymMoveNeg;
                                local bestPick = top4[0];
                                local bestPickEV = evs[0];
                                local bestComb = -99999.0;
                                for (local i = 0; i < top4.len(); ++i)
                                {
                                    local comb = top4[i].Score;
                                    if (useAsymM)
                                    {
                                        local zM = F.tanhApprox((evs[i] - meanEV) / tauM);
                                        comb = top4[i].Score + wPosM * ::Math.maxf(zM, 0.0) + wNegM * ::Math.minf(zM, 0.0);
                                    }
                                    else
                                    {
                                        comb = top4[i].Score + ::Math.maxf(-8.0, ::Math.minf(10.0, (evs[i] - meanEV) * 0.14));
                                    }
                                    if (comb > bestComb) { bestComb = comb; bestPick = top4[i]; bestPickEV = evs[i]; }
                                }
                                // Gen 65 (`AsymRiskScore`): Core-unit `inZoC == 0` proactive ZoC-entry `Q_stay` safety gate
                                // Strictly inside `< 0.65 ms` budget and ONLY when a `dZoc == 0` tile or `canEntityWait` fallback exists!
                                if (useAsymM && !info.IsCrushing && !F.isStepOverBudget65(_entity)
                                    && myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0
                                    && bestPick.Tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) >= 1)
                                {
                                    local isCoreFragile = F.isCasterRole(_entity) || F.isRangedRole(_entity)
                                        || _entity.ClassName == "standard_bearer" || _entity.ClassName == "rf_sergeant" || _entity.ClassName == "rf_marshal"
                                        || (!::BGP.hasShield(_entity) && !_entity.getFlags().has("undead")
                                            && (_entity.getHitpointsPct() < 0.78 || _entity.getHitpointsMax() <= 85 || _entity.getArmorMax(::Const.BodyPart.Body) <= 115));
                                    if (isCoreFragile)
                                    {
                                        local canKillPick = false;
                                        if (bestPick.Target != null && atkSk != null)
                                        {
                                            try {
                                                local dP = atkSk.getExpectedDamage(bestPick.Target);
                                                if ((dP.HitpointDamage + dP.DirectDamage) * 1.10 >= bestPick.Target.getHitpoints())
                                                    canKillPick = true;
                                            } catch (eKP) {}
                                        }
                                        if (!canKillPick)
                                        {
                                            local qStay = F.evaluateMicroRollout(_entity, myTile, null, null, 0);
                                            if (bestPickEV < qStay - 1.20 * tauM)
                                            {
                                                local safeAlt = null;
                                                for (local si = 0; si < top4.len(); ++si)
                                                {
                                                    if (top4[si].Tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0 && evs[si] >= qStay - 0.80 * tauM)
                                                    {
                                                        safeAlt = top4[si];
                                                        break;
                                                    }
                                                }
                                                if (safeAlt != null)
                                                {
                                                    bestPick = safeAlt;
                                                }
                                                else if (topSw == 0 && ::Tactical.TurnSequenceBar.canEntityWait(_entity) && !_entity.getSkills().hasSkill("perk.rf_decisive"))
                                                {
                                                    this.m.TargetTile = null;
                                                    this.m.TargetActor = null;
                                                    this.m.Score = 0;
                                                    return done;
                                                }
                                            }
                                        }
                                    }
                                }
                                this.m.TargetTile = bestPick.Tile;
                                this.m.TargetActor = bestPick.Target;
                            }
                            else if (top4.len() == 1)
                            {
                                this.m.TargetTile = top4[0].Tile;
                                this.m.TargetActor = top4[0].Target;
                            }
                            else
                            {
                                this.m.TargetTile = engCands[0].Tile;
                                this.m.TargetActor = engCands[0].Target;
                            }
                        }
                    }
                } catch (e) {}
            }
            // Gen 91 Step 0.1: Enforce Spearwall sanctuary, funnel-prey ZoC discipline, and pre-Spearwall forward screen
            // on the final chosen stop tile (after engCands had a chance to redirect to safe flanks).
            if (this.m.Score > 0 && this.m.TargetTile != null && !F.isRangedRole(_entity) && !F.isCasterRole(_entity))
            {
                local finalStop = stopTile;
                local finalApAfter = approxApAfter;
                local finalFatAfter = approxFatAfter;
                local finalCost = moveCost;
                if (this.m.TargetTile.ID != origTargetTileID)
                {
                    finalStop = this.m.TargetTile;
                    try {
                        local navF = ::Tactical.getNavigator();
                        local stF = F.navSettings(_entity, navF);
                        if (navF.findPath(myTile, this.m.TargetTile, stF, 0))
                        {
                            local cF = navF.getCostForPath(_entity, stF, ap, availFatOrig);
                            finalCost = cF;
                            if (cF.Tiles > 0)
                            {
                                if (cF.End != null)
                                    finalStop = cF.End;
                                finalApAfter = ap - cF.ActionPointsRequired;
                                finalFatAfter = availFatOrig - cF.FatigueRequired;
                            }
                        }
                    } catch (eFS) {}
                }
                if (finalStop != null && finalStop.ID != myTile.ID)
                {
                    local finalSyn = F.evaluateTileSpearwallAndTankSynergy(_entity, finalStop, myTile, info, finalApAfter, finalFatAfter, finalCost, atkEM, this.m.TargetActor);
                    if ((finalSyn.KillZone && !finalSyn.RescuingCrit)
                        || (finalSyn.FunnelPinOnly && !finalSyn.RescuingCrit)
                        || (finalSyn.ForwardScreen && !finalSyn.HasAdjacentLethal && !finalSyn.RescuingCrit && !finalSyn.ContestedHG))
                    {
                        this.m.TargetTile = null;
                        this.m.TargetActor = null;
                        this.m.Score = 0;
                    }
                }
            }
        }
        return done;
    };
});

// Smart Adrenaline discipline for Autopilot-controlled player brothers:
// Never waste 20 Fatigue on Adrenaline when every nearby threatening enemy already has lower Initiative and the brother is healthy/uninjured!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_adrenaline", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || !::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        local adr = _entity.getSkills().getSkillByID("actives.adrenaline");
        if (adr == null || adr.isHidden() || !adr.isUsable() || !adr.isAffordable() || _entity.getSkills().hasSkill("effects.adrenaline"))
            return ::Const.AI.Behavior.Score.Zero;

        local info = F.assessBattle(_entity, this.getAgent());
        if (info.Enemies.len() == 0)
            return ::Const.AI.Behavior.Score.Zero;

        local hasTempInjury = _entity.getSkills().hasSkillOfType(::Const.SkillType.TemporaryInjury);
        // Attack FIRST before considering Adrenaline unless actively suffering a temporary injury that Reforged Adrenaline suppresses immediately.
        if (!hasTempInjury)
        {
            local atk = F.cheapestMeleeSkill(_entity);
            if (atk != null && F.hasAdjacentTarget(_entity, atk, info.Enemies))
                return ::Const.AI.Behavior.Score.Zero;
        }
        // Keep enough fatigue headroom (+24 Fat) so Adrenaline never stamina-locks next turn's attack in extended brawls.
        local availFat = _entity.getFatigueMax() - _entity.getFatigue();
        if (availFat < adr.getFatigueCost() + 24)
            return ::Const.AI.Behavior.Score.Zero;

        local myTile = _entity.getTile();
        local inZoC = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0;
        local myFatRec = 15;
        try { myFatRec = _entity.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { myFatRec = 15; }
        local myNextIni = _entity.getInitiative() + ::Math.min(_entity.getFatigue(), myFatRec);

        local meleeAdj = 0;
        local fasterAdj = 0;
        local heavyFasterAdj = 0;
        local fasterClose = 0;
        local nearestFastDist = 99;
        local hasHeavyKillOrEliteFaster = false;
        local scanMaxDist = inZoC ? 2 : 3;
        foreach (foe in info.Enemies)
        {
            if (!F.isDangerousMeleeEnemy(foe)) continue;
            // Never burn 20 Fatigue on Adrenaline to "outspeed" high-Initiative Geists/Banshees (low HP, huge MDef).
            if (foe.ClassName == "ghost" || foe.ClassName == "rf_banshee") continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d > scanMaxDist) continue;
            local isAdj = (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1);
            if (isAdj)
                ++meleeAdj;
            local eFatRec = 15;
            try { eFatRec = foe.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { eFatRec = 15; }
            local eNextIni = foe.getInitiative() + ::Math.min(foe.getFatigue(), eFatRec);
            local foeFaster = (eNextIni >= myNextIni - 2) || foe.getSkills().hasSkill("effects.adrenaline");
            if (foeFaster)
            {
                local isHeavyOrElite = F.isHeavyMeleeThreat(foe) || F.enemyEliteScore(foe, info) >= 1.4;
                ++fasterClose;
                if (d < nearestFastDist) nearestFastDist = d;
                if ((isAdj || (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1)))
                {
                    ++fasterAdj;
                    if (isHeavyOrElite) ++heavyFasterAdj;
                }
                if (d <= 2 && (isHeavyOrElite || (foe.getHitpointsPct() <= 0.50 && foe.getHitpointsMax() >= 85)))
                    hasHeavyKillOrEliteFaster = true;
            }
        }

        local hpPct = _entity.getHitpointsPct();
        local bodyArm = _entity.getArmor(::Const.BodyPart.Body);
        local inDanger = inZoC && (hpPct <= 0.55 || (bodyArm <= 45 && hpPct <= 0.75) || (meleeAdj >= 3 && (hpPct <= 0.78 || heavyFasterAdj >= 1)));

        // Core rule: if EVERY nearby threatening enemy is already slower than us (e.g. Zombies),
        // strictly block Adrenaline unless truly needed for Reforged survival / injury immunity!
        if (fasterAdj == 0 && fasterClose == 0)
        {
            if ((inDanger && hpPct <= 0.50) || (inZoC && hasTempInjury))
                return score;
            return ::Const.AI.Behavior.Score.Zero;
        }
        // Against faster enemies, only spend 20 Fatigue when truly in danger, injured, or leapfrogging an adjacent heavy/elite threat with spare fatigue
        // (never waste Adrenaline at 100% HP & full Battle Forged armor against weak fodder zombies!).
        if (fasterAdj > 0 && (inDanger || hasTempInjury || (heavyFasterAdj > 0 && (hpPct <= 0.80 || availFat >= adr.getFatigueCost() + 20))))
            return score;
        if (!inZoC && fasterClose > 0 && hasHeavyKillOrEliteFaster && nearestFastDist <= 2 && availFat >= adr.getFatigueCost() + 26)
            return score;
        return ::Const.AI.Behavior.Score.Zero;
    };
});

// Prevent sword-and-shield brothers from wasting 4 AP + 25 Fatigue on vanilla Riposte when En Garde
// already grants it for free at turn end or when no enemy will melee-attack them before their next turn.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_riposte", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local ripWin = F.evaluateRiposteThreatWindow(_entity, info);
            if (!ripWin.Allow)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

// Prevent unengaged brothers who just raised Spearwall from burning 20 extra fatigue stacking vanilla Shieldwall on the same turn,
// prevent shieldbearers peeling a melee enemy off Mentor from wasting attack AP on Shieldwall,
// and skip pointless Shieldwall when ZERO adjacent/reach enemies can attack before our next turn!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_shieldwall", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local myTile = _entity.getTile();
            local inZoC = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0;
            if (_entity.getSkills().hasSkill("effects.spearwall") && !inZoC)
            {
                return ::Const.AI.Behavior.Score.Zero;
            }
            local info = F.assessBattle(_entity, this.getAgent());
            if (::BGP.hasShield(_entity) && F.isPeelingMentorMelee(_entity, info))
            {
                return ::Const.AI.Behavior.Score.Zero;
            }
            if (inZoC && !(info.EnemyProjectileRanged >= 4.0 && _entity.getHitpointsPct() <= 0.65))
            {
                local preThreat = F.hasThreatBeforeNextTurn(_entity, info.Enemies);
                if (preThreat.Count == 0)
                    return ::Const.AI.Behavior.Score.Zero;
            }
            // Gen 43: During R1 Phase-1 ranged-bait wait, shieldbearers step ~2 tiles and Wait (keeping Phase-2 charge AP) instead of locking AP on early Shieldwall.
            if (!inZoC && ::Time.getRound() == 1 && ::Tactical.TurnSequenceBar.canEntityWait(_entity)
                && F.isRangedBaitPhase1Active(info, _entity))
                return ::Const.AI.Behavior.Score.Zero;
            // Gen 59 CRUSHING blitz: healthy Shieldbearers facing <= 2 melee enemies skip passive Shieldwall and attack immediately!
            if (info.IsCrushing && _entity.getHitpointsPct() >= 0.50 && F.countDangerousMeleeAdjacent(_entity, info.Enemies) <= 2)
                return ::Const.AI.Behavior.Score.Zero;
            // Gen 42 Expected-Damage Shieldwall consistency: never let vanilla Defend.Shieldwall override BGP_Frontline
            // when expected damage saved is negligible (adjacent enemies targeting softer allies or 5% hit-chance floor!).
            local swSk = _entity.getSkills().getSkillByID("actives.shieldwall");
            if (swSk != null)
            {
                local swEV = F.evaluateShieldwallEV(_entity, swSk, info);
                local isHeavyBruiser = (_entity.getHitpointsMax() >= 150);
                local curHP = ::Math.maxf(1.0, _entity.getHitpoints().tofloat());
                local lowHP = _entity.getHitpointsPct() <= 0.45 || _entity.getArmor(::Const.BodyPart.Body) <= 45;
                local lethalRisk = (swEV.DmgNoSW >= curHP * 0.42) || (lowHP && swEV.DmgSaved >= 10.0);
                if (inZoC && !lethalRisk)
                {
                    local meleeAdjSW = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                    if (info.ActiveEnemies == 1 && meleeAdjSW == 1
                        && _entity.getHitpointsPct() >= 0.45 && _entity.getArmor(::Const.BodyPart.Body) >= 40)
                        return ::Const.AI.Behavior.Score.Zero;
                    // Gen 90 Step 0.1(B): Suppress healthy 1v1 Shieldwall spam vs a single non-burst enemy (<=45% hit).
                    if (meleeAdjSW == 1 && _entity.getHitpointsPct() >= 0.78
                        && (_entity.getArmor(::Const.BodyPart.Body) + _entity.getArmor(::Const.BodyPart.Head) >= 180
                            || (_entity.getArmorMax(::Const.BodyPart.Body) > 0
                                && _entity.getArmor(::Const.BodyPart.Body) >= _entity.getArmorMax(::Const.BodyPart.Body) * 0.70)))
                    {
                        local soleFoeSW = null;
                        local myTSW = _entity.getTile();
                        foreach (fSW in info.Enemies)
                        {
                            if (!F.isDangerousMeleeEnemy(fSW)) continue;
                            if (myTSW.getDistanceTo(fSW.getTile()) == 1 && ::Math.abs(myTSW.Level - fSW.getTile().Level) <= 1)
                            { soleFoeSW = fSW; break; }
                        }
                        if (soleFoeSW != null)
                        {
                            local fSksSW = soleFoeSW.getSkills();
                            local fWepSW = soleFoeSW.getMainhandItem();
                            local isBurstSW = fSksSW.hasSkill("racial.champion")
                                || fSksSW.hasSkill("effects.berserker_rage")
                                || fSksSW.hasSkill("racial.unhold")
                                || (!::BGP.hasShield(soleFoeSW) && fWepSW != null && fWepSW.isItemType(::Const.Items.ItemType.TwoHanded)
                                    && (fWepSW.m.RegularDamage + fWepSW.m.RegularDamageMax) >= 115);
                            if (!isBurstSW && F.enemyEffectiveHitOn(soleFoeSW, _entity) <= 45)
                                return ::Const.AI.Behavior.Score.Zero;
                        }
                    }
                    // Gen 43: Mirror BGP_Frontline late-game fatigued Shieldwall stalemate breaker so lone shieldbearers swing instead of timing out at R40!
                    local atkSW = F.cheapestMeleeSkill(_entity);
                    local availFatSW = _entity.getFatigueMax() - _entity.getFatigue();
                    local canComboSW = atkSW != null && F.hasAdjacentTarget(_entity, atkSW, info.Enemies)
                        && _entity.getActionPoints() >= atkSW.getActionPointCost() + swSk.getActionPointCost()
                        && availFatSW >= atkSW.getFatigueCost() + swSk.getFatigueCost();
                    if (!canComboSW && meleeAdjSW <= 2 && !lowHP && ::Time.getRound() >= 8)
                    {
                        local unshieldedAllies = 0;
                        foreach (bro in info.Brothers)
                            if (bro.getID() != _entity.getID() && !::BGP.hasShield(bro)) ++unshieldedAllies;
                        if ((unshieldedAllies == 0 && swEV.DmgSaved < 42.0) || (unshieldedAllies <= 1 && swEV.DmgSaved < 28.0))
                            return ::Const.AI.Behavior.Score.Zero;
                    }
                    local minSave = isHeavyBruiser ? 22.0 : 11.0;
                    if (swEV.DmgSaved < minSave)
                        return ::Const.AI.Behavior.Score.Zero;
                }
                else if (!inZoC)
                {
                    local minSavePre = isHeavyBruiser ? 16.0 : 9.0;
                    if (swEV.DmgSaved < minSavePre
                        && swEV.RangedDmgSaved < 7.5
                        && ((swEV.FocusedThreats == 0 && swEV.DmgSaved < 5.0)
                            || F.countDangerousMeleeWithin(_entity, info.Enemies, 2) < 2))
                    {
                        return ::Const.AI.Behavior.Score.Zero;
                    }
                }
            }
        }
        return __original(_entity);
    };
});

// Prevent vanilla Spearwall from firing in useless backline/screened positions (e.g. standing in front of Mentor
// behind an already-engaged frontline while allies fight ahead) or during flat opening retreat / crushing mop-up.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_spearwall", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local ag = this.getAgent();
            local info = F.assessBattle(_entity, ag);
            local fl = ag != null ? ag.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline) : null;
            local curRound = ::Time.getRound();
            if (info.IsCrushing || F.isFlatRetreatKiteR1Active(info) || F.isOpeningFallbackActiveFor(_entity, info)
                || (fl != null && ("FlatRetreatDoneRound" in fl.m) && fl.m.FlatRetreatDoneRound == curRound))
                return ::Const.AI.Behavior.Score.Zero;
            if (F.countLocalUnengagedChargers(_entity, info.Enemies, 5) >= 2)
                return ::Const.AI.Behavior.Score.Zero;
            local spwPot = F.evaluateSpearwallPotential(_entity, info);
            if (spwPot.OpenFacingHexes == 0 || spwPot.UnscreenedTotal == 0)
                return ::Const.AI.Behavior.Score.Zero;
            if (spwPot.LocalEngagedAllies >= 1 && spwPot.UnscreenedDist2 == 0 && spwPot.UnscreenedChargerDist3 == 0)
                return ::Const.AI.Behavior.Score.Zero;
            if (spwPot.UnscreenedDist2 == 0 && spwPot.UnscreenedChargerDist3 == 0 && spwPot.UnscreenedTotal < 2)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

// Let BGP_Frontline handle smart Throwing Net unbagging & targeting when bgpSmartFrontline is enabled so nets are not wasted on trash
// or unbagged without a valid same-turn target.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_throw_net", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            try { this.m.Thread = null; } catch (eTh) {}
            try { this.m.TargetTile = null; } catch (eTT) {}
            try { this.m.Skill = null; } catch (eSk) {}
            try { this.m.SelectedSkill = null; } catch (eSSk) {}
            this.m.Score = 0;
            return true;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/autopilot_unbag_net", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
            return ::Const.AI.Behavior.Score.Zero;
        return __original(_entity);
    };
});

// Guard upstream autopilot_swap_quiver against throwing weapons (ItemType.Ammo without getAmmoType()) crashing in an infinite loop when a quiver empties!
::BGP.HooksMod.hook("scripts/ai/autopilot_swap_quiver", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        this.m.QuiverToEquip = null;
        local scoreMult = this.getProperties().BehaviorMult[this.m.ID];
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing || _entity.getCurrentProperties().IsStunned)
            return 0;
        if (!_entity.getItems().isActionAffordable([]) || this.queryTargetsInMeleeRange().len() != 0)
            return 0;
        local ammoItem = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
        if (ammoItem == null || ammoItem.getAmmo() != 0)
            return 0;
        local ammoType = null;
        try { ammoType = ammoItem.getAmmoType(); } catch (e) { return 0; }
        local bestQuiver = null;
        foreach (item in _entity.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (item == null || item.getSlotType() != ::Const.ItemSlot.Ammo)
                continue;
            local itType = null;
            try { itType = item.getAmmoType(); } catch (e) { continue; }
            if (item.getAmmo() > 0 && itType == ammoType)
            {
                if (bestQuiver == null || item.getAmmo() > bestQuiver.getAmmo())
                    bestQuiver = item;
            }
        }
        if (bestQuiver == null)
            return 0;
        this.m.QuiverToEquip = bestQuiver;
        return ::Const.AI.Behavior.Score.AP_SwapQuiver * scoreMult;
    };
});

// Prevent vanilla SwitchToMelee (6000 score when Mainhand == null!) / SwitchToRanged from hijacking a 2H backliner
// right after unbag_net (before throw_net fires) or right after throwing a net (before reequip_main restores their Bow/Crossbow)!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_switchto_melee", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local hasNet = _entity.getSkills().hasSkill("actives.throw_net");
            local emptyMain = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == null;
            if (hasNet || emptyMain)
            {
                local info = F.assessBattle(_entity, this.getAgent());
                if (hasNet && F.findBestNetTarget(_entity, info) != null)
                    return ::Const.AI.Behavior.Score.Zero;
                if (emptyMain && F.findReequipMainWeapon(_entity, info) != null)
                    return ::Const.AI.Behavior.Score.Zero;
            }
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_switchto_ranged", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            // Never switch back to a ranged weapon when completely out of all ranged ammo!
            if (!F.hasAnyRangedAmmoLeft(_entity))
                return ::Const.AI.Behavior.Score.Zero;
            if (_entity.getSkills().hasSkill("actives.throw_net"))
            {
                local info = F.assessBattle(_entity, this.getAgent());
                if (F.findBestNetTarget(_entity, info) != null)
                    return ::Const.AI.Behavior.Score.Zero;
            }
        }
        return __original(_entity);
    };
});

// Gate forward movement of ranged/caster units during hold-line.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_engage_ranged", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (this.m.Thread != null && this.m.Thread.getstatus() == "dead")
            this.m.Thread = null;
        local done;
        try { done = __original(_entity); }
        catch (e) {
            local threadDead = this.m.Thread != null && this.m.Thread.getstatus() == "dead";
            if (threadDead) {
                this.m.Thread = null;
                this.m.TargetTile = null;
                this.m.Score = 0;
            }
            if (threadDead && (e == "the index 'getID' does not exist"
                || e == "the index 'IsEmpty' does not exist"
                || e == "the index 'selectBestTarget' does not exist"
                || e == "resuming dead generator"))
                return true;
            throw e;
        }
        local erSk = null;
        try { erSk = this.m.Skill; } catch (eErSk) { erSk = null; }
        if (done && this.m.Score > 0 && (F.shouldSuppressEngageRanged(_entity, this.getAgent(), this.m.TargetTile, erSk)))
        {
            this.m.TargetTile = null;
            this.m.Score = 0;
        }
        return done;
    };
});

// Gen 38: Upgrade 2-tile polearm autopilot_step_n_hit:
//   1) Yield Phase 1 for tactical Wait & zero-FF actives.reap opportunities;
//   2) Fix snh_scorePlan flat-ground /1.5 bug & strongly prefer Row-2 allied-screened tiles (avoiding isolated flanks & Reforged rf_polearm_adjacency);
//   3) Upgrade chosen attack skill dynamically across ALL affordable 2-tile single-target skills (e.g. RF_Halberd sunder/demolish_armor vs impale,
//      Polehammer demolish_armor vs batter, RF_Voulge gouge vs cleave) using full expected-damage / armor-shred / lethal EV!
// A path may be rejected by travel even after a successful path search.
// Keep rejected destinations local to this actor's current decision state.
local function failedSteps(b,a)
{
    local s=b.m.BGPFailedSteps;
    if (s==null || s.Actor!=a.getID() || s.Round!=::Time.getRound()
        || s.Tile!=a.getTile().ID || s.AP!=a.getActionPoints()) return null;
    return s.Destinations;
}

local function rejectStep(b,a,dest)
{
    if (dest!=null && F.isLivePlacedActor(a))
    {
        if (failedSteps(b,a)==null)
            b.m.BGPFailedSteps={Actor=a.getID(),Round=::Time.getRound(),Tile=a.getTile().ID,
                AP=a.getActionPoints(),Destinations={}};
        b.m.BGPFailedSteps.Destinations[dest.ID] <- true;
    }
    b.m.IsMoving=false;
    b.m.Skill=null;
    b.m.TargetTile=null;
    b.m.TargetActor=null;
    b.m.Score=0;
    return true;
}

local function canStepAndStrike(b,a,dest,sk)
{
    local nav=::Tactical.getNavigator(), opts=b.snh_buildSettings(a,nav);
    if (!dest.IsEmpty || dest.IsOccupiedByActor || !nav.findPath(a.getTile(),dest,opts,0)) return false;
    local ap=a.getActionPoints(), riderFat=a.getFatigueMax()-a.getFatigue();
    local riding="PaleSovereign" in ::getroottable() && ::PaleSovereign.Mounts.isMounted(a);
    local room=riding?::PaleSovereign.Mounts.getMountFatigueAvailable(a):riderFat;
    local cost=nav.getCostForPath(a,opts,ap,room);
    if (!cost.IsComplete || cost.End==null || cost.End.ID!=dest.ID || cost.Tiles<1
        || cost.FatigueRequired>room) return false;
    local bill=F.previewSkillCostsAfterMove(a,sk,cost);
    return ap>=cost.ActionPointsRequired+bill.AP && riderFat>=bill.Fat+(riding?0:cost.FatigueRequired);
}

::BGP.HooksMod.hook("scripts/ai/autopilot_step_n_hit", function(q) {
    q.m.BGPFailedSteps <- null;
    q.onTurnStarted = @(__original) function() {
        this.m.BGPFailedSteps=null;
        return __original();
    };
    q.onExecute = @(__original) function(_entity) {
        // Let the navigator finish any outstanding trip before reconsidering.
        if (this.m.IsMoving) return __original(_entity);
        local dest=this.m.TargetTile, sk=this.m.Skill, target=this.m.TargetActor;
        if (dest==null || !F.isLivePlacedActor(_entity) || !F.isLivePlacedActor(target)
            || !target.isAttackable() || target.isAlliedWith(_entity) || target.isHiddenToPlayer()
            || !target.getTile().IsVisibleForPlayer || sk==null || ::MSU.isNull(sk) || sk.isGarbage()
            || !::Autopilot.isUnderAIControl(_entity) || _entity.getCurrentProperties().IsStunned
            || _entity.getMoraleState()==::Const.MoraleState.Fleeing) return rejectStep(this,_entity,dest);
        local container=sk.getContainer();
        if (container==null || ::MSU.isNull(container)) return rejectStep(this,_entity,dest);
        local owner=container.getActor();
        if (owner==null || ::MSU.isNull(owner) || owner.getID()!=_entity.getID()
            || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()) return rejectStep(this,_entity,dest);
        local walk=this.m.IsFirstExecuted && _entity.getTile().ID!=dest.ID;
        if (walk)
        {
            if (!sk.isUsableOn(target.getTile(),dest) || !canStepAndStrike(this,_entity,dest,sk))
                return rejectStep(this,_entity,dest);
        }
        else if (!::std.Actor.isValidTarget(target) || !sk.isUsableOn(target.getTile())) return rejectStep(this,_entity,dest);
        local done=__original(_entity);
        if (done && walk) return rejectStep(this,_entity,dest);
        return done;
    };
    q.onEvaluate = @(__original) function( _entity ) {
        local rejected=failedSteps(this,_entity);
        if (rejected!=null && rejected.len()>=2) return 0;
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local decision = null;
        if (smart && _entity.getTile().getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
        {
            decision = F.shouldActorHold(_entity, this.getAgent());
            if (!::BGP.hasShield(_entity) && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
            {
                local wPlan = F.evaluateTacticalWait(_entity, decision.Info, this.getAgent());
                if ((wPlan != null && wPlan.SuppressMove) || F.hasUnactedShieldAlly(_entity, decision.Info))
                    return 0;
            }
            // Yield single-target step-and-strike whenever a clean zero-FF 2-3 enemy Reap sweep is available (standing or stepping)!
            if (_entity.getSkills().hasSkill("actives.reap"))
            {
                local reapPlan = F.findBestReapPlan(this, _entity, decision.Info);
                if (reapPlan != null)
                    return 0;
            }
        }
        F.Rollout.SNHCands = [];
        local score = __original(_entity);
        if (smart && score > 0 && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion") && F.Rollout.SNHCands.len() >= 2)
        {
            try {
                F.Rollout.SNHCands.sort(@(a, b) b.Score <=> a.Score);
                local topSw = F.Rollout.SNHCands[0].Swings;
                local maxKS = F.isStepOverBudget65(_entity) ? 2 : 4;
                local top4 = [];
                foreach (cp in F.Rollout.SNHCands)
                {
                    if (top4.len() >= maxKS) break;
                    if (cp.Score >= F.Rollout.SNHCands[0].Score * 0.85 && (topSw == 0 || cp.Swings >= 1))
                        top4.push(cp);
                }
                if (top4.len() >= 2)
                {
                    local evs = [];
                    local sumEV = 0.0;
                    foreach (cp in top4)
                    {
                        local ev = F.evaluateMicroRollout(_entity, cp.Tile, cp.Target, cp.Skill, cp.Swings);
                        evs.push(ev);
                        sumEV += ev;
                    }
                    local meanEV = sumEV / top4.len().tofloat();
                    local useAsymS = F.FeatureSwitches.AsymRiskScore;
                    local tauS = ::Math.maxf(4.0, F.FeatureSwitches.AsymTau);
                    local bestTot = -99999.0;
                    local bestPick = top4[0];
                    for (local i = 0; i < top4.len(); ++i)
                    {
                        local roDelta = evs[i] - meanEV;
                        local tot = top4[i].Score;
                        if (useAsymS && top4[i].Score > 0.0)
                        {
                            local zS = F.tanhApprox(roDelta / tauS);
                            tot = top4[i].Score * ::Math.exp(0.14 * ::Math.maxf(zS, 0.0) + 0.28 * ::Math.minf(zS, 0.0));
                        }
                        else
                        {
                            tot = top4[i].Score * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDelta * 0.0085)));
                        }
                        if (tot > bestTot) { bestTot = tot; bestPick = top4[i]; }
                    }
                    this.m.TargetTile = bestPick.Tile;
                    this.m.TargetActor = bestPick.Target;
                    this.m.Skill = bestPick.Skill;
                }
            } catch (e) {}
        }
        if (smart && score > 0 && this.m.TargetTile != null && this.m.TargetActor != null && this.m.Skill != null)
        {
            try {
                local info = decision != null ? decision.Info : F.assessBattle(_entity, this.getAgent());
                local myTile = _entity.getTile();
                local destTile = this.m.TargetTile;
                local target = this.m.TargetActor;
                local targetTile = target.getTile();
                local remAP = _entity.getActionPoints();
                local remFat = _entity.getFatigueMax() - _entity.getFatigue();
                local moveCost = null;
                if (destTile.ID != myTile.ID)
                {
                    local nav = ::Tactical.getNavigator();
                    local settings = this.snh_buildSettings(_entity, nav);
                    if (nav.findPath(myTile, destTile, settings, 0))
                    {
                        moveCost = nav.getCostForPath(_entity, settings, remAP, remFat);
                        if (moveCost.IsComplete)
                        {
                            remAP -= moveCost.ActionPointsRequired;
                            if (!("PaleSovereign" in ::getroottable()) || !::PaleSovereign.Mounts.isMounted(_entity))
                                remFat -= moveCost.FatigueRequired;
                        }
                    }
                }
                local bestSkill = this.m.Skill;
                local baseEV = F.evaluateExpectedStrikeValue(_entity, target, bestSkill, info);
                local baseVal = baseEV.ExpVal + baseEV.PKill * F.computeKillEquivalentValue(_entity, target, info) - bestSkill.getFatigueCost() * 0.25;
                local bestEV = baseVal + 4.0; // Require clear EV margin before upgrading to a higher-fatigue alternate skill!
                local tArm = target.getArmor(::Const.BodyPart.Body) + target.getArmor(::Const.BodyPart.Head);
                local tLiving = !target.getFlags().has("undead");
                foreach (sk in _entity.getSkills().m.Skills)
                {
                    if (sk == null || sk == this.m.Skill || !sk.m.IsActive || !sk.m.IsAttack || !sk.m.IsWeaponSkill || !sk.m.IsTargeted || sk.m.IsRanged)
                        continue;
                    if (sk.isHidden() || !sk.isUsable() || sk.getMaxRange() < 2)
                        continue;
                    local sid = sk.getID();
                    if (sid == "actives.hook" || sid == "actives.repel" || sid == "actives.reap" || sid == "actives.split" || sid == "actives.swing")
                        continue;
                    local effAP = sk.getActionPointCost();
                    local effFat = sk.getFatigueCost();
                    if (moveCost != null && moveCost.IsComplete)
                    {
                        local eff = F.previewSkillCostsAfterMove(_entity, sk, moveCost);
                        effAP = eff.AP;
                        effFat = eff.Fat;
                    }
                    // Gen 56 (`smart_lash_crush`) Fatigue, Body-Armor & Steel-Brow discipline on 2-tile Polearm alternates (`demolish_armor`, `rf_lash_pole`, `rf_gouge`):
                    local bArmTgt = target.getArmor(::Const.BodyPart.Body);
                    local hArmTgt = target.getArmor(::Const.BodyPart.Head);
                    local isCrush = (sid == "actives.demolish_armor" || sid == "actives.crush_armor" || sid == "actives.destroy_armor");
                    local isLash = (sid == "actives.rf_lash_pole" || sid == "actives.lash");
                    if (remAP < effAP || remFat < effFat + (isCrush ? 22 : 18))
                        continue;
                    if (isCrush && (bArmTgt < 185 || target.getHitpoints() <= 45 || baseEV.PKill >= 0.65))
                        continue;
                    if (isLash && (target.getSkills().hasSkill("perk.steel_brow") || hArmTgt >= 95 || baseEV.PKill >= 0.80
                        || (bArmTgt < hArmTgt + 35 && !(hArmTgt == 0 && bArmTgt >= 50))))
                        continue;
                    if (!sk.isUsableOn(targetTile, destTile))
                        continue;
                    local ev = F.evaluateExpectedStrikeValue(_entity, target, sk, info);
                    local val = ev.ExpVal + ev.PKill * F.computeKillEquivalentValue(_entity, target, info) - effFat * 0.30;
                    if (ev.PKill < 0.70)
                    {
                        if (isCrush && bArmTgt >= 205 && target.getHitpoints() >= 70)
                            val += 14.0;
                        else if (isLash && hArmTgt <= 60 && bArmTgt >= 120)
                            val += 14.0;
                        else if (sid == "actives.rf_gouge" && tLiving && bArmTgt <= 60 && target.getHitpoints() >= 35)
                            val += 10.0;
                    }
                    if (val > bestEV)
                    {
                        bestEV = val;
                        bestSkill = sk;
                    }
                }
                this.m.Skill = bestSkill;
            } catch (e) {}
        }
        return score;
    };
    q.snh_scorePlan = @(__original) function( _entity, _target, _skill, _apCost, _tile ) {
        local rejected=failedSteps(this,_entity);
        if ((rejected!=null && _tile.ID in rejected) || !F.isLivePlacedActor(_target)
            || _target.isHiddenToPlayer() || !_target.getTile().IsVisibleForPlayer
            || _target.isAlliedWith(_entity)) return 0;
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return __original(_entity, _target, _skill, _apCost, _tile);
        local v = this.queryTargetValue(_entity, _target, _skill);
        if (v <= 0) return 0;
        local targetTile = _target.getTile();
        local s = v - _apCost * 0.04;
        local lvlDiff = _tile.Level - targetTile.Level;
        if (lvlDiff > 0) s *= 1.35;
        else if (lvlDiff < 0) s *= 0.74;
        if (_tile.IsBadTerrain) s *= 0.65;
        if (this.hasNegativeTileEffect(_tile, _entity) || _tile.Properties.IsMarkedForImpact) s *= 0.25;
        // Row-2 screen & Reforged rf_polearm_adjacency protection: strongly prefer non-ZoC tiles behind allied shields/frontline!
        local dZoc = _tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
        if (dZoc > 0) s *= 0.35;
        local info = F.assessBattle(_entity, this.getAgent());
        if (dZoc >= 2 && _entity.getMoraleState() == ::Const.MoraleState.Breaking && !info.IsCrushing) s *= 0.45;
        local myTileSNH = _entity.getTile();
        if (_apCost > 0 && myTileSNH != null && _tile.ID != myTileSNH.ID)
        {
            local rescuingCritSNH = F.isRescuingCriticallyWoundedAllyAt(_entity, _tile, info);
            if (!rescuingCritSNH && F.isAlliedSpearwallKillZoneTile(_entity, _tile, info))
                return 0;
            local isImmLethSNH = false;
            if (_target != null && _skill != null)
            {
                try {
                    local hSNH = _skill.getHitchance(_target);
                    local dSNH = _skill.getExpectedDamage(_target);
                    if (hSNH >= 35 && (_target.getHitpoints() <= 22 || (dSNH.HitpointDamage + dSNH.DirectDamage) >= _target.getHitpoints()))
                        isImmLethSNH = true;
                } catch (eSNHL) {}
            }
            local availFatSNH = _entity.getFatigueMax() - _entity.getFatigue();
            if (!isImmLethSNH && dZoc > 0 && F.isZoCPinOnlySpearwallFunnelPrey(_entity, _tile, myTileSNH, info, ::Math.max(0, _entity.getActionPoints() - _apCost), availFatSNH, null, _skill, _target, isImmLethSNH))
                return 0;
            if (!isImmLethSNH && F.isPreSpearwallForwardScreenTile(_entity, _tile, info))
                s *= 0.20;
        }
        local exp = F.evaluateTileExposure(_entity, _tile, info);
        local scr = F.countScreenBlockersBetween(_tile, _entity, targetTile);
        if (scr.Blockers > 0) s *= 1.18;
        if (exp.AdjShieldAllies >= 1) s *= 1.22;
        else if (exp.AdjAllies >= 1) s *= 1.10;
        else if (exp.NearAllies2 == 0) s *= 0.62;
        if (F.isBannermanOrInspirer(_entity))
        {
            local inspSNH = F.evaluateBannerInspiringPocket(_entity, _tile, info);
            s *= (1.0 + 0.14 * inspSNH.Inspired + 0.04 * inspSNH.NearContact);
        }
        if (exp.ThreatDist2 >= 2 && exp.AdjShieldAllies == 0 && scr.Blockers == 0) s *= 0.75;
        if (!::BGP.hasShield(_entity) && _skill != null && _skill.getMaxRange() >= 2 && dZoc == 0)
        {
            local aoeRisk = F.evaluateEnemyAoEReach2Risk(_entity, _tile, info);
            if (aoeRisk >= 40.0) s *= 0.36;
            else if (aoeRisk >= 20.0) s *= 0.62;
        }
        if (_apCost == 0 && dZoc == 0) s *= 1.06;
        if (s > 0.0 && dZoc <= 1 && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion"))
        {
            local skAP = ::Math.max(1, _skill.getActionPointCost());
            local remAP = ::Math.max(0, _entity.getActionPoints() - _apCost);
            local nSw = remAP >= skAP ? ::Math.min(2, remAP / skAP) : 0;
            F.Rollout.SNHCands.push({ Tile = _tile, Target = _target, Skill = _skill, Swings = nSw, Score = s });
        }
        return s;
    };
    q.snh_isTileInDanger = @(__original) function( _entity, _tile ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline") && this.hasNegativeTileEffect(_tile, _entity))
            return true;
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline") || F.isCasterRole(_entity) || _entity.getHitpointsPct() < 0.50)
            return __original(_entity, _tile);
        foreach (op in this.getAgent().getKnownOpponents()) {
            local opp = op.Actor;
            if (opp == null || ::MSU.isNull(opp) || !opp.isAlive() || opp.isDying() || opp.isNonCombatant()) continue;
            if (opp.isHiddenToPlayer() || !opp.getTile().IsVisibleForPlayer) continue;
            if (opp.getMoraleState() == ::Const.MoraleState.Fleeing || opp.getCurrentProperties().IsStunned) continue;
            // Gen 44: Never let distant enemy archers/crossbows mark every Row-2 tile as "in danger" and paralyze polearm StepNHit!
            if (opp.isArmedWithRangedWeapon()) continue;
            local ot = opp.getTile();
            local oppZoc = ot.getZoneOfControlCountOtherThan(opp.getAlliedFactions());
            // Enemies already locked in our frontline ZoC cannot walk over to hit a 2-tile polearm bro (unless Footwork).
            // For enemy reach-2 polearms, allow Row-2 striking whenever screened behind an allied frontliner or pinned in ZoC!
            if (oppZoc > 0 && !opp.getSkills().hasSkill("actives.footwork"))
            {
                if (opp.getIdealRange() < 2) continue;
                if (ot.getDistanceTo(_tile) >= 2 && F.countScreenBlockersBetween(_tile, _entity, ot).Blockers > 0) continue;
            }
            if (opp.getIdealRange() >= 2 && ot.getDistanceTo(_tile) >= 2
                && _tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0
                && F.countScreenBlockersBetween(_tile, _entity, ot).Blockers > 0)
                continue;
            if (this.queryActorTurnsNearTarget(opp, _tile, _entity).TurnsWithAttack <= 1.0)
                return true;
        }
        return false;
    };
});
