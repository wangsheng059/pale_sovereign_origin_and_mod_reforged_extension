// Backline archer/caster repositioning, hazard escape, suicidal-dive veto, and companion pet unleash timing.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    // Count unengaged dangerous melee enemies at distance 2 (about to step in and surround our Shieldbearer).
    function countUnengagedMeleeAtDist2( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) == 2 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                ++n;
        }
        return n;
    },

    // Check if an enemy can genuinely reach/strike our backliner (coarse filter used by external callers).
    function isLiveBacklineThreat( _foe )
    {
        if (!this.isDangerousMeleeEnemy(_foe))
            return false;
        local ft = _foe.getTile();
        if (_foe.getIdealRange() >= 2 && !_foe.isArmedWithRangedWeapon())
            return true;
        local fcp = _foe.getCurrentProperties();
        if (fcp.IsRooted || fcp.IsStunned || _foe.getSkills().hasSkill("effects.net"))
            return false;
        if (ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions()) == 0)
            return true;
        local s = _foe.getSkills();
        return s.hasSkill("actives.footwork") || s.hasSkill("actives.line_breaker") || s.hasSkill("actives.teleport");
    },

    // Check if `_tile` sits directly behind an alive, non-fleeing, melee frontline ally currently engaging an enemy in ZoC (Row-2 shoulder-shoot position).
    function hasAdjEngagedFrontAlly( _tile, _actor, _info )
    {
        if (_tile == null || _actor == null)
            return false;
        local myID = _actor.getID();
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!_tile.hasNextTile(dir)) continue;
            local nt = _tile.getNextTile(dir);
            if (!nt.IsOccupiedByActor) continue;
            local occ = nt.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying()) continue;
            if (occ.getID() == myID || !occ.isAlliedWith(_actor)) continue;
            if (this.isRangedRole(occ) || this.isCasterRole(occ)) continue;
            if (occ.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (nt.getZoneOfControlCountOtherThan(occ.getAlliedFactions()) > 0)
                return true;
        }
        return false;
    },

    // Bounded hex reachability check: can `_foe` actually reach/pin/strike `_destTile` on its active/next turn
    // respecting frontline ZoC locking, body-blocking, Rooted/Net/Stun, Footwork, Line Breaker, Orc Charge, and 2-tile polearms?
    function canEnemyReachBacklineTile( _foe, _destTile, _actor )
    {
        if (_foe == null || _destTile == null || _actor == null || !this.isDangerousMeleeEnemy(_foe))
            return false;
        local ft = _foe.getTile();
        if (ft == null)
            return false;
        local dist = ft.getDistanceTo(_destTile);
        if (dist <= 1)
            return true;
        local fSkills = _foe.getSkills();
        local isPole2 = (_foe.getIdealRange() >= 2 && !_foe.isArmedWithRangedWeapon());
        if (isPole2 && dist <= 2 && ::Math.abs(ft.Level - _destTile.Level) <= 1)
            return true;
        local fcp = _foe.getCurrentProperties();
        if (fcp.IsRooted || fcp.IsStunned || fSkills.hasSkill("effects.net"))
            return false;
        if (fSkills.hasSkill("actives.line_breaker") && dist <= 2 && ::Math.abs(ft.Level - _destTile.Level) <= 1)
            return true;
        if (fSkills.hasSkill("actives.teleport") && dist <= 4)
            return true;

        local myCurTile = _actor.getTile();
        local myCurTileID = myCurTile != null ? myCurTile.ID : -1;
        local hasOtherAllyZoc = function( tChk )
        {
            for (local zd = 0; zd < 6; ++zd)
            {
                if (!tChk.hasNextTile(zd)) continue;
                local zt = tChk.getNextTile(zd);
                if (!zt.IsOccupiedByActor || zt.ID == myCurTileID) continue;
                local zocc = zt.getEntity();
                if (zocc != null && !::MSU.isNull(zocc) && zocc.isAlive() && !zocc.isDying()
                    && !zocc.isAlliedWith(_foe) && ::Math.abs(zt.Level - tChk.Level) <= 1)
                {
                    local zOk = false;
                    try { zOk = zocc.hasZoneOfControl(); } catch (e) { zOk = false; }
                    if (zOk)
                        return true;
                }
            }
            return false;
        };

        local hasFootwork = fSkills.hasSkill("actives.footwork");
        local startInZoc = hasOtherAllyZoc(ft);
        if (startInZoc && !hasFootwork)
            return false;

        local apCosts = _foe.getActionPointCosts();
        local minStepAP = 2;
        try {
            for (local ci = 0; ci < apCosts.len(); ++ci)
            {
                if (apCosts[ci] >= 1 && apCosts[ci] < minStepAP)
                    minStepAP = apCosts[ci];
            }
        } catch (eMinAp) { minStepAP = 2; }
        local rawAP = _foe.isTurnDone()
            ? ::Math.max(minStepAP, _foe.getActionPointsMax())
            : (::Time.getRound() == 1 ? ::Math.max(_foe.getActionPoints(), _foe.getActionPointsMax()) : _foe.getActionPoints());
        local moveAP = (startInZoc && hasFootwork) ? ::Math.max(0, rawAP - 3) : rawAP;
        if (moveAP < minStepAP)
            return false;

        local hasCharge = fSkills.hasSkill("actives.charge");
        local maxReachD = (moveAP / minStepAP).tointeger() + (hasCharge ? 1 : 0) + (isPole2 ? 2 : 1);
        if (dist > maxReachD || dist > 6)
            return false;

        local lvlDiffCost = _foe.getLevelActionPointCost();
        local maxTrav = 1;
        try { maxTrav = _foe.getMaxTraversibleLevels(); } catch (e) {}

        local bestCost = {};
        bestCost[ft.ID] <- 0;
        local open = [{ Tile = ft, AP = 0 }];
        local expanded = 0;

        while (open.len() > 0 && expanded < 48)
        {
            local bestIdx = 0;
            for (local oi = 1; oi < open.len(); ++oi)
            {
                if (open[oi].AP < open[bestIdx].AP)
                    bestIdx = oi;
            }
            local curNode = open[bestIdx];
            open.remove(bestIdx);
            local cur = curNode.Tile;
            local curAP = curNode.AP;
            if ((cur.ID in bestCost) && curAP > bestCost[cur.ID])
                continue;
            ++expanded;

            local curInZoc = (cur.ID != ft.ID) && hasOtherAllyZoc(cur);
            local curCanStop = (cur.IsEmpty || cur.ID == myCurTileID);
            if (cur.ID != ft.ID)
            {
                if (curCanStop)
                {
                    local cd = cur.getDistanceTo(_destTile);
                    if (cd <= 1 && ::Math.abs(cur.Level - _destTile.Level) <= 1)
                        return true;
                    if (isPole2 && cd <= 2 && ::Math.abs(cur.Level - _destTile.Level) <= 1 && (moveAP - curAP) >= 4)
                        return true;
                }
                // Entering our frontline ZoC stops further enemy movement past `cur`.
                if (curInZoc)
                    continue;
            }

            // Orc Charge straight 2-tile leap from unengaged empty tile
            if (hasCharge && curCanStop && (moveAP - curAP) >= 4 && !curInZoc && (cur.ID != ft.ID || !startInZoc))
            {
                for (local cdir = 0; cdir < 6; ++cdir)
                {
                    if (!cur.hasNextTile(cdir)) continue;
                    local m1 = cur.getNextTile(cdir);
                    if ((!m1.IsEmpty && m1.ID != myCurTileID) || m1.ID == _destTile.ID) continue;
                    if (::Math.abs(m1.Level - cur.Level) > maxTrav) continue;
                    if (!m1.hasNextTile(cdir)) continue;
                    local m2 = m1.getNextTile(cdir);
                    if ((!m2.IsEmpty && m2.ID != myCurTileID) || m2.ID == _destTile.ID) continue;
                    if (::Math.abs(m2.Level - m1.Level) > maxTrav) continue;
                    if (m2.getDistanceTo(_destTile) <= 1 && ::Math.abs(m2.Level - _destTile.Level) <= 1)
                        return true;
                }
            }

            for (local dir = 0; dir < 6; ++dir)
            {
                if (!cur.hasNextTile(dir)) continue;
                local nb = cur.getNextTile(dir);
                if (nb.ID == _destTile.ID) continue;
                local nbAllyPass = false;
                if (!nb.IsEmpty && nb.ID != myCurTileID)
                {
                    if (!nb.IsOccupiedByActor) continue;
                    local nbOcc = nb.getEntity();
                    if (nbOcc == null || ::MSU.isNull(nbOcc) || !nbOcc.isAlive() || nbOcc.isDying() || !nbOcc.isAlliedWith(_foe))
                        continue;
                    nbAllyPass = true;
                }
                if (::Math.abs(nb.Level - cur.Level) > maxTrav) continue;
                local sc = 2;
                try { sc = apCosts[nb.Type]; } catch (e) { sc = 2; }
                if (sc < 1 || sc > 9) continue;
                if (nb.Level != cur.Level) sc += lvlDiffCost;
                local nextAP = curAP + sc;
                if (nextAP > moveAP) continue;
                if (nbAllyPass && hasOtherAllyZoc(nb)) continue;
                local remSteps = ((moveAP - nextAP) / minStepAP).tointeger() + (hasCharge ? 1 : 0) + (isPole2 ? 2 : 1);
                if (nb.getDistanceTo(_destTile) > remSteps) continue;
                if (!(nb.ID in bestCost) || nextAP < bestCost[nb.ID])
                {
                    bestCost[nb.ID] <- nextAP;
                    open.push({ Tile = nb, AP = nextAP });
                }
            }
        }
        return false;
    },

    // Rate whether a live melee threat near Mentor is truly dangerous (high burst/elite/polearm/swarm/hurt-or-fragile Mentor)
    // vs a lone low-threat fodder unit (Zombie, Ancient Auxiliary, Goblin Skirmisher) that a healthy armored/Nimble Mentor can tolerate briefly.
    function isHighBacklineThreat( _actor, _foe, _info )
    {
        if (_actor.getHitpointsPct() <= 0.65)
            return true;
        local aSkills = _actor.getSkills();
        if (!aSkills.hasSkill("perk.nimble") && !aSkills.hasSkill("perk.battle_forged")
            && _actor.getArmor(::Const.BodyPart.Body) < 70)
            return true;
        if (this.isHeavyMeleeThreat(_foe) || this.enemyEliteScore(_foe, _info) >= 1.2)
            return true;
        if (_foe.getIdealRange() >= 2)
            return true;
        local cn = _foe.ClassName;
        if (cn == "ghost" || cn == "rf_banshee")
            return true;
        local prof = this.getUnitDynamicProfile(_foe);
        if (prof.MeleeThreat >= 1.15 || prof.Has2HMelee)
            return true;
        local fs = _foe.getSkills();
        return fs.hasSkill("actives.ghastly_touch") || fs.hasSkill("actives.werewolf_bite") || fs.hasSkill("effects.berserker_rage");
    },

    function assessBacklineThreat( _actor, _info )
    {
        local myTile = _actor.getTile();
        local nearestDist = 99;
        local nearestTile = null;
        local highNearestDist = 99;
        local highNearestTile = null;
        local closeCount2 = 0;
        local reachableCount = 0;
        foreach (foe in _info.Enemies)
        {
            if (!this.canEnemyReachBacklineTile(foe, myTile, _actor))
                continue;
            ++reachableCount;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < nearestDist) { nearestDist = d; nearestTile = ft; }
            if (d <= 2) ++closeCount2;
            if (this.isHighBacklineThreat(_actor, foe, _info) && d < highNearestDist)
            {
                highNearestDist = d;
                highNearestTile = ft;
            }
        }
        // Two or more truly reachable melee threats within 2 tiles always escalate to urgent high threat.
        local urgentHigh = (highNearestDist <= 2) || (closeCount2 >= 2);
        local unscreenedHigh3 = (!urgentHigh && highNearestDist == 3 && highNearestTile != null
            && this.countScreenBlockersBetween(myTile, _actor, highNearestTile).Blockers == 0);
        return {
            NearestDist = nearestDist,
            NearestTile = nearestTile,
            HighDist = highNearestDist,
            HighTile = highNearestTile,
            CloseCount2 = closeCount2,
            ReachableCount = reachableCount,
            UrgentHigh = urgentHigh,
            UnscreenedHigh3 = unscreenedHigh3,
            LowThreatClose = (!urgentHigh && nearestDist <= 2)
        };
    },

    function nearestLiveBacklineThreatDist( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.canEnemyReachBacklineTile(foe, origin, _actor))
                continue;
            local d = origin.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    function nearestEnemyArcherDist( _tile, _enemies )
    {
        local best = 99;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || !foe.isArmedWithRangedWeapon())
                continue;
            local w = foe.getMainhandItem();
            if (w != null && w.isItemType(::Const.Items.ItemType.Ammo))
                continue;
            local d = _tile.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    // Check if adjacent allies (exact Battle Brothers dist == 1 soft ranged cover: +50% obstruction) block enemy shooters' line of fire to _tile.
    // Note: an ally at dist == 2 does NOT grant BB ranged cover! Require zero unobstructed shooters within 7 tiles and >= 75% covered overall.
    function hasRangedCoverAt( _tile, _actor, _enemies, _maxDist = 9 )
    {
        local shooters = [];
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || !foe.isArmedWithRangedWeapon())
                continue;
            local w = foe.getMainhandItem();
            if (w != null && w.isItemType(::Const.Items.ItemType.Ammo))
                continue;
            local ft = foe.getTile();
            local d = _tile.getDistanceTo(ft);
            if (d <= _maxDist)
                shooters.push({ Tile = ft, Dist = d });
        }
        if (shooters.len() == 0)
            return true;

        local adjBlockers = [];
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!_tile.hasNextTile(dir)) continue;
            local nt = _tile.getNextTile(dir);
            if (!nt.IsOccupiedByActor) continue;
            local occ = nt.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying()) continue;
            if (occ.getID() != _actor.getID() && occ.isAlliedWith(_actor))
                adjBlockers.push(nt);
        }
        if (adjBlockers.len() == 0)
            return false;

        local covered = 0;
        local uncoveredClose = 0;
        foreach (sh in shooters)
        {
            local isBlocked = false;
            foreach (bt in adjBlockers)
            {
                if (bt.getDistanceTo(sh.Tile) < sh.Dist)
                {
                    isBlocked = true;
                    break;
                }
            }
            if (isBlocked)
                ++covered;
            else if (sh.Dist <= 7)
                ++uncoveredClose;
        }
        return uncoveredClose == 0 && covered * 4 >= shooters.len() * 3;
    },

    // Find the lowest AP cost among currently usable & affordable ranged weapon attacks with at least one valid target in sight/range.
    function findCheapestUsableRangedAP( _actor, _info )
    {
        local myTile = _actor.getTile();
        local bestAP = null;
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (s == null || !s.m.IsActive || !s.m.IsAttack || !s.m.IsTargeted || !s.m.IsRanged || !s.m.IsWeaponSkill)
                continue;
            if (s.isHidden() || !s.isUsable() || !s.isAffordable())
                continue;
            local cost = s.getActionPointCost();
            if (bestAP != null && cost >= bestAP)
                continue;
            local maxR = s.getMaxRange();
            local minR = s.getMinRange();
            local hasTarget = false;
            foreach (foe in _info.Enemies)
            {
                local ft = foe.getTile();
                local d = myTile.getDistanceTo(ft);
                if (d < minR || d > maxR + ::Math.max(0, myTile.Level - ft.Level)) continue;
                local ok = false;
                try { ok = s.isUsableOn(ft, myTile); } catch (e) { ok = false; }
                if (ok) { hasTarget = true; break; }
            }
            if (hasTarget)
                bestAP = cost;
        }
        return bestAP;
    },

    // Find a safe kiting/ally-screened tile for backline casters and ranged units under melee or sniper pressure.
    function findBacklineSafeTile( _behavior, _actor, _info )
    {
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local isCaster = this.isCasterRole(_actor);
        if (_actor.getCurrentProperties().IsRooted)
            return null;

        local threat = this.assessBacklineThreat(_actor, _info);
        local curMeleeDist = threat.NearestDist;
        local immediate="DirectCharge" in threat && threat.DirectCharge && !isCaster;
        local rush="NaturalRush" in threat?threat.NaturalRush:null;
        local reserveShot=null;
        local nearestThreatTile = threat.HighTile != null ? threat.HighTile : threat.NearestTile;
        local curScreen = (isCaster && nearestThreatTile != null)
            ? this.countScreenBlockersBetween(myTile, _actor, nearestThreatTile)
            : { Blockers = 1, Strong = 0 };
        local meleeDanger = isCaster
            ? (threat.UrgentHigh || threat.UnscreenedHigh3 || threat.LowThreatClose)
            : (threat.ReachableCount > 0 && (curMeleeDist <= 2 || ("IncomingCharge" in threat && threat.IncomingCharge)));
        local curArcherDist = isCaster ? this.nearestEnemyArcherDist(myTile, _info.Enemies) : 99;
        local isGoblinPoisoned = isCaster && _actor.getSkills().hasSkill("effects.goblin_poison");
        // Keep healthy covered Mentor near the frontline (2-4 hexes); only trigger low-HP sniper flee below 58% HP (70% if goblin-poisoned).
        local lowHpMentor = isCaster && (_actor.getHitpointsPct() < 0.58 || (isGoblinPoisoned && _actor.getHitpointsPct() < 0.70));
        local sniperRange = _info.EnemyProjectileRanged >= 5.0 ? (lowHpMentor ? 9 : 8) : 7;
        local hasCoverNow = isCaster ? this.hasRangedCoverAt(myTile, _actor, _info.Enemies, sniperRange) : true;
        local coverSaturated = isCaster && ((_info.EnemyProjectileRanged >= 10.0 && curArcherDist <= 6)
            || (_info.EnemyProjectileRanged >= 5.0 && curArcherDist <= 5));
        local sniperDanger = isCaster && _info.EnemyProjectileRanged >= 2.0 && curArcherDist <= sniperRange && (!hasCoverNow || lowHpMentor || coverSaturated);

        if (!meleeDanger && !sniperDanger)
            return null;

        // Threat-tiered AP budget:
        // - Mentor (caster): safety first (urgent high -> 6 AP; unscreened dist 3 -> 4 AP; healthy sniper/coverSaturated/fodder -> 2 AP).
        // - Non-caster Ranged (Bow/Crossbow/Throwing): SHOOT FIRST at closer distance for higher hit chance (+ Throwing Mastery dist-2 dmg
        //   & kill/Berserk chance!) whenever remaining AP after shooting still covers terrain escape cost, THEN kite immediately afterwards!
        local maxMoveAP = 0;
        if (isCaster)
        {
            if (threat.UrgentHigh)
                maxMoveAP = ::Math.min(ap, 6);
            else if (threat.UnscreenedHigh3)
                maxMoveAP = ::Math.min(ap, 4);
            else if (threat.LowThreatClose && !sniperDanger)
                maxMoveAP = ::Math.min(ap, 2);
            else if (sniperDanger && !lowHpMentor)
                maxMoveAP = ::Math.min(ap, 2);
            else
                maxMoveAP = ap >= 7 ? 4 : (ap <= 2 ? ap : ::Math.min(ap - 3, 2));
        }
        else
        {
            local stepAP = 2;
            try { stepAP = ::Math.max(2, _actor.getActionPointCosts()[myTile.Type]); } catch (e) {}
            local needEscapeAP = threat.UrgentHigh ? (stepAP * 2) : stepAP;
            local cheapRangedAP = this.findCheapestUsableRangedAP(_actor, _info);
            // Shoot FIRST at dist <= 2 if we have a usable ranged attack AND enough AP left afterwards to retreat safely!
            if (immediate) reserveShot=cheapRangedAP;
            if (!immediate && cheapRangedAP != null && ap - cheapRangedAP >= needEscapeAP)
                return null;
            // Also allow free-swap Crossbow -> Throwing at dist 2 when non-urgent and remaining AP still leaves a 1-tile step (e.g. 6 AP -> 4 AP Throw -> 2 AP kite).
            if (cheapRangedAP == null && !threat.UrgentHigh && ap >= 4 + needEscapeAP)
            {
                local hSwap = this.findHybridRangedSwap(_actor, _info);
                if (hSwap != null && !hSwap.EmptyBundle)
                    return null;
            }
            maxMoveAP=immediate?::Math.min(ap,stepAP*3):(threat.UrgentHigh?::Math.min(ap,stepAP*2): ::Math.min(ap,stepAP));
        }
        if (maxMoveAP < 2)
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, immediate && maxMoveAP>=6?3:(maxMoveAP>=4?2:1));
        local bestTile = null;
        local bestScore = -9999.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID)
                continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
                continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor))
                continue;
            if (!navigator.findPath(myTile, dest, settings, 0))
                continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP)
                continue;

            local minMeleeDist = 99;
            local destReachableCount = 0;
            local destNearestThreat = null;
            foreach (foe in _info.Enemies)
            {
                if (!this.canEnemyReachBacklineTile(foe, dest, _actor))
                    continue;
                ++destReachableCount;
                local ft = foe.getTile();
                local d = dest.getDistanceTo(ft);
                if (d < minMeleeDist) { minMeleeDist = d; destNearestThreat = ft; }
            }
            local newArcherDist = isCaster ? this.nearestEnemyArcherDist(dest, _info.Enemies) : 99;
            local newCover = isCaster ? this.hasRangedCoverAt(dest, _actor, _info.Enemies, sniperRange) : false;
            local newScreen = (isCaster && destNearestThreat != null)
                ? this.countScreenBlockersBetween(dest, _actor, destNearestThreat)
                : { Blockers = 0, Strong = 0 };

            // A sideways step can stop a rush without increasing separation.
            // Do not count the unit's own vacated hex as a screen behind it.
            local brokeLane=false;
            if (rush!=null)
            {
                local start=rush.getTile(), d=dest.getDistanceTo(start);
                local vacated=d==3 && myTile.getDistanceTo(start)==2 && dest.getDistanceTo(myTile)==1
                    && start.getDirectionTo(myTile)==myTile.getDirectionTo(dest)
                    && rush.getSkills().hasSkill("actives.mammoth_wild_charge");
                brokeLane=d>=2 && !vacated && !this.readyFrontierRush(rush,dest);
            }
            if (meleeDanger)
            {
                local reducedReach = destReachableCount < threat.ReachableCount;
                if (!reducedReach && minMeleeDist < curMeleeDist)
                    continue;
                if (!reducedReach && minMeleeDist == curMeleeDist && !(newScreen.Blockers > curScreen.Blockers && minMeleeDist >= 3)
                    && !(brokeLane && destReachableCount<=threat.ReachableCount))
                    continue;
            }
            if (!meleeDanger && sniperDanger)
            {
                if (destReachableCount > 0 && minMeleeDist <= 2) continue;
                if (newArcherDist <= curArcherDist && (coverSaturated || !(newCover && !hasCoverNow))) continue;
            }

            // Gen 38b Ally-Hugging Kite: strongly prefer arcing behind nearby melee/shield/Rotation/soon-to-free allies
            // (so brothers who finish off adjacent enemies or hold Rotation can immediately step in to guard Mentor!),
            // rather than retreating straight backward into an isolated corner!
            local nearAllies = 0;
            local adjAllies = 0;
            local nearestAllyDist = 99;
            local peelSupportBonus = 0.0;
            local openExits = 0;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID()) continue;
                if (this.isRangedRole(bro) || this.isCasterRole(bro)) continue;
                local bt = bro.getTile();
                local d = dest.getDistanceTo(bt);
                if (d < nearestAllyDist) nearestAllyDist = d;
                if (d <= 2)
                {
                    ++nearAllies;
                    if (d == 1) ++adjAllies;
                    local broHealthy = bro.getHitpointsPct() >= 0.45;
                    if (broHealthy)
                    {
                        if (::BGP.hasShield(bro))
                            peelSupportBonus += (d == 1 ? 8.0 : 5.0);
                        if (bro.getSkills().hasSkill("actives.rotation"))
                            peelSupportBonus += (d == 1 ? 12.0 : 7.0);
                        local bZoc = bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions());
                        if (bZoc == 0)
                        {
                            // Free ally can immediately step in to intercept pursuers!
                            peelSupportBonus += (d == 1 ? 9.0 : 6.0);
                        }
                        else
                        {
                            // Check if this ally is about to finish off a wounded adjacent enemy and free up to guard Mentor!
                            for (local bd = 0; bd < 6; ++bd)
                            {
                                if (!bt.hasNextTile(bd)) continue;
                                local bnt = bt.getNextTile(bd);
                                if (!bnt.IsOccupiedByActor) continue;
                                local bOcc = bnt.getEntity();
                                if (bOcc != null && !::MSU.isNull(bOcc) && bOcc.isAlive() && !bOcc.isAlliedWith(_actor) && bOcc.getHitpointsPct() <= 0.45)
                                {
                                    peelSupportBonus += (d == 1 ? 7.0 : 4.5);
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || !u.isPlacedOnMap()) continue;
                local d = dest.getDistanceTo(u.getTile());
                if (d < nearestAllyDist) nearestAllyDist = d;
                if (d <= 2)
                {
                    ++nearAllies;
                    if (d == 1) ++adjAllies;
                    peelSupportBonus += (d == 1 ? 4.5 : 2.5);
                }
            }
            peelSupportBonus = ::Math.minf(16.0, peelSupportBonus * 0.65);
            for (local dir = 0; dir < 6; ++dir)
            {
                if (dest.hasNextTile(dir) && dest.getNextTile(dir).IsEmpty)
                    ++openExits;
            }

            local score = 0.0;
            local hasChargers = _info.EnemyChargers >= 3;
            if (meleeDanger)
            {
                // Reward eliminating reachable threats outright (e.g. stepping safely behind frontline ZoC wall).
                if (rush!=null) score+=brokeLane?26:-24;
                if (destReachableCount == 0)
                    score += 32.0;
                else
                    score += (threat.ReachableCount - destReachableCount) * 18.0;
                local effDistDelta = ::Math.min(4, minMeleeDist - curMeleeDist);
                score += effDistDelta * (hasChargers ? 16.0 : 12.0);
                if (newScreen.Blockers > 0)
                    score += 18.0 + (newScreen.Strong > 0 ? 8.0 : 0.0);
                if (nearAllies == 0)
                    score -= 16.0;
            }
            if (sniperDanger)
                score += ::Math.max(0, newArcherDist - curArcherDist) * 7.5 + (newArcherDist >= 8 ? 9.0 : 0.0) + (newCover ? (lowHpMentor ? 10.0 : 20.0) : 0.0);
            if (isCaster)
            {
                score += peelSupportBonus + (hasChargers ? 0.0 : ::Math.min(2, adjAllies) * 3.5);
                if (nearestAllyDist == 2 || (!hasChargers && nearestAllyDist == 1))
                    score += 12.0;
                else if (nearestAllyDist == 3)
                    score += 6.0;
                else if (nearestAllyDist < 90 && nearestAllyDist >= 4)
                    score -= (nearestAllyDist - 3) * 12.0;
            }
            // Prefer a short sidestep that preserves a shot, unless a longer
            // retreat is the only way to leave the enemy's attack envelope.
            if (immediate)
            {
                if (destReachableCount==0) score+=20;
                if (reserveShot!=null && cost.ActionPointsRequired+reserveShot<=ap) score+=18;
                if (nearAllies==0 && destReachableCount>=threat.ReachableCount) score-=45;
            }
            score += ::Math.min(3, nearAllies) * 4.5 + ::Math.min(3, openExits) * 1.2
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, isCaster ? "caster" : "ranged") * 0.55
                - cost.ActionPointsRequired * 1.0;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Gen 37: Safe forward repositioning for healthy casters (Mentor / Necromancer) who got kited far behind the frontline
    // and would otherwise end their turn Idle out of range of Lich King (Infusion/Reforge), corpses (Raise Dead), or endgame holdouts (Weaken).
    function findCasterRepositionTile( _behavior, _actor, _info )
    {
        if (!this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        if (_info == null || _info.HoldLine || (("HoldingHighGroundDef" in _info) && _info.HoldingHighGroundDef))
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 3)
            return null;
        local hpPct = _actor.getHitpointsPct();
        local isGoblinPoisoned = _actor.getSkills().hasSkill("effects.goblin_poison");
        if (hpPct < 0.60 || (isGoblinPoisoned && hpPct < 0.85))
            return null;

        local threat = this.assessBacklineThreat(_actor, _info);
        if (threat.UrgentHigh || threat.UnscreenedHigh3 || threat.LowThreatClose)
            return null;

        local skills = _actor.getSkills();
        local hasMentorInfuse = skills.hasSkill("actives.bgp_necro_infusion") || skills.hasSkill("actives.bgp_necro_flesh_reforge");
        local hasBgpRaise = skills.hasSkill("actives.bgp_necro_raise");
        local hasVanillaRaise = skills.hasSkill("actives.raise_undead");
        local hasWeaken = skills.hasSkill("actives.pale_weaken");

        local anchorTile = null;
        local wantDist = 3;

        // Priority 1: Champion / Scourge Mentor stays within 2-4 tiles of Lich King / Eternal Guard (close enough for Infusion/Reforge & frontline corpses).
        if (hasMentorInfuse)
        {
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap()) continue;
                local isChampPet = ::BGP.Champion.isGuard(u);
                if (!isChampPet)
                {
                    try { isChampPet = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), u); } catch (e) {}
                }
                if (isChampPet)
                {
                    local pt = u.getTile();
                    if (myTile.getDistanceTo(pt) > 4)
                    {
                        anchorTile = pt;
                        wantDist = 3;
                    }
                    break;
                }
            }
        }

        // Priority 2: Necromancer / Mentor out of Raise Dead / Corpse Explosion range of ALL corpses steps within range of the closest usable corpse.
        if (anchorTile == null && (hasBgpRaise || hasVanillaRaise))
        {
            local rSk = hasBgpRaise ? skills.getSkillByID("actives.bgp_necro_raise") : skills.getSkillByID("actives.raise_undead");
            local raiseRange = rSk != null ? ::Math.min(12, rSk.getMaxRange()) : (hasVanillaRaise ? 9 : 6);
            if (skills.hasSkill("actives.bgp_corpse_explosion"))
            {
                local ceSk = skills.getSkillByID("actives.bgp_corpse_explosion");
                if (ceSk != null) raiseRange = ::Math.min(raiseRange, ceSk.getMaxRange());
            }
            local hasCorpseInRange = false;
            local nearestCorpse = null;
            local nearestCorpseDist = 17;
            local mapSize = ::Tactical.getMapSize();
            for (local x = 0; x < mapSize.X; ++x)
            {
                for (local y = 0; y < mapSize.Y; ++y)
                {
                    local t = ::Tactical.getTileSquare(x, y);
                    if (t == null || !t.IsDiscovered || !t.IsCorpseSpawned || !t.IsEmpty) continue;
                    local d = myTile.getDistanceTo(t);
                    if (d <= raiseRange)
                    {
                        hasCorpseInRange = true;
                        break;
                    }
                    if (d < nearestCorpseDist)
                    {
                        nearestCorpseDist = d;
                        nearestCorpse = t;
                    }
                }
                if (hasCorpseInRange) break;
            }
            if (!hasCorpseInRange && nearestCorpse != null)
            {
                anchorTile = nearestCorpse;
                wantDist = ::Math.max(4, raiseRange - 1);
            }
        }

        // Priority 3: Endgame cleanup (Mentor pale_weaken), Ancient Priest Horror/Miasma positioning, or following far behind advancing melee line (> 6 tiles).
        if (anchorTile == null)
        {
            local hasPriestSpell = skills.hasSkill("actives.horror") || skills.hasSkill("actives.miasma");
            if (hasPriestSpell)
            {
                local bestLiv = null;
                local bestLivD = 99;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getFlags().has("undead")) continue;
                    local d = myTile.getDistanceTo(foe.getTile());
                    if (d < bestLivD) { bestLivD = d; bestLiv = foe.getTile(); }
                }
                if (bestLiv != null && bestLivD > 7)
                {
                    anchorTile = bestLiv;
                    wantDist = 6;
                }
            }
            if (anchorTile == null && hasWeaken && _info.ActiveEnemies <= 4 && ::Time.getRound() >= 8)
            {
                local bestE = null;
                local bestED = 99;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local d = myTile.getDistanceTo(foe.getTile());
                    if (d < bestED) { bestED = d; bestE = foe.getTile(); }
                }
                if (bestE != null && bestED > 5)
                {
                    anchorTile = bestE;
                    wantDist = 4;
                }
            }
            // Gen 86.3: Squad-cohesion melee-pack follow anchor (works identically with visible foes OR ObsEnemyTiles fog memory!).
            // Anchor on the centroid of advancing melee brothers (or full melee pack) instead of the closest lagging/unacted ally!
            local myED = this.infoEnemyDistMetricsAt(myTile, _info).Min;
            local meleeBros = [];
            local advMelee = [];
            local frontMeleeED = 99;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                if (bro.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local bt = bro.getTile();
                if (bt == null) continue;
                local broED = this.infoEnemyDistMetricsAt(bt, _info).Min;
                if (broED < frontMeleeED) frontMeleeED = broED;
                meleeBros.push(bt);
                if (myTile.getDistanceTo(bt) >= 3 && (myED >= 99 || broED <= myED - 2))
                    advMelee.push(bt);
            }
            if (anchorTile == null)
            {
                local pack = advMelee.len() >= 2 ? advMelee : meleeBros;
                if (pack.len() == 0)
                {
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                    {
                        if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap()) continue;
                        pack.push(u.getTile());
                    }
                }
                if (pack.len() > 0)
                {
                    local sx = 0.0, sy = 0.0;
                    foreach (pt in pack)
                    {
                        sx += pt.SquareCoords.X.tofloat();
                        sy += pt.SquareCoords.Y.tofloat();
                    }
                    local cx = sx / pack.len().tofloat();
                    local cy = sy / pack.len().tofloat();
                    local bestCentTile = null;
                    local bestCentSq = 999999.0;
                    foreach (pt in pack)
                    {
                        local dx = pt.SquareCoords.X.tofloat() - cx;
                        local dy = pt.SquareCoords.Y.tofloat() - cy;
                        local d2 = dx * dx + dy * dy;
                        if (d2 < bestCentSq) { bestCentSq = d2; bestCentTile = pt; }
                    }
                    local triggerDist = advMelee.len() >= 2 ? 3 : 4;
                    if (bestCentTile != null && myTile.getDistanceTo(bestCentTile) >= triggerDist)
                    {
                        anchorTile = bestCentTile;
                        wantDist = 2;
                    }
                }
            }
        }

        if (anchorTile == null)
            return null;
        local curAnchorDist = myTile.getDistanceTo(anchorTile);
        if (curAnchorDist <= wantDist)
            return null;

        local frontMeleeEDAll = 99;
        foreach (broF in _info.Brothers)
        {
            if (broF.getID() == _actor.getID() || this.isCasterRole(broF) || this.isRangedRole(broF)) continue;
            if (broF.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local btF = broF.getTile();
            if (btF == null) continue;
            local bED = this.infoEnemyDistMetricsAt(btF, _info).Min;
            if (bED < frontMeleeEDAll) frontMeleeEDAll = bED;
        }

        local lagDist = curAnchorDist - wantDist;
        local maxMoveAP = (lagDist >= 3) ? ::Math.min(ap, 8) : ::Math.min(ap, 5);
        local maxSteps = ::Math.max(1, ::Math.min(4, (maxMoveAP / 2).tointeger()));
        local sniperRange = _info.EnemyProjectileRanged >= 5.0 ? 8 : 7;
        local coverSaturated = _info.EnemyProjectileRanged >= (this.FeatureSwitches.EliteVolleyFocus ? 9.0 : 10.0);

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local newAnchorDist = dest.getDistanceTo(anchorTile);
            if (newAnchorDist >= curAnchorDist) continue;

            local destReachable = false;
            local minAnyMelee = 99;
            local destNearestThreat = null;
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                local d = dest.getDistanceTo(ft);
                if (d < minAnyMelee) { minAnyMelee = d; destNearestThreat = ft; }
                if (d <= 1 || this.canEnemyReachBacklineTile(foe, dest, _actor))
                {
                    destReachable = true;
                    break;
                }
            }
            if (destReachable || minAnyMelee <= 1)
                continue;
            // Strictly stay behind our human melee frontline (works with both visible foes and ObsEnemyTiles fog memory!),
            // without forcing an artificial 4-5 tile raw gap when frontline brothers lock enemies in ZoC.
            if (frontMeleeEDAll < 99)
            {
                local destED = this.infoEnemyDistMetricsAt(dest, _info).Min;
                if (destED < ::Math.max(2, frontMeleeEDAll + 1))
                    continue;
            }

            local newCover = true;
            if (_info.EnemyProjectileRanged >= 2.0)
            {
                local newArch = this.nearestEnemyArcherDist(dest, _info.Enemies);
                newCover = this.hasRangedCoverAt(dest, _actor, _info.Enemies, sniperRange);
                if (newArch <= sniperRange && (!newCover || (coverSaturated && newArch <= 6)))
                    continue;
            }

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local newScreen = destNearestThreat != null
                ? this.countScreenBlockersBetween(dest, _actor, destNearestThreat)
                : { Blockers = 0, Strong = 0 };
            local nearAllies = 0;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() != _actor.getID() && !this.isCasterRole(bro) && dest.getDistanceTo(bro.getTile()) <= 2)
                    ++nearAllies;
            }
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && dest.getDistanceTo(u.getTile()) <= 2)
                    ++nearAllies;
            }

            local score = (curAnchorDist - newAnchorDist) * 14.0
                + (newScreen.Blockers > 0 ? 12.0 : 0.0)
                + (_info.EnemyProjectileRanged >= 2.0 && newCover ? 8.0 : 0.0)
                + ::Math.min(3, nearAllies) * 3.5
                + (dest.Level - myTile.Level) * 3.0
                - (dest.IsBadTerrain ? 4.0 : 0.0)
                - cost.ActionPointsRequired * 0.8;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Find the safest adjacent clean tile to step out of Miasma / Fire / negative tile effects (2-3 AP, leaving AP to shoot/cast/strike).
    function findHazardEscapeTile( _behavior, _actor, _info )
    {
        local myTile = _actor.getTile();
        if (!_behavior.hasNegativeTileEffect(myTile, _actor))
            return null;
        if (_actor.getCurrentProperties().IsRooted || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local maxMoveAP = ::Math.min(ap, 3);
        if (maxMoveAP < 2)
            return null;

        local isBackline = this.isCasterRole(_actor) || this.isRangedRole(_actor);
        local isPolearm = !isBackline && _actor.getIdealRange() >= 2;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestTile = null;
        local bestScore = -9999.0;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local dest = myTile.getNextTile(d);
            if (!dest.IsEmpty || _behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local zones = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
            if ((isBackline || isPolearm) && zones > 0) continue;
            if (!isBackline && zones >= 2) continue;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local minThreat = 99;
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local dist = dest.getDistanceTo(foe.getTile());
                if (dist < minThreat) minThreat = dist;
            }
            local nearAllies = 0;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() != _actor.getID() && dest.getDistanceTo(bro.getTile()) <= 2)
                    ++nearAllies;
            }
            local score = 20.0 + ::Math.min(3, nearAllies) * 3.0 + (dest.Level - myTile.Level) * 2.0
                - cost.ActionPointsRequired * 1.5 - (dest.IsBadTerrain ? 2.5 : 0.0) - zones * 8.0;
            if (isBackline)
                score += ::Math.min(5, minThreat) * 4.0 + (this.hasRangedCoverAt(dest, _actor, _info.Enemies) ? 5.0 : 0.0);
            else if (isPolearm)
                score += (minThreat == 2 ? 8.0 : (minThreat == 3 ? 4.0 : 0.0));
            else
                score += (minThreat <= 2 ? 5.0 : 0.0);

            if (score > bestScore)
            {
                bestScore = score;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Strict anti-surround check: catches immediate 3+ surrounds, next-turn 2-tile convergence traps,
    // zero-attack solo snow-dives by fragile unshielded bros, and critically wounded suicides.
    function isSuicidalDiveV2( _actor, _destTile, _info, _apAfter = 9, _effMinAtkAP = null )
    {
        if (_destTile == null || ::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (_actor.getTile().ID == _destTile.ID || _actor.getSkills().hasSkill("effects.indomitable"))
            return false;
        local exp = this.evaluateTileExposure(_actor, _destTile, _info);
        local skills = _actor.getSkills();
        local hasDefPerk = skills.hasSkill("perk.battle_forged") || skills.hasSkill("perk.nimble");
        local hasUnderdog = skills.hasSkill("perk.underdog");
        local mdef = _actor.getCurrentProperties().getMeleeDefense();
        local isFragile = this.isFragileMelee(_actor);
        local atk = _effMinAtkAP == null ? this.cheapestMeleeSkill(_actor, true) : null;
        local minAtkAP = _effMinAtkAP != null ? _effMinAtkAP : (atk != null ? atk.getActionPointCost() : 4);
        local hpPct = _actor.getHitpointsPct();

        local rawZoc = _destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local effAdj = ::Math.max(exp.AdjEnemies, rawZoc);

        if (effAdj >= 4)
            return true;
        // No unshielded bro without Indomitable should walk into 3+ adjacent enemies (including raw ZoC!) unless high-MDef Underdog
        // or a healthy high-HP bruiser (e.g. Marshal/Orc Berserker >= 140 HP) flanked by 2+ allies with attack AP left!
        local sturdyBruiserGap = (_actor.getHitpointsMax() >= 140 && hpPct >= 0.70 && !isFragile && exp.AdjAllies >= 2 && _apAfter >= minAtkAP);
        if (effAdj >= 3 && !sturdyBruiserGap && (exp.AdjAllies == 0 || mdef < 35 || isFragile || !hasUnderdog || _apAfter < minAtkAP))
            return true;
        // Gen 36 2-tile Polearm/Reach Guard: reach-2 unshielded backliners must NEVER spend leftover AP walking into enemy melee ZoC,
        // and must never walk into 2+ enemy ZoC unless only fleeing enemies remain!
        if (_actor.getIdealRange() >= 2 && _info.ActiveEnemies > 0)
        {
            if (rawZoc >= 2)
                return true;
            if (rawZoc >= 1 && _apAfter < minAtkAP)
            {
                // Allow stepping adjacent with leftover AP ONLY to lock down an unengaged enemy Caster/Archer (no dangerous melee adjacent).
                if (exp.AdjEnemies >= 1)
                    return true;
            }
        }
        // Gen 36 Post-Attack Leftover-AP Dive Guard: an unshielded bro currently free of ZoC who already spent their attack AP
        // (starting move with < minAtkAP, cannot attack this turn) must never casually step into 2+ enemy ZoC!
        if (_actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0
            && _actor.getActionPoints() < minAtkAP && rawZoc >= 2 && _info.ActiveEnemies > 0)
        {
            local peelingMentor = false;
            foreach (bro in _info.Brothers)
            {
                if (this.isCasterRole(bro) && _destTile.getDistanceTo(bro.getTile()) <= 2)
                {
                    peelingMentor = true;
                    break;
                }
            }
            if (!peelingMentor)
                return true;
        }
        // Stop isolated solo flank leaps (zero allies even within 2 tiles, zero attack AP left) into enemy convergence
        // (allow BF frontliners to rush pure light-melee archer swarms like Goblin24, NOT Nomad Executioner/Desert Devil hybrids!).
        if (exp.AdjAllies == 0 && exp.NearAllies2 == 0 && _apAfter < minAtkAP
            && !(_info.LightMeleeVolleyRush && !isFragile && exp.AdjEnemies <= 1)
            && (exp.AdjEnemies >= 1 || exp.ThreatDist2 >= 2 || exp.Polearms2 >= 1))
            return true;
        // Stop unshielded melee brothers (e.g. 2H Hammer/Sword) from sprinting 3+ tiles ahead of the frontline on opening R1-R2
        // into isolated forward tiles (dAllies == 0, no shield/undead support, zero attack AP left) where enemies swarm them next turn!
        // Restrict to opening rounds (<= 2) so mid/late-battle flankers returning from killing backline Priests never freeze in Idle!
        local moveDist = _actor.getTile().getDistanceTo(_destTile);
        if (::Time.getRound() <= 2 && moveDist >= 3 && _apAfter < minAtkAP
            && !(_info.LightMeleeVolleyRush && !isFragile && exp.AdjEnemies <= 1))
        {
            if (_info.HybridRangedHeavyMelee && exp.AdjShieldAllies == 0
                && (exp.AdjEnemies >= 1 || (exp.Polearms2 >= 1 && exp.AdjAllies < 2)))
                return true;
            if (exp.AdjAllies == 0 && exp.AdjShieldAllies == 0)
            {
                local nearEnemies3 = 0;
                foreach (foe in _info.Enemies)
                {
                    if (this.isDangerousMeleeEnemy(foe) && _destTile.getDistanceTo(foe.getTile()) <= 3)
                        ++nearEnemies3;
                }
                if (nearEnemies3 >= 2)
                    return true;
            }
        }
        // On opening R1-R2, prevent unshielded frontliners from stepping 2+ tiles into ZoC with insufficient post-move AP to strike
        // (using dynamic previewSkillCostsAfterMove AP, so Vigorous Assault / Vanquisher bros who CAN strike after moving 2 tiles are never blocked!)
        // right in front of enemy polearms / 3+ convergence traps without an adjacent Shieldbearer protecting them!
        if (::Time.getRound() <= 2 && moveDist >= 2 && _apAfter < minAtkAP
            && exp.AdjEnemies >= 1 && exp.AdjShieldAllies == 0 && (exp.Polearms2 >= 1 || exp.PotentialSurround >= 3)
            && !(_info.LightMeleeVolleyRush && !isFragile && exp.AdjEnemies <= 1))
            return true;
        // Never walk into a Halberdier/Ancient Polearm kill-box (2+ adjacent + reach-2 polearms) with zero shield support and zero attack AP left!
        if (exp.AdjEnemies >= 2 && (exp.Polearms2 >= 2 || (exp.Polearms2 >= 1 && mdef < 28)) && exp.AdjShieldAllies == 0 && _apAfter < minAtkAP && mdef < 35)
            return true;
        if (exp.AdjEnemies >= 2 && exp.AdjAllies == 0 && _apAfter < minAtkAP && (exp.Polearms2 >= 1 || exp.ThreatDist2 >= 2) && mdef < 30)
            return true;
        if (!hasDefPerk && !hasUnderdog && exp.AdjEnemies >= 3 && exp.AdjShieldAllies == 0)
            return true;
        if (isFragile && exp.AdjAllies == 0 && exp.AdjEnemies >= 2)
            return true;
        if (isFragile && exp.AdjAllies == 0 && exp.AdjEnemies >= 1 && exp.ThreatDist2 >= 2)
            return true;
        // Gen 37: Fragile unshielded melee (e.g. light-armor / <20 MDef Duelists with Vigorous Assault)
        // must never solo-dive (AdjAllies == 0) into enemy convergence (PotentialSurround >= 3 or R1-R2 >= 2-tile leap),
        // even when Vigorous Assault leaves AP for a single swing!
        if (isFragile && exp.AdjAllies == 0 && exp.AdjEnemies >= 1 && _info.ActiveEnemies > 2)
        {
            local peelingChiefFrag = false;
            foreach (bro in _info.Brothers)
            {
                if (this.isCasterRole(bro) && _destTile.getDistanceTo(bro.getTile()) <= 2)
                {
                    peelingChiefFrag = true;
                    break;
                }
            }
            if (!peelingChiefFrag)
            {
                if (exp.PotentialSurround >= 3)
                    return true;
                if (::Time.getRound() <= 2 && moveDist >= 2 && !(_info.LightMeleeVolleyRush && exp.PotentialSurround <= 2))
                    return true;
            }
        }
        // Prevent fragile low-MDef or no-BF/no-Nimble 1H unshielded bros from burning AP walking into melee contact with zero AP left to strike
        // against non-ranged/non-caster melee waves (do NOT paralyze 2H 6-AP heavy frontliners who normally move 2 tiles!).
        if (isFragile && (mdef < 18 || !hasDefPerk) && minAtkAP <= 4 && _apAfter < minAtkAP)
        {
            if (exp.AdjEnemies >= 2)
                return true;
            if (exp.AdjAllies == 0 && (exp.AdjEnemies >= 1 || exp.ThreatDist2 >= 2))
                return true;
            if (exp.PotentialSurround >= 3 && exp.AdjShieldAllies == 0)
                return true;
            local urgentAdvance = _info.EnemyProjectileRanged >= 3.0 || _info.EnemyUrgentCasters > 0 || _info.EnemyChargers >= 3;
            if (!urgentAdvance && exp.AdjEnemies >= 1 && exp.AdjShieldAllies == 0)
            {
                // Still allow peeling an enemy standing within 2 tiles of our Mentor.
                local peelingChief = false;
                foreach (bro in _info.Brothers)
                {
                    if (this.isCasterRole(bro) && _destTile.getDistanceTo(bro.getTile()) <= 2)
                    {
                        peelingChief = true;
                        break;
                    }
                }
                if (!peelingChief)
                    return true;
            }
        }
        if (this.shouldWoundedRetreat(_actor, _info) && exp.AdjEnemies >= 1)
            return true;
        // Gen 39 FAVORABLE survival-first anti-dive: when already winning, unshielded non-Underdog DPS must not jump into 3+ convergence pockets without shield cover!
        if (_info != null && ("IsFavorable" in _info) && _info.IsFavorable && _info.ActiveEnemies > 2
            && !hasUnderdog && exp.AdjShieldAllies == 0 && exp.PotentialSurround >= 3 && (exp.AdjEnemies >= 2 || hpPct <= 0.72))
            return true;
        if (hpPct <= 0.35 && mdef < 18 && (exp.AdjEnemies >= 2 || (exp.AdjEnemies >= 1 && exp.AdjAllies == 0)))
            return true;
        return false;
    },

    // Check if a target enemy is afflicted by any necromantic debuff.
    function hasNecroDebuff( _target )
    {
        if (_target == null || ::MSU.isNull(_target)) return false;
        local skills = _target.getSkills();
        if (skills == null) return false;
        if (skills.hasSkill("effects.pale_weaken") || skills.hasSkill("effects.bgp_curse_of_ages")
            || skills.hasSkill("effects.pale_corpse_poison") || skills.hasSkill("effects.bgp_undead_poison")
            || skills.hasSkill("effects.pale_prey"))
            return true;
        local st = skills.getSkillByID("effects.staggered");
        return st != null && ("BGP_FromCorpseExplosion" in st.m) && st.m.BGP_FromCorpseExplosion;
    },

    // Smart evaluation & tile selection for regular combat pets (warhounds, dreadwolves, beasts - NOT Pale Sovereign Lich King).
    // Holds pets during the opening so they don't suicide on Round 1-2 and feed enemy Confident morale;
    // unleashes when: (1) owner is surrounded / low HP needing survival peel, (2) owner needs surround hit-chance bonus
    // against a tough/high-value engaged enemy and can attack same turn, or (3) late battle / enemy routing cleanup.
    function evaluateSmartPetUnleash( _behavior, _entity, _skill )
    {
        local myTile = _entity.getTile();
        local info = this.assessBattle(_entity, _behavior.getAgent());
        if (info.Enemies.len() == 0)
            return { Score = 0.0, Tile = null };

        local round = ::Time.getRound();
        local ap = _entity.getActionPoints();
        local unleashAP = _skill.getActionPointCost();
        local hpPct = _entity.getHitpointsPct();
        local hasInjury = _entity.getSkills().hasSkillOfType(::Const.SkillType.TemporaryInjury);
        local isShield = ::BGP.hasShield(_entity);
        local meleeAdj = this.countDangerousMeleeAdjacent(_entity, info.Enemies);
        local alliesAdj = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local nt = myTile.getNextTile(d);
            if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_entity) && nt.getEntity().isAlive())
                ++alliesAdj;
        }

        // Count active vs fleeing enemies & detect any threatened fragile/Mentor ally nearby.
        local activeEnemies = 0;
        local fleeingEnemies = 0;
        foreach (foe in info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) ++fleeingEnemies;
            else ++activeEnemies;
        }
        local fragileThreatTile = null;
        foreach (bro in info.Brothers)
        {
            if (bro.getID() == _entity.getID()) continue;
            if (!(this.isCasterRole(bro) || this.isRangedRole(bro) || bro.getHitpointsPct() <= 0.40)) continue;
            local bt = bro.getTile();
            if (myTile.getDistanceTo(bt) > 2) continue;
            if (bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions()) > 0)
            {
                fragileThreatTile = bt;
                break;
            }
        }

        // Trigger 1: Emergency survival / peel (stricter on Round 1; on Round 2 allow fragile unshielded owners in 2+ melee to peel early).
        local emergencySurvival = (round <= 1)
            ? ((meleeAdj >= 3 && (!isShield || hpPct <= 0.60))
                || (meleeAdj >= 1 && hpPct <= 0.50))
            : (round == 2)
                ? ((meleeAdj >= 3 && (!isShield || hpPct <= 0.60))
                    || (meleeAdj >= 2 && this.isFragileMelee(_entity))
                    || (meleeAdj >= 1 && hpPct <= 0.55)
                    || (fragileThreatTile != null))
            : ((meleeAdj >= 3)
                || (meleeAdj >= 2 && (!isShield || hpPct <= 0.60 || alliesAdj == 0))
                || (meleeAdj >= 1 && (hpPct <= 0.50 || (hasInjury && hpPct <= 0.65)))
                || (fragileThreatTile != null));

        local urgentTargets = [];
        if (this.FeatureSwitches.G82LivingTactics && !emergencySurvival && !_entity.getFlags().has("undead"))
        {
            foreach (foe in info.Enemies)
            {
                local ft = foe.getTile();
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || myTile.getDistanceTo(ft) > 2) continue;
                if (foe.ClassName == "ghost" || foe.ClassName == "rf_banshee")
                    urgentTargets.push(ft);
                else if (foe.ClassName == "orc_berserker" && !foe.isTurnDone() && !foe.getCurrentProperties().IsRooted)
                {
                    foreach (ally in info.Brothers)
                    {
                        local at = ally.getTile();
                        if (!::BGP.hasShield(ally) && (this.isRangedRole(ally) || ally.getHitpointsPct() <= 0.55)
                            && myTile.getDistanceTo(at) <= 2 && ft.getDistanceTo(at) <= 2)
                        {
                            urgentTargets.push(ft);
                            break;
                        }
                    }
                }
            }
            emergencySurvival = urgentTargets.len() > 0;
        }

        // Trigger 2: Surround hit-chance bonus against a tough/evasive/high-value engaged enemy (mid-battle, Round >= 2, melee joined).
        local surroundTarget = null;
        local surroundNeed = false;
        if (!emergencySurvival && round >= 2 && meleeAdj >= 1 && info.EngagedBrothers >= 1)
        {
            local atk = this.cheapestMeleeSkill(_entity);
            local canComboAtk = atk != null && (ap - unleashAP >= atk.getActionPointCost());
            local bestTargetScore = 0.0;
            foreach (foe in info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                if (myTile.getDistanceTo(ft) != 1 || ::Math.abs(myTile.Level - ft.Level) > 1) continue;
                local hit = 70;
                if (atk != null) { try { hit = atk.getHitchance(foe); } catch (e) {} }
                local tough = foe.getSkills().hasSkill("racial.champion") || foe.isArmedWithShield()
                    || foe.getHitpointsMax() >= 115 || foe.getCurrentProperties().getMeleeDefense() >= 20;
                if ((hit <= 68 || tough) && (canComboAtk || round >= 3))
                {
                    local ts = (100 - hit) + (tough ? 25.0 : 0.0) + (foe.getSkills().hasSkill("racial.champion") ? 30.0 : 0.0);
                    if (ts > bestTargetScore) { bestTargetScore = ts; surroundTarget = foe; }
                }
            }
            if (surroundTarget != null)
                surroundNeed = true;
        }

        // Trigger 3: Safe late-battle cleanup or enemy routing chase.
        local safeCleanup = ::Tactical.Entities.isEnemyRetreating()
            || (fleeingEnemies >= 2 && fleeingEnemies >= activeEnemies)
            || (round >= 5 && activeEnemies > 0 && activeEnemies <= 5 && info.EngagedBrothers >= 1);

        // Gen 77 (#8 `G77PetLateCleanupHold`): Hold non-summon companion pets out of R2-R4 meatgrinder
        // in large camps (>=8 active foes) unless emergency; unleash for mid/late cleanup or exposed caster/Necro pursuit.
        if (this.FeatureSwitches.G77PetLateCleanupHold && !emergencySurvival)
        {
            local exposedCaster = false;
            foreach (foeC in info.Enemies)
            {
                if (foeC.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local cnC = foeC.ClassName;
                local skC = foeC.getSkills();
                if ((cnC == "necromancer" || cnC == "goblin_shaman" || cnC == "goblin_overseer"
                    || cnC == "skeleton_priest" || cnC == "desert_stalker" || cnC == "master_archer"
                    || skC.hasSkill("actives.raise_undead") || skC.hasSkill("actives.horror") || skC.hasSkill("actives.miasma"))
                    && myTile.getDistanceTo(foeC.getTile()) <= 7)
                {
                    exposedCaster = true;
                    break;
                }
            }
            local lateWindow = (round >= 5 && activeEnemies <= 9 && info.EngagedBrothers >= 1) || (round >= 6 && exposedCaster);
            if (activeEnemies >= 8 && round <= 4 && surroundNeed)
            {
                surroundNeed = false;
                ++this.Perf.G77PetHold;
            }
            if (lateWindow)
                safeCleanup = true;
        }

        // Gen 63 (#7): Never unleash non-emergency warhounds while squad is in HoldLine or before frontline contact!
        if (!emergencySurvival && !safeCleanup && (info.HoldLine || (info.EngagedBrothers == 0 && info.FrontlineMinDist > 2)))
            return { Score = 0.0, Tile = null };

        if (!emergencySurvival && !surroundNeed && !safeCleanup)
            return { Score = 0.0, Tile = null };

        // Score every valid adjacent empty tile for optimal surround & pet survivability.
        local bestTile = null;
        local bestTileScore = -9999.0;
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local tile = myTile.getNextTile(d);
            // Use full isUsableOn() so elevation/range rules match skill execution on cliffs.
            if (!tile.IsEmpty || !_skill.isUsableOn(tile, myTile)) continue;
            if (_behavior.hasNegativeTileEffect(tile, _entity)) continue;

            local adjDang = 0;
            local adjAllies = 0;
            local adjToSurround = (surroundTarget != null && tile.getDistanceTo(surroundTarget.getTile()) == 1 && ::Math.abs(tile.Level - surroundTarget.getTile().Level) <= 1);
            local adjToAnyMelee = false;
            local screensFragile = (fragileThreatTile != null && tile.getDistanceTo(fragileThreatTile) <= 2);
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!tile.hasNextTile(d2)) continue;
                local n = tile.getNextTile(d2);
                if (!n.IsOccupiedByActor || ::Math.abs(n.Level - tile.Level) > 1) continue;
                local occ = n.getEntity();
                if (!occ.isAlive()) continue;
                if (occ.isAlliedWith(_entity)) ++adjAllies;
                else if (this.isDangerousMeleeEnemy(occ)) { ++adjDang; adjToAnyMelee = true; }
            }

            if (urgentTargets.len() > 0)
            {
                local protects = false;
                foreach (ft in urgentTargets)
                {
                    if (tile.getDistanceTo(ft) == 1 && ::Math.abs(tile.Level - ft.Level) <= 1)
                    {
                        protects = true;
                        break;
                    }
                }
                if (!protects || adjDang >= 3) continue;
            }

            // For non-emergency surround/cleanup, NEVER drop a fragile pet directly adjacent to 3+ dangerous enemies!
            if (!emergencySurvival && adjDang >= 3)
                continue;
            // For surround trigger, require the pet tile to actually flank the target (or at least an adjacent enemy).
            if (surroundNeed && !emergencySurvival && !adjToSurround && !adjToAnyMelee)
                continue;

            local ts = 20.0 + ::Math.min(3, adjAllies) * 6.0;
            if (adjToSurround) ts += 40.0;
            else if (adjToAnyMelee) ts += 18.0;
            if (screensFragile) ts += 28.0;
            if (adjDang >= 3) ts -= (adjDang - 2) * 35.0;
            else if (adjDang == 2) ts -= 8.0;
            if (tile.IsBadTerrain) ts -= 8.0;

            if (ts > bestTileScore)
            {
                bestTileScore = ts;
                bestTile = tile;
            }
        }

        if (bestTile == null)
            return { Score = 0.0, Tile = null };

        // Score above normal weapon attack (~150-400) so owner unleashes FIRST to gain +5% surround hit bonus before swinging,
        // while staying below emergency Rotation / Shieldwall (~900) unless truly critical.
        local finalScore = 0.0;
        if (emergencySurvival)
            finalScore = (hpPct <= 0.45 || meleeAdj >= 3) ? 820.0 : 620.0;
        else if (surroundNeed)
            finalScore = 540.0;
        else if (safeCleanup)
            finalScore = 460.0;

        return { Score = finalScore, Tile = bestTile };
    },

    // Gen 70 (P2v5): Pure O(1) zero-shot-loss safe 1-tile step before shooting for ranged units
    // (hill climb +10%, cover clear +18%, outer-range close, and throwing d=4->3 sweet-spot entry).
    // Strictly zero getHitchance / getExpectedDamage calls and zero getHostilesNum()!
    function findRangedMoveThenShootTile( _behavior, _actor, _info )
    {
        if (!this.FeatureSwitches.G70RangedMoveThenShoot || _actor == null || _info == null)
            return null;
        if (this.isStepOverBudget65(_actor))
            return null;
        if (_actor.getFaction() != ::Const.Faction.Player || !this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        if (!_actor.isArmedWithRangedWeapon() || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local w = _actor.getMainhandItem();
        if (w == null || !this.hasUsableRangedAmmo(_actor, w))
            return null;

        local isXbow = false, isFirearm = false, isThrow = false, isBow = false;
        try { isXbow = w.isWeaponType(::Const.Items.WeaponType.Crossbow); } catch (e) {}
        try { isFirearm = w.isWeaponType(::Const.Items.WeaponType.Firearm); } catch (e) {}
        try { isThrow = w.isWeaponType(::Const.Items.WeaponType.Throwing); } catch (e) {}
        try { isBow = w.isWeaponType(::Const.Items.WeaponType.Bow); } catch (e) {}
        if (isXbow || isFirearm)
        {
            local loaded = true;
            try { if ("isLoaded" in w) loaded = w.isLoaded(); } catch (e) {}
            if (!loaded)
                return null;
        }
        // Respect FALLBACK_REAR opening high-ground discipline
        if (::Time.getRound() <= 2 && _info.OpeningPlan != null && _info.OpeningPlan.Mode == "FALLBACK_REAR")
            return null;

        local _t0 = ::Time.getExactTime();
        // Fast AP/skill pre-filter BEFORE scanning enemies!
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFlags().has("undead") ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
        local rngSks = [];
        local minSkAPAny = 99;
        foreach (sk in _actor.getSkills().m.Skills)
        {
            if (!sk.isAttack() || !sk.isRanged() || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()) continue;
            if (sk.getID() == "actives.fire_handgonne") continue;
            local sAP = sk.getActionPointCost();
            if (ap >= sAP && availFat >= sk.getFatigueCost())
            {
                rngSks.push(sk);
                if (sAP < minSkAPAny) minSkAPAny = sAP;
            }
        }
        if (rngSks.len() == 0 || ap - minSkAPAny < 2)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }
        if (isXbow)
        {
            local rlChk = _actor.getSkills().getSkillByID("actives.reload_bolt");
            local rlAPChk = rlChk != null ? rlChk.getActionPointCost() : 4;
            if (ap >= minSkAPAny + rlAPChk && ap - (minSkAPAny + rlAPChk) < 2)
            {
                this.addStepNetElapsed(_actor, _t0);
                return null;
            }
        }

        local shootTargets = [];
        local meleeFoes = [];
        local eShooters = [];
        local allLiveE = [];
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            allLiveE.push(foe);
            local isGhost = foe.getFlags().has("ghost") || foe.ClassName == "ghost" || foe.ClassName == "rf_banshee";
            if (!isGhost)
                shootTargets.push(foe);
            if (!foe.isArmedWithRangedWeapon() && !foe.getCurrentProperties().IsStunned)
                meleeFoes.push(foe);
            if (foe.isArmedWithRangedWeapon() && this.hasUsableRangedAmmo(foe, foe.getMainhandItem())
                && foe.getTile().getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                eShooters.push(foe);
        }
        if (shootTargets.len() == 0)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        local myLvl = myTile.Level;
        local curThreat = this.assessBacklineThreat(_actor, _info);
        if (curThreat.ReachableCount > 0 && curThreat.NearestDist <= 2)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }
        local curAdjEngFront = this.hasAdjEngagedFrontAlly(myTile, _actor, _info);

        local cp = _actor.getCurrentProperties();
        local vision = 7;
        try { vision = cp.getVision(); } catch (e) {}
        local hasTtr = _actor.getSkills().hasSkill("perk.rf_through_the_ranks");
        local hasAimEff = isXbow && _actor.getSkills().hasSkill("effects.rf_take_aim");

        // Pure O(1) 6-neighbor obstruction check around target tile (avoids heavy getBlockedTiles & isUsableOn inside loops)
        local hereShots = [];
        local hasQuickHere = false;
        local minShotAP = 99;
        local minShotFat = 99;
        local allHereDist4Plus = true;
        foreach (foe in shootTargets)
        {
            local ft = foe.getTile();
            local d0 = myTile.getDistanceTo(ft);
            if (d0 > 10) continue;
            local matchedSk = null;
            foreach (sk in rngSks)
            {
                local sid = sk.getID();
                local noElev = (sid == "actives.shoot_stake" || sid == "actives.fire_handgonne");
                local maxR = sk.getMaxRange();
                local lvlAdv = noElev ? 0 : (maxR >= 4 ? ::Math.max(0, myLvl - ft.Level) : 0);
                if (d0 < sk.getMinRange() || d0 > maxR + lvlAdv) continue;
                if (matchedSk == null || sk.getActionPointCost() < matchedSk.getActionPointCost())
                    matchedSk = sk;
            }
            if (matchedSk == null) continue;
            if (!myTile.hasLineOfSightTo(ft, ::Math.max(1, vision) + ::Math.max(0, myLvl - ft.Level)))
                continue;
            local blkFlag = 0;
            if (!hasAimEff && !hasTtr)
            {
                for (local bd = 0; bd < 6; ++bd)
                {
                    if (!ft.hasNextTile(bd)) continue;
                    local bt = ft.getNextTile(bd);
                    local bDist = bt.getDistanceTo(myTile);
                    if (bt.IsOccupiedByActor && bDist < d0)
                    {
                        // Exact BB shooting-over-shoulder rule: friendly units directly adjacent to shooter (`bDist <= 1`) never block.
                        local bEnt = bt.getEntity();
                        if (bDist <= 1 && bEnt != null && bEnt.isAlliedWith(_actor))
                            continue;
                        blkFlag = 1;
                        break;
                    }
                }
            }
            hereShots.push({ Foe = foe, Tile = ft, Skill = matchedSk, Dist = d0, Blk = blkFlag });
            if (d0 < 4) allHereDist4Plus = false;
            local skAP = matchedSk.getActionPointCost();
            local skFat = matchedSk.getFatigueCost();
            if (skAP <= 4) hasQuickHere = true;
            if (skAP < minShotAP) minShotAP = skAP;
            if (skFat < minShotFat) minShotFat = skFat;
        }
        if (hereShots.len() == 0)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        // Zero-shot-loss / zero-reload-loss action economy budget (exact P2v5 rules)
        local reqApAfter = minShotAP;
        local reqFatAfter = minShotFat;
        if (isXbow)
        {
            local rlSk = _actor.getSkills().getSkillByID("actives.reload_bolt");
            local rlAP = rlSk != null ? rlSk.getActionPointCost() : 4;
            local rlFat = rlSk != null ? rlSk.getFatigueCost() : 15;
            local shAP = minShotAP < 99 ? minShotAP : 3;
            if (ap >= shAP + rlAP)
            {
                reqApAfter = shAP + rlAP;
                reqFatAfter = minShotFat + rlFat;
            }
            else
            {
                reqApAfter = shAP;
                reqFatAfter = minShotFat;
            }
        }
        else if (!isFirearm)
        {
            if (hasQuickHere && ap >= minShotAP * 2)
            {
                if (isThrow && allHereDist4Plus)
                {
                    reqApAfter = minShotAP;
                    reqFatAfter = minShotFat;
                }
                else
                {
                    reqApAfter = minShotAP * 2;
                    reqFatAfter = minShotFat * 2;
                }
            }
        }

        local maxStepAP = ap - reqApAfter;
        if (maxStepAP < 2)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        local frontAllies = [];
        local frontMinMelee = 99;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID() || this.isRangedRole(bro) || this.isCasterRole(bro)) continue;
            frontAllies.push(bro);
            local bt = bro.getTile();
            foreach (mf in meleeFoes)
            {
                local dm = bt.getDistanceTo(mf.getTile());
                if (dm < frontMinMelee) frontMinMelee = dm;
            }
        }

        local curMinArch = 99;
        foreach (es in eShooters)
        {
            local da = myTile.getDistanceTo(es.getTile());
            if (da < curMinArch) curMinArch = da;
        }
        local hasAdjAllyCoverO1 = function( tChk, selfActor, shList )
        {
            if (shList.len() == 0) return true;
            for (local dc = 0; dc < 6; ++dc)
            {
                if (!tChk.hasNextTile(dc)) continue;
                local nt = tChk.getNextTile(dc);
                if (!nt.IsOccupiedByActor) continue;
                local oc = nt.getEntity();
                if (oc == null || ::MSU.isNull(oc) || !oc.isAlive() || oc.getID() == selfActor.getID() || !oc.isAlliedWith(selfActor)) continue;
                foreach (es in shList)
                {
                    local est = es.getTile();
                    local dT = tChk.getDistanceTo(est);
                    if (dT <= 9 && nt.getDistanceTo(est) < dT)
                        return true;
                }
            }
            return false;
        };
        local curHasRCov = hasAdjAllyCoverO1(myTile, _actor, eShooters);
        local perTileVal = isThrow ? 15.0 : (isXbow ? 3.0 : (hasQuickHere ? 4.0 : 2.5));
        local wMaxR = 6;
        try { wMaxR = w.getRangeMax(); } catch (e) {}
        local outerRThresh = isThrow ? 4 : ::Math.max(6, wMaxR);
        local fatHeadroom = _actor.getFlags().has("undead") ? 0 : 24;

        // Pure O(1) baseline anchor target selection from current tile
        local bestHereVal = -999.0;
        local anchorFoe = null;
        local anchorTile = null;
        local anchorSk = null;
        local anchorD0 = 99;
        local anchorBlk0 = 0;
        foreach (hs in hereShots)
        {
            local kVal = (hs.Blk == 0 ? 0.0 : -18.0) - hs.Dist.tofloat() * perTileVal
                + (myLvl > hs.Tile.Level ? 10.0 : 0.0)
                + (hs.Foe.getHitpointsPct() <= 0.50 ? 8.0 : 0.0);
            if (kVal > bestHereVal)
            {
                bestHereVal = kVal;
                anchorFoe = hs.Foe;
                anchorTile = hs.Tile;
                anchorSk = hs.Skill;
                anchorD0 = hs.Dist;
                anchorBlk0 = hs.Blk;
            }
        }
        if (anchorFoe == null || anchorSk == null)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        local needRangeClose = (anchorD0 >= outerRThresh) || (isBow && !hasQuickHere && anchorD0 >= 7);
        local maxTrav = 1;
        try { maxTrav = _actor.getMaxTraversibleLevels(); } catch (e) {}
        local anchorSkID = anchorSk.getID();
        local noElevAnc = (anchorSkID == "actives.shoot_stake" || anchorSkID == "actives.fire_handgonne");
        local ancMinR = anchorSk.getMinRange();
        local ancMaxR = anchorSk.getMaxRange();
        local ancLvl = anchorTile.Level;
        local eProj = _info.EnemyProjectileRanged;

        local bestDest = null;
        local bestGain = 0.0;
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!myTile.hasNextTile(dir)) continue;
            local dest = myTile.getNextTile(dir);
            if (!dest.IsEmpty || dest.IsBadTerrain || _behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            local dLvl = dest.Level;
            if (dLvl < myLvl || ::Math.abs(dLvl - myLvl) > maxTrav) continue;

            // Pure O(1) adjacent step cost check (ZERO navigator.findPath calls in loop!)
            local stCost = this.stepMoveCostO1(_actor, myTile, dest);
            if (stCost.AP > maxStepAP || stCost.Fat + reqFatAfter + fatHeadroom > availFat) continue;

            // True enemy next-turn reachability check (allows safe Row-2 shoulder-shooting directly behind engaged frontline allies!)
            local newMinMelee = 99;
            local destReachableThreat = false;
            foreach (mf in meleeFoes)
            {
                local mft = mf.getTile();
                local dm = dest.getDistanceTo(mft);
                if (dm < newMinMelee) newMinMelee = dm;
                if (dm <= 1 || this.canEnemyReachBacklineTile(mf, dest, _actor))
                {
                    destReachableThreat = true;
                    break;
                }
            }
            if (destReachableThreat) continue;
            local isSafeRow2 = this.hasAdjEngagedFrontAlly(dest, _actor, _info) && newMinMelee >= 2;
            if (!isSafeRow2 && newMinMelee < 3) continue;

            local minAnyE = 99;
            foreach (ef in allLiveE)
            {
                local de = dest.getDistanceTo(ef.getTile());
                if (de < minAnyE) minAnyE = de;
            }
            if (minAnyE < ((isThrow || isSafeRow2) ? 2 : 3)) continue;
            if (frontMinMelee < 99 && !isSafeRow2 && newMinMelee < frontMinMelee && dLvl <= myLvl) continue;

            if (frontAllies.len() > 0)
            {
                local nearA1 = 0, nearA2 = 0;
                foreach (al in frontAllies)
                {
                    local da = dest.getDistanceTo(al.getTile());
                    if (da <= 1) ++nearA1;
                    if (da <= 2) ++nearA2;
                }
                if (nearA1 == 0 && nearA2 < 2 && dLvl <= myLvl) continue;
            }
            if (::Time.getRound() <= 2 && _info.HoldLine && dLvl <= myLvl && anchorBlk0 == 0 && !isSafeRow2) continue;

            // Enemy sniper cover & danger guard (adjacent frontline ally in Row 2 also grants soft ranged cover)
            local newHasRCov = true;
            if (eShooters.len() > 0)
            {
                local newMinArch = 99;
                foreach (es in eShooters)
                {
                    local da = dest.getDistanceTo(es.getTile());
                    if (da < newMinArch) newMinArch = da;
                }
                newHasRCov = hasAdjAllyCoverO1(dest, _actor, eShooters);
                if (curHasRCov && !newHasRCov && dLvl <= myLvl && newMinArch <= 9) continue;
                local archDangerR = eProj >= 8.0 ? 9 : 7;
                if (eProj >= 4.0 && newMinArch < curMinArch && newMinArch <= archDangerR && dLvl <= myLvl)
                {
                    if (!((anchorBlk0 > 0 || isSafeRow2) && newHasRCov && eProj < 8.0))
                        continue;
                }
            }

            // Pure O(1) shot improvement vs anchor target (with exact BB over-the-shoulder friendly exemption!)
            local dNew = dest.getDistanceTo(anchorTile);
            local lvlAdvNew = noElevAnc ? 0 : (ancMaxR >= 4 ? ::Math.max(0, dLvl - ancLvl) : 0);
            if (dNew < ancMinR || dNew > ancMaxR + lvlAdvNew) continue;
            if (!dest.hasLineOfSightTo(anchorTile, ::Math.max(1, vision) + ::Math.max(0, dLvl - ancLvl))) continue;

            local blkNew = 0;
            if (!hasAimEff && !hasTtr)
            {
                for (local bd2 = 0; bd2 < 6; ++bd2)
                {
                    if (!anchorTile.hasNextTile(bd2)) continue;
                    local bt2 = anchorTile.getNextTile(bd2);
                    local bDist2 = bt2.getDistanceTo(dest);
                    if (bt2.IsOccupiedByActor && bDist2 < dNew)
                    {
                        local bEnt2 = bt2.getEntity();
                        if (bDist2 <= 1 && bEnt2 != null && bEnt2.isAlliedWith(_actor))
                            continue;
                        blkNew = 1;
                        break;
                    }
                }
            }
            if (blkNew > anchorBlk0) continue;

            local climbsHill = dLvl > myLvl;
            local clearsCover = anchorBlk0 > 0 && blkNew == 0;
            local closesOuter = needRangeClose && dNew < anchorD0;
            local entersRow2Shoot = isSafeRow2 && !curAdjEngFront && blkNew == 0 && dNew < anchorD0 && dNew >= 2;
            if (isXbow)
            {
                if (!(climbsHill || (clearsCover && (eProj < 4.0 || newHasRCov)) || entersRow2Shoot)) continue;
            }
            else if (!(climbsHill || clearsCover || closesOuter || entersRow2Shoot))
            {
                continue;
            }

            local distGain = (anchorD0 - dNew).tofloat() * perTileVal;
            local elevGain = climbsHill ? 10.0 : 0.0;
            local coverGain = clearsCover ? 18.0 : 0.0;
            local row2Gain = entersRow2Shoot ? (dNew == 2 ? 14.0 : 10.0) : (isSafeRow2 && clearsCover ? 6.0 : 0.0);
            local sweetGain = (isThrow && anchorD0 >= 4 && dNew <= 3) ? 12.0 : 0.0;
            local totGain = distGain + elevGain + coverGain + row2Gain + sweetGain;
            if (totGain < (isXbow ? 8.0 : 2.5)) continue;

            local sc = totGain + (dLvl - myLvl).tofloat() * 4.0 - stCost.AP.tofloat() * 0.5;
            if (sc > bestGain)
            {
                bestGain = sc;
                bestDest = dest;
            }
        }
        this.addStepNetElapsed(_actor, _t0);
        return bestDest;
    },

    // Bannerman Pre-Rally Approach: before blowing Rally the Troops (5 AP, 4-tile radius, -10 Resolve per hex),
    // step 1-2 safe tiles closer using leftover AP (`<= ap - ralAP`, up to 4 AP) whenever that brings
    // out-of-range fleeing/breaking allies inside 4 tiles or strictly cuts the `-10 * dist` penalty!
    function findBannermanPreRallyTile( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ralSk = _actor.getSkills().getSkillByID("actives.rally_the_troops");
        if (ralSk == null || ralSk.isHidden() || !ralSk.isUsable() || !ralSk.isAffordable())
            return null;

        local ralAP = ralSk.getActionPointCost();
        local ralFat = ralSk.getFatigueCost();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFlags().has("undead") ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
        if (ap < ralAP + 2 || availFat < ralFat + 4)
            return null;

        local distressed = [];
        foreach (a in ::Tactical.Entities.getInstancesOfFaction(_actor.getFaction()))
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || a.getID() == _actor.getID()) continue;
            if (a.getFlags().has("undead")) continue;
            local ms = a.getMoraleState();
            if (ms == ::Const.MoraleState.Ignore || ms >= ::Const.MoraleState.Steady) continue;
            local at = a.getTile();
            if (myTile.getDistanceTo(at) > 7) continue;
            local w = (ms == ::Const.MoraleState.Fleeing) ? 3.2 : ((ms == ::Const.MoraleState.Breaking) ? 2.4 : 1.0);
            distressed.push({ Tile = at, Weight = w, Severe = (ms <= ::Const.MoraleState.Breaking) });
        }
        if (distressed.len() == 0)
            return null;

        local evalUtil = function( _tile ) {
            local u = 0.0, nSev = 0, nWav = 0;
            foreach (da in distressed)
            {
                local d = _tile.getDistanceTo(da.Tile);
                if (d <= 4)
                {
                    u += da.Weight * (55.0 - 10.0 * d.tofloat());
                    if (da.Severe) ++nSev;
                    else ++nWav;
                }
            }
            return { Util = u, Severe = nSev, Wavering = nWav };
        };

        local curRes = evalUtil(myTile);
        local maxMoveAP = ::Math.min(4, ap - ralAP);
        if (maxMoveAP < 2)
            return null;
        local maxSteps = maxMoveAP >= 4 ? 2 : 1;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local bestTile = null;
        local bestScore = -9999.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;

            local nRes = evalUtil(dest);
            if (nRes.Severe == 0 && nRes.Wavering < 2) continue;
            if (nRes.Util < curRes.Util + 10.0) continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                continue;
            if (availFat - cost.FatigueRequired < ralFat)
                continue;

            local minUnpinnedFoe = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.isArmedWithRangedWeapon() || foe.getCurrentProperties().IsStunned) continue;
                local ft = foe.getTile();
                if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                {
                    local df = dest.getDistanceTo(ft);
                    if (df < minUnpinnedFoe) minUnpinnedFoe = df;
                }
            }
            local dangerPen = (minUnpinnedFoe <= 2) ? 8.0 : 0.0;
            local sc = nRes.Util - dangerPen + (dest.Level - myTile.Level) * 3.0 - cost.ActionPointsRequired * 0.8;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        return bestTile;
    }
}) F[_k] <- _v;
