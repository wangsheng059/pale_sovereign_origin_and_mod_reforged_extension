// BGP_Frontline Phase C evaluation: Vanguard/spearwall, Shield Bash, Shieldwall, Indomitable, tactical/anti-Riposte Wait, terrain anchor, polearm AoE/reap, and approach fallbacks.
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.frontlineEvalStancesAndMovement <- function( _entity, F, agent, decision, info, myTile, inZoC, isShield, isRanged, isCaster, canWait, tacticalWait )
{
        if (canWait && F.losesWaitWindow(_entity)) canWait = false;
        // 3. Shieldbearer urgent Mentor/backline peel intercept ONLY (routine frontline engagement uses Vanilla+Reforged `ai_engage_melee`!).
        local interceptPlan = null;
        if (isShield && !inZoC && !_entity.getCurrentProperties().IsRooted
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound())
        {
            if (this.m.MovedTileID==-1 && "findChargeScreen" in F)
                interceptPlan=F.findChargeScreen(this,_entity,info);
            if (interceptPlan==null && F.hasBacklineBreach(info))
                interceptPlan=F.findShieldInterceptTile(this,_entity,info);
        }

        if (interceptPlan != null && interceptPlan.Urgent
            && interceptPlan.Tile.ID != myTile.ID && interceptPlan.Tile.ID != this.m.MovedTileID)
        {
            this.m.Mode = "vanguard_move";
            this.m.TargetTile = interceptPlan.Tile;
            return 885.0;
        }

        // 3a. Early Spearwall opener against approaching unengaged, unscreened non-charger melee enemies.
        if (isShield && !inZoC && !info.IsCrushing && !_entity.getSkills().hasSkill("effects.spearwall") && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !F.isFlatRetreatKiteR1Active(info) && !F.isOpeningFallbackActiveFor(_entity, info)
            && this.m.FlatRetreatDoneRound != ::Time.getRound()
            && info.EnemyProjectileRanged < 3.0 && ::Time.getRound() <= 3)
        {
            local spw = _entity.getSkills().getSkillByID("actives.spearwall");
            if (spw != null && !this.isSkillFailedThisRound(spw) && !spw.isHidden() && spw.isUsable() && spw.isAffordable())
            {
                local spwPot = F.evaluateSpearwallPotential(_entity, info);
                local localChargers = F.countLocalUnengagedChargers(_entity, info.Enemies, 5);
                local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                if (spwPot.OpenFacingHexes >= 1 && spwPot.UnscreenedTotal >= 2
                    && (info.EngagedBrothers == 0 || spwPot.UnscreenedDist2 >= 1)
                    && localChargers <= 1 && availFat >= spw.getFatigueCost() + 24)
                {
                    this.m.Mode = "spearwall";
                    this.m.Skill = spw;
                    return 870.0;
                }
            }
        }

        // 3b. Uphill-bait stand-off & Initiative-aware Shieldbearer Wait:
        // When no equal-elevation intercept exists and uphill melee/polearm enemies sit above us:
        //   - If enemy archers already shot in Phase 1 (wait_shield_read), wait first so uphill enemies step down before we commit!
        //   - Otherwise step cleanly to dist 2 from uphill 1-tile melee (dist 3 from uphill 2-tile polearms) retaining Shieldwall AP!
        local uphillBaitPlan = null;
        if (!inZoC && !isRanged && !isCaster && !info.IsCrushing && !_entity.getCurrentProperties().IsRooted
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound())
        {
            uphillBaitPlan = F.findUphillBaitTile(this, _entity, info);
        }

        // If Shieldbearer can safely wait in Phase 1 (0 unacted enemy archers left!) before moving/shieldwalling, read enemy movement first!
        if (isShield && !inZoC && tacticalWait != null && tacticalWait.Reason == "wait_shield_read")
        {
            this.m.Mode = "wait";
            return tacticalWait.Score;
        }

        // Shieldbearer uphill-bait step (move to dist 2 vs 1-tile uphill melee / dist 3 vs uphill polearm, then follow up with Shieldwall!).
        if (isShield && uphillBaitPlan != null && !uphillBaitPlan.HoldHere
            && uphillBaitPlan.Tile.ID != myTile.ID && uphillBaitPlan.Tile.ID != this.m.MovedTileID
            && this.m.UphillBaitRound != ::Time.getRound())
        {
            this.m.Mode = "uphill_bait";
            this.m.TargetTile = uphillBaitPlan.Tile;
            return 840.0;
        }

        // 3c. Reforged Shield Bash on undazed heavy melee threats (once per round).
        if (isShield && inZoC && _entity.getHitpointsPct() >= 0.45 && this.m.BashedRound != ::Time.getRound())
        {
            local bash = _entity.getSkills().getSkillByID("actives.rf_shield_bash");
            if (bash != null && !this.isSkillFailedThisRound(bash) && !bash.isHidden() && bash.isUsable() && bash.isAffordable())
            {
                local sw = _entity.getSkills().getSkillByID("actives.shieldwall");
                local hasSW = _entity.getSkills().hasSkill("effects.shieldwall");
                local meleeAdj = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                local canFollowSW = hasSW
                    || (meleeAdj <= 1 && availFat >= bash.getFatigueCost() + 18)
                    || (sw != null && !sw.isHidden() && sw.isUsable()
                        && _entity.getActionPoints() >= bash.getActionPointCost() + sw.getActionPointCost()
                        && availFat >= bash.getFatigueCost() + sw.getFatigueCost() + 14);
                if (canFollowSW)
                {
                    local bestBashTile = null;
                    local bestBashScore = 0.0;
                    foreach (foe in info.Enemies)
                    {
                        if (!F.isHeavyMeleeThreat(foe)) continue;
                        if (foe.getCurrentProperties().IsImmuneToDaze || foe.getSkills().hasSkill("effects.dazed")) continue;
                        if (!foe.getSkills().hasSkill("racial.champion") && foe.getHitpointsPct() < 0.35) continue;
                        local ft = foe.getTile();
                        if (myTile.getDistanceTo(ft) != 1 || !bash.isUsableOn(ft, myTile)) continue;
                        local hit = 0;
                        try { hit = bash.getHitchance(foe); } catch (e) {}
                        if (hit < 50) continue;
                        local stB = F.enemyLiveStats(foe);
                        local sc = hit + (foe.getSkills().hasSkill("racial.champion") ? 45.0 : 20.0) + (foe.getHitpointsPct() >= 0.50 ? 15.0 : 0.0);
                        // Prioritize dazing enemies BEFORE they act this round, especially high relative hit-chance attackers!
                        if (stB.CanActThisRound) sc += (stB.TurnsUntil <= 3 ? 28.0 : 18.0);
                        else sc -= 20.0;
                        if (F.enemyEffectiveHitOn(foe, _entity) >= 50) sc += 14.0;
                        if (sc > bestBashScore) { bestBashScore = sc; bestBashTile = ft; }
                    }
                    if (bestBashTile != null)
                    {
                        this.m.Mode = "shield_bash";
                        this.m.Skill = bash;
                        this.m.TargetTile = bestBashTile;
                        // Higher than Shieldwall (900) when we still have AP to Bash (4 AP) + Shieldwall (4 AP) in the same turn!
                        return 915.0;
                    }
                }
            }
        }

        // 4. Gen 42 Expected-Damage Shieldwall (accounts for enemy target selection toward lowest-MDef allies in reach,
        // 5% hit-chance floor, weapon expected damage, and opportunity cost of skipping attacks!).
        // Skipped when peeling an enemy currently engaged in melee with Mentor so the shieldbearer attacks immediately.
        if (isShield && !_entity.getSkills().hasSkill("effects.shieldwall") && !F.isPeelingMentorMelee(_entity, info))
        {
            local sw = _entity.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !this.isSkillFailedThisRound(sw) && !sw.isHidden() && sw.isUsable() && sw.isAffordable())
            {
                local meleeAdj = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                local meleeWithin2 = F.countDangerousMeleeWithin(_entity, info.Enemies, 2);
                local zone = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                local lowHP = _entity.getHitpointsPct() <= 0.45;
                local lowArm = _entity.getArmor(::Const.BodyPart.Body) <= 45;
                local justIntercepted = this.m.MovedTileID != -1;
                local rootedUnderFire = _entity.getCurrentProperties().IsRooted && meleeAdj == 0 && info.EnemyProjectileRanged >= 4.0 && _entity.getActionPoints() <= 5;
                local isHeavyShieldBruiser = (_entity.getHitpointsMax() >= 150);
                local uphillBaitSW = (zone == 0 && uphillBaitPlan != null && uphillBaitPlan.HoldHere && uphillBaitPlan.NeedsShieldwall);

                local swEV = F.evaluateShieldwallEV(_entity, sw, info);
                local atkSW = F.cheapestMeleeSkill(_entity);
                local canAtkNow = (atkSW != null && F.hasAdjacentTarget(_entity, atkSW, info.Enemies));
                local availFatSW = _entity.getFatigueMax() - _entity.getFatigue();
                local canComboSW = canAtkNow
                    && _entity.getActionPoints() >= atkSW.getActionPointCost() + sw.getActionPointCost()
                    && availFatSW >= atkSW.getFatigueCost() + sw.getFatigueCost();

                local needSW = false;
                if (rootedUnderFire || uphillBaitSW)
                {
                    needSW = (swEV.DmgSaved >= 6.0 || info.EnemyProjectileRanged >= 4.0);
                }
                else if (zone == 0)
                {
                    // Gen 70 (P1v2): Shieldbearer who stepped forward as R1 arrow-bait raises Shieldwall in Phase 2 to absorb ranged volleys!
                    if (F.FeatureSwitches.G70R1ShieldBait && ::Time.getRound() == 1
                        && this.m.RangedBaitSteppedRound == 1 && _entity.isWaitActionSpent()
                        && availFatSW >= sw.getFatigueCost() + 18
                        && info.EnemyProjectileRanged >= 2.5
                        && (info.HoldLine || info.EnemyProjectileRanged >= 4.0 || _entity.getActionPoints() <= 5))
                    {
                        needSW = true;
                    }
                    // Pre-contact Shieldwall ONLY when meaningful incoming damage is actually expected on THIS shieldbearer
                    // (never burn 4 AP + 20 Fat on Round 1 when enemy melee is far away and enemy crossbows cannot even reach!).
                    else if (!isHeavyShieldBruiser)
                    {
                        if ((info.HoldLine && meleeWithin2 >= 2)
                            || (meleeWithin2 >= 1 && swEV.DmgSaved >= 9.0)
                            || swEV.DmgSaved >= 12.0
                            || swEV.RangedDmgSaved >= 7.5)
                            needSW = true;
                    }
                    else if (meleeWithin2 >= 2 && swEV.DmgSaved >= 16.0)
                    {
                        needSW = true;
                    }
                }
                else if (meleeAdj > 0)
                {
                    // Engaged in melee: decide strictly by Expected Damage Saved (accounting for enemy aggro diversion
                    // onto lower-MDef allies and the 5% hit-chance floor!).
                    local curHP = ::Math.maxf(1.0, _entity.getHitpoints().tofloat());
                    local lethalRisk = (swEV.DmgNoSW >= curHP * 0.42) || ((lowHP || lowArm) && swEV.DmgSaved >= 10.0);
                    if (lethalRisk && swEV.DmgSaved >= 8.0)
                    {
                        needSW = true;
                    }
                    else if (isHeavyShieldBruiser)
                    {
                        // Heavy-HP offensive shield bruiser (e.g. Orc Warrior): only Shieldwall when enemies are actually focused on us
                        // and Shieldwall saves high expected damage (higher bar when fatigued and sacrificing our ONLY attack!).
                        local bar = canComboSW ? 24.0 : 34.0;
                        if (swEV.DmgSaved >= bar || (swEV.FocusedThreats >= 2 && swEV.DmgSaved >= 18.0))
                            needSW = true;
                    }
                    else
                    {
                        // Standard shield tank: require genuine expected damage saved (if adjacent enemies will hit a softer ally
                        // or our MDef already floors them at 5%, DmgSaved drops below threshold -> swing twice instead!).
                        local bar = canComboSW ? 13.0 : 19.0;
                        if (info.IsPressure && !_entity.getFlags().has("undead")
                            && (("AllyFragileMorale" in info && info.AllyFragileMorale >= 0.28)
                                || (!("HasNecroMentor" in info && info.HasNecroMentor) && _entity.getHitpointsPct() < 0.75)))
                            bar *= 0.85;
                        if (swEV.DmgSaved >= bar || (swEV.FocusedThreats >= 2 && swEV.DmgSaved >= 10.0))
                            needSW = true;
                    }
                }

                // Skip Shieldwall in CRUSHING blitz mode when healthy facing <= 2 enemies,
                // or in a 1v1 last-enemy duel (breaks Knight vs Knight Shieldwall stalemates!),
                // or when casting Shieldwall at 1-ZoC would fatigue-starve our ONLY melee attack against a surrounded/2H foe!
                if (needSW && info.IsCrushing && _entity.getHitpointsPct() >= 0.50 && meleeAdj <= 2)
                    needSW = false;
                if (needSW && inZoC && canAtkNow && !canComboSW && meleeAdj == 1
                    && _entity.getHitpointsPct() >= 0.58
                    && (_entity.getArmor(::Const.BodyPart.Body) + _entity.getArmor(::Const.BodyPart.Head)) >= 130
                    && _entity.getActionPoints() >= atkSW.getActionPointCost()
                    && availFatSW >= atkSW.getFatigueCost()
                    && !(swEV.DmgNoSW >= ::Math.maxf(1.0, _entity.getHitpoints().tofloat()) * 0.42)
                    && swEV.FocusedThreats <= 1)
                {
                    local myTSW = _entity.getTile();
                    foreach (fSW in info.Enemies)
                    {
                        if (fSW == null || ::MSU.isNull(fSW) || !fSW.isAlive() || fSW.isDying()
                            || fSW.getMoraleState() == ::Const.MoraleState.Fleeing)
                            continue;
                        local ftSW = fSW.getTile();
                        if (ftSW == null || myTSW.getDistanceTo(ftSW) > atkSW.getMaxRange()
                            || ::Math.abs(myTSW.Level - ftSW.Level) > 1)
                            continue;
                        local ripSafeSW = F.evaluateRiposteAttackSafety(_entity, fSW, atkSW, myTSW);
                        if (!ripSafeSW.Allow) continue;
                        local foeZocSW = ftSW.getZoneOfControlCountOtherThan(fSW.getAlliedFactions());
                        if (!::BGP.hasShield(fSW) || foeZocSW >= 2 || fSW.getHitpointsPct() <= 0.40)
                        {
                            needSW = false;
                            break;
                        }
                    }
                }
                if (needSW && inZoC && info.ActiveEnemies == 1 && meleeAdj == 1
                    && _entity.getHitpointsPct() >= 0.45 && _entity.getArmor(::Const.BodyPart.Body) >= 40)
                    needSW = false;
                if (needSW && inZoC && meleeAdj == 1 && _entity.getHitpointsPct() >= 0.78
                    && (_entity.getArmor(::Const.BodyPart.Body) + _entity.getArmor(::Const.BodyPart.Head) >= 180
                        || (_entity.getArmorMax(::Const.BodyPart.Body) > 0
                            && _entity.getArmor(::Const.BodyPart.Body) >= _entity.getArmorMax(::Const.BodyPart.Body) * 0.70)))
                {
                    local soleFoeF = null;
                    local myTF = _entity.getTile();
                    foreach (fF in info.Enemies)
                    {
                        if (!F.isDangerousMeleeEnemy(fF)) continue;
                        if (myTF.getDistanceTo(fF.getTile()) == 1 && ::Math.abs(myTF.Level - fF.getTile().Level) <= 1)
                        { soleFoeF = fF; break; }
                    }
                    if (soleFoeF != null)
                    {
                        local fSksF = soleFoeF.getSkills();
                        local fWepF = soleFoeF.getMainhandItem();
                        local isBurstF = fSksF.hasSkill("racial.champion")
                            || fSksF.hasSkill("effects.berserker_rage")
                            || fSksF.hasSkill("racial.unhold")
                            || (!::BGP.hasShield(soleFoeF) && fWepF != null && fWepF.isItemType(::Const.Items.ItemType.TwoHanded)
                                && (fWepF.m.RegularDamage + fWepF.m.RegularDamageMax) >= 115);
                        if (!isBurstF && F.enemyEffectiveHitOn(soleFoeF, _entity) <= 45)
                            needSW = false;
                    }
                }
                if (needSW && inZoC && !canComboSW && meleeAdj <= 2 && !lowHP && ::Time.getRound() >= 8)
                {
                    local unshieldedAllies = 0;
                    foreach (bro in info.Brothers)
                        if (bro.getID() != _entity.getID() && !::BGP.hasShield(bro)) ++unshieldedAllies;
                    if ((unshieldedAllies == 0 && swEV.DmgSaved < 42.0) || (unshieldedAllies <= 1 && swEV.DmgSaved < 28.0))
                        needSW = false;
                }

                if (needSW)
                {
                    local attackFirst = meleeAdj > 0 && !lowHP && F.shouldShieldbearerAttackFirst(_entity, sw, info.Enemies, meleeAdj);
                    if (!attackFirst)
                    {
                        this.m.Mode = "shieldwall";
                        this.m.Skill = sw;
                        return 900.0;
                    }
                }
            }
        }

        // 4b. Indomitable under heavy melee pressure or incoming chargers.
        if (!isRanged && !isCaster && !_entity.getSkills().hasSkill("effects.indomitable"))
        {
            local indom = _entity.getSkills().getSkillByID("actives.indomitable");
            if (indom != null && !this.isSkillFailedThisRound(indom) && !indom.isHidden() && indom.isUsable() && indom.isAffordable())
            {
                if (inZoC)
                {
                    local meleeAdj = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                    local heavyAdj = F.hasHeavyMeleeAdjacent(_entity, info.Enemies);
                    local atk = F.cheapestMeleeSkill(_entity);
                    local hasSW = _entity.getSkills().hasSkill("effects.shieldwall");
                    // Only combine attack + Indomitable when weapon AP and Indomitable AP fit in one turn.
                    local canComboWithAtk = atk != null && (_entity.getActionPointsMax() >= atk.getActionPointCost() + indom.getActionPointCost());
                    local lowHP = _entity.getHitpointsPct() <= (isShield ? 0.50 : (canComboWithAtk ? 0.65 : 0.45));
                    local needIndom = lowHP || (hasSW ? meleeAdj >= 3 : (canComboWithAtk ? (meleeAdj >= 2 || (heavyAdj && _entity.getHitpointsPct() <= 0.80))
                                                                                         : (meleeAdj >= 3 && _entity.getHitpointsPct() <= 0.70)));
                    if (needIndom && !(info.EnemyProjectileRanged >= 4.0 && _entity.getHitpointsPct() <= 0.55))
                    {
                        if (F.hasThreatBeforeNextTurn(_entity, info.Enemies).Count == 0)
                            needIndom = false;
                    }
                    if (needIndom)
                    {
                        local attackFirst = false;
                        if (!lowHP && !hasSW && atk != null)
                        {
                            local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                            if (F.hasAdjacentTarget(_entity, atk, info.Enemies)
                                && _entity.getActionPoints() >= atk.getActionPointCost() + indom.getActionPointCost()
                                && availFat >= atk.getFatigueCost() + indom.getFatigueCost())
                                attackFirst = true;
                        }
                        if (!attackFirst)
                        {
                            this.m.Mode = "indomitable";
                            this.m.Skill = indom;
                            return 880.0;
                        }
                    }
                }
                else if ((info.HoldLine || (isShield && _entity.getActionPoints() <= 5))
                    && F.hasIncomingChargerWithin(_entity, info.Enemies, 3))
                {
                    // Pre-cast Indomitable ONLY while holding line or with leftover <= 5 AP on a Shieldbearer (never paralyze unengaged 2H/Duelist DPS from walking in to kill Orcs!).
                    local atk = F.cheapestMeleeSkill(_entity);
                    local canHitNow = atk != null && F.hasAdjacentTarget(_entity, atk, info.Enemies);
                    if (!canHitNow)
                    {
                        this.m.Mode = "indomitable";
                        this.m.Skill = indom;
                        return 860.0;
                    }
                }
            }
        }

        // 4b-2. Initiative & Turn-Order Tactical Wait (safe in-ZoC armor-strip/surround combo wait, buff-expire wait,
        // unengaged surround/focus-fire wait, first-strike/uphill bait wait, or ranged wait-for-range):
        // Runs strictly AFTER rescues, nets, kiting, Mentor peels, Shield Bash, Shieldwall, Indomitable, and Spearwall!
        if (tacticalWait != null)
        {
            this.m.Mode = "wait";
            return tacticalWait.Score;
        }
        // Anti-Riposte in-ZoC Wait / Hold-Pass fallback: when every reachable melee target is an active Riposte trap
        // at unsafe hit chance (and no higher-priority rescue/Shieldwall/stance-breaker fired), Wait in Phase 1 or
        // cleanly end turn in place in Phase 2 instead of swinging into Riposte or walking out of ZoC into AoO!
        if (inZoC && !isRanged && !isCaster && F.allInRangeMeleeBlockedByRiposte(_entity, info))
        {
            if (canWait && !_entity.getSkills().hasSkill("perk.rf_decisive"))
            {
                this.m.Mode = "wait";
                return 545.0;
            }
            this.m.Mode = "local_hold_pass";
            this.m.Skill = null;
            return 540.0;
        }

        // 4c. High-priority terrain positioning (climb high ground or leave Swamp/bad terrain) BEFORE waiting/holding (at most once per round).
        // Gen 44: Never hijack an actor who already moved this turn (unless escaping Swamp), never hijack mid-battle R3+ melee out of combat,
        // and never interrupt a ranged actor needing Reload or already shooting from high ground!
        local terrainPlan = null;
        local allowTerrainAnchor = !inZoC && !_entity.getCurrentProperties().IsRooted
            && (info.EnemyMiasmaPriests == 0 || myTile.IsBadTerrain) && ::Time.getRound() < 10
            && (_entity.getActionPoints() >= _entity.getActionPointsMax() || myTile.IsBadTerrain)
            && ((!info.IsCrushing && !(("EndgameMopUp" in info) && info.EndgameMopUp)) || myTile.IsBadTerrain)
            && !(::Time.getRound() <= 2 && info.OpeningPlan != null && info.OpeningPlan.Mode != "NONE" && !myTile.IsBadTerrain)
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.TerrainMovedRound != ::Time.getRound()
            && this.m.MovedTileID == -1;
        if (allowTerrainAnchor && !isRanged && !isCaster && (::Time.getRound() >= 3 || info.EngagedBrothers > 0) && !myTile.IsBadTerrain && !info.HoldLine)
            allowTerrainAnchor = false;
        if (allowTerrainAnchor && isRanged && !myTile.IsBadTerrain)
        {
            local rw = _entity.getMainhandItem();
            local unloaded = false;
            try { if (rw != null && ("isLoaded" in rw) && !rw.isLoaded()) unloaded = true; } catch (e) {}
            if (unloaded || (myTile.Level >= 1 && F.hasRangedShotAvailable(_entity, info.Enemies)))
                allowTerrainAnchor = false;
        }
        if (allowTerrainAnchor)
        {
            terrainPlan = F.findTacticalTerrainTile(this, _entity, info);
            if (terrainPlan != null && terrainPlan.HighPriority && terrainPlan.Tile.ID != myTile.ID)
            {
                this.m.Mode = "terrain_anchor";
                this.m.TargetTile = terrainPlan.Tile;
                return 545.0;
            }
        }

        // 4d. Zero-friendly-fire Step-and-Reap for 2-tile polearms (Warscythe / Swordlance / Scythe):
        // steps 1-2 safe non-ZoC tiles (using dynamic previewSkillCostsAfterMove for Polearm Mastery / Vigorous Assault)
        // to line up a clean 2-3 enemy Reap arc with ZERO allied hits!
        if (!inZoC && !isRanged && !isCaster && !_entity.getCurrentProperties().IsRooted
            && _entity.getSkills().hasSkill("actives.reap")
            && this.m.BlockedRound != ::Time.getRound())
        {
            local reapPlan = F.findBestReapPlan(this, _entity, info);
            if (reapPlan != null && reapPlan.NeedsMove
                && reapPlan.OriginTile.ID != myTile.ID && reapPlan.OriginTile.ID != this.m.MovedTileID)
            {
                this.m.Mode = "step_reap";
                this.m.TargetTile = reapPlan.OriginTile;
                this.m.ReapAimTile = reapPlan.AimTile;
                this.m.Skill = reapPlan.Skill;
                return reapPlan.Score;
            }
        }

        // 4e. Gen 70 (P5v2): Pure O(1) one-shot-safe 1-tile pre-surround step for 2-tile polearms when net hitchance strictly increases.
        // Scored at 630.0 (strictly above AttackDefault ~150-550, strictly below emergency Rotate/Net/Kite/Shieldwall ~820+).
        if (F.FeatureSwitches.G70Reach2PreSurround && !isShield && !isRanged && !isCaster && !inZoC
            && _entity.getIdealRange() >= 2 && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.Reach2PreStepRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local r2PreTile = F.findReach2PreSurroundTile(this, _entity, info);
            if (r2PreTile != null && r2PreTile.ID != myTile.ID)
            {
                this.m.Mode = "reach2_pre_surround";
                this.m.TargetTile = r2PreTile;
                return 630.0;
            }
        }

        // 4e-0. Reach-2 Polearm Pre-Attack 1-Hex AoE Sidestep (score 635.0, above AttackDefault/StepNHit):
        // If standing on an enemy 2H Greatsword Split / Reap AoE ray at dist == 2, step 1 hex off-axis BEFORE attacking while preserving full swings!
        if (!isShield && !isRanged && !isCaster && !inZoC && _entity.getIdealRange() >= 2
            && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local curAoE4e = F.evaluateEnemyAoEReach2Risk(_entity, myTile, info);
            if (curAoE4e >= 34.0)
            {
                local atk4e = F.cheapestMeleeSkill(_entity, true);
                if (atk4e != null && !atk4e.isHidden() && atk4e.isUsable())
                {
                    local ap4e = _entity.getActionPoints();
                    local fat4e = _entity.getFlags().has("undead") ? 999 : ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue());
                    local atkAP4e = ::Math.max(1, atk4e.getActionPointCost());
                    local swingsHere = 0;
                    if (ap4e >= atkAP4e && fat4e >= atk4e.getFatigueCost())
                    {
                        foreach (fe4 in info.Enemies)
                        {
                            if (fe4.getMoraleState() == ::Const.MoraleState.Fleeing && info.ActiveEnemies > 0) continue;
                            if (atk4e.isUsableOn(fe4.getTile(), myTile))
                            {
                                swingsHere = ::Math.min(2, ap4e / atkAP4e);
                                break;
                            }
                        }
                    }
                    local nav4e = ::Tactical.getNavigator();
                    local navSt4e = F.navSettings(_entity, nav4e);
                    local myInit4e = 0;
                    try { myInit4e = _entity.getInitiative(); } catch (eI4) {}
                    local bestNt4e = null;
                    local bestSc4e = -9999.0;
                    for (local d4 = 0; d4 < 6; ++d4)
                    {
                        if (!myTile.hasNextTile(d4)) continue;
                        local nt4 = myTile.getNextTile(d4);
                        if (!nt4.IsEmpty || nt4.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0) continue;
                        if (this.hasNegativeTileEffect(nt4, _entity)) continue;
                        local up4 = F.isUphillMeleeTrap(nt4, _entity, info);
                        if (up4.IsTrap || up4.PolearmTrap) continue;
                        if (!nav4e.findPath(myTile, nt4, navSt4e, 0)) continue;
                        local c4 = nav4e.getCostForPath(_entity, navSt4e, ap4e, fat4e);
                        if (!c4.IsComplete || c4.End == null || c4.End.ID != nt4.ID) continue;
                        local eff4 = F.previewSkillCostsAfterMove(_entity, atk4e, c4);
                        local apRem4 = ap4e - c4.ActionPointsRequired;
                        local fatRem4 = fat4e - c4.FatigueRequired;
                        if (apRem4 < eff4.AP || fatRem4 < eff4.Fat) continue;
                        local swingsAfter = ::Math.min(2, apRem4 / ::Math.max(1, eff4.AP));
                        if (swingsAfter < ::Math.max(1, swingsHere)) continue;
                        local hasTgt4 = false;
                        local unactUnscr4 = false;
                        foreach (fe4 in info.Enemies)
                        {
                            if (fe4.getMoraleState() == ::Const.MoraleState.Fleeing && info.ActiveEnemies > 0) continue;
                            local ft4 = fe4.getTile();
                            if (atk4e.isUsableOn(ft4, nt4)) hasTgt4 = true;
                            if (nt4.getDistanceTo(ft4) == 2 && ::Math.abs(nt4.Level - ft4.Level) <= 1
                                && F.isDangerousMeleeEnemy(fe4)
                                && ft4.getZoneOfControlCountOtherThan(fe4.getAlliedFactions()) == 0)
                            {
                                local fInit4 = 0;
                                try { fInit4 = fe4.getInitiative(); } catch (eFI4) {}
                                if ((!fe4.isTurnDone() || fInit4 > myInit4e)
                                    && F.countScreenBlockersBetween(nt4, _entity, ft4).Blockers == 0)
                                    unactUnscr4 = true;
                            }
                        }
                        if (!hasTgt4 || unactUnscr4) continue;
                        local dstAoE4e = F.evaluateEnemyAoEReach2Risk(_entity, nt4, info);
                        if (curAoE4e - dstAoE4e < 25.0) continue;
                        local sc4 = (curAoE4e - dstAoE4e) + nt4.Level * 6.0 - c4.ActionPointsRequired * 1.5;
                        if (sc4 > bestSc4e) { bestSc4e = sc4; bestNt4e = nt4; }
                    }
                    if (bestNt4e != null)
                    {
                        this.m.Mode = "step_attack";
                        this.m.TargetTile = bestNt4e;
                        return 635.0;
                    }
                }
            }
        }

        // 5. Urgent Chief Mentor peel & HoldLine same-turn strike (all routine melee/polearm flanking uses Vanilla+Reforged `ai_engage_melee` + `autopilot_step_n_hit`!).
        if (!isShield && !isRanged && !isCaster && !inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            if (F.hasBacklineBreach(info))
            {
                local smartPlan = F.findSmartDpsMeleeTile(this, _entity, info);
                if (smartPlan != null && smartPlan.ChiefPeel && smartPlan.Tile != null && smartPlan.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "dynamic_melee_move";
                    this.m.TargetTile = smartPlan.Tile;
                    return 780.0;
                }
            }
            if (info.HoldLine && decision.StrikePlan != null
                && decision.StrikePlan.Tile != null && decision.StrikePlan.Tile.ID != myTile.ID
                && !F.isSuicidalDiveV2(_entity, decision.StrikePlan.Tile, info, decision.StrikePlan.APAfter, decision.StrikePlan.EffAP))
            {
                this.m.Mode = "step_attack";
                this.m.TargetTile = decision.StrikePlan.Tile;
                return 320.0;
            }
        }

        // 5b. No-ranged melee discipline: when enemy has ZERO ranged units (no archers/crossbows/javelins) and no Miasma/Horror priests,
        // wait in Phase 1 during early/mid engagements whenever an unengaged melee brother cannot strike this turn (lets Zombies/melee walk into OUR first-strike range!).
        if (info.NoEnemyRanged && !isRanged && !isCaster && !inZoC && canWait && ::Time.getRound() <= 8
            && _entity.getActionPoints() >= 4 && !F.hasBacklineBreach(info))
        {
            local strikeNow = F.findSameTurnStrikePlan(_entity, info.Enemies);
            if (strikeNow == null)
            {
                this.m.Mode = "wait";
                return 480.0;
            }
        }

        // 5c-0. Unshielded melee uphill-bait stand-off (stop at dist 2 from uphill 1-tile melee / dist 3 from uphill polearms).
        if (!isShield && uphillBaitPlan != null && !uphillBaitPlan.HoldHere
            && uphillBaitPlan.Tile.ID != myTile.ID && uphillBaitPlan.Tile.ID != this.m.MovedTileID
            && this.m.UphillBaitRound != ::Time.getRound())
        {
            this.m.Mode = "uphill_bait";
            this.m.TargetTile = uphillBaitPlan.Tile;
            return 430.0;
        }

        // 5c. Cohesive R1 advance against hybrid heavy-ranged + strong-melee armies (Nomads/Nobles/Southern armies):
        // Gen 46: Restrict to Round 1 ONLY so Round 2 charges full speed into Nomad Archers / Crossbows instead of crawling at 4-5 AP Idle!
        if (!inZoC && !isRanged && !isCaster && !_entity.getCurrentProperties().IsRooted
            && ::Time.getRound() == 1 && info.HybridRangedHeavyMelee && !info.HoldLine && !info.IsCrushing
            && (info.IsPressure || info.EnemyProjectileRanged >= 8.0)
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            local advTile = F.findCohesiveAdvanceTile(this, _entity, info);
            if (advTile != null && advTile.ID != myTile.ID)
            {
                this.m.Mode = "cohesive_advance";
                this.m.TargetTile = advTile;
                return 410.0;
            }
        }

        // 5c-2. Gen 39 2-Tile Polearm Row-2 Idle-Breaker: score 25 sits strictly BELOW autopilot_step_n_hit / Attack.Default / EngageMelee
        // and strictly ABOVE ai_idle (1), so it NEVER interrupts attacks while eliminating high-AP Polearm idles!
        if (!isShield && !isRanged && !isCaster && !inZoC && _entity.getIdealRange() >= 2
            && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.PolearmMovedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local poleTile = F.findSmartPolearmTile(this, _entity, info);
            if (poleTile != null && poleTile.ID != myTile.ID)
            {
                this.m.Mode = "polearm_row2";
                this.m.TargetTile = poleTile;
                return 25.0;
            }
        }

        // 5d. Gen 37 + Gen 86.3 Safe Caster Squad-Cohesion Follow: when a healthy Mentor / Necromancer has no immediate spell in range
        // and the squad is advancing (NOT holding line/high ground), follow 2-3 hexes behind the advancing melee pack (up to 3-4 hexes / 8 AP).
        // Score 65 sits strictly below ALL spell-casting / raise / possess behaviors (>= 130) and kite (1750), strictly above ai_idle (1).
        if (isCaster && !inZoC && !decision.Hold
            && !(("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef)
            && !_entity.getCurrentProperties().IsRooted
            && _entity.getActionPoints() >= 3
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.KitedRound != ::Time.getRound()
            && this.m.CasterReposRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local reposTile = F.findCasterRepositionTile(this, _entity, info);
            if (reposTile != null && reposTile.ID != myTile.ID)
            {
                this.m.Mode = "caster_reposition";
                this.m.TargetTile = reposTile;
                return 65.0;
            }
        }

        // 6. Lower-priority terrain anchor (R1-R2 opening chokepoint / flank anchoring ONLY when otherwise idle; never double-move polearms or hijack ranged).
        if (terrainPlan != null && terrainPlan.Tile.ID != myTile.ID && F.countLocalUnengagedChargers(_entity, info.Enemies, 6) <= 1 && ::Time.getRound() <= 2
            && !isRanged && _entity.getActionPoints() >= _entity.getActionPointsMax()
            && this.m.PolearmMovedRound != ::Time.getRound())
        {
            this.m.Mode = "terrain_anchor";
            this.m.TargetTile = terrainPlan.Tile;
            return 90.0;
        }

        // 7. Gen 44 Universal Safe Melee Approach Fallback: score 18 sits strictly BELOW all attacks/Waits/EngageMelee/polearm_row2
        // and strictly ABOVE ai_idle (1), preventing veto-induced 9/9 AP Idle freezes (e.g. Marshal/Footman/Berserker behind frontline)!
        if (!inZoC && !isRanged && !isCaster && !_entity.getCurrentProperties().IsRooted
            && _entity.getActionPoints() >= 4
            && !decision.Hold && !F.shouldWoundedRetreat(_entity, info)
            && this.m.FlatRetreatDoneRound != ::Time.getRound()
            && !(::Time.getRound() == 1 && F.isFlatRetreatKiteR1Active(info))
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.SafeApproachRound != ::Time.getRound()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local apprTile = F.findSafeApproachFallbackTile(this, _entity, info);
            if (apprTile != null && apprTile.ID != myTile.ID)
            {
                this.m.Mode = "safe_approach";
                this.m.TargetTile = apprTile;
                return 18.0;
            }
        }

        // 7b. Out-of-Range Ranged Advance Fallback (score 16.0, strictly below EngageRanged/Attack/Wait/Reload, strictly above ai_idle 1):
        // Prevents loaded Crossbows/Bows parked out of range (or fleeing-cleanup shooters & unloaded shooters below reload AP)
        // from idling or falling through to vanilla melee-charge when Vanilla EngageRanged returns 0 due to bushes/LoS!
        if (isRanged && !inZoC && !_entity.getCurrentProperties().IsRooted && _entity.isArmedWithRangedWeapon()
            && F.hasAnyRangedAmmoLeft(_entity)
            && _entity.getActionPoints() >= 2
            && !decision.Hold
            && (info.ActiveEnemies == 0 || !(("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef))
            && this.m.SafeApproachRound != ::Time.getRound()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1
            && !F.hasRangedShotAvailable(_entity, info.Enemies))
        {
            local rwAdv = _entity.getMainhandItem();
            local isLoadedAdv = true;
            try { if (rwAdv != null && ("isLoaded" in rwAdv) && !rwAdv.isLoaded()) isLoadedAdv = false; } catch (eRA) {}
            local canReloadFirst = false;
            if (!isLoadedAdv)
            {
                local relAdv = _entity.getSkills().getSkillByID("actives.reload_bolt");
                if (relAdv == null) relAdv = _entity.getSkills().getSkillByID("actives.reload_handgonne");
                if (relAdv != null && !relAdv.isHidden() && relAdv.isUsable() && relAdv.isAffordable()
                    && _entity.getActionPoints() >= relAdv.getActionPointCost())
                    canReloadFirst = true;
            }
            if (isLoadedAdv || !canReloadFirst)
            {
                local validFoesR = [];
                local curMinDR = 99;
                foreach (foeR in info.Enemies)
                {
                    if (info.ActiveEnemies > 0 && foeR.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    if (F.isUnreachableFleeingTarget(_entity, foeR, info)) continue;
                    validFoesR.push(foeR);
                    local dr0 = myTile.getDistanceTo(foeR.getTile());
                    if (dr0 < curMinDR) curMinDR = dr0;
                }
                local canAdvR = validFoesR.len() > 0 && (
                    curMinDR > 5
                    || (info.ActiveEnemies == 0 && curMinDR > 2)
                    || (!isLoadedAdv && !canReloadFirst && curMinDR > 4)
                );
                if (canAdvR)
                {
                    local maxMoveR = ::Math.min(_entity.getActionPoints(), 6);
                    local availFatRA = _entity.getFlags().has("undead") ? 999 : ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue());
                    local navRA = ::Tactical.getNavigator();
                    local navStRA = F.navSettings(_entity, navRA);
                    local bestRngTile = null;
                    local bestRngSc = 0.0;
                    foreach (destR in F.tilesInRange(myTile, 1, 2))
                    {
                        if (!destR.IsEmpty || destR.ID == myTile.ID) continue;
                        if (destR.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0) continue;
                        if (this.hasNegativeTileEffect(destR, _entity)) continue;
                        local safeM = true;
                        foreach (feM in info.Enemies)
                        {
                            if (!F.isDangerousMeleeEnemy(feM)) continue;
                            local ftM = feM.getTile();
                            local dmR = destR.getDistanceTo(ftM);
                            local isFreeM = (ftM.getZoneOfControlCountOtherThan(feM.getAlliedFactions()) == 0);
                            if ((isFreeM && dmR < 4) || (!isFreeM && dmR < 3)) { safeM = false; break; }
                        }
                        if (!safeM) continue;
                        local newMinDR = 99;
                        foreach (vf in validFoesR)
                        {
                            local dnR = destR.getDistanceTo(vf.getTile());
                            if (dnR < newMinDR) newMinDR = dnR;
                        }
                        if (newMinDR >= curMinDR) continue;
                        if (!navRA.findPath(myTile, destR, navStRA, 0)) continue;
                        local cRA = navRA.getCostForPath(_entity, navStRA, maxMoveR, availFatRA);
                        if (!cRA.IsComplete || cRA.End == null || cRA.End.ID != destR.ID || cRA.ActionPointsRequired > maxMoveR) continue;
                        local apLeftRA = _entity.getActionPoints() - cRA.ActionPointsRequired;
                        local scR = (curMinDR - newMinDR) * 12.0
                            + (newMinDR <= 6 && apLeftRA >= 3 ? 25.0 : 0.0)
                            + destR.Level * 5.0
                            - cRA.ActionPointsRequired * 0.8;
                        if (scR > bestRngSc) { bestRngSc = scR; bestRngTile = destR; }
                    }
                    if (bestRngTile != null)
                    {
                        this.m.Mode = "safe_approach";
                        this.m.TargetTile = bestRngTile;
                        return 16.0;
                    }
                }
            }
        }

        // 8. Round-1 Phase-1 Caster Wait Fallback (score 40.0, strictly below all spells/unleash/summons ~100-4800 and above ai_idle 1):
        // When Fog/HoldLine delays R1 flat-retreat until Phase 2 and Mentor has leftover AP with no immediate spell in range,
        // Wait instead of Idling so Mentor retreats cohesively with the melee line in Phase 2 instead of being stranded ahead!
        if (isCaster && !inZoC && ::Time.getRound() == 1 && info.EngagedBrothers == 0
            && canWait && _entity.getActionPoints() >= 4
            && (info.HeavyFogUnknown || info.HoldLine || info.NoEnemyRanged))
        {
            this.m.Mode = "wait";
            return 40.0;
        }

        return ::Const.AI.Behavior.Score.Zero;
};
