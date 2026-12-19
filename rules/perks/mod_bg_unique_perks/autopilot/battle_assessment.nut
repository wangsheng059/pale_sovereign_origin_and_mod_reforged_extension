// Unit dynamic profiles, battlefield assessment, threat counters, and Shieldwall / aggro EV.
local A = ::BGP.Autopilot;
local F = A.Frontline;

if (!("include" in ::getroottable()) && !("getUnitDynamicProfile" in F))
{
    local _pfx = "";
    try { local _pf = ::file("rules/perks/mod_bg_unique_perks/autopilot/unit_and_weapon_profile.nut", "r"); _pf.close(); }
    catch (_e) { _pfx = "../"; }
    dofile(_pfx + "rules/perks/mod_bg_unique_perks/autopilot/unit_and_weapon_profile.nut");
    dofile(_pfx + "rules/perks/mod_bg_unique_perks/autopilot/tile_risk_and_spearwall_eval.nut");
}

foreach (_k, _v in {
    function collectEnemies( _actor, _agent )
    {
        local seen = {};
        local enemies = [];
        local all = ::Tactical.Entities.getAllInstances();
        foreach (factionIdx, list in all)
        {
            if (list.len() == 0 || factionIdx == _actor.getFaction() || _actor.isAlliedWith(factionIdx))
                continue;
            foreach (e in list)
            {
                if (!this.isLivePlacedActor(e) || !e.isAttackable() || e.isNonCombatant())
                    continue;
                local et = e.getTile();
                if (e.isHiddenToPlayer() || !et.IsVisibleForPlayer)
                    continue;
                local id = e.getID();
                if (!(id in seen))
                {
                    seen[id] <- true;
                    enemies.push(e);
                }
            }
        }
        if (_agent != null)
        {
            foreach (entry in _agent.getKnownOpponents())
            {
                local e = entry.Actor;
                if (!this.isLivePlacedActor(e) || !e.isAttackable() || e.isNonCombatant())
                    continue;
                local et = e.getTile();
                if (e.isAlliedWith(_actor) || e.isHiddenToPlayer() || !et.IsVisibleForPlayer)
                    continue;
                local id = e.getID();
                if (!(id in seen))
                {
                    seen[id] <- true;
                    enemies.push(e);
                }
            }
        }
        return enemies;
    },

    // Gen 65: Maintain per-battle public observation table (`ObsEnemies`) and Reforged-isomorphic topbar counts
    // (`DiscoveredAlive`, `FogDiscovered`, `HasUndiscovered`) without ever exposing exact undiscovered count or hidden coordinates!
    function updateAndGetPublicHostiles( _actor, _agent )
    {
        local state = this.battleState();
        local round = ::Time.getRound();
        local visEnemies = (_actor != null && !::MSU.isNull(_actor)) ? this.collectEnemies(_actor, _agent) : [];
        local liveVisEnemies = [];
        local visSet = {};
        foreach (ve in visEnemies)
        {
            if (!this.isLivePlacedActor(ve))
                continue;
            local vt = ve.getTile();
            local vid = ve.getID();
            visSet[vid] <- true;
            liveVisEnemies.push(ve);
            local vp = this.getUnitDynamicProfile(ve);
            state.ObsEnemies[vid] <- {
                ID = vid,
                Cls = ve.ClassName,
                LastSeenTileID = vt.ID,
                LastSeenX = vt.SquareCoords.X,
                LastSeenY = vt.SquareCoords.Y,
                LastSeenRound = round,
                IsRanged = ve.isArmedWithRangedWeapon() || vp.HasProjectileRanged,
                Has2H = vp.Has2HMelee,
                HasShield = vp.HasShield,
                IsCaster = vp.IsCaster,
                IdealRange = ::Math.max(1, ve.getIdealRange()),
                APMax = ve.getActionPointsMax(),
                MeleeThreat = vp.MeleeThreat,
                CombatPower = vp.CombatPower
            };
        }

        local discAlive = 0;
        local hasUndisc = false;
        local aliveDiscSet = {};
        local all = ::Tactical.Entities.getAllInstances();
        foreach (fi, list in all)
        {
            if (list.len() == 0) continue;
            if (_actor != null && !::MSU.isNull(_actor))
            {
                if (fi == _actor.getFaction() || _actor.isAlliedWith(fi)) continue;
            }
            else if (fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals)
            {
                continue;
            }
            foreach (e in list)
            {
                if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap() || !e.isAttackable() || e.isNonCombatant())
                    continue;
                local eid = e.getID();
                local disc = (eid in visSet) || (eid in state.ObsEnemies);
                if (!disc)
                {
                    try { disc = e.isDiscovered(); } catch (err) { disc = false; }
                }
                if (disc)
                {
                    ++discAlive;
                    aliveDiscSet[eid] <- true;
                }
                else
                {
                    hasUndisc = true;
                }
            }
        }

        // Prune dead discovered units and clear stale last-seen tile markers that are currently inside clear friendly sight
        local deadKeys = [];
        foreach (oid, rec in state.ObsEnemies)
        {
            if (!(oid in aliveDiscSet))
                deadKeys.push(oid);
            else if (!(oid in visSet) && ("LastSeenX" in rec) && rec.LastSeenX >= 0)
            {
                try {
                    local lst = ::Tactical.getTileSquare(rec.LastSeenX, rec.LastSeenY);
                    if (lst != null && lst.IsVisibleForPlayer && !lst.IsHidingEntity)
                    {
                        rec.ClearedLastTile <- true;
                    }
                } catch (err2) {}
            }
        }
        foreach (dk in deadKeys)
            delete state.ObsEnemies[dk];

        local fogDisc = ::Math.max(0, discAlive - liveVisEnemies.len());
        return {
            Enemies = liveVisEnemies,
            VisSet = visSet,
            DiscoveredAlive = discAlive,
            FogDiscovered = fogDisc,
            HasUndiscovered = hasUndisc,
            ObsEnemies = state.ObsEnemies
        };
    },

    function assessBattle( _actor, _agent )
    {
        local state = this.battleState();
        local round = ::Time.getRound();
        local pub = this.updateAndGetPublicHostiles(_actor, _agent);
        local enemies = pub.Enemies;
        local brothers = [];
        local allAllies = [];
        local allySig = "";
        if (_actor != null && !::MSU.isNull(_actor))
        {
            local all = ::Tactical.Entities.getAllInstances();
            foreach (factionIdx, list in all)
            {
                if (list.len() == 0 || (factionIdx != _actor.getFaction() && !_actor.isAlliedWith(factionIdx)))
                    continue;
                foreach (ally in list)
                {
                    if (!this.isLivePlacedActor(ally))
                        continue;
                    allAllies.push(ally);
                    if (factionIdx == ::Const.Faction.Player)
                        brothers.push(ally);
                    local at = ally.getTile();
                    allySig += ally.getID() + "@" + at.ID + ":" + ally.getHitpoints() + ",";
                }
            }
        }
        // Key AssessCache on exact live enemy and ally ID/tile/HP signatures plus actor AP/Fatigue so
        // Berserk kills + simultaneous zombie resurrections can never collide and return stale dead actors.
        local cKey = null;
        if (state.Round == round && this.isLivePlacedActor(_actor))
        {
            local cTile = _actor.getTile();
            local enemySig = "";
            foreach (fe in enemies)
            {
                local fet = fe.getTile();
                if (fet != null)
                    enemySig += fe.getID() + "@" + fet.ID + ":" + fe.getHitpoints() + ",";
            }
            cKey = round + ":" + _actor.getID() + ":" + _actor.getActionPoints() + ":" + _actor.getFatigue() + ":" + cTile.ID + ":"
                + enemies.len() + ":" + pub.DiscoveredAlive + ":" + (pub.HasUndiscovered ? 1 : 0) + ":" + (_agent != null ? 1 : 0)
                + "|E=" + enemySig + "|A=" + allySig;
            if (state.AssessCache != null && state.AssessCache.Key == cKey && this.isAssessInfoValid(state.AssessCache.Info))
                return state.AssessCache.Info;
        }

        local playerRanged = 0.0;
        local playerProjectileRanged = 0.0;
        foreach (ally in allAllies)
        {
            local aProf = this.getUnitDynamicProfile(ally);
            local prs = this.unitRangedScore(ally, false);
            playerRanged += prs;
            if (ally.isArmedWithRangedWeapon() || aProf.HasProjectileRanged)
                playerProjectileRanged += aProf.RangedThreatScore;
        }

        local enemyRanged = 0.0;
        local enemyProjectileRanged = 0.0;
        foreach (foe in enemies)
        {
            local eProf = this.getUnitDynamicProfile(foe);
            local rs = this.unitRangedScore(foe, true);
            enemyRanged += rs;
            if (foe.isArmedWithRangedWeapon() || eProf.HasProjectileRanged)
                enemyProjectileRanged += eProf.RangedThreatScore;
        }
        // Gen 86.2: Wire recently-observed enemies from `pub.ObsEnemies` into ranged threat, geometry, and HoldLine/High-Ground memory
        // so stepping back onto rear high ground never resets HoldLine/HoldingHighGroundDef when enemies slip 1 hex out of sight.
        local obsEnemyTiles = [];
        local obsEnemyRanged = 0.0;
        local obsProjectileRanged = 0.0;
        local minObsAge = 99;
        foreach (oid, rec in pub.ObsEnemies)
        {
            if (oid in pub.VisSet)
                continue;
            local age = round - rec.LastSeenRound;
            if (age < minObsAge)
                minObsAge = age;
            local cleared = ("ClearedLastTile" in rec) && rec.ClearedLastTile;
            local isRecRanged = ("IsRanged" in rec) && rec.IsRanged;
            local isRecCaster = ("IsCaster" in rec) && rec.IsCaster;
            if (age <= 4)
            {
                local rDec = (!cleared && age <= 2) ? 1.0 : 0.75;
                if (isRecRanged)
                {
                    obsProjectileRanged += 2.5 * rDec;
                    obsEnemyRanged += 2.5 * rDec;
                }
                else if (isRecCaster)
                {
                    obsEnemyRanged += 2.5 * rDec;
                }
            }
            local lst = null;
            try {
                if (("LastSeenX" in rec) && rec.LastSeenX >= 0)
                    lst = ::Tactical.getTileSquare(rec.LastSeenX, rec.LastSeenY);
            } catch (eObsT) { lst = null; }
            if (lst != null && (!cleared || age <= 2))
            {
                obsEnemyTiles.push({
                    Tile = lst,
                    IsRanged = isRecRanged,
                    IsCaster = isRecCaster,
                    IsDangerousMelee = !(isRecRanged || isRecCaster),
                    Reach = ("IdealRange" in rec) ? rec.IdealRange : 1,
                    Age = age,
                    Cleared = cleared
                });
            }
        }
        enemyRanged += obsEnemyRanged;
        enemyProjectileRanged += obsProjectileRanged;

        local frontlineMinDist = 99;
        local engagedBrothers = 0;
        local maxBroZoc = 0;
        local activeEnemies = 0;
        local enemyChargers = 0;
        local enemyUrgentCasters = 0;
        local enemyMiasmaPriests = 0;
        local enemyStrongMelee = 0;
        local allyInHazard = false;
        foreach (ally in allAllies)
        {
            local at = ally.getTile();
            if (at != null && at.Properties.Effect != null && at.Properties.Effect.IsPositive == false
                && (ally.getFaction() == ::Const.Faction.Player || ::BGP.Champion.isGuard(ally)))
            {
                allyInHazard = true;
                break;
            }
        }
        foreach (foe in enemies)
        {
            if (!this.isLivePlacedActor(foe))
                continue;
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing)
            {
                ++activeEnemies;
                local fs = foe.getSkills();
                local ft = foe.getTile();
                if (ft == null) continue;
                local minBroDist = 99;
                foreach (bro in brothers)
                {
                    local bt = bro.getTile();
                    if (bt == null) continue;
                    local bd = ft.getDistanceTo(bt);
                    if (bd < minBroDist) minBroDist = bd;
                }
                local minAllyDist = minBroDist;
                if (minAllyDist > 7)
                {
                    foreach (ally in allAllies)
                    {
                        local at = ally.getTile();
                        if (at == null) continue;
                        local ad = ft.getDistanceTo(at);
                        if (ad < minAllyDist) minAllyDist = ad;
                    }
                }
                // Gen 63 (#2): Only count unengaged, unstunned chargers within realistic threat proximity (<= 7 hexes of brothers).
                if (fs.hasSkill("actives.charge")
                    && !foe.getCurrentProperties().IsStunned
                    && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                    && minBroDist <= 7)
                {
                    ++enemyChargers;
                }
                if (fs.hasSkill("actives.raise_undead") || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma"))
                    ++enemyUrgentCasters;
                // Gen 63 (#1): Gate Ancient Priest Miasma/Horror push by actual spell reach (<= 7 hexes to any ally or an ally already in hazard)
                // so a distant Priest at 9-14 hexes never forces a Round-1 sprint into an Ancient Legion Shieldwall + Pike phalanx.
                if ((fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma"))
                    && (minAllyDist <= 7 || allyInHazard))
                {
                    ++enemyMiasmaPriests;
                }
                if (this.isDangerousMeleeEnemy(foe))
                {
                    local fProf = this.getUnitDynamicProfile(foe);
                    if (fProf.MeleeThreat >= 1.10 || fProf.EffectiveEHP >= 190.0 || fProf.Has2HMelee)
                        ++enemyStrongMelee;
                }
            }
        }
        local engagedBrothers = 0;
        local maxBroZoc = 0;
        local enemyPolearmInRange = false;
        foreach (bro in brothers)
        {
            local bt = bro.getTile();
            local bZoc = bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions());
            if (bZoc > 0)
            {
                ++engagedBrothers;
                if (bZoc > maxBroZoc) maxBroZoc = bZoc;
            }
            foreach (foe in enemies)
            {
                if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                    continue;
                local ft = foe.getTile();
                if (ft == null) continue;
                local d = bt.getDistanceTo(ft);
                if (d < frontlineMinDist)
                    frontlineMinDist = d;
                if (d <= 2 && foe.getIdealRange() >= 2 && !foe.isArmedWithRangedWeapon()
                    && !foe.getCurrentProperties().IsStunned && ::Math.abs(bt.Level - ft.Level) <= 1)
                    enemyPolearmInRange = true;
            }
        }
        if (activeEnemies == 0 && obsEnemyTiles.len() > 0)
        {
            foreach (bro in brothers)
            {
                local btObs = bro.getTile();
                foreach (oe in obsEnemyTiles)
                {
                    local dObs = btObs.getDistanceTo(oe.Tile);
                    if (dObs < frontlineMinDist)
                        frontlineMinDist = dObs;
                }
            }
        }

        // Hold-line is an early-battle opener only: once real melee has joined (including enemy 2-tile Pikes poking our line from dist 2
        // OR our Lich King / >= 2 undead vanguard blockers actively clashing within 3-4 hexes of our human line against >= 3 close enemies!)
        // Sticky melee contact latch: once frontline brothers join combat (`engagedBrothers`) or an enemy Reach-2 polearm strikes in range,
        // never re-enter hold mode (do NOT trigger on disposable summons clashing ahead of our ridge against Ancient/Necro!).
        local round = ::Time.getRound();
        local rangedAdvPre = (enemyRanged <= 0.01 || enemyRanged < playerRanged) && enemyMiasmaPriests == 0 && enemyChargers < 3;
        if (engagedBrothers >= 2
            || enemyPolearmInRange
            || (engagedBrothers >= 1 && (round >= 3 || maxBroZoc >= 2 || !rangedAdvPre))
            || ::Tactical.Entities.isEnemyRetreating()
            || (enemies.len() > 0 && activeEnemies == 0))
        {
            state.MeleeJoined = true;
        }
        // Gen 63 (#6B): Dynamic scout-clearance reset. If 1-2 fast vanguard scouts (e.g. zombie hounds / direwolves) died early (Rounds 1-5)
        // while the main enemy body (>= 4 active enemies) is still >= 4 hexes away and zero allies remain in ZoC, re-anchor HoldLine & CompanyContact!
        else if (state.MeleeJoined && round <= 5 && engagedBrothers == 0 && frontlineMinDist >= 4 && activeEnemies >= 4
            && !state.StallBroken && !::Tactical.Entities.isEnemyRetreating())
        {
            local anyUndeadEngaged = false;
            foreach (ally in allAllies)
            {
                if (ally.getFaction() == ::Const.Faction.PlayerAnimals && ally.getFlags().has("undead")
                    && ally.getTile().getZoneOfControlCountOtherThan(ally.getAlliedFactions()) > 0)
                {
                    anyUndeadEngaged = true;
                    break;
                }
            }
            if (!anyUndeadEngaged)
            {
                state.MeleeJoined = false;
                try {
                    if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign.Battle != null)
                        ::PaleSovereign.Battle.CompanyContact = false;
                } catch (e) {}
            }
        }

        // Stall-breaker: if enemies refuse to close distance for 2 consecutive rounds while no brother is engaged (e.g. lone backline Necromancer), break hold.
        // Also track whether melee enemies stubbornly camp on high ground above our frontline for 2 rounds so uphill bait escalates to flanking/climbing.
        local enemyCampingHighGround = false;
        if (engagedBrothers == 0 && activeEnemies > 0 && brothers.len() > 0)
        {
            foreach (foe in enemies)
            {
                if (!this.isLivePlacedActor(foe) || !this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                if (ft == null) continue;
                local nearBroDist = 99;
                local nearBroLvl = ft.Level;
                foreach (bro in brothers)
                {
                    if (!this.isLivePlacedActor(bro) || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    local bt = bro.getTile();
                    if (bt == null) continue;
                    local d = ft.getDistanceTo(bt);
                    if (d < nearBroDist) { nearBroDist = d; nearBroLvl = bt.Level; }
                }
                if (nearBroDist <= 5 && ft.Level > nearBroLvl)
                {
                    enemyCampingHighGround = true;
                    break;
                }
            }
        }
        local squadMinLvl = 99;
        local curSquadXSum = 0.0;
        local curSquadYSum = 0.0;
        foreach (broL in brothers)
        {
            local btL = broL.getTile();
            if (btL.Level < squadMinLvl) squadMinLvl = btL.Level;
            curSquadXSum += btL.SquareCoords.X.tofloat();
            curSquadYSum += btL.SquareCoords.Y.tofloat();
        }
        // Gen 86.2: Anchor high-ground baseline against visible/remembered enemies and initial OpeningPlan base level
        // so 100% of our squad climbing onto Level=1 above Level=0 enemies keeps `squadMinLvl == 0` (`elevatedBrosCnt == 7`, not 0!).
        foreach (foeMin in enemies)
        {
            if (foeMin.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ftMin = foeMin.getTile();
            if (ftMin != null && ftMin.Level < squadMinLvl) squadMinLvl = ftMin.Level;
        }
        foreach (oeMin in obsEnemyTiles)
        {
            if (oeMin.Tile != null && oeMin.Tile.Level < squadMinLvl) squadMinLvl = oeMin.Tile.Level;
        }
        if (state.OpeningPlan != null && state.OpeningPlan.Mode != "NONE")
        {
            local opBaseLvl = ::Math.floor(state.OpeningPlan.SquadBaseLvl + 0.01).tointeger();
            if (opBaseLvl < squadMinLvl) squadMinLvl = opBaseLvl;
        }
        if (squadMinLvl >= 99) squadMinLvl = 0;
        local elevatedBrosCnt = 0;
        foreach (broL in brothers)
        {
            if (broL.getTile().Level >= squadMinLvl + 1)
                ++elevatedBrosCnt;
        }
        local curSquadAvgX = brothers.len() > 0 ? (curSquadXSum / brothers.len().tofloat()) : -1.0;
        local curSquadAvgY = brothers.len() > 0 ? (curSquadYSum / brothers.len().tofloat()) : -1.0;
        local curEnemyXSum = 0.0;
        local curEnemyYSum = 0.0;
        local curEnemyCnt = 0;
        foreach (foeL in enemies)
        {
            if (foeL.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ftL = foeL.getTile();
            curEnemyXSum += ftL.SquareCoords.X.tofloat();
            curEnemyYSum += ftL.SquareCoords.Y.tofloat();
            ++curEnemyCnt;
        }
        local curEnemyAvgX = curEnemyCnt > 0 ? (curEnemyXSum / curEnemyCnt.tofloat()) : -1.0;
        local curEnemyAvgY = curEnemyCnt > 0 ? (curEnemyYSum / curEnemyCnt.tofloat()) : -1.0;
        local freshFogLim = (elevatedBrosCnt >= 2 && engagedBrothers == 0 && !state.MeleeJoined) ? 3 : 2;
        local freshFogHostiles = (pub.FogDiscovered > 0 && minObsAge <= freshFogLim && obsEnemyTiles.len() > 0);
        local knownHostilesForHold = (activeEnemies > 0 || freshFogHostiles);
        local holdingHighGroundPre = (elevatedBrosCnt >= 2 && engagedBrothers == 0 && !state.MeleeJoined
            && enemyProjectileRanged <= playerProjectileRanged + 0.5 && enemyMiasmaPriests == 0 && enemyChargers < 3
            && !::Tactical.Entities.isEnemyRetreating() && knownHostilesForHold);

        if (round > state.Round)
        {
            if (state.Round >= 1 && activeEnemies > 0 && engagedBrothers == 0)
            {
                // Gen 86.1: Direction-invariant check so our own squad retreat onto rear high ground (or active enemy advance)
                // is NEVER miscounted as enemy stalling!
                local squadRetreated = false;
                local enemyAdvanced = false;
                if (state.LastSquadAvgX >= 0.0 && state.LastEnemyAvgX >= 0.0 && curSquadAvgX >= 0.0 && curEnemyAvgX >= 0.0)
                {
                    local ax = state.LastEnemyAvgX - state.LastSquadAvgX;
                    local ay = state.LastEnemyAvgY - state.LastSquadAvgY;
                    local lenSq = ax * ax + ay * ay;
                    if (lenSq > 0.01)
                    {
                        local ourRetreatDot = -((curSquadAvgX - state.LastSquadAvgX) * ax + (curSquadAvgY - state.LastSquadAvgY) * ay);
                        local foeAdvanceDot = -((curEnemyAvgX - state.LastEnemyAvgX) * ax + (curEnemyAvgY - state.LastEnemyAvgY) * ay);
                        if (ourRetreatDot > 0.0 && (ourRetreatDot * ourRetreatDot) >= (0.4225 * lenSq))
                            squadRetreated = true;
                        if (foeAdvanceDot > 0.0 && (foeAdvanceDot * foeAdvanceDot) >= (0.2025 * lenSq))
                            enemyAdvanced = true;
                    }
                }
                if (frontlineMinDist >= state.LastMinDist && state.LastOffenseRound < round - 1 && !squadRetreated && !enemyAdvanced)
                    ++state.StallRounds;
                else if (frontlineMinDist <= 2 && round >= 3 && !holdingHighGroundPre)
                    ++state.StallRounds;
                else
                    state.StallRounds = 0;
                local stallLim = holdingHighGroundPre ? 3 : 2;
                if (state.StallRounds >= stallLim || (round >= 3 && frontlineMinDist <= 2 && !holdingHighGroundPre))
                    state.StallBroken = true;
            }
            else if (state.Round >= 1 && activeEnemies == 0 && engagedBrothers == 0 && pub.FogDiscovered > 0 && minObsAge > freshFogLim)
            {
                // Gen 86.2: If remembered enemies stay passively hidden in fog beyond `freshFogLim` rounds (e.g. defensive camp guards),
                // break passive hold for the whole squad simultaneously so melee advances cohesively instead of 1-by-1 yo-yoing.
                state.StallBroken = true;
            }
            else if (engagedBrothers > 0)
            {
                state.StallRounds = 0;
            }
            if (state.Round >= 1 && engagedBrothers == 0 && enemyCampingHighGround && frontlineMinDist >= state.LastMinDist)
            {
                ++state.HillBaitRounds;
                if (state.HillBaitRounds >= 2)
                    state.HillCampStall = true;
            }
            else if (engagedBrothers > 0 || !enemyCampingHighGround || frontlineMinDist < state.LastMinDist)
            {
                state.HillBaitRounds = 0;
            }
            if (activeEnemies > 0)
                state.LastMinDist = frontlineMinDist;
            if (curSquadAvgX >= 0.0) { state.LastSquadAvgX = curSquadAvgX; state.LastSquadAvgY = curSquadAvgY; }
            if (curEnemyAvgX >= 0.0) { state.LastEnemyAvgX = curEnemyAvgX; state.LastEnemyAvgY = curEnemyAvgY; }
            state.Round = round;
        }

        local heavyFogUnknown = (round <= 3 && (
            (pub.HasUndiscovered && enemies.len() <= ::Math.max(4, (brothers.len() * 55) / 100))
            || (pub.DiscoveredAlive >= 8 && enemies.len() * 100 < pub.DiscoveredAlive * 55)
        ));
        local rangedAdvantage = !heavyFogUnknown && (enemyRanged <= 0.01 || enemyRanged < playerRanged);
        // Only long-range AoE/CC punishers (Ancient Priests within 7 hexes) force immediate Round-1/2 charges;
        // enemy Necromancers behind slow Zombies do NOT force our melee brothers to charge into Zombies and gift first strike!
        local casterPush = (enemyMiasmaPriests > 0);
        local holdingHighGroundDef = holdingHighGroundPre && !state.StallBroken;
        local pureMeleeVisibleNow = (enemyProjectileRanged <= 0.01 && enemyMiasmaPriests == 0 && enemyChargers < 3
            && !state.StallBroken && !::Tactical.Entities.isEnemyRetreating() && knownHostilesForHold);
        // Gen 86.1/86.2: In R1-R2 pre-contact openings (or when holding high ground), pure-melee visible or recently-remembered hostiles
        // keep HoldLine active even under small-camp fog so no brother or Mentor breaks formation into fog!
        local noEnemyRanged = ((!heavyFogUnknown || (round <= 2 && engagedBrothers == 0) || holdingHighGroundDef) && pureMeleeVisibleNow);
        local holdLine = (noEnemyRanged || (round == 1 && rangedAdvantage) || holdingHighGroundDef)
            && !(round >= 3 && frontlineMinDist <= 2 && !holdingHighGroundDef)
            && enemyChargers < 3 && !casterPush && !state.StallBroken && !state.MeleeJoined && knownHostilesForHold;
        // Distinguish pure light-melee archer swarms (e.g. Goblins: rush to silence bows) from hybrid heavy-ranged + elite-melee armies
        // (e.g. Nomads with Executioners/Desert Devils, Noble/Southern armies: advance cohesively behind Shieldwalls instead of scatter-sprinting!).
        local lightMeleeVolleyRush = (enemyProjectileRanged >= 10.0 && enemyStrongMelee <= 4);
        local hybridRangedHeavyMelee = (enemyProjectileRanged >= 5.0 && enemyStrongMelee >= 5);

        // Gen 59 (`morale_regime_v2`): Two-Sided Morale & Weighted Dynamic Battle Regime (PRESSURE / EVEN / FAVORABLE / CRUSHING).
        // Accounts for both enemy morale collapse (`enemyCollapseRatio`) and player fragile morale (`allyFragileMorale`),
        // discounts disposable summons (`0.60x` power, `0.45` headcount), and shifts power toward live offensive lethality (`0.38 EHP + 0.62 Offense`).
        local enemyPower = 0.0;
        local eConf = 0, eWav = 0, eBrk = 0, eFlee = 0;
        foreach (foe in enemies)
        {
            local em = foe.getMoraleState();
            if (em == ::Const.MoraleState.Fleeing)
            {
                ++eFlee;
                continue;
            }
            if (em == ::Const.MoraleState.Confident) ++eConf;
            else if (em == ::Const.MoraleState.Wavering) ++eWav;
            else if (em == ::Const.MoraleState.Breaking) ++eBrk;
            enemyPower += this.getUnitDynamicProfile(foe).CombatPower;
        }
        // Include publicly known alive enemies that temporarily slipped into Fog of War (e.g. after our squad retreats 2 hexes)
        // so stepping back never artificially deflates enemyPower and triggers false regime flips mid-battle.
        foreach (oid, rec in pub.ObsEnemies)
        {
            if (oid in pub.VisSet) continue;
            local age = round - rec.LastSeenRound;
            local decay = (age <= 2) ? 1.0 : 0.80;
            local recPow = ("CombatPower" in rec) ? rec.CombatPower : 0.65;
            enemyPower += recPow * decay;
        }
        local knownActiveEnemies = activeEnemies + pub.FogDiscovered;
        local enemyCollapseRatio = (eWav * 0.55 + eBrk * 1.0 + eFlee * 0.85) / ::Math.max(1, enemies.len() + pub.FogDiscovered).tofloat();

        local allyPower = 0.0;
        local effAllies = 0.0;
        local summonCount = 0;
        local hasNecroMentor = false;
        local pConf = 0, pFearless = 0, pWav = 0, pBrk = 0, pFlee = 0;
        foreach (bro in brothers)
        {
            local bm = bro.getMoraleState();
            if (bm == ::Const.MoraleState.Fleeing) ++pFlee;
            else if (bm == ::Const.MoraleState.Breaking) ++pBrk;
            else if (bm == ::Const.MoraleState.Wavering) ++pWav;
            else if (bm == ::Const.MoraleState.Confident) ++pConf;
            else if (bm > ::Const.MoraleState.Confident) ++pFearless;
            if (bro.getSkills().hasSkill("actives.bgp_necro_raise"))
                hasNecroMentor = true;
        }
        foreach (ally in allAllies)
        {
            if (ally.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local cp = this.getUnitDynamicProfile(ally).CombatPower;
            local isCore = (ally.getFaction() == ::Const.Faction.Player) || ::BGP.Champion.isGuard(ally);
            if (!isCore)
            {
                try {
                    isCore = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), ally);
                } catch (e) {}
            }
            if (isCore)
            {
                allyPower += cp;
                effAllies += 1.0;
            }
            else
            {
                ++summonCount;
                allyPower += cp * 0.60;
                effAllies += 0.45;
            }
        }
        if (round <= 2 && hasNecroMentor && summonCount < 4)
        {
            // Count only actual remaining free summon charges on Mentor (never inflate early-game Mentor without free summons!).
            local freeSumRem = 0;
            foreach (bro in brothers)
            {
                if (!this.isCasterRole(bro)) continue;
                foreach (sid in ["actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
                {
                    local sSk = bro.getSkills().getSkillByID(sid);
                    if (sSk != null && !sSk.isHidden())
                    {
                        try { freeSumRem += ::Math.max(0, sSk.getFreeUses() - sSk.m.FreeUsed); } catch (eFS) {}
                    }
                }
            }
            local bonusSum = ::Math.min(4 - summonCount, freeSumRem);
            if (bonusSum > 0)
                allyPower += bonusSum * 0.45;
        }

        local nBros = ::Math.max(1, brothers.len()).tofloat();
        local allyFragileMorale = (pWav * 0.60 + pBrk * 1.10 + pFlee * 1.20) / nBros;
        local allyConfRatio = (pConf * 1.0 + pFearless * 0.35) / nBros;
        local rawPressure = enemyPower / ::Math.maxf(0.5, allyPower);
        local moraleTilt = ::Math.maxf(0.58, ::Math.minf(1.45,
            1.0 + allyFragileMorale * 0.35 - enemyCollapseRatio * 0.38 - allyConfRatio * 0.08
            + (eConf.tofloat() / ::Math.max(1, activeEnemies).tofloat()) * 0.10));
        local pressureIndex = rawPressure * moraleTilt;

        local isRetreating = ::Tactical.Entities.isEnemyRetreating();
        // Gen 63 (#5) + Gen 65 Public-Info Fog Concealment Guard in Rounds 1-2:
        // Strictly uses Reforged topbar public signals (`HasUndiscovered` "??" flag and `DiscoveredAlive` count), NEVER `getHostilesNum()`.
        local fogConcealed = !isRetreating && round <= 2 && (
            (pub.HasUndiscovered && enemies.len() < brothers.len())
            || (pub.DiscoveredAlive >= 6 && pub.FogDiscovered >= 3 && enemies.len() * 100 < pub.DiscoveredAlive * 80)
        );
        local isPressure = !isRetreating && (
            pressureIndex >= 1.28
            || (knownActiveEnemies >= 7 && knownActiveEnemies >= effAllies * 1.45 && pressureIndex >= 1.08)
            || (allyFragileMorale >= 0.42 && (pBrk + pFlee) >= 2 && enemyCollapseRatio < 0.35)
        );
        // Opening-discipline cutoff: do not trigger IsCrushing blitz during Rounds 1-3 (or pre-contact pure-melee / high-ground hold!)
        // so opening HoldLine / high-ground defense cohesion can never be broken prematurely by a Round-4 Crushing flip before contact!
        local preContactPureMeleeHold = !isRetreating && engagedBrothers == 0 && !state.MeleeJoined && !state.StallBroken
            && enemyProjectileRanged <= 0.01 && enemyMiasmaPriests == 0 && enemyChargers < 3
            && (round <= 5 || holdingHighGroundDef);
        local allowCrushing = isRetreating || (round >= 4 && !preContactPureMeleeHold);
        local isCrushing = allowCrushing && !isPressure && !fogConcealed && !((pBrk + pFlee) >= 2 && knownActiveEnemies >= 3) && (
            isRetreating
            || pressureIndex <= 0.56
            || (enemyCollapseRatio >= 0.55 && pressureIndex <= 0.78 && allyFragileMorale < 0.25)
            || (knownActiveEnemies <= 4 && pressureIndex <= 0.70 && effAllies >= knownActiveEnemies * 1.60)
            || (knownActiveEnemies <= 3 && effAllies >= knownActiveEnemies * 1.85)
        );
        local isFavorable = !isPressure && !isCrushing && !fogConcealed && !(allyFragileMorale >= 0.38 && enemyCollapseRatio < 0.30) && (
            pressureIndex <= 0.86
            || (enemyCollapseRatio >= 0.40 && pressureIndex <= 0.98)
            || (knownActiveEnemies <= 5 && effAllies >= knownActiveEnemies + 2.2 && pressureIndex <= 0.96)
        );
        local regime = isPressure ? "PRESSURE" : (isCrushing ? "CRUSHING" : (isFavorable ? "FAVORABLE" : "EVEN"));
        local onlyRangedOrFleeing = (enemies.len() > 0 && activeEnemies > 0 && enemyStrongMelee == 0);
        if (onlyRangedOrFleeing)
        {
            foreach (efM in enemies)
            {
                if (efM.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local pfM = this.getUnitDynamicProfile(efM);
                if (!pfM.HasProjectileRanged)
                {
                    onlyRangedOrFleeing = false;
                    break;
                }
            }
        }
        local strictEndgameMopUp = !fogConcealed && !pub.HasUndiscovered && !isPressure && (
            isRetreating
            || (activeEnemies == 0 && enemies.len() > 0)
            || (round >= 4 && knownActiveEnemies <= 3 && effAllies >= knownActiveEnemies * 2.0 && brothers.len() >= 4)
            || (round >= 4 && onlyRangedOrFleeing && knownActiveEnemies <= 4 && effAllies >= knownActiveEnemies + 2.0)
        );
        if (isCrushing || strictEndgameMopUp)
        {
            holdLine = false;
            noEnemyRanged = false;
            holdingHighGroundDef = false;
        }

        // Gen 41: Compute and cache company-level Round-1 opening terrain plan (SEIZE_FORWARD / FALLBACK_REAR / NONE)
        // once from initial spawn geometry so the squad acts coherently instead of waiting at the foot of a slope.
        if (state.OpeningPlan == null && round == 1 && engagedBrothers == 0 && activeEnemies > 0 && brothers.len() > 0)
        {
            state.OpeningPlan = this.evaluateOpeningTerrainPlan(
                brothers, enemies, rangedAdvantage, playerRanged, enemyProjectileRanged,
                enemyMiasmaPriests, lightMeleeVolleyRush, isCrushing, pub
            );
        }
        local openingPlan = (round <= 2 && !state.MeleeJoined && engagedBrothers == 0 && !state.StallBroken)
            ? state.OpeningPlan : null;

        local resInfo = {
            Enemies = enemies,
            Brothers = brothers,
            AllAllies = allAllies,
            ActiveEnemies = activeEnemies,
            EffAllies = effAllies,
            HasNecroMentor = hasNecroMentor,
            DiscoveredAlive = pub.DiscoveredAlive,
            FogDiscovered = pub.FogDiscovered,
            HasUndiscovered = pub.HasUndiscovered,
            HeavyFogUnknown = heavyFogUnknown,
            ObsEnemies = pub.ObsEnemies,
            ObsEnemyTiles = obsEnemyTiles,
            KnownHostilesForHold = knownHostilesForHold,
            EnemyCollapseRatio = enemyCollapseRatio,
            AllyFragileMorale = allyFragileMorale,
            PlayerRanged = playerRanged,
            PlayerProjectileRanged = playerProjectileRanged,
            EnemyRanged = enemyRanged,
            EnemyProjectileRanged = enemyProjectileRanged,
            EnemyChargers = enemyChargers,
            EnemyUrgentCasters = enemyUrgentCasters,
            EnemyMiasmaPriests = enemyMiasmaPriests,
            EnemyStrongMelee = enemyStrongMelee,
            LightMeleeVolleyRush = lightMeleeVolleyRush,
            HybridRangedHeavyMelee = hybridRangedHeavyMelee,
            PressureIndex = pressureIndex,
            Regime = regime,
            IsPressure = isPressure,
            IsFavorable = (isFavorable || isCrushing),
            IsCrushing = isCrushing,
            EndgameMopUp = strictEndgameMopUp,
            FrontlineMinDist = frontlineMinDist,
            EngagedBrothers = engagedBrothers,
            RangedAdvantage = rangedAdvantage,
            HoldLine = holdLine,
            NoEnemyRanged = noEnemyRanged,
            SquadMinLvl = squadMinLvl,
            ElevatedBrosCount = elevatedBrosCnt,
            HoldingHighGroundDef = holdingHighGroundDef,
            StallBroken = state.StallBroken,
            HillCampStall = state.HillCampStall,
            OpeningPlan = openingPlan
        };
        if (cKey != null)
            state.AssessCache = { Key = cKey, Info = resInfo };
        return resInfo;
    },

    function nearestActiveEnemyDist( _actor, _enemies )
    {
        if (!this.isLivePlacedActor(_actor))
            return 99;
        local origin = _actor.getTile();
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;
            local ft = foe.getTile();
            if (ft == null)
                continue;
            local d = origin.getDistanceTo(ft);
            if (d < best)
                best = d;
        }
        return best;
    },

    function cheapestMeleeSkill( _actor, _ignoreAffordable = false )
    {
        local best = null;
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (s == null || !s.m.IsActive || !s.m.IsAttack || !s.m.IsTargeted || s.m.IsRanged)
                continue;
            local sidM = s.getID();
            local isBodyMeleeM = (sidM == "actives.hand_to_hand"
                || sidM == "actives.pale_heavy_stomp"
                || sidM == "actives.pale_rending_pounce"
                || sidM == "actives.rf_vampire_bite"
                || sidM == "actives.rf_zombie_orc_bite");
            if (!s.m.IsWeaponSkill && !isBodyMeleeM)
                continue;
            if (s.isHidden() || !s.isUsable() || (!_ignoreAffordable && !s.isAffordable()))
                continue;
            if (best == null || s.getActionPointCost() < best.getActionPointCost()
                || (s.getActionPointCost() == best.getActionPointCost() && s.getFatigueCost() < best.getFatigueCost()))
                best = s;
        }
        return best;
    },

    // Compute exact post-movement AP and Fatigue costs of _skill after executing _moveCost across all installed mods:
    // starts from live getActionPointCost()/getFatigueCost() (covering all static/current-state modifiers across all mods)
    // and simulates Reforged's 4 movement-dependent perks (Spear Mastery expiry, Vigorous Assault, Opportunist, Vanquisher).
    function previewSkillCostsAfterMove( _actor, _skill, _moveCost )
    {
        local effAP = _skill.getActionPointCost();
        local effFat = _skill.getFatigueCost();
        local bonus = false;
        if (_moveCost == null || _moveCost.Tiles <= 0)
            return { AP = effAP, Fat = effFat, Bonus = false };

        local skills = _actor.getSkills();
        local spearExpired = false;

        // 1. Reforged Spear Mastery (reverse trap): 0 AP / 0.5x Fat expires if total tiles moved exceeds allowed limit
        // (1 tile for 1H spears, 0 tiles for 2H spears); if it stays active after a 1-tile 1H move, flag Bonus = true.
        local sp = skills.getSkillByID("perk.mastery.spear");
        if (sp != null)
        {
            try {
                if (!sp.m.IsSpent && sp.isSkillValid(_skill))
                {
                    if (sp.m.TilesMoved + _moveCost.Tiles > sp.getMaxTilesAllowed())
                    {
                        spearExpired = true;
                        local baseAP = 4;
                        try {
                            baseAP = _skill.getBaseValue("ActionPointCost");
                        } catch (e2) {
                            local w = _skill.getItem();
                            baseAP = (w != null && !::MSU.isNull(w) && w.isItemType(::Const.Items.ItemType.TwoHanded)) ? 6 : 4;
                        }
                        effAP = ::Math.max(0, baseAP + _actor.getCurrentProperties().AdditionalActionPointCost);
                        effFat = ::Math.ceil(effFat / ::Math.maxf(0.1, sp.m.FatigueCostMultMult)).tointeger();
                    }
                    else
                    {
                        bonus = true;
                    }
                }
            } catch (e) {}
        }

        // 2. Reforged Vigorous Assault: every BonusEveryXTiles (2) moved grants -1 AP (min 1) & -10% Fat on next attack.
        // Note: Autopilot keeps IsControlledByPlayer == true, so Reforged does not pre-discount live ActionPointCost.
        local va = skills.getSkillByID("perk.rf_vigorous_assault");
        if (va != null)
        {
            try {
                if (va.isSkillValid(_skill))
                {
                    local step = ::Math.max(1, va.m.BonusEveryXTiles);
                    local curStacks = (va.m.NumTilesMoved / step).tointeger();
                    local newStacks = ((va.m.NumTilesMoved + _moveCost.Tiles) / step).tointeger();
                    local apDrop = spearExpired ? newStacks : (newStacks - curStacks);
                    if (apDrop > 0)
                    {
                        if (effAP > 1)
                            effAP = ::Math.max(1, effAP - apDrop);
                        bonus = true;
                    }
                    if (newStacks > curStacks)
                    {
                        local curMult = ::Math.maxf(0.0, 1.0 - 0.1 * curStacks);
                        local newMult = ::Math.maxf(0.0, 1.0 - 0.1 * newStacks);
                        // Apply the movement multiplier before the flat adjustment and final rounding.
                        local cp = _actor.getCurrentProperties();
                        local raw = _skill.m.FatigueCost * _skill.m.FatigueCostMult * cp.FatigueEffectMult;
                        local add = cp.FatigueOnSkillUse;
                        try {
                            foreach (adj in cp.SkillCostAdjustments) {
                                if (adj == null || !_skill.isAdjustmentApplicable(adj)) continue;
                                if ("FatigueMultAdjust" in adj) raw *= adj.FatigueMultAdjust;
                                if ("FatigueAdjust" in adj) add += adj.FatigueAdjust;
                            }
                        } catch (ignoredAdjustments) {}
                        if (spearExpired) raw /= ::Math.maxf(0.1, sp.m.FatigueCostMultMult);
                        local scaled = curMult > 0.01 ? raw * newMult / curMult : 0.0;
                        effFat = ::Math.max(0, ::Math.ceil(::Math.round((scaled + add) * 10.0) / 10.0).tointeger());
                        bonus = true;
                    }
                }
            } catch (e) {}
        }

        // 3. Reforged Opportunist: stepping onto an unused enemy corpse primes 0 AP & reduced Fat for next Throwing attack.
        local opp = skills.getSkillByID("perk.rf_opportunist");
        if (opp != null && _moveCost.End != null)
        {
            try {
                if (!opp.m.IsPrimed && opp.isSkillValid(_skill) && opp.canProcOntile(_moveCost.End))
                {
                    effAP = 0;
                    effFat = ::Math.floor(effFat * opp.m.FatigueCostMult).tointeger();
                    bonus = true;
                }
            } catch (e) {}
        }

        // 4. Reforged Vanquisher: stepping onto a tile where this actor killed an enemy this turn halves next skill AP (>1).
        local vanq = skills.getSkillByID("perk.rf_vanquisher");
        if (vanq != null && _moveCost.End != null)
        {
            try {
                if (!vanq.m.IsSpent && !vanq.m.IsInEffect && vanq.isTileValid(_moveCost.End))
                {
                    if (effAP > 1)
                        effAP = (effAP / 2).tointeger();
                    bonus = true;
                }
            } catch (e) {}
        }

        return { AP = effAP, Fat = effFat, Bonus = bonus };
    },

    function hasAdjacentTarget( _actor, _skill, _enemies )
    {
        local origin = _actor.getTile();
        foreach (foe in _enemies)
        {
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) <= _skill.getMaxRange() && _skill.isUsableOn(ft, origin))
                return true;
        }
        return false;
    },

    function isDangerousMeleeEnemy( _foe )
    {
        if (::MSU.isNull(_foe) || !_foe.isAlive() || _foe.isDying())
            return false;
        if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing || _foe.getCurrentProperties().IsStunned)
            return false;
        // Pure ranged archers and enemy casters do not warrant wasting AP/fatigue on Shieldwall when we can kill them.
        if (_foe.isArmedWithRangedWeapon())
        {
            local w = _foe.getMainhandItem();
            if (w != null && !w.isItemType(::Const.Items.ItemType.Ammo))
                return false;
        }
        local tSkills = _foe.getSkills();
        if (tSkills.hasSkill("actives.raise_undead") || tSkills.hasSkill("actives.root") || tSkills.hasSkill("actives.hex"))
            return false;
        return true;
    },

    function countDangerousMeleeAdjacent( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) == 1 && ::Math.abs(origin.Level - ft.Level) <= 1)
                ++n;
        }
        return n;
    },

    function countDangerousMeleeWithin( _actor, _enemies, _range )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            if (origin.getDistanceTo(foe.getTile()) <= _range)
                ++n;
        }
        return n;
    },

    // Gen 63 (#2): Local Spearwall helpers so distant Orc Young on the far flank never disable Spearwall against Orc Warriors/Berserkers!
    function countNonChargerDangerousMeleeWithin( _actor, _enemies, _range )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.getSkills().hasSkill("actives.charge"))
                continue;
            if (origin.getDistanceTo(foe.getTile()) <= _range)
                ++n;
        }
        return n;
    },

    // True while the company is actively executing a Round 1-2 FALLBACK_REAR retreat and this brother
    // has not yet settled onto the rear high ground (prevents Spearwall from pinning one brother ahead of the retreating squad).
    function isOpeningFallbackActiveFor( _actor, _info )
    {
        if (_actor == null || _info == null || ::Time.getRound() > 2 || _info.EngagedBrothers > 0 || _info.StallBroken)
            return false;
        if (_info.OpeningPlan == null || _info.OpeningPlan.Mode != "FALLBACK_REAR")
            return false;
        local myTile = _actor.getTile();
        if (myTile == null)
            return false;
        local plan = _info.OpeningPlan;
        local curMetrics = this.infoEnemyDistMetricsAt(myTile, _info);
        local settledOnRidge = (myTile.Level >= plan.TargetLvl && myTile.Level > plan.SquadBaseLvl + 0.25
            && curMetrics.Avg >= plan.SquadAvgDist + 0.35);
        return !settledOnRidge;
    }
}) F[_k] <- _v;
