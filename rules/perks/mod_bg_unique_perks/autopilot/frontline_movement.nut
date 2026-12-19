// Safe approach fallback, tactical terrain positioning, Mentor pre-summon step, Shield intercept, and DPS/Polearm/Cohesive movement.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    // Gen 44: Universal safe melee approach / flank-unblock fallback (score 18: strictly below all attacks/Waits/EngageMelee,
    // strictly above Idle(1)) so melee units whose EngageMelee target was vetoed or who got traffic-jammed behind allies
    // step 1-2 safe tiles forward or around the flank instead of freezing at 9/9 AP Idle(1)!
    function findSafeApproachFallbackTile( _behavior, _actor, _info )
    {
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 4 || availFat < 6)
            return null;
        local atk = this.cheapestMeleeSkill(_actor, true);
        if (atk != null && atk.isAffordable() && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;

        local isShield = ::BGP.hasShield(_actor);
        local isReach2 = (!isShield && _actor.getIdealRange() >= 2);
        local swAP = 0;
        if (isShield)
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
                swAP = sw.getActionPointCost();
        }

        // Compute current distance to nearest live enemy AND nearest enemy that still has an open adjacent melee slot (flank anchor).
        local curMinDist = 99;
        local curOpenDist = 99;
        local openEnemyTiles = [];
        local liveEnemyTiles = [];
        foreach (foe in _info.Enemies)
        {
            if (_info.ActiveEnemies > 0 && foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (this.isUnreachableFleeingTarget(_actor, foe, _info)) continue;
            local ft = foe.getTile();
            liveEnemyTiles.push(ft);
            local d = myTile.getDistanceTo(ft);
            if (d < curMinDist) curMinDist = d;
            local hasOpen = false;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!ft.hasNextTile(dir)) continue;
                local nt = ft.getNextTile(dir);
                if (nt.IsEmpty && ::Math.abs(nt.Level - ft.Level) <= 1)
                {
                    hasOpen = true;
                    break;
                }
            }
            if (hasOpen)
            {
                openEnemyTiles.push(ft);
                if (d < curOpenDist) curOpenDist = d;
            }
        }
        if (liveEnemyTiles.len() == 0)
            return null;

        local allowDetour = (::Time.getRound() >= 3 && _info.EngagedBrothers >= 1 && curMinDist >= 2);
        local maxMoveAP = allowDetour ? ::Math.min(ap, 8) : (isShield ? ::Math.min(ap, 7) : ::Math.min(ap, 6));
        local maxSteps = maxMoveAP >= 6 ? 3 : (maxMoveAP >= 4 ? 2 : 1);
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestOpenGoal = null;
        local curGoalPathSteps = 99;
        if (allowDetour && openEnemyTiles.len() > 0)
        {
            local bestGoalStraight = 99;
            foreach (oft in openEnemyTiles)
            {
                for (local og = 0; og < 6; ++og)
                {
                    if (!oft.hasNextTile(og)) continue;
                    local ot = oft.getNextTile(og);
                    if (!ot.IsEmpty || ::Math.abs(ot.Level - oft.Level) > 1) continue;
                    local dg = myTile.getDistanceTo(ot);
                    if (dg < bestGoalStraight)
                    {
                        bestGoalStraight = dg;
                        bestOpenGoal = ot;
                    }
                }
            }
            if (bestOpenGoal != null && navigator.findPath(myTile, bestOpenGoal, settings, 0))
            {
                local gc0 = navigator.getCostForPath(_actor, settings, 99, 999);
                if (gc0.IsComplete) curGoalPathSteps = gc0.Tiles;
            }
        }
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local dZoc = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
            if (isReach2 && dZoc > 0) continue;

            local newMinDist = 99;
            foreach (ft in liveEnemyTiles)
            {
                local d = dest.getDistanceTo(ft);
                if (d < newMinDist) newMinDist = d;
            }
            local newOpenDist = 99;
            foreach (ft in openEnemyTiles)
            {
                local d = dest.getDistanceTo(ft);
                if (d < newOpenDist) newOpenDist = d;
            }
            local closerMain = (newMinDist < curMinDist);
            local closerFlank = (openEnemyTiles.len() > 0 && newOpenDist < curOpenDist && newMinDist <= curMinDist + 1);
            local detourGain = 0;
            if (!closerMain && !closerFlank && allowDetour && bestOpenGoal != null && curGoalPathSteps < 99 && newMinDist <= curMinDist + 1)
            {
                if (navigator.findPath(dest, bestOpenGoal, settings, 0))
                {
                    local gcd = navigator.getCostForPath(_actor, settings, 99, 999);
                    if (gcd.IsComplete && gcd.Tiles < curGoalPathSteps)
                        detourGain = curGoalPathSteps - gcd.Tiles;
                }
            }
            if (!closerMain && !closerFlank && detourGain <= 0) continue;

            local isContestedHG = this.isContestedForwardHighGroundForTank(_actor, dest, myTile, _info);
            if (!isContestedHG && this.isBadOpeningProtrusionOrDescent(_actor, dest, null, _info)) continue;
            local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphill.IsTrap || (uphill.PolearmTrap && (isShield || dZoc > 0))) continue;

            local destMaxAP = (allowDetour || isContestedHG || (isShield && dest.Level > myTile.Level)) ? maxMoveAP : ::Math.min(maxMoveAP, 6);
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, destMaxAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > destMaxAP)
                continue;

            local apLeft = ap - cost.ActionPointsRequired;
            if (!isContestedHG && uphill.EmptyHillTrap && (atk == null || apLeft < atk.getActionPointCost()))
                continue;
            local exp = this.evaluateTileExposure(_actor, dest, _info);
            if (!isShield)
            {
                // Gen 45: safe_approach is a staging/flank-unblock fallback — NEVER walk unshielded melee into ZoC on R1-R2
                // or into 2+ enemy ZoC on any round (prevents R1 2H Mace suicide dives into dZoc=2)!
                if (::Time.getRound() <= 2 && dZoc > 0) continue;
                if (dZoc >= 2) continue;
                local effAP = null;
                if (atk != null)
                    effAP = this.previewSkillCostsAfterMove(_actor, atk, cost).AP;
                if (this.isSuicidalDiveV2(_actor, dest, _info, apLeft, effAP)) continue;
                if (this.isGivingMeleeFirstStrike(_actor, dest, _info, apLeft, effAP)) continue;
                if (dZoc == 1)
                {
                    local apprAggro = this.estimateTileAggroRisk(_actor, dest, _info, -1);
                    if (apprAggro.ExpectedDmg >= _actor.getHitpoints() * 0.45) continue;
                }
            }
            else
            {
                if (::Time.getRound() <= 2 && dZoc >= 2 && !isContestedHG) continue;
                if (::Time.getRound() <= 2 && dZoc == 1 && apLeft < swAP && !isContestedHG) continue;
                if (exp.AdjEnemies >= 3 && (exp.AdjAllies == 0 || apLeft < swAP)) continue;
                if (exp.AdjEnemies >= 2 && exp.AdjAllies == 0 && exp.NearAllies2 == 0 && !isContestedHG) continue;
            }
            // Gen 46: Never block a non-ZoC (dZoc == 0) flanker/Champion from walking across open ground to rejoin the fight!
            if (dZoc > 0 && !isContestedHG && exp.AdjAllies == 0 && exp.NearAllies2 == 0 && _info.Brothers.len() >= 3) continue;

            local swSyn = this.evaluateTileSpearwallAndTankSynergy(_actor, dest, myTile, _info, apLeft, availFat - cost.FatigueRequired, cost, atk);
            if (swSyn.KillZone && !swSyn.RescuingCrit) continue;

            local sc = 10.0;
            if (closerMain) sc += (curMinDist - newMinDist) * 12.0;
            if (closerFlank) sc += (curOpenDist - newOpenDist) * 14.0;
            if (detourGain > 0) sc += detourGain * 8.0;
            if (dZoc == 0) sc += 6.0;
            else if (dZoc == 1 && (isShield || (atk != null && apLeft >= atk.getActionPointCost()))) sc += 10.0;
            else sc -= dZoc * 8.0;
            sc += ::Math.min(2, exp.AdjAllies) * 5.0 + ::Math.min(2, exp.AdjShieldAllies) * 4.0
                + (dest.Level - myTile.Level) * (allowDetour && curMinDist >= 3 ? 2.0 : 8.0)
                - (dest.IsBadTerrain ? 10.0 : 0.0)
                - cost.ActionPointsRequired * 0.6;
            if (this.isBannermanOrInspirer(_actor))
                sc += this.evaluateBannerInspiringPocket(_actor, dest, _info).Inspired * 8.0;
            if (swSyn.ForwardScreen && !swSyn.HasAdjacentLethal) sc -= 65.0;
            if (swSyn.FunnelPinOnly) sc -= 65.0;
            if (isContestedHG) sc += 38.0;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    function findTacticalTerrainTile( _behavior, _actor, _info )
    {
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local isShield = ::BGP.hasShield(_actor);
        local isCaster = this.isCasterRole(_actor);
        local isRanged = this.isRangedRole(_actor);
        local role = isShield ? "tank" : (isCaster ? "caster" : (isRanged ? "ranged" : "dps"));
        local curDist = (_info.Enemies.len() > 0)
            ? this.nearestDangerousMeleeDist(_actor, _info.Enemies)
            : this.infoEnemyDistMetricsAt(myTile, _info).MinMelee;
        local maxCheckDist = ::Time.getRound() <= 2 ? 14 : 8;
        if (curDist > maxCheckDist || curDist <= 1)
            return null;
        if (isCaster && curDist <= 3)
            return null; // Backline kite handles close threats for Mentor.
        // Gen 40: Never waste a turn climbing a minor bump via terrain_anchor during CRUSHING blitzes or when a same-turn melee strike is available!
        if (_info.IsCrushing)
            return null;
        if (!isCaster && !isRanged && this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        if (isShield && (_info.EnemyProjectileRanged >= 3.0 || curDist <= 5))
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
                reserveAP = sw.getActionPointCost();
        }
        else if (isCaster)
        {
            reserveAP = 4; // Keep enough AP for Mentor summon/weaken/raise after stepping onto high ground.
        }
        else if (isRanged)
        {
            // Gen 44: Keep enough AP to actually shoot after stepping onto high ground instead of ping-ponging at 2 AP Idle!
            local cheapestShot = 99;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                local sc = s.getActionPointCost();
                if (sc < cheapestShot) cheapestShot = sc;
            }
            if (cheapestShot < 99 && (this.hasRangedShotAvailable(_actor, _info.Enemies) || curDist <= 9))
                reserveAP = cheapestShot;
        }
        local baseMoveAP = ::Math.min(ap - reserveAP, isCaster ? 3 : (isRanged ? 4 : 6));
        local allowContestedClimbR12 = isShield && ::Time.getRound() <= 2 && _info.EnemyProjectileRanged < 3.0 && ap >= 6;
        local climbMoveAP = allowContestedClimbR12 ? ::Math.min(ap, 7) : baseMoveAP;
        if (baseMoveAP < 2 && climbMoveAP < 2)
            return null;

        local curScore = this.scoreTerrainAdvantage(_actor, myTile, null, _info.Enemies, role);
        local maxNearbyEnemyLvl = -99;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) <= 6 && ft.Level > maxNearbyEnemyLvl)
                maxNearbyEnemyLvl = ft.Level;
        }
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local baseMaxRange = (!isCaster && baseMoveAP >= 4) ? 2 : 1;
        local scanMaxRange = allowContestedClimbR12 ? 3 : baseMaxRange;
        local candidates = this.tilesInRange(myTile, 1, scanMaxRange);
        local bestTile = null;
        local bestGain = 10.0; // Require clear meaningful terrain improvement (e.g. +1 elevation or leaving bad terrain).
        local bestHighPriority = false;
        local broCount = _info.Brothers.len();
        local isLWTerr = _actor.getSkills().hasSkill("perk.lone_wolf");
        local mAncTerr = (!isCaster && !isLWTerr) ? this.getMeleeFormationAnchor(_actor, _info) : null;
        local curAncDTerr = (mAncTerr != null && mAncTerr.Tile != null) ? myTile.getDistanceTo(mAncTerr.Tile) : 0;
        local isReach2Terr = (!isShield && !isRanged && !isCaster && _actor.getIdealRange() >= 2);
        local nFront1Terr = 0;
        local front1MinDistTerr = 99;
        if (isReach2Terr && _info.EngagedBrothers == 0)
        {
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                if (::BGP.hasShield(bro) || bro.getIdealRange() <= 1)
                {
                    ++nFront1Terr;
                    local bd = (_info.Enemies.len() > 0)
                        ? this.nearestDangerousMeleeDistAt(bro.getTile(), _info.Enemies)
                        : this.infoEnemyDistMetricsAt(bro.getTile(), _info).MinMelee;
                    if (bd < front1MinDistTerr) front1MinDistTerr = bd;
                }
            }
        }
        local allowShieldRearHill = (_info.OpeningPlan != null && _info.OpeningPlan.Mode == "FALLBACK_REAR")
            || (("HoldingHighGroundDef" in _info) && _info.HoldingHighGroundDef);

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || _behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            local isContestedClimb = allowContestedClimbR12 && dest.Level > myTile.Level
                && this.isContestedForwardHighGroundForTank(_actor, dest, myTile, _info);
            if (!isContestedClimb)
            {
                if (baseMoveAP < 2 || myTile.getDistanceTo(dest) > baseMaxRange)
                    continue;
            }
            local effMaxMoveAP = isContestedClimb ? climbMoveAP : baseMoveAP;
            if (this.isAlliedSpearwallKillZoneTile(_actor, dest, _info) && !this.isRescuingCriticallyWoundedAllyAt(_actor, dest, _info)) continue;
            local newDist = (_info.Enemies.len() > 0)
                ? this.nearestDangerousMeleeDistAt(dest, _info.Enemies)
                : this.infoEnemyDistMetricsAt(dest, _info).MinMelee;
            // Never step closer into enemy range while repositioning as a fragile, ranged, or caster bro.
            if (isCaster && newDist < 4) continue;
            if ((isRanged || !isShield) && newDist <= 2) continue;
            if (!isShield && newDist < curDist && curDist <= 4) continue;
            // Gen 90 Step 0.1(A): Pre-contact unshielded reach-2 polearms leave uncovered front hills for 1-tile frontliners.
            if (isReach2Terr && _info.EngagedBrothers == 0 && nFront1Terr >= 2 && newDist <= front1MinDistTerr && newDist < curDist)
            {
                local screenedFront1 = false;
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    if (!(::BGP.hasShield(bro) || bro.getIdealRange() <= 1)) continue;
                    local bt = bro.getTile();
                    if (dest.getDistanceTo(bt) == 1)
                    {
                        local bd = (_info.Enemies.len() > 0)
                            ? this.nearestDangerousMeleeDistAt(bt, _info.Enemies)
                            : this.infoEnemyDistMetricsAt(bt, _info).MinMelee;
                        if (bd < newDist) { screenedFront1 = true; break; }
                    }
                }
                if (!screenedFront1) continue;
            }
            // Formation cohesion cap: non-Lone-Wolf melee never detach >4 hexes from melee centroid to chase isolated corner hills,
            // short/medium-range shooters (e.g. Crossbows) never detach >3 hexes behind melee or walk backward once melee is joined,
            // and healthy shieldbearers never back away from enemies outside FALLBACK_REAR / HoldingHighGroundDef!
            if (mAncTerr != null && mAncTerr.Count >= 2 && mAncTerr.Tile != null)
            {
                local dstAncDT = dest.getDistanceTo(mAncTerr.Tile);
                local maxAncCap = (isRanged && _actor.getIdealRange() <= 6) ? 3 : 4;
                if (dstAncDT > maxAncCap && dstAncDT > curAncDTerr) continue;
            }
            if (isRanged && curDist >= 4 && newDist > curDist)
            {
                if (_info.EngagedBrothers > 0 || (_actor.getIdealRange() <= 6 && newDist > _actor.getIdealRange() + 1))
                    continue;
            }
            if ((isShield || isReach2Terr) && !allowShieldRearHill && (_info.EngagedBrothers > 0 || _actor.getHitpointsPct() > 0.65) && newDist > curDist) continue;
            // Don't retreat farther away from the fight just to climb an even higher ridge once we already hold high ground above enemies.
            if (!isCaster && !isRanged && maxNearbyEnemyLvl > -99 && myTile.Level >= maxNearbyEnemyLvl + 1 && newDist > curDist) continue;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, effMaxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > effMaxMoveAP) continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            // Once melee is joined ahead, never waste AP climbing an uncontested rear/lateral hill that no enemy melee will approach.
            if (!isCaster && !isRanged && !isContestedClimb && !allowShieldRearHill
                && _info.EngagedBrothers > 0 && dest.Level > myTile.Level
                && newDist >= curDist && exp.AdjEnemies == 0 && exp.ThreatDist2 == 0 && exp.Polearms2 == 0)
                continue;
            local nearAny2 = exp.NearAllies2;
            if (nearAny2 == 0 && broCount > 1)
            {
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() != _actor.getID() && dest.getDistanceTo(bro.getTile()) <= 2)
                        ++nearAny2;
                }
            }
            if (broCount > 2 && nearAny2 == 0 && !isContestedClimb) continue; // Stay connected to the company line!
            if (isCaster && broCount >= 4 && nearAny2 < 2) continue;
            local highPriority = (dest.Level > myTile.Level) || (myTile.IsBadTerrain && !dest.IsBadTerrain);
            if (isCaster && !highPriority) continue;
            local destScore = this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role);
            local slotB = (::Time.getRound() <= 2 && dest.Level > myTile.Level && this.FeatureSwitches.OpeningSlotMatch) ? this.openingSlotBiasAt(_actor, dest, _info) : 0.0;
            local gain = destScore - curScore + slotB * 0.55 + ::Math.min(2, exp.AdjAllies) * 2.5 - cost.ActionPointsRequired * 0.8;
            if (isContestedClimb)
                gain += 12.0;
            if (this.isPreSpearwallForwardScreenTile(_actor, dest, _info))
                gain -= 65.0;
            if (gain > bestGain)
            {
                bestGain = gain;
                bestTile = dest;
                bestHighPriority = highPriority;
            }
        }
        if (bestTile == null)
            return null;
        return { Tile = bestTile, HighPriority = bestHighPriority, Gain = bestGain };
    },

    // Evaluate immediate and next-turn surround exposure at a candidate tile (including 2-tile polearms like Noble Halberdiers / Ancient Polearms).
    function evaluateTileExposure( _actor, _tile, _info )
    {
        local adjEnemies = 0;
        local adjElites = 0;
        local threatDist2 = 0;
        local polearms2 = 0;
        local adjAllies = 0;
        local adjShieldAllies = 0;
        local nearAllies2 = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local adj = _tile.getNextTile(d);
            if (!adj.IsOccupiedByActor || ::Math.abs(adj.Level - _tile.Level) > 1) continue;
            local occ = adj.getEntity();
            if (occ.getID() == _actor.getID() || !occ.isAlive()) continue;
            if (occ.isAlliedWith(_actor))
            {
                ++adjAllies;
                if (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                    ++adjShieldAllies;
            }
            else if (this.isDangerousMeleeEnemy(occ))
            {
                ++adjEnemies;
                if (this.enemyEliteScore(occ, _info) >= 1.5)
                    ++adjElites;
            }
        }
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local ft = foe.getTile();
            if (_tile.getDistanceTo(ft) == 2)
            {
                if ((foe.getIdealRange() >= 2 || this.getUnitDynamicProfile(foe).MaxMeleeReach >= 2) && ::Math.abs(ft.Level - _tile.Level) <= 1)
                    ++polearms2;
                else if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    ++threatDist2;
            }
        }
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            local d = _tile.getDistanceTo(bro.getTile());
            if (d <= 2 && !this.isCasterRole(bro) && !this.isRangedRole(bro))
                ++nearAllies2;
        }
        if (this.FeatureSwitches.FoWParticles && !::BGP.hasShield(_actor))
        {
            local fogR = this.fogMeleeExposureAt(_actor, _tile, _info);
            if (fogR >= 0.40 && adjShieldAllies == 0)
                threatDist2 += 1;
        }
        return {
            AdjEnemies = adjEnemies,
            AdjElites = adjElites,
            ThreatDist2 = threatDist2,
            Polearms2 = polearms2,
            PotentialSurround = adjEnemies + ::Math.min(3, threatDist2 + polearms2),
            AdjAllies = adjAllies,
            AdjShieldAllies = adjShieldAllies,
            NearAllies2 = nearAllies2
        };
    },

    // Gen 65 (#1): Cohesive shield-first fog advance when 0 enemies are currently visible (`_info.Enemies.len() == 0`).
    function findFogContactVanguardTile( _behavior, _actor, _info )
    {
        if (!this.FeatureSwitches.FoWParticles || _actor == null || _info == null || _actor.getCurrentProperties().IsRooted)
            return null;
        if (_info.Enemies.len() > 0 || (!_info.HasUndiscovered && _info.FogDiscovered <= 0))
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local parts = this.getBeliefParticles(_actor, _info);
        if (parts.len() == 0)
            return null;
        local goalT = parts[0].Tile;
        if (goalT == null)
            return null;
        local curGD = myTile.getDistanceTo(goalT);
        local isShield = ::BGP.hasShield(_actor);
        local isRanged = this.isRangedRole(_actor);
        local isCaster = this.isCasterRole(_actor);
        if (isCaster)
            return null;

        local tankMinGD = 99;
        local hasTank = false;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() != _actor.getID() && ::BGP.hasShield(bro))
            {
                hasTank = true;
                local d = bro.getTile().getDistanceTo(goalT);
                if (d < tankMinGD) tankMinGD = d;
            }
        }
        foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
        {
            if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap() && ::BGP.Champion.isGuard(u))
            {
                hasTank = true;
                local d = u.getTile().getDistanceTo(goalT);
                if (d < tankMinGD) tankMinGD = d;
            }
        }

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local resAP = 0;
        if (isShield && curGD <= 5 && ap >= 6 && _actor.getSkills().hasSkill("actives.shieldwall"))
            resAP = 4;
        else if (isRanged)
            resAP = 4;
        local mvAP = ::Math.min(ap - resAP, 4);
        if (mvAP < 2)
            return null;

        local nav = ::Tactical.getNavigator();
        local st = this.navSettings(_actor, nav);
        local bestTile = null;
        local bestSc = -999.0;
        foreach (dest in this.tilesInRange(myTile, 1, 2))
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            local newGD = dest.getDistanceTo(goalT);
            if (newGD >= curGD && dest.Level <= myTile.Level) continue;
            if (!isShield && hasTank && newGD < tankMinGD) continue;
            if (isRanged && newGD <= 3) continue;
            if (!nav.findPath(myTile, dest, st, 0)) continue;
            local c = nav.getCostForPath(_actor, st, mvAP, availFat);
            if (!c.IsComplete || c.End == null || c.End.ID != dest.ID || c.Tiles > 2 || c.ActionPointsRequired > mvAP) continue;
            local adjAl = 0;
            local adjSh = 0;
            for (local d0 = 0; d0 < 6; ++d0)
            {
                if (!dest.hasNextTile(d0)) continue;
                local nb = dest.getNextTile(d0);
                if (nb.IsOccupiedByActor && nb.getEntity().isAlliedWith(_actor))
                {
                    ++adjAl;
                    if (::BGP.hasShield(nb.getEntity())) ++adjSh;
                }
            }
            local sc = (curGD - newGD) * 12.0 + dest.Level * 8.0 + ::Math.min(2, adjSh) * 6.0 + ::Math.min(2, adjAl) * 4.0 - c.ActionPointsRequired * 0.8;
            if (sc > bestSc) { bestSc = sc; bestTile = dest; }
        }
        return bestTile;
    },

    // Gen 62 (`mentor_pre_summon_step`): R1-R2 safe 1-tile Mentor step toward the Frontline Threat Hotspot BEFORE summoning
    // when forward summon hexes are blocked (`!fwdEmpty && curHd >= 4`) OR on hilly maps (`isHillyMap && EnemyChargers < 2 && curHd >= 6`),
    // strictly preserving full cast AP (`ap - stepAP >= reqCastAP`) and >= 4-tile melee safety!
    function findMentorPreSummonStepTile( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || ::Time.getRound() > 2 || _actor.getHitpointsPct() < 0.80)
            return null;
        if ((_info.OpeningPlan != null && _info.OpeningPlan.Mode == "FALLBACK_REAR")
            || (("HoldingHighGroundDef" in _info) && _info.HoldingHighGroundDef)
            || (::Time.getRound() == 1 && this.isFlatRetreatKiteR1Active(_info)))
            return null;
        if (!("PaleSovereign" in ::getroottable()) || !::PaleSovereign.isChief(_actor))
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;

        local unlSk = _actor.getSkills().getSkillByID("actives.unleash_companion");
        local pet = ::PaleSovereign.mainPet();
        local needUnl = unlSk != null && !unlSk.isHidden() && unlSk.isUsable() && unlSk.isAffordable()
            && pet != null && ::Autopilot.conf("paleAutoChampion") && !::PaleSovereign.isDeployed(pet);
        local totalFree = 0;
        foreach (sid in ["actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
        {
            local sk = _actor.getSkills().getSkillByID(sid);
            if (sk != null && !sk.isHidden())
            {
                try { totalFree += ::Math.max(0, sk.getFreeUses() - sk.m.FreeUsed); } catch (e) {}
            }
        }
        local hasFreeSum = totalFree > 1;
        local rnd = ::Time.getRound();
        if (!needUnl && !(hasFreeSum && rnd <= 2))
            return null;

        local reqCastAP = (needUnl ? unlSk.getActionPointCost() : 0)
            + ((hasFreeSum && rnd == 1) ? 4 : (rnd == 2 ? 6 : 4));
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap - 2 < reqCastAP || availFat < 28)
            return null;

        local enemyTiles = [];
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing)
                enemyTiles.push(foe.getTile());
        }
        if (enemyTiles.len() == 0)
            return null;

        local hot = this.computeFrontlineThreatHotspot(myTile, enemyTiles, _info.Brothers);
        if (hot == null || hot.Tile == null)
            return null;
        local curHd = myTile.getDistanceTo(hot.Tile);
        local fwdEmpty = false;
        for (local d0 = 0; d0 < 6; ++d0)
        {
            if (!myTile.hasNextTile(d0)) continue;
            local nt0 = myTile.getNextTile(d0);
            if (nt0.IsEmpty && ::Math.abs(nt0.Level - myTile.Level) <= 1 && nt0.getDistanceTo(hot.Tile) < curHd)
            {
                fwdEmpty = true;
                break;
            }
        }

        local barTag = "" + ::Tactical.TurnSequenceBar;
        if (!("BGP_MapBarTag" in this) || this.BGP_MapBarTag != barTag)
        {
            this.BGP_MapBarTag <- barTag;
            local hilly = false;
            local mapSz = ::Tactical.getMapSize();
            for (local mx = 0; mx < mapSz.X && !hilly; ++mx)
            {
                for (local my = 0; my < mapSz.Y; ++my)
                {
                    local mt = ::Tactical.getTileSquare(mx, my);
                    if (mt != null && mt.Level >= 2) { hilly = true; break; }
                }
            }
            this.BGP_IsHillyMap <- hilly;
        }
        local isHillyMap = this.BGP_IsHillyMap;
        local hasOrcChargers = _info.EnemyChargers >= 2;
        if (!((!fwdEmpty && curHd >= 4) || (isHillyMap && !hasOrcChargers && curHd >= 6)))
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestTile = null;
        local bestScore = -999.0;
        local reqEmptyAdj = needUnl ? 2 : 1;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local nb = myTile.getNextTile(d);
            if (!nb.IsEmpty || ::Math.abs(nb.Level - myTile.Level) > 1) continue;
            if (_behavior.hasNegativeTileEffect(nb, _actor)) continue;
            if (nb.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            local nbHd = nb.getDistanceTo(hot.Tile);
            if (nbHd >= curHd) continue;
            local nbMeleeDist = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.isArmedWithRangedWeapon()) continue;
                local fd = nb.getDistanceTo(foe.getTile());
                if (fd < nbMeleeDist) nbMeleeDist = fd;
            }
            if (nbMeleeDist < 4) continue;
            local emptyAdj = 0;
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!nb.hasNextTile(d2)) continue;
                local nb2 = nb.getNextTile(d2);
                if (nb2.IsEmpty) ++emptyAdj;
            }
            if (emptyAdj < reqEmptyAdj) continue;
            if (!navigator.findPath(myTile, nb, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, 2, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != nb.ID || cost.Tiles != 1) continue;
            if (cost.ActionPointsRequired > 2 || ap - cost.ActionPointsRequired < reqCastAP) continue;

            local sc = (curHd - nbHd) * 10.0 + emptyAdj * 2.0 + nb.Level * 2.0;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = nb;
            }
        }
        return bestTile;
    },

    function findShieldInterceptTile( _behavior, _actor, _info )
    {
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        // Gen 42: High-HP offensive shield bruisers (e.g. 8-AP Orc Warriors) with no fragile backline to screen
        // should NOT crawl 2 tiles/turn reserving 4 AP for 0-ZoC Shieldwall when enemies are >= 4 tiles away!
        local hasFragileBackline = false;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (this.isCasterRole(bro) || this.isRangedRole(bro)) { hasFragileBackline = true; break; }
        }
        if (_actor.getHitpointsMax() >= 150 && !hasFragileBackline && this.nearestDangerousMeleeDist(_actor, _info.Enemies) >= 4)
            return null;
        local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
        local reserveAP = (sw != null && !sw.isHidden() && sw.isUsable()) ? sw.getActionPointCost() : 0;
        local reserveFat = (sw != null && !sw.isHidden() && sw.isUsable()) ? sw.getFatigueCost() : 0;
        local moveAPBudget = ap - reserveAP;
        if (moveAPBudget < 2)
            return null;

        // Limit vanguard step radius to at most 2 tiles so shieldbearers never dive solo out of formation.
        local maxSteps = ::Math.min(2, ::Math.max(1, (moveAPBudget / 2).tointeger()));
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);

        // Identify fragile allies & Mentor we want to screen.
        local squishies = [];
        local chiefTile = null;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (this.isCasterRole(bro)) chiefTile = bro.getTile();
            if (!::BGP.hasShield(bro) || this.isRangedRole(bro) || this.isCasterRole(bro))
                squishies.push(bro.getTile());
        }

        local seen = {};
        local bestTile = null;
        local bestScore = 0.0;
        local bestUrgent = false;
        local largeBattle = _info.Enemies.len() >= 12;
        local tankMDefSI = 0;
        local tankArmSI = 0;
        try { tankMDefSI = _actor.getCurrentProperties().getMeleeDefense(); } catch (eMSI) {}
        try { tankArmSI = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head); } catch (eASI) {}
        local canTryContestedHGSI = ap >= 6 && _actor.getHitpointsPct() >= 0.72
            && (tankMDefSI >= 24 || (tankMDefSI >= 22 && tankArmSI >= 220));

        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            local foeElite = this.enemyEliteScore(foe, _info);
            local foeNearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3);
            local foeBreachChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2 && this.isDangerousMeleeEnemy(foe));
            // Always preserve Shieldwall AP/Fat in large battles except for emergency Mentor peels or contested high-ground seizures;
            // allow early low-tier single-elite intercepts (<10 enemies) to pin Marauders in snow.
            local isCrushMove = (_info != null && ("IsCrushing" in _info) && _info.IsCrushing && _actor.getHitpointsPct() >= 0.50);
            local allowFullMove = (isCrushMove || foeNearChief || (!largeBattle && foeElite >= 1.5)) && _actor.getHitpointsPct() >= (foeBreachChief ? 0.45 : (isCrushMove ? 0.50 : 0.65));
            local effAP = allowFullMove ? ::Math.max(moveAPBudget, ::Math.min(ap, (foeBreachChief || isCrushMove) ? 7 : 6)) : moveAPBudget;
            local maxTileCap = (foeBreachChief || isCrushMove) ? 3 : 2;
            local effSteps = ::Math.min(maxTileCap, ::Math.max(maxSteps, (effAP / 2).tointeger()));
            local scanSteps = canTryContestedHGSI ? ::Math.max(effSteps, 3) : effSteps;
            local dMeFoe = myTile.getDistanceTo(ft);
            if (dMeFoe > scanSteps + 1)
                continue;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!ft.hasNextTile(dir))
                    continue;
                local dest = ft.getNextTile(dir);
                if (!dest.IsEmpty || dest.ID == myTile.ID || (dest.ID in seen))
                    continue;
                if (::Math.abs(dest.Level - ft.Level) > 1)
                    continue;
                local isContestedHG = this.isContestedForwardHighGroundForTank(_actor, dest, myTile, _info);
                if (!isContestedHG && dMeFoe > effSteps + 1)
                    continue;
                seen[dest.ID] <- true;
                if (_behavior.hasNegativeTileEffect(dest, _actor))
                    continue;
                local tileCap = isContestedHG ? 3 : maxTileCap;
                local apCap = isContestedHG ? ::Math.min(ap, 7) : effAP;
                if (!navigator.findPath(myTile, dest, settings, 0))
                    continue;
                local cost = navigator.getCostForPath(_actor, settings, isContestedHG ? apCap : ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > tileCap)
                    continue;
                if (isContestedHG && cost.ActionPointsRequired > apCap)
                    continue;
                local canSWAfter = (ap - cost.ActionPointsRequired >= reserveAP)
                    && (reserveFat <= 0 || availFat - cost.FatigueRequired >= reserveFat);
                if (!canSWAfter && !allowFullMove && !isContestedHG)
                    continue;

                // Evaluate enemy exposure, elite pinning, and allied line cohesion.
                local adjEnemies = 0;
                local unengagedEnemies = 0;
                local unengagedEliteSum = 0.0;
                local alreadyOnSoftAlly = 0;
                local pinsChiefThreat = false;
                local adjAllies = 0;
                local adjShieldAllies = 0;
                local myMDefTank = _actor.getCurrentProperties().getMeleeDefense();
                local hasBashOrRot = _actor.getSkills().hasSkill("actives.rf_shield_bash") || _actor.getSkills().hasSkill("actives.rotation");
                for (local d2 = 0; d2 < 6; ++d2)
                {
                    if (!dest.hasNextTile(d2))
                        continue;
                    local adj = dest.getNextTile(d2);
                    if (!adj.IsOccupiedByActor || ::Math.abs(adj.Level - dest.Level) > 1)
                        continue;
                    local occ = adj.getEntity();
                    if (occ.getID() == _actor.getID() || !occ.isAlive())
                        continue;
                    if (!occ.isAlliedWith(_actor) && occ.getMoraleState() != ::Const.MoraleState.Fleeing)
                    {
                        ++adjEnemies;
                        local isUneng = adj.getZoneOfControlCountOtherThan(occ.getAlliedFactions()) == 0;
                        if (isUneng)
                        {
                            ++unengagedEnemies;
                            unengagedEliteSum += this.enemyEliteScore(occ, _info);
                        }
                        else if (!hasBashOrRot)
                        {
                            // Gen 42: Check if this enemy is ALREADY adjacent to a lower-MDef ally — hugging them as a high-MDef tank
                            // will NOT pull enemy aggro away from that softer ally!
                            for (local d3 = 0; d3 < 6; ++d3)
                            {
                                if (!adj.hasNextTile(d3)) continue;
                                local a3 = adj.getNextTile(d3);
                                if (!a3.IsOccupiedByActor || ::Math.abs(a3.Level - adj.Level) > 1) continue;
                                local o3 = a3.getEntity();
                                if (o3 != null && o3.getID() != _actor.getID() && o3.isAlive() && o3.isAlliedWith(_actor)
                                    && o3.getCurrentProperties().getMeleeDefense() + 12 < myMDefTank)
                                {
                                    ++alreadyOnSoftAlly;
                                    break;
                                }
                            }
                        }
                        if (chiefTile != null && adj.getDistanceTo(chiefTile) <= 3
                            && (adj.getDistanceTo(chiefTile) <= 2 || dest.getDistanceTo(chiefTile) < adj.getDistanceTo(chiefTile)))
                            pinsChiefThreat = true;
                    }
                    else if (occ.isAlliedWith(_actor))
                    {
                        ++adjAllies;
                        if (::BGP.hasShield(occ))
                            ++adjShieldAllies;
                    }
                }

                // Gen 39 Regime-aware Shieldbearer discipline:
                //   - PRESSURE: Shieldbearers willingly absorb 3-enemy blocks when adjacent to allies or plugging Mentor/squishy breaches!
                //   - FAVORABLE: survival-first — avoid 3+ surrounds & non-SW dives, double adjacent Shieldwall phalanx synergy!
                local isPres = (_info != null && ("IsPressure" in _info) && _info.IsPressure);
                local isCrush = (_info != null && ("IsCrushing" in _info) && _info.IsCrushing);
                local isFav = (_info != null && ("IsFavorable" in _info) && _info.IsFavorable && !isCrush);
                if (adjEnemies >= 3 && (isFav ? !pinsChiefThreat : (adjAllies == 0 && !pinsChiefThreat)))
                    continue;
                if (cost.Tiles >= 2 && adjAllies == 0 && adjEnemies >= 2 && !pinsChiefThreat && !isCrush && !isContestedHG)
                    continue;
                if (!canSWAfter && !isCrush && !isContestedHG && (isFav ? (!pinsChiefThreat && adjEnemies >= 1) : (adjEnemies >= 2 || (largeBattle && !pinsChiefThreat))))
                    continue;
                // High-ground discipline: never pin an uphill melee/polearm enemy from below when we can engage equal-level targets or lure them down!
                if (!pinsChiefThreat)
                {
                    local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
                    if (uphill.IsTrap || (uphill.PolearmTrap && !canSWAfter))
                        continue;
                }
                // Against melee-only enemies with NO ranged weapons, don't march a shieldbearer forward to feed Zombies first strike unless peeling Mentor or striking this turn!
                if (_info.NoEnemyRanged && !pinsChiefThreat && !isContestedHG)
                {
                    local shAtk = this.cheapestMeleeSkill(_actor, true);
                    local canStrikeDest = false;
                    if (shAtk != null && shAtk.isUsableOn(ft, dest))
                    {
                        local effSh = this.previewSkillCostsAfterMove(_actor, shAtk, cost);
                        if (ap - cost.ActionPointsRequired >= effSh.AP && availFat - cost.FatigueRequired >= effSh.Fat)
                            canStrikeDest = true;
                    }
                    if (!canStrikeDest)
                        continue;
                }

                local shAtkSyn = this.cheapestMeleeSkill(_actor, true);
                local swSyn = this.evaluateTileSpearwallAndTankSynergy(_actor, dest, myTile, _info, ap - cost.ActionPointsRequired, availFat - cost.FatigueRequired, cost, shAtkSyn, foe);
                if (swSyn.KillZone && !swSyn.RescuingCrit && !pinsChiefThreat)
                    continue;

                // Gen 42: Strongly reward pinning UNENGAGED enemies BEFORE they reach softer allies (forces pTarget=1.0 onto Tank!),
                // and discount hugging enemies already locked onto a lower-MDef ally (unless peeling Mentor or holding Bash/Rotation).
                local score = 8.0 + ::Math.min(2, unengagedEnemies) * 8.5 + unengagedEliteSum * 9.5;
                if (!pinsChiefThreat && alreadyOnSoftAlly > 0 && unengagedEnemies == 0)
                    score -= ::Math.min(2, alreadyOnSoftAlly) * 7.5;
                if (pinsChiefThreat)
                    score += foeBreachChief ? 28.0 : 18.0;
                if (foeBreachChief && chiefTile != null)
                {
                    if (dest.getDistanceTo(chiefTile) < ft.getDistanceTo(chiefTile))
                        score += 8.0;
                    // When Mentor is engaged in melee (dist <= 1), reward arriving with enough AP to strike immediately instead of Shieldwalling!
                    if (ft.getDistanceTo(chiefTile) <= 1)
                    {
                        local shAtk = this.cheapestMeleeSkill(_actor, true);
                        if (shAtk != null)
                        {
                            local effSh = this.previewSkillCostsAfterMove(_actor, shAtk, cost);
                            if (ap - cost.ActionPointsRequired >= effSh.AP && availFat - cost.FatigueRequired >= effSh.Fat)
                                score += 14.0;
                        }
                    }
                }
                if (!canSWAfter)
                    score -= 4.0;
                // Reward staying connected to the allied line and adjacent to fellow shieldbearers!
                score += ::Math.min(2, adjAllies) * 4.5 + ::Math.min(2, adjShieldAllies) * (isFav ? 6.0 : 3.5);
                // Super-Tank (Royal Knight / Underdog heavy shield tank) pressure-medoid anchoring & multi-pin bonus:
                // pull heavy shield tanks into the thickest enemy melee cluster instead of drifting onto lone flank duels.
                local myArmST = 0;
                try { myArmST = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head); } catch (eAST) {}
                local isSuperTankM = ::BGP.hasShield(_actor) && _actor.getHitpointsPct() >= 0.70 && myArmST >= 350
                    && (myMDefTank >= 30 || (myMDefTank >= 25 && _actor.getSkills().hasSkill("perk.underdog")));
                if (isSuperTankM)
                {
                    if (adjEnemies >= 2)
                        score += (adjEnemies >= 3) ? 18.0 : 12.0;
                    local meleeCntST = 0;
                    local sumDistST = 0.0;
                    foreach (feST in _info.Enemies)
                    {
                        if (feST == null || ::MSU.isNull(feST) || !feST.isAlive() || feST.isDying()
                            || feST.isArmedWithRangedWeapon() || feST.getMoraleState() == ::Const.MoraleState.Fleeing)
                            continue;
                        local ftST = feST.getTile();
                        if (ftST != null)
                        {
                            sumDistST += dest.getDistanceTo(ftST);
                            ++meleeCntST;
                        }
                    }
                    if (meleeCntST >= 3)
                    {
                        local avgD = sumDistST / meleeCntST.tofloat();
                        score += ::Math.maxf(-18.0, 14.0 - avgD * 4.5);
                    }
                }
                else if (adjEnemies >= 3)
                    score -= (adjEnemies - 2) * (isPres ? 3.5 : 8.5);
                foreach (sq in squishies)
                {
                    local sqDist = sq.getDistanceTo(ft);
                    if (dest.getDistanceTo(sq) <= 2 && dest.getDistanceTo(ft) < sqDist)
                    {
                        score += isPres ? 9.0 : 4.5;
                        break;
                    }
                }
                score += (dest.Level - ft.Level) * 6.0 + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "tank") * 0.65
                    - cost.ActionPointsRequired * 0.6;
                if (swSyn.KillZone && !swSyn.RescuingCrit) score -= 120.0;
                if (swSyn.ForwardScreen && !swSyn.HasAdjacentLethal) score -= 65.0;
                if (swSyn.FunnelPinOnly) score -= 65.0;
                if (isContestedHG) score += 38.0;
                if (score > bestScore)
                {
                    bestScore = score;
                    bestTile = dest;
                    // Only true Mentor-breach peels override early Spearwall (870); regular intercepts stay at 850.
                    bestUrgent = pinsChiefThreat || (!largeBattle && unengagedEliteSum >= 1.5);
                }
            }
        }
        if (bestTile != null)
            return { Tile = bestTile, Urgent = bestUrgent, Score = bestScore };

        // Secondary: if an unengaged Enemy Elite or Mentor-breacher is 3-5 tiles away,
        // step 1 tile into a blocking lane directly between that threat and our Mentor/fragiles with AP left for Shieldwall/Spearwall!
        if (moveAPBudget >= 2)
        {
            local laneThreat = null;
            local laneThreatScore = 0.0;
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0) continue;
                local dMe = myTile.getDistanceTo(ft);
                if (dMe < 3 || dMe > 5) continue;
                local es = this.enemyEliteScore(foe, _info);
                local breachCh = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3);
                local nearCh = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 5);
                // Always allow Mentor-breach lane-blocking even under enemy ranged fire; gate regular elite blocking as before.
                if (!breachCh && (_info.EnemyProjectileRanged >= 3.0 || _info.NoEnemyRanged)) continue;
                if (largeBattle && !nearCh) continue;
                if (es < 1.4 && !nearCh) continue;
                local sc = es * 10.0 + (breachCh ? 24.0 : (nearCh ? 12.0 : 0.0)) - dMe * 2.0;
                if (sc > laneThreatScore) { laneThreatScore = sc; laneThreat = foe; }
            }
            if (laneThreat != null)
            {
                local lft = laneThreat.getTile();
                local curDist = myTile.getDistanceTo(lft);
                local bestLaneTile = null;
                local bestLaneScore = 0.0;
                for (local d = 0; d < 6; ++d)
                {
                    if (!myTile.hasNextTile(d)) continue;
                    local step = myTile.getNextTile(d);
                    if (!step.IsEmpty || _behavior.hasNegativeTileEffect(step, _actor)) continue;
                    if (step.getDistanceTo(lft) >= curDist) continue;
                    if (this.isAlliedSpearwallKillZoneTile(_actor, step, _info) && !this.isRescuingCriticallyWoundedAllyAt(_actor, step, _info)) continue;
                    local stepContestedHG = this.isContestedForwardHighGroundForTank(_actor, step, myTile);
                    if (!navigator.findPath(myTile, step, settings, 0)) continue;
                    local effLaneBudget = stepContestedHG ? ap : moveAPBudget;
                    local cost = navigator.getCostForPath(_actor, settings, effLaneBudget, availFat);
                    if (!cost.IsComplete || cost.End == null || cost.End.ID != step.ID) continue;
                    if (!stepContestedHG && ap - cost.ActionPointsRequired < reserveAP) continue;
                    if (!stepContestedHG && reserveFat > 0 && availFat - cost.FatigueRequired < reserveFat) continue;
                    local adjAllies = 0;
                    for (local d2 = 0; d2 < 6; ++d2)
                    {
                        if (!step.hasNextTile(d2)) continue;
                        local nt = step.getNextTile(d2);
                        if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_actor) && nt.getEntity().getID() != _actor.getID())
                            ++adjAllies;
                    }
                    local ls = 10.0 + (curDist - step.getDistanceTo(lft)) * 6.0 + ::Math.min(2, adjAllies) * 4.0
                        + this.scoreTerrainAdvantage(_actor, step, myTile, _info.Enemies, "tank") * 0.7;
                    if (chiefTile != null && step.getDistanceTo(chiefTile) <= 4 && step.getDistanceTo(lft) < chiefTile.getDistanceTo(lft))
                        ls += 8.0;
                    local stepSyn = this.evaluateTileSpearwallAndTankSynergy(_actor, step, myTile, _info, ap - cost.ActionPointsRequired, availFat - cost.FatigueRequired, cost, this.cheapestMeleeSkill(_actor, true));
                    if (stepSyn.ForwardScreen && !stepSyn.HasAdjacentLethal) ls -= 65.0;
                    if (stepSyn.FunnelPinOnly) ls -= 65.0;
                    if (stepContestedHG) ls += 38.0;
                    if (ls > bestLaneScore) { bestLaneScore = ls; bestLaneTile = step; }
                }
                if (bestLaneTile != null)
                    return { Tile = bestLaneTile, Urgent = true, Score = bestLaneScore };
            }
        }
        return null;
    },

    // Dynamic safe melee routing for unshielded DPS: flank weaker/fragile/already-engaged enemies with allies,
    // avoid suicidal solo snow-dives into 3+ enemy convergence traps, and peel threats closing on Mentor.
    function findSmartDpsMeleeTile( _behavior, _actor, _info )
    {
        if (::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local atk = this.cheapestMeleeSkill(_actor, true);
        if (atk == null)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local minRange = atk.getMinRange();
        local maxRange = atk.getMaxRange();
        // Polearm / 2-tile weapons are already handled cleanly by autopilot_step_n_hit.
        if (maxRange >= 2)
            return null;
        // Already in melee attack range without moving.
        if (atk.isAffordable() && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;

        local hasTeamTank = false;
        local chiefTile = null;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (::BGP.hasShield(bro)) hasTeamTank = true;
            if (this.isCasterRole(bro)) chiefTile = bro.getTile();
        }
        if (!hasTeamTank)
        {
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && u.getFlags().has("undead"))
                {
                    hasTeamTank = true;
                    break;
                }
            }
        }

        local netSkill = _actor.getSkills().getSkillByID("actives.throw_net");
        local canUseNet = netSkill != null && !netSkill.isHidden() && netSkill.isUsable() && netSkill.isAffordable()
            && (::Autopilot.conf("nets") || ::Autopilot.conf("bgpAutoEquippedNet"));
        local isFragile = this.isFragileMelee(_actor);
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local seen = {};
        local bestTile = null;
        local bestScore = 0.0;
        local bestChiefPeel = false;
        local dpsCands = [];

        foreach (foe in _info.Enemies)
        {
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) > 4)
                continue;
            local fleeing = foe.getMoraleState() == ::Const.MoraleState.Fleeing;
            if ((_info.ActiveEnemies > 0 && fleeing) || this.isUnreachableFleeingTarget(_actor, foe, _info))
                continue;
            local foeElite = this.enemyEliteScore(foe, _info);
            local foeFragile = this.isFragileHighThreat(foe, _info);
            local foeEngaged = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0;
            local foeNearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3 && !fleeing);
            local foeBreachChief = (chiefTile != null && !fleeing && ft.getDistanceTo(chiefTile) <= 2 && this.isDangerousMeleeEnemy(foe));

            for (local dir = 0; dir < 6; ++dir)
            {
                if (!ft.hasNextTile(dir)) continue;
                local dest = ft.getNextTile(dir);
                if (!dest.IsEmpty || dest.ID == myTile.ID || (dest.ID in seen)) continue;
                seen[dest.ID] <- true;
                if (::Math.abs(dest.Level - ft.Level) > 1) continue;
                if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
                if (!atk.isUsableOn(ft, dest)) continue;
                if (this.isBadOpeningProtrusionOrDescent(_actor, dest, foe, _info)) continue;
                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID) continue;

                local apLeft = ap - cost.ActionPointsRequired;
                local fatLeft = availFat - cost.FatigueRequired;
                local eff = this.previewSkillCostsAfterMove(_actor, atk, cost);
                local canStrike = (apLeft >= eff.AP && fatLeft >= eff.Fat);
                local isLethalStrike = false;
                if (canStrike)
                {
                    try {
                        local hit = atk.getHitchance(foe);
                        local dmg = atk.getExpectedDamage(foe);
                        if (hit >= 40 && dmg.HitpointDamage + dmg.DirectDamage >= foe.getHitpoints())
                            isLethalStrike = true;
                    } catch (e) {}
                }

                // Critically wounded unshielded bro never re-enters melee unless securing a same-turn kill or fleeing cleanup.
                if (this.shouldWoundedRetreat(_actor, _info) && !fleeing && !isLethalStrike)
                    continue;
                // Hard anti-surround veto: never step into suicidal solo or 3+ surround pockets.
                if (!fleeing && this.isSuicidalDiveV2(_actor, dest, _info, apLeft, eff.AP))
                    continue;
                // High-ground discipline: never dive adjacent below uphill melee enemies unless executing a lethal kill or peeling Mentor.
                local urgentMentorPeel = (foeBreachChief && _actor.getHitpointsPct() >= 0.45);
                if (!fleeing && !isLethalStrike && !urgentMentorPeel && this.isUphillMeleeTrap(dest, _actor, _info).IsTrap)
                    continue;
                local swSyn = this.evaluateTileSpearwallAndTankSynergy(_actor, dest, myTile, _info, apLeft, fatLeft, cost, atk, foe, isLethalStrike);
                if (swSyn.KillZone && !swSyn.RescuingCrit)
                    continue;
                if (!fleeing && !urgentMentorPeel && !swSyn.RescuingCrit && swSyn.FunnelPinOnly)
                    continue;
                // Fragile bros must not burn all AP walking into melee with zero attack left (except healthy Mentor breach peel).
                if (isFragile && !canStrike && !fleeing && !urgentMentorPeel)
                    continue;

                // Never steal aggro of a full-HP Elite that our Shieldbearer/undead tank is already pinning while weaker foes live!
                local pinnedElite = this.isElitePinnedByTank(_actor, foe, _info) || this.hasAdjacentPinnedElite(_actor, dest, _info);
                if (pinnedElite && isFragile && _actor.getCurrentProperties().getMeleeDefense() < 18 && !isLethalStrike)
                    continue;

                local exp = this.evaluateTileExposure(_actor, dest, _info);
                // Gen 37: Enforce cohesive strike & anti-solo-dive discipline on ALL unshielded melee (both sturdy AND fragile!),
                // so Vigorous Assault / agile Duelists never leap solo (AdjAllies == 0) ahead of tanks & undead screens into early death!
                if (!fleeing)
                {
                    if (!canStrike && !urgentMentorPeel)
                        continue;
                    if (exp.AdjEnemies >= 3 || (exp.PotentialSurround >= (isFragile ? 3 : 4) && exp.AdjShieldAllies == 0 && !urgentMentorPeel && !isLethalStrike))
                        continue;
                    if (isFragile && exp.AdjEnemies >= 2 && exp.AdjShieldAllies == 0 && !urgentMentorPeel && !isLethalStrike)
                        continue;
                    if (exp.AdjAllies == 0 && !isLethalStrike && !foeNearChief && !urgentMentorPeel)
                        continue;
                    if (_actor.getIdealRange() >= 2 && !::BGP.hasShield(_actor) && !isLethalStrike && !urgentMentorPeel)
                    {
                        if (exp.AdjEnemies >= 1)
                            continue;
                        local exposedR2Dps = false;
                        if (::Time.getRound() <= 3 || !canStrike)
                        {
                            foreach (e2 in _info.Enemies)
                            {
                                if (e2.getMoraleState() == ::Const.MoraleState.Fleeing || e2.isTurnDone()) continue;
                                if (!this.isDangerousMeleeEnemy(e2)) continue;
                                local et2 = e2.getTile();
                                if (et2.getZoneOfControlCountOtherThan(e2.getAlliedFactions()) > 0) continue;
                                if (dest.getDistanceTo(et2) == 2 && ::Math.abs(dest.Level - et2.Level) <= 1
                                    && this.countScreenBlockersBetween(dest, _actor, et2).Blockers == 0)
                                {
                                    exposedR2Dps = true;
                                    break;
                                }
                            }
                        }
                        if (exposedR2Dps)
                            continue;
                    }
                }
                local score = 12.0;
                if (canStrike)
                {
                    score += 22.0 + (eff.Bonus ? 4.0 : 0.0);
                    if (isLethalStrike)
                        score += 18.0;
                }
                if (foeEngaged && !pinnedElite) score += 14.0;
                if (pinnedElite) score -= 28.0;
                if (foe.getSkills().hasSkill("effects.net") || foe.getCurrentProperties().IsStunned) score += 12.0;
                if (foeFragile) score += 11.0;
                if (!fleeing && foe.getHitpointsPct() <= 0.60) score += (0.65 - foe.getHitpointsPct()) * 16.0;
                if (foeBreachChief)
                {
                    score += 34.0;
                    if (dest.getDistanceTo(chiefTile) < ft.getDistanceTo(chiefTile))
                        score += 10.0;
                }
                else if (foeNearChief)
                {
                    score += 18.0;
                }
                // Discourage fragile unshielded DPS from solo-engaging full-HP unengaged elites when our tank/undead can pin them.
                if (isFragile && hasTeamTank && !foeEngaged && foeElite >= 1.5 && foe.getHitpointsPct() >= 0.70)
                    score -= 18.0;
                // Bonus if moving here also lets us throw our held net at an elite/high-threat target this turn.
                if (canUseNet && apLeft >= netSkill.getActionPointCost() && !fleeing && foeElite >= 1.2
                    && !foe.getSkills().hasSkill("effects.net") && !foe.getCurrentProperties().IsRooted)
                    score += 10.0;

                // Cohesion, anti-surround, enemy-aggro-selection EV, and terrain/elevation scoring.
                // Gen 42, 44 & 45: Account for enemy target selection at dest: penalize tiles that pull high expected damage
                // off a tank onto this unshielded DPS, and hard-reject R1-R2 convergence traps (PotentialSurround >= 3 on < 120 HP bros)
                // or fragile tiles where enemy focus-fire deals >= 48% HP!
                local aggroRisk = this.estimateTileAggroRisk(_actor, dest, _info, isLethalStrike ? foe.getID() : -1);
                if (!fleeing && !isLethalStrike && !urgentMentorPeel)
                {
                    if ((::Time.getRound() <= 2 || isFragile) && aggroRisk.ExpectedDmg >= _actor.getHitpoints() * 0.48)
                        continue;
                    if (::Time.getRound() <= 2 && (isFragile || _actor.getHitpointsMax() < 120) && exp.PotentialSurround >= 3)
                        continue;
                }
                score -= aggroRisk.ExpectedDmg * (isFragile ? 0.36 : 0.18);
                if (this.FeatureSwitches.G82LivingTactics && !::BGP.hasShield(_actor)
                    && _actor.getSkills().hasSkill("perk.dodge"))
                {
                    local freeAdj = 0;
                    local freeOrAlly = 0;
                    foreach (adj in this.tilesInRange(dest, 1, 1))
                    {
                        if (adj.IsEmpty || adj.ID == myTile.ID)
                        {
                            ++freeAdj;
                            ++freeOrAlly;
                        }
                        else if (adj.IsOccupiedByActor && adj.getEntity().isAlliedWith(_actor))
                        {
                            ++freeOrAlly;
                        }
                    }
                    if (exp.AdjEnemies >= 2)
                        score -= ::Math.min(2, ::Math.max(0, 3 - freeAdj)) * 12.0;
                    else if (freeOrAlly < 3)
                        score -= (3 - freeOrAlly) * 10.0;
                }
                if (aggroRisk.AggroPullCount > 0 && !isLethalStrike && !urgentMentorPeel)
                    score -= aggroRisk.AggroPullCount * (isFragile ? 11.0 : 5.5);
                if (aggroRisk.SafeDecoyCount > 0)
                    score += ::Math.min(2, aggroRisk.SafeDecoyCount) * 7.5;
                score += ::Math.min(2, exp.AdjAllies) * 10.0 + ::Math.min(2, exp.AdjShieldAllies) * 8.0 + ::Math.min(2, exp.NearAllies2) * 3.0;
                if (exp.PotentialSurround >= 3)
                    score -= (exp.PotentialSurround - 2) * 14.0;
                if (isFragile && exp.AdjEnemies >= 2)
                    score -= 12.0;
                score += (dest.Level - ft.Level) * 7.5 + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "dps") * 0.65
                    - cost.ActionPointsRequired * 0.8;
                if (swSyn.ForwardScreen && !swSyn.HasAdjacentLethal) score -= 65.0;
                if (swSyn.FunnelPinOnly) score -= 65.0;

                local nSwDps = canStrike ? ::Math.min(2, ::Math.max(1, apLeft / ::Math.max(1, eff.AP))) : 0;
                dpsCands.push({ Tile = dest, Target = foe, Swings = nSwDps, Score = score, ChiefPeel = urgentMentorPeel });
                if (score > bestScore)
                {
                    bestScore = score;
                    bestTile = dest;
                    bestChiefPeel = urgentMentorPeel;
                }
            }
        }
        if (bestTile != null && !F.Rollout.ServerOnline && ::Autopilot.conf("bgpMicroRollout") && !_actor.getFlags().has("zombie_minion") && dpsCands.len() >= 2)
        {
            try {
                dpsCands.sort(@(a, b) b.Score <=> a.Score);
                local topSw0 = dpsCands[0].Swings;
                local top4 = [];
                foreach (cp in dpsCands)
                {
                    if (top4.len() >= 4) break;
                    if (cp.Score >= dpsCands[0].Score - 10.0 && (topSw0 == 0 || cp.Swings >= 1))
                        top4.push(cp);
                }
                if (top4.len() >= 2)
                {
                    local evs = [];
                    local sumEV = 0.0;
                    foreach (cp in top4)
                    {
                        local ev = this.evaluateMicroRollout(_actor, cp.Tile, cp.Target, atk, cp.Swings);
                        evs.push(ev);
                        sumEV += ev;
                    }
                    local meanEV = sumEV / top4.len().tofloat();
                    local bestComb = -99999.0;
                    for (local i = 0; i < top4.len(); ++i)
                    {
                        local comb = top4[i].Score + ::Math.maxf(-8.0, ::Math.minf(10.0, (evs[i] - meanEV) * 0.14));
                        if (comb > bestComb)
                        {
                            bestComb = comb;
                            bestTile = top4[i].Tile;
                            bestChiefPeel = top4[i].ChiefPeel;
                        }
                    }
                }
            } catch (e) {}
        }
        return bestTile != null ? { Tile = bestTile, ChiefPeel = bestChiefPeel } : null;
    },

    // Detect active Reforged `perk.inspiring_presence` (+3 AP at adjacent ally turn start).
    function hasActiveInspiringPresence( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return false;
        local sks = _actor.getSkills();
        if (sks == null)
            return false;
        local ipSk = sks.getSkillByID("perk.inspiring_presence");
        if (ipSk == null)
            return false;
        try { if (("isEnabled" in ipSk) && ipSk.isEnabled()) return true; } catch (eIP1) {}
        try { if (("m" in ipSk) && ipSk.m != null && ("IsForceEnabled" in ipSk.m) && ipSk.m.IsForceEnabled) return true; } catch (eIP2) {}
        try {
            local mh = _actor.getMainhandItem();
            if (mh != null && ("getID" in mh))
            {
                local mhid = mh.getID();
                if ((mhid.find("banner") != null || mhid.find("standard") != null) && mhid.find("pale_battle_standard") == null)
                    return true;
            }
        } catch (eIP3) {}
        return false;
    },

    function isBannermanOrInspirer( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (this.hasActiveInspiringPresence(_actor))
            return true;
        local sks = _actor.getSkills();
        if (sks != null && sks.hasSkill("actives.rally_the_troops"))
            return true;
        try {
            local mh = _actor.getMainhandItem();
            if (mh != null && ("getID" in mh))
            {
                local mhid = mh.getID();
                if ((mhid.find("banner") != null || mhid.find("standard") != null) && mhid.find("pale_battle_standard") == null)
                    return true;
            }
        } catch (eBnI) {}
        return false;
    },

    // Evaluate Reforged `perk.inspiring_presence` (+3 AP) teammate adjacency at `_tile` (all 6 neighbors,
    // including Row-2 ranged/polearm allies next to engaged frontliners, excluding allies already covered by another inspirer).
    function evaluateBannerInspiringPocket( _actor, _tile, _info )
    {
        local ret = { Inspired = 0, NearContact = 0, AdjAllies = 0, Score = 0.0 };
        if (_actor == null || _tile == null)
            return ret;
        local myID = _actor.getID();
        local myFac = _actor.getFaction();
        local inspActive = this.hasActiveInspiringPresence(_actor);
        local tileHasAdjHostile = function( _t0 )
        {
            if (_t0 == null) return false;
            for (local d0 = 0; d0 < 6; ++d0)
            {
                if (!_t0.hasNextTile(d0)) continue;
                local nb0 = _t0.getNextTile(d0);
                if (!nb0.IsOccupiedByActor) continue;
                local h0 = nb0.getEntity();
                if (h0 != null && !::MSU.isNull(h0) && h0.isAlive() && !h0.isDying() && !h0.isAlliedWith(_actor))
                    return true;
            }
            return false;
        };
        local selfAdjHostile = tileHasAdjHostile(_tile);
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nb = _tile.getNextTile(d);
            if (!nb.IsOccupiedByActor) continue;
            local occ = nb.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.getID() == myID) continue;
            if (!occ.isAlliedWith(_actor)) continue;
            if (occ.getMoraleState() == ::Const.MoraleState.Fleeing || occ.getCurrentProperties().IsStunned) continue;
            ++ret.AdjAllies;
            local sameFac = (occ.getFaction() == myFac);
            local occTile = occ.getTile();
            local alreadyCovered = false;
            local occHasHostile = tileHasAdjHostile(occTile);
            local occAdjAllyHasHostile = (sameFac && selfAdjHostile);
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!occTile.hasNextTile(d2)) continue;
                local nb2 = occTile.getNextTile(d2);
                if (!nb2.IsOccupiedByActor) continue;
                local oth = nb2.getEntity();
                if (oth == null || ::MSU.isNull(oth) || !oth.isAlive() || oth.isDying()) continue;
                local othID = oth.getID();
                if (othID == myID || othID == occ.getID()) continue;
                if (oth.getFaction() == occ.getFaction())
                {
                    if (!alreadyCovered && this.hasActiveInspiringPresence(oth))
                        alreadyCovered = true;
                    if (!occAdjAllyHasHostile && tileHasAdjHostile(oth.getTile()))
                        occAdjAllyHasHostile = true;
                }
            }
            local qualifies = occHasHostile || occAdjAllyHasHostile;
            local nearFoeD = 99;
            if (_info != null && ("Enemies" in _info) && _info.Enemies != null)
            {
                foreach (fe in _info.Enemies)
                {
                    if (fe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local fd = occTile.getDistanceTo(fe.getTile());
                    if (fd < nearFoeD) nearFoeD = fd;
                }
            }
            if (inspActive && sameFac && !alreadyCovered)
            {
                if (qualifies)
                {
                    ++ret.Inspired;
                    ret.Score += (this.isRangedRole(occ) ? 9.5 : 11.0);
                    try { if (!occ.isTurnDone()) ret.Score += 1.5; } catch (eTD) {}
                }
                else if (nearFoeD <= 2)
                {
                    ++ret.NearContact;
                    ret.Score += 3.0;
                }
                else
                {
                    ret.Score += 1.0;
                }
            }
            else if (qualifies)
            {
                ret.Score += 2.5;
            }
            else
            {
                ret.Score += 1.0;
            }
        }
        return ret;
    },

    // Gen 38: Row-2 safe positioning for 2-tile polearms (Halberd / Billhook / Polehammer / Voulge / Warscythe / Ancient Pike)
    // when no same-turn step-and-hit or Reap is available: advance cleanly to Row-2 behind allied Shieldbearers/frontline
    // (dist 2-3 from live enemies, zoc == 0 to avoid Reforged rf_polearm_adjacency -10% malus, screened from unengaged melee)
    // instead of idling with 6-9 AP or flanking solo like a Wolfrider!
    function findSmartPolearmTile( _behavior, _actor, _info )
    {
        if (::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        if (_actor.getIdealRange() < 2 || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 2)
            return null;
        // Never compete with an immediate standing or same-turn 2-tile attack!
        local atk = this.cheapestMeleeSkill(_actor, true);
        if (atk != null && atk.isAffordable() && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;
        if (this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return null;

        local curMeleeDist = 99;
        local nearestFoeTile = null;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < curMeleeDist) { curMeleeDist = d; nearestFoeTile = ft; }
        }
        if (nearestFoeTile == null)
            return null;
        local isBanInsp = this.isBannermanOrInspirer(_actor);
        local curInsp = isBanInsp ? this.evaluateBannerInspiringPocket(_actor, myTile, _info) : null;
        local curScreen = this.countScreenBlockersBetween(myTile, _actor, nearestFoeTile);
        local curAoERisk = this.evaluateEnemyAoEReach2Risk(_actor, myTile, _info);
        local alreadySettledRow2 = (curMeleeDist == 2 && curScreen.Blockers > 0 && curAoERisk < 30.0 && !myTile.IsBadTerrain && !_behavior.hasNegativeTileEffect(myTile, _actor));
        local leftoverAPNear = (ap < _actor.getActionPointsMax() && curMeleeDist <= 3);
        // Gen 44: Non-banner polearms never burn leftover AP double-moving near Row-2 or leave a settled Row-2 pocket.
        // Active Bannerman / Inspiring Presence bearers MAY spend leftover 2..=4 AP strictly to tuck into a dz==0, dist==2
        // pocket that touches MORE qualifying +3 AP allies; if already on the max-ally pocket, return null (hold steady)!
        local requireInspireGain = false;
        if (leftoverAPNear || alreadySettledRow2)
        {
            if (!isBanInsp)
                return null;
            requireInspireGain = true;
        }

        local maxMoveAP = (curMeleeDist == 3 && ap >= 7) ? 3 : ::Math.min(ap, 6);
        local maxRange = maxMoveAP >= 4 ? 2 : 1;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxRange);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (this.isAlliedSpearwallKillZoneTile(_actor, dest, _info) && !this.isRescuingCriticallyWoundedAllyAt(_actor, dest, _info)) continue;

            local newDist = 99;
            local destNearestFoe = null;
            local foesAt2 = 0;
            local unengagedMeleesAt2 = 0;
            local unactedUnengMeleesAt2 = 0;
            local myInitP = 0;
            try { myInitP = _actor.getInitiative(); } catch (eIP) {}
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = dest.getDistanceTo(ft);
                if (d < newDist) { newDist = d; destNearestFoe = ft; }
                if (d == 2 && ::Math.abs(dest.Level - ft.Level) <= 1)
                {
                    ++foesAt2;
                    if (this.isDangerousMeleeEnemy(foe) && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    {
                        ++unengagedMeleesAt2;
                        local fInitP = 0;
                        try { fInitP = foe.getInitiative(); } catch (eFIP) {}
                        if (!foe.isTurnDone() || fInitP > myInitP)
                        {
                            if (this.countScreenBlockersBetween(dest, _actor, ft).Blockers == 0)
                                ++unactedUnengMeleesAt2;
                        }
                    }
                }
            }
            if (newDist <= 1 || destNearestFoe == null) continue;
            local dstInsp = isBanInsp ? this.evaluateBannerInspiringPocket(_actor, dest, _info) : null;
            if (requireInspireGain)
            {
                if (newDist > 2 || dstInsp == null || dstInsp.Inspired <= curInsp.Inspired)
                    continue;
            }
            else if (isBanInsp && curMeleeDist == 2 && curAoERisk < 30.0 && !myTile.IsBadTerrain && dstInsp != null && dstInsp.Inspired < curInsp.Inspired)
            {
                continue;
            }
            // Require meaningful forward progress toward Row-2 (dist 2-3), high ground / screen, +3 AP pocket upgrade, or dodging an active enemy Split/Reap ray.
            local dstAoERisk = this.evaluateEnemyAoEReach2Risk(_actor, dest, _info);
            local dodgesAoE = (curAoERisk >= 30.0 && newDist == 2 && dstAoERisk + 20.0 <= curAoERisk);
            local improvedDist = (curMeleeDist > 3 && newDist < curMeleeDist) || (curMeleeDist == 3 && newDist == 2);
            local improvedPos = (newDist <= 3 && (dest.Level > myTile.Level || (curScreen.Blockers == 0 && this.countScreenBlockersBetween(dest, _actor, destNearestFoe).Blockers > 0)));
            local improvedInsp = (isBanInsp && newDist <= 2 && dstInsp != null && curInsp != null && dstInsp.Inspired > curInsp.Inspired);
            if (!improvedDist && !improvedPos && !dodgesAoE && !improvedInsp)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            // Never park a 2-tile polearm isolated on a flank or exposed in front of unengaged melee killers without allied screen!
            if (exp.AdjAllies == 0 && exp.NearAllies2 < 2) continue;
            local scr = this.countScreenBlockersBetween(dest, _actor, destNearestFoe);
            if (newDist == 2 && (unactedUnengMeleesAt2 >= 1 || (unengagedMeleesAt2 >= 1 && scr.Blockers == 0 && exp.AdjShieldAllies == 0)))
                continue;
            local uphillChk = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphillChk.IsTrap || uphillChk.PolearmTrap)
                continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local sc = 10.0;
            if (newDist == 2) sc += 22.0 + ::Math.min(3, foesAt2) * 5.0;
            else if (newDist == 3) sc += 14.0 + ::Math.max(0, curMeleeDist - newDist) * 8.0;
            else sc += ::Math.max(0, curMeleeDist - newDist) * 10.0;
            if (scr.Blockers > 0) sc += 16.0 + (scr.Strong > 0 ? 6.0 : 0.0);
            if (isBanInsp && dstInsp != null)
                sc += ::Math.min(2, exp.AdjShieldAllies) * 6.0 + dstInsp.Score;
            else
                sc += ::Math.min(2, exp.AdjShieldAllies) * 9.0 + ::Math.min(2, exp.AdjAllies) * 5.0;
            if (exp.Polearms2 >= 1 && scr.Blockers == 0) sc -= 8.0;
            if (unengagedMeleesAt2 >= 1) sc -= unengagedMeleesAt2 * 6.0;
            if (dodgesAoE) sc += 24.0;
            sc -= dstAoERisk * 0.85;
            sc += (dest.Level - destNearestFoe.Level) * 6.0 + (dest.Level - myTile.Level) * 4.0
                - (dest.IsBadTerrain ? 6.0 : 0.0) - cost.ActionPointsRequired * 0.7;
            if (this.isPreSpearwallForwardScreenTile(_actor, dest, _info))
                sc -= 65.0;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Cohesive R1-R2 advance against hybrid heavy-ranged + strong-melee armies (e.g. Nomad mega-camps, Southern/Noble stacks):
    // Shieldbearers advance 1-2 tiles together keeping full Shieldwall AP/Fat; unshielded melee step 1-2 tiles right behind/beside them
    // with ranged cover instead of scattering 4 tiles ahead into Executioners/Desert Devils/Halberdiers!
    function findCohesiveAdvanceTile( _behavior, _actor, _info )
    {
        if (::Time.getRound() > 2 || !_info.HybridRangedHeavyMelee || _info.HoldLine)
            return null;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk != null && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;
        // Never pass up a real same-turn step-and-attack (e.g. R2 2-tile polearms or counter-strikers).
        if (this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return null;

        local isShield = ::BGP.hasShield(_actor);
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        local reserveFat = 0;
        if (isShield)
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
            {
                reserveAP = sw.getActionPointCost();
                reserveFat = sw.getFatigueCost();
            }
        }
        local moveAPBudget = isShield ? (ap - reserveAP) : ::Math.min(ap, 4);
        if (moveAPBudget < 2)
            return null;

        local curEnemyDist = 99;
        local nearestFoeTile = null;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < curEnemyDist) { curEnemyDist = d; nearestFoeTile = ft; }
        }
        if (nearestFoeTile == null || curEnemyDist <= 2)
            return null;

        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, 2);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local isContestedHG = this.isContestedForwardHighGroundForTank(_actor, dest, myTile);
            local dZoc = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
            if (!isShield && dZoc > 0) continue;
            if (isShield && dZoc > (isContestedHG ? 2 : 1)) continue;

            local newEnemyDist = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local d = dest.getDistanceTo(foe.getTile());
                if (d < newEnemyDist) newEnemyDist = d;
            }
            local climbs = dest.Level > myTile.Level;
            if (newEnemyDist >= curEnemyDist && !(climbs && newEnemyDist == curEnemyDist))
                continue;
            // Unshielded melee never step within 2 tiles of unengaged dangerous melee killers on opening R1-R2 without striking!
            local newMeleeDist = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
            if (!isShield && newMeleeDist <= 2)
                continue;
            local isReach2Adv = (!isShield && _actor.getIdealRange() >= 2);
            if (isReach2Adv && _info.EngagedBrothers == 0 && newMeleeDist < curEnemyDist)
            {
                local nF1Adv = 0;
                local f1MinAdv = 99;
                local scrAdv = false;
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    if (!(::BGP.hasShield(bro) || bro.getIdealRange() <= 1)) continue;
                    ++nF1Adv;
                    local bt = bro.getTile();
                    local bd = this.nearestDangerousMeleeDistAt(bt, _info.Enemies);
                    if (bd < f1MinAdv) f1MinAdv = bd;
                    if (dest.getDistanceTo(bt) == 1 && bd < newMeleeDist) scrAdv = true;
                }
                if (nF1Adv >= 2 && !scrAdv && newMeleeDist <= f1MinAdv)
                    continue;
            }
            // High-ground discipline: never park cohesive advance below uphill melee or inside uphill polearm reach.
            local uphillAdv = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphillAdv.IsTrap || uphillAdv.PolearmTrap)
                continue;

            local effBudget = isContestedHG ? ap : moveAPBudget;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, effBudget, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > 2 || cost.ActionPointsRequired > effBudget)
                continue;
            if (isShield && !isContestedHG && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            if (exp.AdjAllies == 0 && exp.NearAllies2 < 2)
                continue;
            local swSyn = this.evaluateTileSpearwallAndTankSynergy(_actor, dest, myTile, _info, ap - cost.ActionPointsRequired, availFat - cost.FatigueRequired, cost, atk);
            if (swSyn.KillZone && !swSyn.RescuingCrit)
                continue;

            local sc = (curEnemyDist - newEnemyDist) * 14.0
                + ::Math.min(2, exp.AdjAllies) * 10.0
                + ::Math.min(2, exp.AdjShieldAllies) * (isShield ? 8.0 : 12.0)
                + ::Math.min(3, exp.NearAllies2) * 3.5
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, isShield ? "tank" : "dps") * 0.75
                - cost.ActionPointsRequired * 0.5;
            if (swSyn.ForwardScreen && !swSyn.HasAdjacentLethal) sc -= 65.0;
            if (swSyn.FunnelPinOnly) sc -= 65.0;
            if (isContestedHG) sc += 38.0;
            if (isShield)
            {
                if (exp.AdjEnemies >= 2) sc -= 18.0;
                if (chiefTile != null && dest.getDistanceTo(chiefTile) <= 4 && dest.getDistanceTo(nearestFoeTile) < chiefTile.getDistanceTo(nearestFoeTile))
                    sc += 8.0;
            }
            else
            {
                if (this.hasRangedCoverAt(dest, _actor, _info.Enemies, 8))
                    sc += 10.0;
                if (exp.Polearms2 >= 1 && exp.AdjShieldAllies == 0)
                    sc -= 10.0;
            }
            if (sc > bestScore) { bestScore = sc; bestTile = dest; }
        }
        return bestTile;
    },

    // Gen 70 (P5v2): Pure O(1) one-shot-safe 1-tile pre-surround step for 2-tile polearms when net hitchance strictly increases.
    // Strictly zero getHitchance / getExpectedDamage calls and zero getHostilesNum()!
    function findReach2PreSurroundTile( _behavior, _actor, _info )
    {
        if (!this.FeatureSwitches.G70Reach2PreSurround || _actor == null || _info == null)
            return null;
        if (this.isStepOverBudget65(_actor))
            return null;
        if (_actor.getFaction() != ::Const.Faction.Player || ::BGP.hasShield(_actor)
            || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        if (_actor.getIdealRange() < 2 || _actor.getCurrentProperties().IsRooted || _actor.getHitpointsPct() < 0.60)
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;

        local priSk = this.cheapestMeleeSkill(_actor, false);
        if (priSk == null || priSk.m.IsAOE || priSk.getMinRange() > 1 || priSk.getMaxRange() < 2)
            return null;

        // Strictly forbid unmastered close-quarters (-15 MSk at dist==1) polearm weapons
        local pid = priSk.getID();
        local aSkills = _actor.getSkills();
        if ((pid == "actives.rf_flail_pole" || pid == "actives.rf_lash_pole") && !aSkills.hasSkill("perk.mastery.flail"))
            return null;
        if (pid == "actives.rf_voulge_cleave" && !aSkills.hasSkill("perk.mastery.cleaver"))
            return null;
        if ((pid == "actives.impale" || pid == "actives.strike" || pid == "actives.rupture"
            || pid == "actives.reap" || pid == "actives.rf_gouge") && !aSkills.hasSkill("perk.mastery.polearm"))
            return null;

        local _t0 = ::Time.getExactTime();

        // Fast dist-2 pre-filter BEFORE doing any skill/Reap checks!
        local dist2Foes = [];
        foreach (foe in _info.Enemies)
            if (myTile.getDistanceTo(foe.getTile()) == 2) dist2Foes.push(foe);
        if (dist2Foes.len() == 0)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        // Pure O(1) immediate zero-FF multi-target Reap guard from myTile (ZERO pathfinder / ZERO AoE EV calls!)
        local reapSk = aSkills.getSkillByID("actives.reap");
        if (reapSk != null && !reapSk.isHidden() && reapSk.isUsable() && reapSk.isAffordable() && dist2Foes.len() >= 2)
        {
            local reapMaxLvl = 1;
            try { reapMaxLvl = reapSk.m.MaxLevelDifference; } catch (e) {}
            foreach (rf in dist2Foes)
            {
                local rft = rf.getTile();
                if (::Math.abs(myTile.Level - rft.Level) > reapMaxLvl) continue;
                local hE = 1, hA = 0;
                for (local dr = 0; dr < 6; ++dr)
                {
                    if (!rft.hasNextTile(dr)) continue;
                    local rnt = rft.getNextTile(dr);
                    if (rnt.getDistanceTo(myTile) != 2 || !rnt.IsOccupiedByActor) continue;
                    local ro = rnt.getEntity();
                    if (ro == null || ::MSU.isNull(ro) || !ro.isAlive() || ro.getID() == _actor.getID()) continue;
                    if (ro.isAlliedWith(_actor)) ++hA;
                    else ++hE;
                }
                if (hE >= 2 && hA == 0)
                {
                    this.addStepNetElapsed(_actor, _t0);
                    return null;
                }
            }
        }

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFlags().has("undead") ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
        local priAP = priSk.getActionPointCost();
        local nHere = ap / ::Math.max(1, priAP);
        if (nHere <= 0)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        local isEndgameOrCrush = _info.IsCrushing || _info.ActiveEnemies <= 5;
        local myLvl = myTile.Level;
        local cp = _actor.getCurrentProperties();
        local mskEff = cp.getMeleeSkill();
        local survBuf = _actor.getHitpoints().tofloat() + 0.60 * _actor.getArmor(::Const.BodyPart.Body).tofloat();
        local myHP = _actor.getHitpoints().tofloat();
        local maxLvlDiff = 1;
        try { maxLvlDiff = priSk.m.MaxLevelDifference; } catch (e) {}
        local maxTrav = 1;
        try { maxTrav = _actor.getMaxTraversibleLevels(); } catch (e) {}

        local mySurrB = 5.0;
        local myReach = 2;
        local myAffReach = true;
        local myBonusRA = 0;
        try { mySurrB = cp.SurroundedBonus * cp.SurroundedBonusMult; } catch (e) {}
        try { myReach = cp.getReach(); } catch (e) {}
        try { myAffReach = cp.IsAffectedByReach; } catch (e) {}
        try { myBonusRA = cp.BonusPerReachAdvantage; } catch (e) {}

        local activeE = [];
        foreach (foe in _info.Enemies)
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing) activeE.push(foe);

        local effOneTile = this.previewSkillCostsAfterMove(_actor, priSk, { Tiles = 1 });
        local bestDest = null;
        local bestSc = 0.0;

        foreach (foe in dist2Foes)
        {
            local ft = foe.getTile();
            local eLvl = ft.Level;
            if (::Math.abs(myLvl - eLvl) > maxLvlDiff) continue;
            local fSkills = foe.getSkills();
            if (fSkills.hasSkill("effects.spearwall") || fSkills.hasSkill("effects.riposte")) continue;

            local adjAOnE = 0;
            for (local dE = 0; dE < 6; ++dE)
            {
                if (!ft.hasNextTile(dE)) continue;
                local nbE = ft.getNextTile(dE);
                if (nbE.IsOccupiedByActor && ::Math.abs(nbE.Level - eLvl) <= 1)
                {
                    local oa = nbE.getEntity();
                    if (oa != null && !::MSU.isNull(oa) && oa.isAlive() && oa.isAlliedWith(_actor) && oa.getID() != _actor.getID())
                        ++adjAOnE;
                }
            }
            local eCp = foe.getCurrentProperties();
            local eSurrD = 0.0;
            try { eSurrD = eCp.SurroundedDefense.tofloat(); } catch (e) {}
            local surrGain = (adjAOnE >= 1 && !fSkills.hasSkill("perk.underdog"))
                ? ::Math.max(0, ::Math.round(mySurrB - eSurrD).tointeger())
                : 0;

            local reachUnlock = 0;
            local eAffReach = true;
            try { eAffReach = eCp.IsAffectedByReach; } catch (e) {}
            if (myAffReach && eAffReach)
            {
                local reachBlockedHere = false;
                for (local dR = 0; dR < 6; ++dR)
                {
                    if (!myTile.hasNextTile(dR)) continue;
                    local nbR = myTile.getNextTile(dR);
                    if (nbR.getDistanceTo(ft) == 1 && nbR.IsOccupiedByActor)
                    {
                        reachBlockedHere = true;
                        break;
                    }
                }
                if (reachBlockedHere)
                {
                    local eReach = 2, eDefRI = 0;
                    try { eReach = eCp.getReach(); } catch (e) {}
                    try { eDefRI = eCp.DefensiveReachIgnore; } catch (e) {}
                    local rdiff = myReach - eReach;
                    if (rdiff > 0)
                    {
                        rdiff = ::Math.max(0, rdiff - eDefRI);
                        if (rdiff > 0)
                        {
                            local rBon = 0;
                            for (local ir = 0; ir < rdiff; ++ir)
                                rBon += ::Math.max(1, 5 - ir);
                            reachUnlock = rBon + rdiff * myBonusRA;
                        }
                    }
                }
            }

            local lvlHere = myLvl > eLvl ? 10 : (eLvl > myLvl ? -10 * (eLvl - myLvl) : 0);
            local eMain = foe.getMainhandItem();
            local eDmgRaw = 45.0;
            local eIs2H = false;
            if (eMain != null)
            {
                try { eDmgRaw = eMain.getRegularDamageMax().tofloat(); } catch (e) {
                    try { eDmgRaw = eMain.m.RegularDamageMax.tofloat(); } catch (e2) { eDmgRaw = 45.0; }
                }
                try { eIs2H = (eMain.getBlockedSlotType() == ::Const.ItemSlot.Offhand) && !foe.isArmedWithRangedWeapon(); } catch (e) {}
            }
            else
            {
                try { eDmgRaw = eCp.DamageRegularMax.tofloat(); } catch (e) { eDmgRaw = 45.0; }
            }
            local eMaxDmg = eDmgRaw * (eIs2H ? 1.25 : 1.0) * (fSkills.hasSkill("racial.champion") ? 1.20 : 1.0);

            for (local dM = 0; dM < 6; ++dM)
            {
                if (!myTile.hasNextTile(dM)) continue;
                local dest = myTile.getNextTile(dM);
                if (!dest.IsEmpty || dest.getDistanceTo(ft) != 1 || dest.IsBadTerrain) continue;
                if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
                local dLvl = dest.Level;
                if (dLvl < myLvl || ::Math.abs(dLvl - myLvl) > maxTrav || ::Math.abs(dLvl - eLvl) > maxLvlDiff) continue;

                // Pure O(1) 1-tile step AP/Fatigue + post-move attack cost check (ZERO navigator.findPath calls!)
                local stCost = this.stepMoveCostO1(_actor, myTile, dest);
                local apLeft = ap - stCost.AP;
                local fatLeft = availFat - stCost.Fat;
                if (apLeft < effOneTile.AP || fatLeft < effOneTile.Fat) continue;
                if ((apLeft / ::Math.max(1, effOneTile.AP)) < nHere) continue;

                local dz = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
                if (dz > 1) continue;
                if (dz == 1)
                {
                    if (!isEndgameOrCrush || fSkills.hasSkill("actives.throw_dirt")) continue;
                    // Verify sole ZoC holder is `foe` itself
                    local onlyEZoC = true;
                    for (local dZ = 0; dZ < 6; ++dZ)
                    {
                        if (!dest.hasNextTile(dZ)) continue;
                        local nbZ = dest.getNextTile(dZ);
                        if (nbZ.IsOccupiedByActor && ::Math.abs(nbZ.Level - dLvl) <= 1)
                        {
                            local oz = nbZ.getEntity();
                            if (oz != null && !::MSU.isNull(oz) && oz.isAlive() && !oz.isAlliedWith(_actor) && oz.getID() != foe.getID())
                            {
                                local hasZ = false;
                                try { hasZ = oz.hasZoneOfControl(); } catch (e) { hasZ = !oz.isArmedWithRangedWeapon(); }
                                if (hasZ) { onlyEZoC = false; break; }
                            }
                        }
                    }
                    if (!onlyEZoC) continue;
                    if (survBuf < eMaxDmg * 1.75 || myHP < eMaxDmg * 0.80) continue;

                    local thirdThreat = false;
                    foreach (oe in activeE)
                    {
                        if (oe.getID() == foe.getID() || oe.isArmedWithRangedWeapon() || oe.getCurrentProperties().IsStunned)
                            continue;
                        local oet = oe.getTile();
                        if (oet.getZoneOfControlCountOtherThan(oe.getAlliedFactions()) == 0 && dest.getDistanceTo(oet) <= 2)
                        {
                            thirdThreat = true;
                            break;
                        }
                    }
                    if (thirdThreat) continue;
                }

                local lvlDest = dLvl > eLvl ? 10 : (eLvl > dLvl ? -10 * (eLvl - dLvl) : 0);
                local lvlDelta = lvlDest - lvlHere;
                local adjMalus = dz > 0 ? ::Math.round(mskEff * 0.10).tointeger() : 0;
                local netHitDelta = lvlDelta + surrGain + reachUnlock - adjMalus;
                if (netHitDelta <= 0) continue;

                local swSyn = this.evaluateTileSpearwallAndTankSynergy(_actor, dest, myTile, _info, apLeft, fatLeft, { Tiles = 1, ActionPointsRequired = stCost.AP, FatigueRequired = stCost.Fat }, priSk, foe, false);
                if (swSyn.KillZone && !swSyn.RescuingCrit) continue;

                local adjADest = 0;
                for (local dA = 0; dA < 6; ++dA)
                {
                    if (!dest.hasNextTile(dA)) continue;
                    local nbA = dest.getNextTile(dA);
                    if (nbA.IsOccupiedByActor)
                    {
                        local oa2 = nbA.getEntity();
                        if (oa2 != null && !::MSU.isNull(oa2) && oa2.isAlive() && oa2.isAlliedWith(_actor) && oa2.getID() != _actor.getID())
                            ++adjADest;
                    }
                }
                local sc = netHitDelta.tofloat() * 2.0 + (dz == 0 ? 3.0 : 0.0)
                    + ::Math.min(2, adjADest).tofloat() * 1.5 - stCost.AP.tofloat() * 0.5;
                if (swSyn.ForwardScreen && !swSyn.HasAdjacentLethal) sc -= 65.0;
                if (dz > 0 && swSyn.FunnelPinOnly) sc -= 65.0;
                if (sc > bestSc)
                {
                    bestSc = sc;
                    bestDest = dest;
                }
            }
        }
        this.addStepNetElapsed(_actor, _t0);
        return bestDest;
    },

    // Gen 91 Step 0.1: True iff stepping onto _destTile directly screens/peels an engaged ally below 35% HP.
    function isRescuingCriticallyWoundedAllyAt( _actor, _destTile, _info )
    {
        if (_actor == null || _destTile == null || _info == null)
            return false;
        local myID = _actor.getID();
        for (local d = 0; d < 6; ++d)
        {
            if (!_destTile.hasNextTile(d)) continue;
            local nt = _destTile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _destTile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.getID() == myID)
                continue;
            if (occ.isAlliedWith(_actor))
            {
                if (occ.getMoraleState() != ::Const.MoraleState.Fleeing
                    && occ.getHitpointsPct() < 0.35
                    && nt.getZoneOfControlCountOtherThan(occ.getAlliedFactions()) > 0)
                    return true;
            }
            else if (occ.getMoraleState() != ::Const.MoraleState.Fleeing)
            {
                for (local d2 = 0; d2 < 6; ++d2)
                {
                    if (!nt.hasNextTile(d2)) continue;
                    local nb2 = nt.getNextTile(d2);
                    if (!nb2.IsOccupiedByActor || ::Math.abs(nb2.Level - nt.Level) > 1) continue;
                    local al = nb2.getEntity();
                    if (al != null && !::MSU.isNull(al) && al.isAlive() && !al.isDying()
                        && al.getID() != myID && al.isAlliedWith(_actor)
                        && al.getMoraleState() != ::Const.MoraleState.Fleeing
                        && al.getHitpointsPct() < 0.35)
                        return true;
                }
            }
        }
        return false;
    },

    // Check whether _actor has an immediate lethal kill at _destTile after moving with (_apAfter, _fatAfter).
    function hasImmediateLethalAtTile( _actor, _destTile, _apAfter, _fatAfter, _moveCost = null, _atkSkill = null, _targetFoe = null, _knownLethal = false )
    {
        if (_knownLethal)
            return true;
        if (_actor == null || _destTile == null || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        local atk = _atkSkill != null ? _atkSkill : this.cheapestMeleeSkill(_actor, true);
        if (atk == null)
            return false;
        local reqAP = atk.getActionPointCost();
        local reqFat = atk.getFatigueCost();
        if (_moveCost != null)
        {
            local eff = this.previewSkillCostsAfterMove(_actor, atk, _moveCost);
            reqAP = eff.AP;
            reqFat = eff.Fat;
        }
        local isUd = _actor.getFlags().has("undead");
        if (_apAfter < reqAP || (!isUd && _fatAfter < reqFat))
            return false;
        local minR = atk.getMinRange();
        local maxR = atk.getMaxRange();
        local self = this;
        local checkLethalOn = function( foe ) {
            if (!self.isLivePlacedActor(foe) || foe.isAlliedWith(_actor))
                return false;
            local ft = foe.getTile();
            local df = _destTile.getDistanceTo(ft);
            if (df < minR || df > maxR || !atk.isUsableOn(ft, _destTile))
                return false;
            try {
                local hit = atk.getHitchance(foe);
                local dmg = atk.getExpectedDamage(foe);
                if (hit >= 35 && (foe.getHitpoints() <= 22 || (dmg.HitpointDamage + dmg.DirectDamage) >= foe.getHitpoints()))
                    return true;
            } catch (eLeth) {}
            return false;
        };
        if (_targetFoe != null && checkLethalOn(_targetFoe))
            return true;
        local candidates = this.tilesInRange(_destTile, minR, maxR);
        foreach (nt in candidates)
        {
            if (!nt.IsOccupiedByActor) continue;
            if (checkLethalOn(nt.getEntity()))
                return true;
        }
        return false;
    },

    // Gen 91 Step 0.1: True iff _destTile steps into enemy ZoC solely to pin Spearwall funnel prey without an immediate lethal kill.
    function isZoCPinOnlySpearwallFunnelPrey( _actor, _destTile, _myTile, _info, _apAfter, _fatAfter, _moveCost = null, _atkSkill = null, _targetFoe = null, _knownLethal = false )
    {
        if (_actor == null || _destTile == null || _info == null)
            return false;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (_destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) <= 0)
            return false;
        local hasFunnel = false;
        local hasNonFunnel = false;
        for (local d = 0; d < 6; ++d)
        {
            if (!_destTile.hasNextTile(d)) continue;
            local nt = _destTile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _destTile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (!this.isLivePlacedActor(occ) || occ.isAlliedWith(_actor)) continue;
            if (_info.ActiveEnemies > 0 && occ.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (this.isSpearwallFunnelPrey(_actor, occ, _info))
                hasFunnel = true;
            else
                hasNonFunnel = true;
        }
        if (!hasFunnel || hasNonFunnel)
            return false;
        return !this.hasImmediateLethalAtTile(_actor, _destTile, _apAfter, _fatAfter, _moveCost, _atkSkill, _targetFoe, _knownLethal);
    },

    // Gen 91 Step 0.1: Unified Spearwall sanctuary, forward-screen, funnel-prey ZoC, and tank contested high-ground check.
    function evaluateTileSpearwallAndTankSynergy( _actor, _destTile, _myTile, _info, _apAfter, _fatAfter, _moveCost = null, _atkSkill = null, _targetFoe = null, _knownLethal = false )
    {
        local rescuingCrit = this.isRescuingCriticallyWoundedAllyAt(_actor, _destTile, _info);
        local killZone = this.isAlliedSpearwallKillZoneTile(_actor, _destTile, _info);
        local forwardScreen = this.isPreSpearwallForwardScreenTile(_actor, _destTile, _info);
        local contestedHG = this.isContestedForwardHighGroundForTank(_actor, _destTile, _myTile);
        local dZoc = _destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local funnelOnly = false;
        local hasAdjLethal = _knownLethal;
        if (dZoc > 0 && !this.isRangedRole(_actor) && !this.isCasterRole(_actor))
        {
            local hasFunnel = false;
            local hasNonFunnel = false;
            for (local d = 0; d < 6; ++d)
            {
                if (!_destTile.hasNextTile(d)) continue;
                local nt = _destTile.getNextTile(d);
                if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _destTile.Level) > 1) continue;
                local occ = nt.getEntity();
                if (!this.isLivePlacedActor(occ) || occ.isAlliedWith(_actor)) continue;
                if (_info.ActiveEnemies > 0 && occ.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                if (this.isSpearwallFunnelPrey(_actor, occ, _info))
                    hasFunnel = true;
                else
                    hasNonFunnel = true;
            }
            if (hasFunnel && !hasNonFunnel)
            {
                if (!hasAdjLethal)
                    hasAdjLethal = this.hasImmediateLethalAtTile(_actor, _destTile, _apAfter, _fatAfter, _moveCost, _atkSkill, _targetFoe, _knownLethal);
                funnelOnly = !hasAdjLethal;
            }
        }
        if (forwardScreen && !hasAdjLethal)
            hasAdjLethal = this.hasImmediateLethalAtTile(_actor, _destTile, _apAfter, _fatAfter, _moveCost, _atkSkill, _targetFoe, _knownLethal);
        return {
            RescuingCrit = rescuingCrit,
            KillZone = killZone,
            ForwardScreen = forwardScreen,
            ContestedHG = contestedHG,
            HasAdjacentLethal = hasAdjLethal,
            FunnelPinOnly = funnelOnly
        };
    }
}) F[_k] <- _v;
