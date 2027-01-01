// BGP_Frontline Phase B evaluation: Banner pre-rally, R1-R2 opening terrain/bait/kite, hold-line, Rotation rescue, nets, kiting, swaps, and Aim/pre-step.
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.frontlineEvalOpeningAndRescue <- function( _entity, F, agent, decision, info, myTile, inZoC, isShield, isRanged, isCaster, canWait, tacticalWait )
{
        if (canWait && F.losesWaitWindow(_entity)) canWait = false;
        // 0-rally. Bannerman Pre-Rally Approach: step 1-2 safe tiles closer to fleeing/breaking/wavering allies BEFORE blowing Rally!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.RallySteppedRound != ::Time.getRound()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1
            && _entity.getSkills().hasSkill("actives.rally_the_troops"))
        {
            local ralTile = F.findBannermanPreRallyTile(this, _entity, info);
            if (ralTile != null && ralTile.ID != myTile.ID)
            {
                this.m.Mode = "rally_pre_step";
                this.m.TargetTile = ralTile;
                return 1180.0;
            }
        }

        // 0a. Gen 43 + Gen 70 (P1v2) R1 Ranged-Bait Doctrine: when enemy ranged firepower outweighs/matches ours and enemies won't charge,
        // wait in Phase 1 (shieldbearers first step 1-2 safe tiles forward into VIP arrow-screen lanes then wait) so enemy shooters
        // fire at long range / shields before our melee wave engages in Phase 2!
        if (F.FeatureSwitches.G70R1ShieldBait && !inZoC && canWait && ::Time.getRound() == 1
            && this.m.RangedBaitSteppedRound == 1)
        {
            this.m.Mode = "wait";
            return 565.0;
        }
        if (info.Enemies.len() > 0 && !inZoC && !isRanged && !isCaster && canWait && ::Time.getRound() == 1
            && F.isRangedBaitPhase1Active(info, _entity))
        {
            if (isShield && this.m.RangedBaitSteppedRound != 1
                && !_entity.getCurrentProperties().IsRooted
                && _entity.getActionPoints() >= 6
                && this.m.BlockedRound != 1 && this.m.MovedTileID == -1)
            {
                local baitTile = F.findRangedBaitStepTile(this, _entity, info);
                if (baitTile != null && baitTile.ID != myTile.ID)
                {
                    this.m.Mode = "ranged_bait_step";
                    this.m.TargetTile = baitTile;
                    return 575.0;
                }
            }
            this.m.Mode = "wait";
            return 565.0;
        }

        // 0b. Gen 41 Cohesive R1-R2 Opening Terrain Positioning (SEIZE_FORWARD / FALLBACK_REAR)
        // plus high-priority R1-R2 terrain fixes (escaping Swamp / seizing adjacent high ground) BEFORE Hold-line Wait!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && ::Time.getRound() <= 2 && info.EngagedBrothers == 0 && !info.StallBroken
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && !this.hasNegativeTileEffect(myTile, _entity)
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            if (!this.m.OpeningSettled && this.m.OpeningMovedRound != ::Time.getRound()
                && info.OpeningPlan != null && info.OpeningPlan.Mode != "NONE"
                && !(info.EnemyProjectileRanged >= 3.0 && !info.RangedAdvantage))
            {
                local openPlan = F.findOpeningTerrainTile(this, _entity, info, canWait);
                if (openPlan != null)
                {
                    if (openPlan.WaitForRear)
                    {
                        this.m.Mode = "wait";
                        return openPlan.Score;
                    }
                    if (openPlan.Tile != null && openPlan.Tile.ID != myTile.ID)
                    {
                        this.m.Mode = "opening_terrain";
                        this.m.TargetTile = openPlan.Tile;
                        if (isCaster && info.OpeningPlan.Mode == "FALLBACK_REAR" && _entity.getActionPoints() >= 8)
                            return 4850.0;
                        return openPlan.Score;
                    }
                }
            }
            // When OpeningPlan == NONE (e.g. Swamp start or isolated side hill while holding line), or when standing in bad terrain,
            // allow high-priority R1-R2 terrain fixes BEFORE decision.Hold freezes the brother in place!
            // Never run generic terrain_anchor when an active OpeningPlan (SEIZE_FORWARD / FALLBACK_REAR) is coordinating the squad.
            // Gen 63 (#3): Only suppress high-priority R1-R2 terrain fixes when an Ancient Priest is actually within Miasma/Horror range
            // (and ALWAYS allow stepping out of Swamp / bad terrain even when casters are present!).
            local planActive = (info.OpeningPlan != null && info.OpeningPlan.Mode != "NONE");
            local allowPreWaitRngPerch = (F.FeatureSwitches.OpeningSlotMatch && ::Time.getRound() == 1 && isRanged && !planActive
                && myTile.Level <= 0 && F.enemyWillChargeR1(info));
            if ((decision.Hold || allowPreWaitRngPerch) && (info.EnemyMiasmaPriests == 0 || myTile.IsBadTerrain) && this.m.TerrainMovedRound != ::Time.getRound()
                && (!planActive || myTile.IsBadTerrain))
            {
                local holdTerrain = F.findTacticalTerrainTile(this, _entity, info);
                if (holdTerrain != null && holdTerrain.HighPriority && holdTerrain.Tile.ID != myTile.ID
                    && (!planActive || (myTile.IsBadTerrain && !holdTerrain.Tile.IsBadTerrain)))
                {
                    this.m.Mode = "terrain_anchor";
                    this.m.TargetTile = holdTerrain.Tile;
                    return allowPreWaitRngPerch ? 640.0 : 545.0;
                }
            }
        }

        // 0b-flat. Gen 70 (P6v3) Flat-ground R1 squad-wide 2-tile retreat kite (pure melee confirmed, !HasUndiscovered, no Necromancer):
        // ranged units with ap >= shootAP + 4 shoot first then retreat 2 tiles; Mentor retreats keeping Unleash+Summon (or Free Summon) AP!
        if (info.Enemies.len() > 0 && F.FeatureSwitches.G70FlatRetreatKite && !inZoC && !_entity.getCurrentProperties().IsRooted
            && ::Time.getRound() == 1 && this.m.FlatRetreatDoneRound != 1
            && this.m.BlockedRound != 1 && this.m.MovedTileID == -1
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && F.isFlatRetreatKiteR1Active(info))
        {
            local flatPlan = F.findFlatRetreatKitePlan(this, _entity, info);
            if (flatPlan != null)
            {
                if (flatPlan.ShootFirst)
                    return ::Const.AI.Behavior.Score.Zero;
                if (("WaitForRear" in flatPlan) && flatPlan.WaitForRear)
                {
                    this.m.Mode = "wait";
                    return 575.0;
                }
                if (flatPlan.Tile != null && flatPlan.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "flat_retreat_kite";
                    this.m.TargetTile = flatPlan.Tile;
                    return isCaster ? 4850.0 : 580.0;
                }
            }
            this.m.FlatRetreatDoneRound = 1;
        }

        // 0c. Gen 86.1 High-Ground Line Regroup & Shield Crest Anchor:
        //   (1) pull flat-ground brothers protruding ahead of our elevated line back onto/beside the ridge;
        //   (2) step elevated Shieldbearers forward onto the high-ground front crest in front of elevated non-shielded/ranged allies!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && ("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.TerrainMovedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            if (myTile.Level <= info.SquadMinLvl)
            {
                local hgRegroup = F.findHighGroundRegroupTile(this, _entity, info);
                if (hgRegroup != null && hgRegroup.Tile != null && hgRegroup.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "terrain_anchor";
                    this.m.TargetTile = hgRegroup.Tile;
                    return hgRegroup.Score;
                }
            }
            else if (isShield)
            {
                local hgCrest = F.findHighGroundCrestShieldTile(this, _entity, info);
                if (hgCrest != null && hgCrest.Tile != null && hgCrest.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "terrain_anchor";
                    this.m.TargetTile = hgCrest.Tile;
                    return hgCrest.Score;
                }
            }
        }

        // 1. Hold-line phase-1 Wait: hold formation when enemy has no or weaker ranged firepower.
        if (decision.Hold && !inZoC)
        {
            if (canWait && _entity.getActionPoints() >= 4)
            {
                // Lower than attacks/summons/ranged shots (~100-2500), higher than ai_idle (~1).
                this.m.Mode = "wait";
                return 45.0;
            }
            return ::Const.AI.Behavior.Score.Zero;
        }

        // Gen 86.2: When 0 enemies are currently visible (`info.Enemies.len() == 0`), opening terrain climbs (`0b`),
        // high-ground line regroup (`0c`), and hold-line wait (`1`) above already ran using `ObsEnemies` memory;
        // only fall through to fog ambush wait/shieldwall and stop before attack/engage behaviors below.
        if (info.Enemies.len() == 0)
        {
            if (F.FeatureSwitches.FoWParticles && (info.HasUndiscovered || info.FogDiscovered > 0))
            {
                local myT0 = _entity.getTile();
                local parts0 = F.getBeliefParticles(_entity, info);
                local hasCloseAmbush = false;
                local hasObsClose2 = false;
                foreach (p0 in parts0)
                {
                    local d0 = myT0 != null ? myT0.getDistanceTo(p0.Tile) : 99;
                    if ((("FromObs" in p0) && p0.FromObs) || d0 <= 5)
                        hasCloseAmbush = true;
                    if (("FromObs" in p0) && p0.FromObs && d0 <= 2)
                        hasObsClose2 = true;
                }
                if (hasCloseAmbush && myT0 != null && myT0.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
                {
                    local isSh0 = ::BGP.hasShield(_entity);
                    if (!isSh0 && this.m.MovedTileID == -1 && canWait && _entity.getActionPoints() >= 4 && !_entity.getSkills().hasSkill("perk.rf_decisive"))
                    {
                        foreach (bro0 in info.Brothers)
                        {
                            if (bro0.getID() != _entity.getID() && !bro0.isTurnDone() && ::BGP.hasShield(bro0) && myT0.getDistanceTo(bro0.getTile()) <= 4)
                            {
                                this.m.Mode = "wait";
                                return 505.0;
                            }
                        }
                    }
                    if (isSh0 && hasObsClose2 && this.m.MovedTileID != -1 && _entity.getActionPoints() <= 5)
                    {
                        local sw0 = _entity.getSkills().getSkillByID("actives.shieldwall");
                        if (sw0 != null && !this.isSkillFailedThisRound(sw0) && !sw0.isHidden() && sw0.isUsable() && sw0.isAffordable() && !_entity.getSkills().hasSkill("effects.shieldwall"))
                        {
                            this.m.Mode = "shieldwall";
                            this.m.Skill = sw0;
                            return 850.0;
                        }
                    }
                }
            }
            // Gen 86.3: When HoldLine & High-Ground defense have released and the melee squad marches into fog (`Enemies.len() == 0`),
            // let Mentor safely follow 2-3 hexes behind the advancing melee pack instead of staying stranded on the old ridge!
            if (isCaster && !inZoC && !decision.Hold
                && !(("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef)
                && !_entity.getCurrentProperties().IsRooted
                && _entity.getActionPoints() >= 3
                && this.m.BlockedRound != ::Time.getRound()
                && this.m.KitedRound != ::Time.getRound()
                && this.m.CasterReposRound != ::Time.getRound()
                && this.m.MovedTileID == -1)
            {
                local fogFollowTile = F.findCasterRepositionTile(this, _entity, info);
                if (fogFollowTile != null && fogFollowTile.ID != myTile.ID)
                {
                    this.m.Mode = "caster_reposition";
                    this.m.TargetTile = fogFollowTile;
                    return 65.0;
                }
            }
            return ::Const.AI.Behavior.Score.Zero;
        }

        // 2. Non-shield melee brothers yield phase 1 to unacted nearby shieldbearers so tanks engage first.
        if (!isShield && !isRanged && !isCaster && !inZoC && canWait && _entity.getActionPoints() >= 4
            && F.hasUnactedShieldAlly(_entity, info))
        {
            this.m.Mode = "wait";
            return 500.0;
        }

        // 0b-g76. Gen 76 Plan A (`G76BFHeavyR12CounterWait`, 1:1 with `g76_heavy_r12_counter_wait = 2.0`):
        // Disciplined R1-R2 counter-charge Wait for unengaged Battle Forged heavy 2H melee (`bodyArmMax >= 200`)
        // when zero enemy shooters are visible and nearest visible enemy is 3..5 hexes away (O(1), zero FoW leakage!).
        if (F.FeatureSwitches.G76BFHeavyR12CounterWait && ::Time.getRound() <= 2
            && !inZoC && canWait && !isRanged && !isShield && !isCaster
            && !_entity.getFlags().has("isChief")
            && !_entity.getSkills().hasSkill("perk.rf_decisive")
            && _entity.getActionPoints() >= _entity.getActionPointsMax()
            && this.m.MovedTileID == -1
            && _entity.getSkills().hasSkill("perk.battle_forged")
            && _entity.getArmorMax(::Const.BodyPart.Body) >= 200
            && info.EnemyProjectileRanged <= 0.1)
        {
            local mh76 = _entity.getMainhandItem();
            if (mh76 != null && mh76.isItemType(::Const.Items.ItemType.TwoHanded))
            {
                local minED76 = 99;
                foreach (foe76 in info.Enemies)
                {
                    if (foe76.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local d76 = myTile.getDistanceTo(foe76.getTile());
                    if (d76 < minED76) minED76 = d76;
                }
                if (minED76 >= 3 && minED76 <= 5)
                {
                    ++F.Perf.G76BFWait;
                    this.m.Mode = "wait";
                    return 515.0;
                }
            }
        }

        // P12: Reforged Juggernaut Charge (`actives.rf_swordmaster_charge`) base policy
        if (F.FeatureSwitches.G82LivingTactics && !inZoC && !isRanged && !isCaster
            && !_entity.getCurrentProperties().IsRooted && _entity.getHitpointsPct() >= 0.55)
        {
            local chgSk = _entity.getSkills().getSkillByID("actives.rf_swordmaster_charge");
            if (chgSk != null && !this.isSkillFailedThisRound(chgSk) && !chgSk.isHidden() && chgSk.isUsable() && chgSk.isAffordable()
                && (_entity.getFatigueMax() - _entity.getFatigue()) >= chgSk.getFatigueCost() + 18)
            {
                local bestChgTile = null;
                local bestChgSc = 0.0;
                foreach (candT in F.tilesInRange(myTile, 1, 2))
                {
                    if (!candT.IsEmpty || ::Math.abs(candT.Level - myTile.Level) > 1 || this.hasNegativeTileEffect(candT, _entity))
                        continue;
                    if (!chgSk.isUsableOn(candT, myTile))
                        continue;
                    local dzC = candT.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    if (dzC == 0 || dzC > 2)
                        continue;
                    local adjFoesC = 0;
                    for (local dC = 0; dC < 6; ++dC)
                    {
                        if (!candT.hasNextTile(dC)) continue;
                        local ntC = candT.getNextTile(dC);
                        if (ntC.IsOccupiedByActor && !ntC.getEntity().isAlliedWith(_entity) && ::Math.abs(ntC.Level - candT.Level) <= 1)
                            ++adjFoesC;
                    }
                    if (adjFoesC > 0)
                    {
                        local scC = 25.0 + adjFoesC * 12.0 + candT.Level * 5.0 - ::Math.max(0, dzC - 1) * 10.0;
                        if (scC > bestChgSc) { bestChgSc = scC; bestChgTile = candT; }
                    }
                }
                if (bestChgTile != null)
                {
                    this.m.Mode = "local_skill_target";
                    this.m.Skill = chgSk;
                    this.m.TargetTile = bestChgTile;
                    return 940.0;
                }
            }
        }

        // 0b-g76b. Gen 76 Plan A (`G76NecroDecapitate`, 1:1 with `g76_necro_decapitate = 1.0`):
        // When a visible Necromancer (or Raise Undead caster) is alive, Cleaver fighters proactively use
        // `actives.decapitate` against adjacent wounded non-skeleton undead (`hpPct <= 0.72`) to deny corpse raises!
        if (F.FeatureSwitches.G76NecroDecapitate && !isRanged && !isCaster)
        {
            local decSk76 = _entity.getSkills().getSkillByID("actives.decapitate");
            if (decSk76 != null && !this.isSkillFailedThisRound(decSk76) && !decSk76.isHidden() && decSk76.isUsable() && decSk76.isAffordable())
            {
                local hasNecro76 = false;
                foreach (eN76 in info.Enemies)
                {
                    if (eN76.ClassName == "necromancer" || eN76.getSkills().hasSkill("actives.raise_undead"))
                    {
                        hasNecro76 = true;
                        break;
                    }
                }
                if (hasNecro76)
                {
                    local bestDecTile = null;
                    local bestDecScore = -1.0;
                    foreach (eD76 in info.Enemies)
                    {
                        if (!eD76.getFlags().has("undead") || eD76.getFlags().has("skeleton")) continue;
                        if (eD76.getHitpointsPct() > 0.72) continue;
                        local ftD76 = eD76.getTile();
                        if (myTile.getDistanceTo(ftD76) > decSk76.getMaxRange()) continue;
                        if (!decSk76.isUsableOn(ftD76, myTile)) continue;
                        local scD = (1.0 - eD76.getHitpointsPct()) * 50.0 + (eD76.ClassName == "rf_zombie_hero" ? 20.0 : 0.0);
                        if (scD > bestDecScore)
                        {
                            bestDecScore = scD;
                            bestDecTile = ftD76;
                        }
                    }
                    if (bestDecTile != null)
                    {
                        ++F.Perf.G76Decap;
                        this.m.Mode = "g76_decapitate";
                        this.m.Skill = decSk76;
                        this.m.TargetTile = bestDecTile;
                        return 760.0;
                    }
                }
            }
        }

        // 2b. Player brother Role-Safe Rotation & Proactive Polearm Extraction (Gen 58):
        //   - Supports both `actives.rotation` and Reforged `actives.rf_dynamic_duo_shuffle`.
        //   - NEVER puts a 2-tile Polearm, Ranged, or Caster into enemy ZoC (`myZone > 0`), and NEVER lets a Reach-2/Ranged/Caster
        //     rotate itself into ZoC (except healthy Reach-2 emergency rescue of Mentor onto `myZone == 0`).
        //   - Proactively extracts a 2-tile Polearm or Ranged brother trapped in `allyZone >= 1` onto `myZone == 0` via an adjacent Shieldbearer!
        local rot = _entity.getSkills().getSkillByID("actives.rotation");
        if (rot == null || this.isSkillFailedThisRound(rot) || rot.isHidden() || !rot.isUsable() || !rot.isAffordable())
            rot = _entity.getSkills().getSkillByID("actives.rf_dynamic_duo_shuffle");
        local minRotHP = (isShield && info.IsPressure) ? 0.25 : 0.40;
        local canSelfEscRot = (isRanged || isCaster || (!isShield && _entity.getIdealRange() >= 2)) && inZoC;
        if (rot != null && !this.isSkillFailedThisRound(rot) && !rot.isHidden() && rot.isUsable() && rot.isAffordable()
            && (_entity.getHitpointsPct() >= minRotHP || canSelfEscRot) && !_entity.getCurrentProperties().IsRooted)
        {
            local myZone = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
            local myHP = _entity.getHitpointsPct();
            local myBodyArm = 0;
            local myTotArm = 0;
            try {
                myBodyArm = _entity.getArmor(::Const.BodyPart.Body);
                myTotArm = myBodyArm + _entity.getArmor(::Const.BodyPart.Head);
            } catch (eMArm) {}
            local selfReach2 = !isShield && _entity.getIdealRange() >= 2;
            local myHasSW = _entity.getSkills().hasSkill("effects.shieldwall");
            local availFatRotTop = _entity.getFatigueMax() - _entity.getFatigue();
            local canTwoHopRot = isShield && !isRanged && !isCaster && myZone == 0 && myHP >= 0.65
                && _entity.getActionPoints() >= rot.getActionPointCost() * 2
                && availFatRotTop >= rot.getFatigueCost() * 2;
            local estPostSwapThreat = function( _victim, _vTile, _partner, _pTile ) {
                local dmgSum = 0.0;
                local vInit = _victim.getInitiative();
                local pHasZoc = (_partner != null && !::MSU.isNull(_partner) && _partner.isAlive() && _partner.hasZoneOfControl());
                foreach (feT in info.Enemies)
                {
                    if (feT == null || ::MSU.isNull(feT) || !feT.isAlive() || feT.isDying()
                        || feT.getMoraleState() == ::Const.MoraleState.Fleeing
                        || feT.getCurrentProperties().IsStunned || feT.isDisarmed())
                        continue;
                    if (feT.isTurnDone() && feT.getInitiative() <= vInit + 2)
                        continue;
                    local ftT = feT.getTile();
                    if (ftT == null) continue;
                    local dT = _vTile.getDistanceTo(ftT);
                    local dlT = ::Math.abs(_vTile.Level - ftT.Level);
                    if (!feT.isArmedWithRangedWeapon())
                    {
                        if (!F.sameMeleeLayer(_victim, feT))
                            continue;
                        local swingsT = 0.0;
                        local eR = ::Math.max(1, feT.getIdealRange());
                        if (dT == 1 && dlT <= 1) swingsT = 1.15;
                        else if (dT == 2 && dlT <= 1 && eR >= 2) swingsT = 1.0;
                        else if (dT == 2 && !feT.getCurrentProperties().IsRooted)
                        {
                            local pinnedP = pHasZoc && _pTile != null && F.sameMeleeLayer(_partner, feT) && _pTile.getDistanceTo(ftT) == 1 && ::Math.abs(_pTile.Level - ftT.Level) <= 1;
                            if (!pinnedP && ftT.getZoneOfControlCountOtherThan(feT.getAlliedFactions()) == 0)
                                swingsT = 0.85;
                        }
                        if (swingsT > 0.0)
                        {
                            local eSkT = F.cheapestMeleeSkill(feT, true);
                            local hcT = 0.45;
                            local ehpT = 22.0;
                            if (eSkT != null)
                            {
                                try {
                                    hcT = ::Math.max(5, ::Math.min(95, eSkT.getHitchance(_victim))) * 0.01;
                                    local exT = eSkT.getExpectedDamage(_victim);
                                    ehpT = (exT.HitpointDamage + exT.DirectDamage).tofloat();
                                } catch (eET) {}
                            }
                            dmgSum += swingsT * hcT * ehpT;
                        }
                    }
                    else if (_victim.getHitpoints() <= 48 && _victim.getArmor(::Const.BodyPart.Body) <= 60 && dT <= 7)
                    {
                        dmgSum += 9.0;
                    }
                }
                return dmgSum;
            };
            local hasSecondHopEscape = function( _resc, _landTile, _partner ) {
                local landZoc = _landTile.getZoneOfControlCountOtherThan(_resc.getAlliedFactions());
                if (landZoc == 0 && !_resc.isTurnDone() && !_resc.getCurrentProperties().IsStunned
                    && !_resc.getCurrentProperties().IsRooted && _resc.getActionPoints() >= 4)
                    return true;
                for (local ds = 0; ds < 6; ++ds)
                {
                    if (!_landTile.hasNextTile(ds)) continue;
                    local nbS = _landTile.getNextTile(ds);
                    if (!nbS.IsOccupiedByActor || ::Math.abs(nbS.Level - _landTile.Level) > 1) continue;
                    local oS = nbS.getEntity();
                    if (oS == null || ::MSU.isNull(oS) || !oS.isAlive() || oS.isDying()
                        || oS.getID() == _resc.getID() || oS.getID() == _partner.getID()
                        || !oS.isAlliedWith(_resc) || !F.sameMeleeLayer(_resc, oS)
                        || oS.isTurnDone() || oS.getActionPoints() < 4
                        || oS.getCurrentProperties().IsStunned || oS.getCurrentProperties().IsRooted)
                        continue;
                    if (oS.getSkills().hasSkill("actives.rotation")
                        && nbS.getZoneOfControlCountOtherThan(oS.getAlliedFactions()) == 0)
                    {
                        if (estPostSwapThreat(_resc, nbS, oS, _landTile) < _resc.getHitpoints() * 0.65)
                            return true;
                    }
                }
                return false;
            };
            local bestRotTile = null;
            local bestRotScore = 0.0;
            for (local d = 0; d < 6; ++d)
            {
                if (!myTile.hasNextTile(d)) continue;
                local nt = myTile.getNextTile(d);
                if (!nt.IsOccupiedByActor || !rot.isUsableOn(nt)) continue;
                if (this.hasNegativeTileEffect(nt, _entity)) continue;
                local ally = nt.getEntity();
                if (ally == null || ::MSU.isNull(ally) || !ally.isAlive() || ally.isDying() || !ally.isAlliedWith(_entity)) continue;
                if (ally.getFaction() != ::Const.Faction.Player) continue;
                // Block exact same-partner A<->B ping-pong in the same turn (multi-hop A<->B then A<->C remains allowed!).
                if (ally.getID() == this.m.LastRotPartnerID) continue;
                local allyZone = nt.getZoneOfControlCountOtherThan(ally.getAlliedFactions());
                local allyHP = ally.getHitpointsPct();
                local allyBodyArm = 0;
                local allyTotArm = 0;
                try {
                    allyBodyArm = ally.getArmor(::Const.BodyPart.Body);
                    allyTotArm = allyBodyArm + ally.getArmor(::Const.BodyPart.Head);
                } catch (eAArm) {}
                local isMentor = F.isCasterRole(ally);
                local allyIsRanged = F.isRangedRole(ally);
                local allyReach2 = !::BGP.hasShield(ally) && ally.getIdealRange() >= 2;
                local fragile = isMentor || allyIsRanged;
                local allyWantsZeroZoC = fragile || allyReach2;

                // Mode A2 (Shieldman 2-Rotation Relay Hop): healthy 0-ZoC shieldman with AP+Fat for 2 Rotations
                // swaps with an adjacent 0-ZoC ally to reach and immediately extract a critically endangered HVT!
                if (canTwoHopRot && allyZone == 0 && !myHasSW
                    && !ally.getSkills().hasSkill("effects.shieldwall")
                    && !ally.getSkills().hasSkill("effects.spearwall"))
                {
                    for (local dh = 0; dh < 6; ++dh)
                    {
                        if (!nt.hasNextTile(dh)) continue;
                        local ht = nt.getNextTile(dh);
                        if (!ht.IsOccupiedByActor || ::Math.abs(ht.Level - nt.Level) > 1) continue;
                        local hEnt = ht.getEntity();
                        if (hEnt == null || ::MSU.isNull(hEnt) || !hEnt.isAlive() || hEnt.isDying()
                            || hEnt.getID() == _entity.getID() || hEnt.getID() == ally.getID()
                            || hEnt.getFaction() != ::Const.Faction.Player)
                            continue;
                        if (!F.sameMeleeLayer(_entity, hEnt) || hEnt.getCurrentProperties().IsRooted
                            || this.hasNegativeTileEffect(ht, _entity))
                            continue;
                        local hChargeLocked = false;
                        try
                        {
                            if ("PaleSovereign" in ::getroottable() && ::PaleSovereign != null && "Mounts" in ::PaleSovereign)
                            {
                                local hMSt = ::PaleSovereign.Mounts.getState(hEnt);
                                if (hMSt != null && hMSt.Locked) hChargeLocked = true;
                            }
                        }
                        catch (eHCL) {}
                        if (hChargeLocked) continue;
                        local hop2Usable = false;
                        try { hop2Usable = rot.isUsableOn(ht, nt); } catch (eH2U) { hop2Usable = false; }
                        if (!hop2Usable) continue;
                        local hz = ht.getZoneOfControlCountOtherThan(hEnt.getAlliedFactions());
                        local hBodyArm = 0;
                        try { hBodyArm = hEnt.getArmor(::Const.BodyPart.Body); } catch (eHA) {}
                        local hCrit = hz >= 1 && (F.isCasterRole(hEnt) || F.isRangedRole(hEnt)
                            || hEnt.getHitpointsPct() < 0.38 || (hBodyArm <= 35 && hEnt.getHitpointsPct() < 0.52));
                        if (!hCrit) continue;
                        local hDmgPre = estPostSwapThreat(hEnt, ht, _entity, nt);
                        local hDmgPost = estPostSwapThreat(hEnt, nt, _entity, ht);
                        local sDmgFront = estPostSwapThreat(_entity, ht, hEnt, nt);
                        if (hDmgPost < hEnt.getHitpoints() * 0.80
                            && hDmgPost + 2.0 < hDmgPre * 0.78
                            && (F.isCasterRole(hEnt) || sDmgFront < _entity.getHitpoints() * 0.85))
                        {
                            local sRelay = (F.isCasterRole(hEnt) ? 1180.0 : (F.isRangedRole(hEnt) ? 940.0 : 880.0))
                                + (1.0 - hEnt.getHitpointsPct()) * 140.0;
                            if (sRelay > bestRotScore) { bestRotScore = sRelay; bestRotTile = nt; }
                        }
                    }
                }

                // Mode B (Self-Escape Rotation): engaged Ranged / Caster / threatened Reach-2 swaps out of ZoC onto an adjacent 0-ZoC
                // Shieldbearer / 1-tile frontliner, or (for Ranged / Caster) a heavily armored Reach-2 ally (>=210 body, >=380 total)!
                local allyFrontEscape = !allyIsRanged && !isMentor && !allyReach2
                    && (::BGP.hasShield(ally) || ally.getIdealRange() <= 1)
                    && allyHP >= 0.55;
                local allyArmoredReach2Escape = (isRanged || isCaster) && allyReach2
                    && !allyIsRanged && !isMentor
                    && allyHP >= 0.75 && allyBodyArm >= 210 && allyTotArm >= 380 && myZone == 1;
                local selfEscapeRot = (isRanged || isCaster || (selfReach2 && (myHP < 0.65 || myZone >= 2)))
                    && myZone >= 1 && allyZone == 0
                    && (allyFrontEscape || allyArmoredReach2Escape)
                    && !ally.getSkills().hasSkill("effects.shieldwall")
                    && !ally.getSkills().hasSkill("effects.spearwall");
                if (selfEscapeRot)
                {
                    local selfDmgPost = estPostSwapThreat(_entity, nt, ally, myTile);
                    local allyDmgFront = estPostSwapThreat(ally, myTile, _entity, nt);
                    if ((isCaster || allyDmgFront < ally.getHitpoints() * 0.90)
                        && (selfDmgPost < _entity.getHitpoints() * 0.88 || hasSecondHopEscape(_entity, nt, ally)))
                    {
                        local sEsc = (isCaster ? 1260.0 : (isRanged ? 1160.0 : 960.0))
                            + (allyFrontEscape ? 0.0 : -25.0)
                            + myZone * 35.0 + allyHP * 40.0;
                        if (sEsc > bestRotScore) { bestRotScore = sEsc; bestRotTile = nt; }
                    }
                    continue;
                }

                // Never cancel our own active Shieldwall unless rescuing Mentor from immediate ZoC onto 0-ZoC!
                if (myHasSW && !(isMentor && allyZone >= 1 && myZone == 0))
                    continue;
                // Strictly require moving `ally` into a strictly safer tile (`myZone < allyZone`) — never swap 1-ZoC with 1-ZoC or pull Row-2 into ZoC!
                if (myZone >= allyZone)
                    continue;
                // Target Role Safety: NEVER put a 2-tile Polearm, Ranged, or Caster into `myZone > 0` (except emergency Mentor ZoC reduction)!
                if (allyWantsZeroZoC && myZone > 0 && !isMentor)
                    continue;
                // Self Role Safety: Ranged, Caster, and unshielded 2-tile Polearms never rotate themselves into `allyZone > 0`
                // except a heavily armored Reach-2 brother (>=75% HP, >=210 body, >=380 total) rescuing Mentor/Ranged from 1-ZoC!
                local reach2ExtractFragile = selfReach2 && myZone == 0 && myHP >= 0.75 && myBodyArm >= 210 && myTotArm >= 380
                    && allyZone == 1 && (allyIsRanged || isMentor);
                if ((isRanged || isCaster || selfReach2) && !reach2ExtractFragile)
                    continue;
                // Post-swap survival check: veto futile swaps where `ally` still dies on `myTile` without a 2nd escape hop,
                // or where the rescuer gets suicided on `nt` (unless rescuing Mentor).
                local allyDmgPre = estPostSwapThreat(ally, nt, _entity, myTile);
                local allyDmgPost = estPostSwapThreat(ally, myTile, _entity, nt);
                local myDmgFront = estPostSwapThreat(_entity, nt, ally, myTile);
                if (!isMentor && myDmgFront >= _entity.getHitpoints() * 0.90)
                    continue;
                if (allyDmgPost >= ally.getHitpoints() * 0.88 && !hasSecondHopEscape(ally, myTile, _entity))
                    continue;
                if (allyDmgPost >= allyDmgPre * 0.85 && myZone > 0)
                    continue;
                // Do not pull an allied Shieldwall/Spearwall anchor out of position unless critically hurt (`< 38%` HP).
                if ((ally.getSkills().hasSkill("effects.shieldwall") || ally.getSkills().hasSkill("effects.spearwall")) && allyHP >= 0.38)
                    continue;

                local availFatRot = _entity.getFatigueMax() - _entity.getFatigue();
                local allyArmorCracked = allyBodyArm <= 35 && allyHP <= 0.65 && (allyZone >= 2 || !::BGP.hasShield(ally));
                local trueEmergRot = isMentor || allyIsRanged || allyHP < 0.42
                    || allyArmorCracked
                    || (!::BGP.hasShield(ally) && allyHP < 0.52 && (allyZone >= 2 || allyBodyArm < 60));
                local canDirectWalkStrikeSame = false;
                if (!trueEmergRot && myZone == 0 && !isRanged && !isCaster)
                {
                    local atkRot = F.cheapestMeleeSkill(_entity, true);
                    if (atkRot != null && !atkRot.isHidden() && atkRot.isUsable())
                    {
                        local curAPRot = _entity.getActionPoints();
                        local atkAPRot = ::Math.max(1, atkRot.getActionPointCost());
                        local rotSwings = (curAPRot >= rot.getActionPointCost() + atkAPRot)
                            ? ::Math.min(2, (curAPRot - rot.getActionPointCost()) / atkAPRot)
                            : 0;
                        local needSwings = ::Math.max(1, rotSwings);
                        local maxWalkAP = ::Math.min(4, curAPRot - atkAPRot);
                        if (maxWalkAP >= 2)
                        {
                            local navR = ::Tactical.getNavigator();
                            local navStR = F.navSettings(_entity, navR);
                            for (local df = 0; df < 6 && !canDirectWalkStrikeSame; ++df)
                            {
                                if (!nt.hasNextTile(df)) continue;
                                local ftR = nt.getNextTile(df);
                                if (!ftR.IsOccupiedByActor || ::Math.abs(nt.Level - ftR.Level) > 1) continue;
                                local feR = ftR.getEntity();
                                if (feR == null || ::MSU.isNull(feR) || !feR.isAlive() || feR.isDying()
                                    || feR.isAlliedWith(_entity) || feR.getMoraleState() == ::Const.MoraleState.Fleeing)
                                    continue;
                                for (local dw = 0; dw < 6; ++dw)
                                {
                                    if (!ftR.hasNextTile(dw)) continue;
                                    local wtR = ftR.getNextTile(dw);
                                    if (!wtR.IsEmpty || wtR.ID == myTile.ID || ::Math.abs(wtR.Level - ftR.Level) > 1) continue;
                                    if (this.hasNegativeTileEffect(wtR, _entity)) continue;
                                    if (!isShield && wtR.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 2) continue;
                                    if (!navR.findPath(myTile, wtR, navStR, 0)) continue;
                                    local cW = navR.getCostForPath(_entity, navStR, maxWalkAP, availFatRot);
                                    if (!cW.IsComplete || cW.End == null || cW.End.ID != wtR.ID || cW.ActionPointsRequired > maxWalkAP) continue;
                                    local effW = F.previewSkillCostsAfterMove(_entity, atkRot, cW);
                                    local apRemW = curAPRot - cW.ActionPointsRequired;
                                    if (apRemW >= effW.AP && availFatRot - cW.FatigueRequired >= effW.Fat)
                                    {
                                        local wSwings = ::Math.min(2, apRemW / ::Math.max(1, effW.AP));
                                        if (wSwings >= needSwings)
                                        {
                                            canDirectWalkStrikeSame = true;
                                            break;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if (!trueEmergRot && canDirectWalkStrikeSame)
                    continue;

                local proactivePoleExtract = isShield && myZone == 0 && myHP >= 0.50 && allyZone >= 1 && (
                    allyIsRanged
                    || (allyReach2 && (allyHP < 0.62 || allyBodyArm < 90 || allyZone >= 2)
                        && !canDirectWalkStrikeSame && availFatRot >= rot.getFatigueCost() + 18)
                );
                local tankSwapDying = isShield && myZone < allyZone && !::BGP.hasShield(ally) && allyZone >= 1
                    && ((myHP >= (info.IsPressure ? 0.30 : 0.60) && allyHP <= (info.IsPressure ? 0.52 : 0.45))
                        || (myZone == 0 && myHP >= 0.72 && allyArmorCracked));
                local favSaveTank = myHP >= 0.72 && myZone == 0 && allyZone >= 1
                    && ((!info.IsPressure && ::BGP.hasShield(ally) && allyHP <= 0.38 && allyZone >= 2)
                        || allyArmorCracked);

                if (isMentor || proactivePoleExtract || reach2ExtractFragile || tankSwapDying || favSaveTank || (myHP >= 0.58 && allyHP <= 0.46))
                {
                    local s = (isMentor ? 1250.0 : (fragile ? 980.0 : (proactivePoleExtract ? 945.0 : 900.0)))
                        + (1.0 - allyHP) * 180.0 + (allyZone - myZone) * 35.0;
                    if (s > bestRotScore) { bestRotScore = s; bestRotTile = nt; }
                }
            }
            if (bestRotTile != null)
            {
                this.m.Mode = "rotate_rescue";
                this.m.Skill = rot;
                this.m.TargetTile = bestRotTile;
                return bestRotScore;
            }
        }

        // 2b-1. Smart Throwing Net on high-threat elites, Mentor-breachers, or flanking melee threats.
        local netPlan = F.findBestNetTarget(_entity, info);
        if (netPlan != null && !this.isSkillFailedThisRound(netPlan.Skill))
        {
            this.m.Mode = "throw_net";
            this.m.Skill = netPlan.Skill;
            this.m.TargetTile = netPlan.Tile;
            return 1650.0;
        }

        // 2b-1b. Immediately re-equip primary weapon from bag if Mainhand is empty (e.g. right after a 2H backliner threw a backpack Net)
        // BEFORE considering unbagging a second net, so backliners never stay bare-handed or dump both nets without shooting!
        if (_entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == null && this.m.SwapFailedRound != ::Time.getRound())
        {
            local reequipWep = F.findReequipMainWeapon(_entity, info);
            if (reequipWep != null)
            {
                this.m.Mode = "reequip_main";
                this.m.WeaponToEquip = reequipWep;
                return 1100.0;
            }
        }

        // 2b-1c. Smart backpack Throwing Net unbagging (including 2H Crossbow/Bow/Polearm backliners) when a high-threat target is in same-turn range!
        local bagNetPlan = (this.m.SwapFailedRound != ::Time.getRound()) ? F.findBagNetPlan(_entity, info) : null;
        if (bagNetPlan != null)
        {
            this.m.Mode = "unbag_net";
            this.m.WeaponToEquip = bagNetPlan.Net;
            return bagNetPlan.Score;
        }
        // 2b-1d. P8 (`Quick Hands` 0-AP stow offhand net -> `Double Grip` `+25%` melee damage when engaged with no net target!)
        if (F.FeatureSwitches.G82LivingTactics && inZoC && !isRanged && !isCaster && _entity.getActionPoints() >= 4
            && !(("BGP_StowTriedRound" in _entity.m) && _entity.m.BGP_StowTriedRound == ::Time.getRound()))
        {
            local itStow = _entity.getItems();
            local mhStow = itStow.getItemAtSlot(::Const.ItemSlot.Mainhand);
            local ohStow = itStow.getItemAtSlot(::Const.ItemSlot.Offhand);
            if (mhStow != null && mhStow.isItemType(::Const.Items.ItemType.MeleeWeapon) && !mhStow.isItemType(::Const.Items.ItemType.TwoHanded)
                && ohStow != null && (ohStow.getID() == "tool.throwing_net" || ohStow.getID() == "tool.reinforced_throwing_net")
                && F.emptyBagSlots(itStow) > 0 && itStow.getActionCost([ohStow]) == 0)
            {
                this.m.Mode = "local_stow_offhand";
                this.m.WeaponToEquip = ohStow;
                return 895.0;
            }
        }

        // 2b-2. Step out of Miasma / Fire / negative tile effects (2-3 AP) for unengaged living brothers before shooting/casting/attacking!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1
            && this.hasNegativeTileEffect(myTile, _entity))
        {
            local cleanTile = F.findHazardEscapeTile(this, _entity, info);
            if (cleanTile != null && cleanTile.ID != myTile.ID)
            {
                this.m.Mode = "hazard_step";
                this.m.TargetTile = cleanTile;
                return isCaster ? 1500.0 : (isRanged ? 950.0 : 890.0);
            }
        }

        // 2c. Backline kiting retreat for Mentor (caster) or Ranged brothers when a live melee threat closes to <= 2 tiles or Mentor is exposed to heavy archers.
        if ((isCaster || isRanged) && !inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            local safeTile = F.findBacklineSafeTile(this, _entity, info);
            if (safeTile != null && safeTile.ID != myTile.ID)
            {
                this.m.Mode = "backline_kite";
                this.m.TargetTile = safeTile;
                if (isCaster)
                {
                    local threat = F.assessBacklineThreat(_entity, info);
                    local curArch = F.nearestEnemyArcherDist(myTile, info.Enemies);
                    local isGoblinPoisoned = _entity.getSkills().hasSkill("effects.goblin_poison");
                    local lowHpSniper = (_entity.getHitpointsPct() < 0.58 || (isGoblinPoisoned && _entity.getHitpointsPct() < 0.70))
                        && info.EnemyProjectileRanged >= 2.0
                        && curArch <= (info.EnemyProjectileRanged >= 5.0 ? 9 : 7);
                    local deepVolleyZone = (info.EnemyProjectileRanged >= 10.0 && curArch <= 6)
                        || (info.EnemyProjectileRanged >= 5.0 && curArch <= 5)
                        || (info.EnemyProjectileRanged >= 5.0 && curArch <= 7 && !F.hasRangedCoverAt(myTile, _entity, info.Enemies, 8));
                    // Threat-tiered Mentor kiting priority:
                    // - Urgent high melee threat (dist <= 2, swarm, or fragile/hurt) OR Mentor HP < 55% (or goblin-poisoned < 78%) inside sniper range:
                    //   2550-2600 (below Lich King & emergency reserve summon, ABOVE routine Curse/CE/Raise so wounded Mentor actually retreats!).
                    // - Inside 6 tiles of 5+ enemy shooters (saturated soft cover like Goblin24): 1750 (cheap 2-AP step back before casting Curse/Raise!).
                    // - Unscreened high melee threat at dist 3 OR healthy Mentor exposed without adjacent ranged cover: 1400.
                    // - Lone low-threat fodder at dist 2 (healthy armored/Nimble Mentor): 950 (cast impactful spells first, sidestep with leftover AP).
                    if (threat.UrgentHigh)
                        return 2600.0;
                    if (lowHpSniper)
                        return 2550.0;
                    if (deepVolleyZone)
                        return 1750.0;
                    if (threat.LowThreatClose && !threat.UnscreenedHigh3)
                        return 950.0;
                    return 1400.0;
                }
                local rThreat = F.assessBacklineThreat(_entity, info);
                if ("DirectCharge" in rThreat && rThreat.DirectCharge) return 1380.0;
                return rThreat.UrgentHigh ? 960.0 : 820.0;
            }
        }

        // 2c-1. Gen 62 (`mentor_pre_summon_step`): R1-R2 safe 1-tile Mentor step toward the Frontline Threat Hotspot BEFORE summoning
        // when forward summon hexes are blocked OR on hilly maps (`curHd >= 6 && EnemyChargers < 2`), preserving full Unleash+Summon AP!
        if (isCaster && !inZoC && !_entity.getCurrentProperties().IsRooted && ::Time.getRound() <= 2
            && _entity.getActionPoints() >= _entity.getActionPointsMax()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.KitedRound != ::Time.getRound()
            && this.m.CasterReposRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local preStepTile = F.findMentorPreSummonStepTile(this, _entity, info);
            if (preStepTile != null && preStepTile.ID != myTile.ID)
            {
                this.m.Mode = "caster_reposition";
                this.m.TargetTile = preStepTile;
                return 4800.0;
            }
        }

        // 2c-2. Critically wounded unshielded melee bro (<= 28% HP, free of ZoC) retreats behind healthy allies to survive!
        if (!inZoC && F.shouldWoundedRetreat(_entity, info)
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            local retreatTile = F.findWoundedRetreatTile(this, _entity, info);
            if (retreatTile != null && retreatTile.ID != myTile.ID)
            {
                this.m.Mode = "wounded_retreat";
                this.m.TargetTile = retreatTile;
                return 820.0;
            }
        }

        // 2d. Emergency Switch-to-Melee for ranged brothers caught in melee ZoC with a backup melee weapon in bag.
        if (isRanged && inZoC && _entity.isArmedWithRangedWeapon() && this.m.SwapFailedRound != ::Time.getRound()
            && !_entity.getSkills().hasSkill("actives.footwork") && !_entity.getSkills().hasSkill("actives.rf_move_under_cover"))
        {
            local backup = F.findBestBagMeleeWeapon(_entity);
            if (backup != null)
            {
                local itemsSM = _entity.getItems();
                local curMain = itemsSM.getItemAtSlot(::Const.ItemSlot.Mainhand);
                local curOff = itemsSM.getItemAtSlot(::Const.ItemSlot.Offhand);
                local needDropOff = (curOff != null && backup.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swapList = [];
                if (curMain != null) swapList.push(curMain);
                if (needDropOff) swapList.push(curOff);
                swapList.push(backup);
                if (itemsSM.isActionAffordable(swapList) && (curMain == null || !needDropOff || F.emptyBagSlots(itemsSM) > 0))
                {
                    this.m.Mode = "switch_melee";
                    this.m.WeaponToEquip = backup;
                    return 780.0;
                }
            }
        }

        // 2d-0. Restore primary ranged weapon from bag once out of ZoC and safe (after backline_kite already cleared dist <= 2 threats!),
        // preventing Vanilla SwitchToRanged (`isOpponentTooClose` + `EngageMelee=0`) from stranding archers with a 1H backup sword!
        if (isRanged && !inZoC && !_entity.isArmedWithRangedWeapon() && !agent.getIntentions().IsChangingWeapons
            && this.m.SwapFailedRound != ::Time.getRound())
        {
            local restoreRng = F.findReequipMainWeapon(_entity, info, true);
            if (restoreRng != null)
            {
                this.m.Mode = "reequip_main";
                this.m.WeaponToEquip = restoreRng;
                return 795.0;
            }
        }

        // 2d-0b. Out-of-Range Safe Reload: when a safe ranged brother holds an UNLOADED Crossbow/Handgonne out of firing range,
        // reload immediately (4 AP) so leftover AP can step forward into range instead of idling unloaded!
        if (isRanged && !inZoC && _entity.isArmedWithRangedWeapon() && !F.hasRangedShotAvailable(_entity, info.Enemies))
        {
            local rwOut = _entity.getMainhandItem();
            local isUnloadedOut = false;
            try { if (rwOut != null && ("isLoaded" in rwOut) && !rwOut.isLoaded()) isUnloadedOut = true; } catch (eRO) {}
            if (isUnloadedOut)
            {
                local relOut = _entity.getSkills().getSkillByID("actives.reload_bolt");
                if (relOut == null) relOut = _entity.getSkills().getSkillByID("actives.reload_handgonne");
                if (relOut != null && !this.isSkillFailedThisRound(relOut) && !relOut.isHidden() && relOut.isUsable() && relOut.isAffordable())
                {
                    this.m.Mode = "local_recover";
                    this.m.Skill = relOut;
                    return 785.0;
                }
            }
        }

        // 2d-1b. Late-battle Out-of-Ammo Melee Join: when a ranged brother has 0 ranged ammo left anywhere
        // and enemies are wounded/routing/late-battle, swap to backup melee weapon and join the surround!
        if (isRanged && !inZoC && _entity.isArmedWithRangedWeapon() && this.m.SwapFailedRound != ::Time.getRound()
            && F.shouldOutOfAmmoJoinMelee(_entity, info))
        {
            local backup = F.findBestBagMeleeWeapon(_entity);
            if (backup != null)
            {
                local items = _entity.getItems();
                local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
                local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
                local needDropOff = (curOff != null && backup.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swapList = [];
                if (curMain != null) swapList.push(curMain);
                if (needDropOff) swapList.push(curOff);
                swapList.push(backup);
                if (items.isActionAffordable(swapList) && (!needDropOff || F.emptyBagSlots(items) > 0))
                {
                    this.m.Mode = "out_of_ammo_melee";
                    this.m.WeaponToEquip = backup;
                    return 720.0;
                }
            }
        }

        // 2d-2. Smart Crossbow/Bow <-> Throwing weapon swap for hybrid ranged brothers (perk.rf_hybridization / Quick Hands).
        if (isRanged && !inZoC && this.m.SwapFailedRound != ::Time.getRound())
        {
            if (this.m.HybridSwapRound != ::Time.getRound())
            {
                this.m.HybridSwapRound = ::Time.getRound();
                this.m.HybridSwapCount = 0;
            }
            if (this.m.HybridSwapCount < 2)
            {
                local hSwap = F.findHybridRangedSwap(_entity, info);
                if (hSwap != null && (hSwap.EmptyBundle || this.m.HybridSwapCount == 0))
                {
                    this.m.Mode = "hybrid_ranged_swap";
                    this.m.WeaponToEquip = hSwap.Weapon;
                    return hSwap.Score;
                }
            }
        }

        // 2e. Gen 56.1+ Sniper Crossbow Take Aim (zeroes cover penalty & friendly fire):
        // Allow whenever AP-lossless: either full `Take Aim + Shoot + Reload` (>= 9 AP) OR post-Reload `Take Aim + Shoot` (5..6 AP, where a 2nd Reload cannot fit),
        // keeping `+ 24` stamina headroom, skipping Hybrid Crossbow+Thrower 2..3-tile Javelin sweet spot, and targeting obstructed HVTs (including armored 2H/polearms!).
        if (isRanged && !inZoC && _entity.getActionPoints() >= 5 && !_entity.getSkills().hasSkill("effects.rf_take_aim")
            && F.nearestLiveBacklineThreatDist(_entity, info.Enemies) > 2)
        {
            local skipHybridBurst = false;
            if (_entity.getSkills().hasSkill("perk.rf_hybridization") || _entity.getSkills().hasSkill("perk.quick_hands"))
            {
                local hasBagThrow = false;
                foreach (bi in _entity.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                {
                    if (bi == null) continue;
                    try {
                        if (bi.isWeaponType(::Const.Items.WeaponType.Throwing) && bi.getAmmo() > 0)
                        {
                            hasBagThrow = true;
                            break;
                        }
                    } catch (e) {}
                }
                if (hasBagThrow)
                {
                    local vis = _entity.getCurrentProperties().getVision();
                    foreach (foe in info.Enemies)
                    {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getFlags().has("skeleton")) continue;
                        local ft = foe.getTile();
                        local d = myTile.getDistanceTo(ft);
                        if (d >= 2 && d <= 3 && myTile.hasLineOfSightTo(ft, vis))
                        {
                            skipHybridBurst = true;
                            break;
                        }
                    }
                }
            }
            local takeAim = skipHybridBurst ? null : _entity.getSkills().getSkillByID("actives.rf_take_aim");
            local shoot = _entity.getSkills().getSkillByID("actives.shoot_bolt");
            local relBolt = _entity.getSkills().getSkillByID("actives.reload_bolt");
            local relAP = relBolt != null ? relBolt.getActionPointCost() : 4;
            local curAPTA = _entity.getActionPoints();
            local taAP = takeAim != null ? takeAim.getActionPointCost() : 2;
            local shAP = shoot != null ? shoot.getActionPointCost() : 3;
            local taApLossless = (curAPTA >= taAP + shAP) && (curAPTA >= taAP + shAP + relAP || curAPTA < shAP + relAP);
            local availFat = _entity.getFatigueMax() - _entity.getFatigue();
            if (taApLossless && takeAim != null && shoot != null && !this.isSkillFailedThisRound(takeAim) && !takeAim.isHidden() && takeAim.isUsable() && takeAim.isAffordable()
                && !shoot.isHidden() && shoot.isUsable() && shoot.isAffordable()
                && availFat >= takeAim.getFatigueCost() + shoot.getFatigueCost() + 24)
            {
                local hasBlockedHVT = false;
                local hasCleanHVT = false;
                local maxRng = shoot.getMaxRange();
                foreach (foe in info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local dist = myTile.getDistanceTo(ft);
                    if (dist < 2 || dist > maxRng + ::Math.max(0, myTile.Level - ft.Level) || !shoot.isUsableOn(ft, myTile)) continue;
                    local fs = foe.getSkills();
                    local isPriest = fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma");
                    if (foe.getFlags().has("skeleton") && !isPriest) continue;
                    if (foe.ClassName == "rf_banshee" || foe.ClassName == "ghost") continue;
                    local foeProf = F.getUnitDynamicProfile(foe);
                    local isSniperHVT = isPriest || foe.isArmedWithRangedWeapon() || foeProf.HasProjectileRanged
                        || foeProf.IsCaster || foeProf.IsCommandSupport
                        || foe.getHitpointsPct() <= 0.50
                        || (!foe.isArmedWithShield() && (foeProf.Has2HMelee || foeProf.MaxMeleeReach >= 2 || foe.getIdealRange() >= 2 || F.isFragileHighThreat(foe, info)));
                    if (!isSniperHVT) continue;
                    local blocked = false;
                    try {
                        blocked = ::Const.Tactical.Common.getBlockedTiles(myTile, ft, _entity.getFaction()).len() > 0;
                    } catch (e) {
                        for (local d = 0; d < 6; ++d)
                        {
                            if (!ft.hasNextTile(d)) continue;
                            local bt = ft.getNextTile(d);
                            if (bt.IsOccupiedByActor && bt.getDistanceTo(myTile) < dist) { blocked = true; break; }
                        }
                    }
                    if (blocked) hasBlockedHVT = true;
                    else hasCleanHVT = true;
                }
                if (hasBlockedHVT && !hasCleanHVT)
                {
                    this.m.Mode = "take_aim";
                    this.m.Skill = takeAim;
                    return 620.0;
                }
            }
        }

        // 2f. Gen 70 (P2v5): Pure O(1) zero-shot-loss safe 1-tile step before shooting for ranged units
        // (climb hill +10%, clear cover +18%, outer-range close, or thrower d=4->3 sweet spot), scored strictly above AttackBow (~100-450).
        if (F.FeatureSwitches.G70RangedMoveThenShoot && isRanged && !isCaster && !inZoC
            && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.RangedPreStepRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local rPreTile = F.findRangedMoveThenShootTile(this, _entity, info);
            if (rPreTile != null && rPreTile.ID != myTile.ID)
            {
                this.m.Mode = "ranged_pre_step";
                this.m.TargetTile = rPreTile;
                return 610.0;
            }
        }
    return null;
};
