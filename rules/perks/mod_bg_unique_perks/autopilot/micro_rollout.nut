// =================================================================================================
// Gen 61 Dual-Mode Multi-Step / Cross-Turn Rollout Engine (Plan A Built-In + Plan B Coprocessor)
// - Plan A (100% built into zz_local_rules.zip Squirrel, active for all players out-of-the-box):
//   Bellman-clean continuation micro-rollout (gamma = 0.52, Step-0 pure state transition, soft-kill
//   survival discounting, disc < 0.002 cutoff ~10 plies in < 0.6 ms, mean-centered across Top-K).
// - Plan B (Optional local Python/Numba HTTP coprocessor `tools/headless_bb/rollout_server.py` on
//   127.0.0.1:18765 via CoherentUI `rollout_bridge.js`): auto-detected on TacticalScreen show;
//   zero-latency fallback to Plan A whenever offline!
// =================================================================================================
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.Rollout <- {
    Gamma = 0.52,
    ServerOnline = false,
    CachedDeliver = null,
    SNHCands = []
};

F.primaryRolloutSkill <- function( _u )
{
    local best = null;
    local bestAP = 99;
    try {
        foreach (sk in _u.getSkills().m.Skills)
        {
            if (sk == null || !sk.m.IsActive || !sk.m.IsAttack || !sk.m.IsWeaponSkill || !sk.m.IsTargeted) continue;
            if (sk.m.IsAOE || sk.isHidden() || !sk.isUsable()) continue;
            local sid = sk.getID();
            if (sid == "actives.knock_back" || sid == "actives.repel" || sid == "actives.hook"
                || sid == "actives.split_shield" || sid == "actives.knock_out" || sid == "actives.strike_down")
                continue;
            local ap = sk.getActionPointCost();
            if (ap < bestAP) { bestAP = ap; best = sk; }
        }
    } catch (e) {}
    return best;
};

F.evaluateMicroRollout <- function( _root, _candTile, _candTarget, _candSkill, _nRootSwings = 1 )
{
    if (_root == null || ::MSU.isNull(_root) || !_root.isAlive() || _candTile == null)
        return 0.0;
    ++this.Perf.RolloutCalls;

    local gamma = this.Rollout.Gamma;
    local actors = {};
    local simTile = {};
    local simHP = {};
    local simArm = {};
    local simMDef = {};
    local simOvw = {};
    local simDist = {};
    local simNet = {};
    local unactedSet = {};
    local surv = {};
    local valW = {};
    local liveIDs = [];
    local unacted = [];
    local nextRound = [];
    local rootID = _root.getID();

    local isEternalChampRoute = false;
    local corpseBonus = 0.0;
    try {
        foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
        {
            if (bro != null && !::MSU.isNull(bro) && bro.isAlive())
            {
                if (bro.getSkills().hasSkill("actives.bgp_corpse_explosion"))
                {
                    corpseBonus = 9.0;
                    break;
                }
                else if (bro.getSkills().hasSkill("actives.bgp_necro_raise"))
                {
                    isEternalChampRoute = true;
                    corpseBonus = 5.5;
                }
            }
        }
    } catch (e) {}

    foreach (fi, fList in ::Tactical.Entities.getAllInstances())
    {
        foreach (u in fList)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap())
                continue;
            if (u.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local isAlly = u.isAlliedWith(_root);
            local ut = (u.getID() == rootID) ? _candTile : u.getTile();
            if (ut == null || _candTile.getDistanceTo(ut) > 10)
                continue;
            if (!isAlly && (u.isHiddenToPlayer() || !ut.IsVisibleForPlayer))
                continue;

            local uid = u.getID();
            local uSkSet = u.getSkills();
            actors[uid] <- u;
            simTile[uid] <- ut;
            simHP[uid] <- ::Math.maxf(1.0, u.getHitpoints().tofloat());
            simArm[uid] <- ::Math.maxf(0.0, u.getArmor(::Const.BodyPart.Body).tofloat());
            local md = 0.0;
            try { md = u.getCurrentProperties().getMeleeDefense().tofloat(); } catch (e) { md = 0.0; }
            simMDef[uid] <- md;
            simOvw[uid] <- uSkSet.hasSkill("effects.overwhelmed") ? 1 : 0;
            simDist[uid] <- uSkSet.hasSkill("effects.distracted");
            simNet[uid] <- uSkSet.hasSkill("effects.net") || u.getCurrentProperties().IsRooted;
            surv[uid] <- 1.0;
            liveIDs.push(uid);

            if (isAlly)
            {
                local isSummon = (u.getFaction() == ::Const.Faction.PlayerAnimals && !::BGP.Champion.isGuard(u));
                local hasShield = ::BGP.hasShield(u);
                local isUndead = u.getFlags().has("undead");
                local isBannerOrCmd = u.ClassName == "standard_bearer" || u.ClassName == "rf_sergeant" || u.ClassName == "rf_marshal"
                    || uSkSet.hasSkill("actives.rally_the_troops") || uSkSet.hasSkill("actives.rf_command") || uSkSet.hasSkill("actives.rf_hold_steady");
                local isAvatar = this.isCasterRole(u) || u.getFlags().has("IsPlayerCharacter");
                if (isAvatar) valW[uid] <- 1.85;
                else if (isBannerOrCmd) valW[uid] <- 1.52;
                else if (this.isRangedRole(u)) valW[uid] <- 1.34;
                else if (::BGP.Champion.isGuard(u)) valW[uid] <- isEternalChampRoute ? 0.85 : 1.12;
                else if (isSummon) valW[uid] <- 0.38;
                else if (!hasShield && !isUndead && (uSkSet.hasSkill("perk.duelist")
                    || (uSkSet.hasSkill("perk.nimble") && uSkSet.hasSkill("perk.dodge"))
                    || u.getHitpointsMax() <= 85 || u.getArmorMax(::Const.BodyPart.Body) <= 115))
                {
                    valW[uid] <- 1.44;
                }
                else if (!hasShield && !isUndead) valW[uid] <- 1.20;
                else valW[uid] <- 1.05;
            }
            else
            {
                valW[uid] <- 0.95 + 0.34 * this.foeOffenseThreat(u);
            }

            local curIni = u.getInitiative();
            if (uid != rootID && !u.isTurnDone() && !u.getCurrentProperties().IsStunned && u.getActionPoints() >= 4)
            {
                unacted.push({ ID = uid, Ini = curIni });
                unactedSet[uid] <- true;
            }
            local fatRec = 15;
            try { fatRec = u.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { fatRec = 15; }
            nextRound.push({ ID = uid, Ini = curIni + ::Math.min(u.getFatigue(), fatRec) });
        }
    }

    if (liveIDs.len() <= 1)
        return 0.0;

    unacted.sort(@(a, b) b.Ini <=> a.Ini);
    nextRound.sort(@(a, b) b.Ini <=> a.Ini);
    local order = [];
    foreach (it in unacted) { if (order.len() >= 14) break; order.push(it.ID); }
    foreach (it in nextRound) { if (order.len() >= 14) break; order.push(it.ID); }

    local applySoftHitState = function( atk, dfn, expHPRaw, expArmRaw, pHit, nSw, weight, sHP, sArm, sSurv, sOvw, sUnact )
    {
        if (nSw <= 0 || expHPRaw <= 0.5)
            return 0.0;
        local uidD = dfn.getID();
        if (!(uidD in sSurv))
            return 0.0;
        local oldSurv = sSurv[uidD];
        if (oldSurv <= 0.04)
            return 0.0;
        if ((uidD in sUnact) && !atk.isAlliedWith(dfn) && atk.getSkills().hasSkill("perk.overwhelm"))
            sOvw[uidD] = ::Math.min(7, sOvw[uidD] + nSw);
        local hpDealt = ::Math.minf(sHP[uidD] + 12.0, pHit * expHPRaw * nSw);
        local armDealt = ::Math.minf(sArm[uidD], pHit * expArmRaw * nSw);
        sArm[uidD] = ::Math.maxf(0.0, sArm[uidD] - armDealt);
        sHP[uidD] -= hpDealt;

        local killThresh = ::Math.maxf(16.0, expHPRaw * 0.85);
        local newSurv = oldSurv;
        if (sHP[uidD] <= 0.0)
            newSurv = ::Math.maxf(0.0, oldSurv * (1.0 - ::Math.minf(0.92, pHit * 1.05)));
        else if (sHP[uidD] < killThresh)
            newSurv = oldSurv * (1.0 - ::Math.minf(0.85, pHit * (1.0 - sHP[uidD] / killThresh)));
        sSurv[uidD] = newSurv;

        local deltaKill = ::Math.maxf(0.0, oldSurv - newSurv);
        local dfnAlly = dfn.isAlliedWith(_root);
        local cb = (!dfnAlly && dfn.ClassName != "ghost" && dfn.ClassName != "rf_banshee") ? corpseBonus : 0.0;
        local evStep = (hpDealt * 0.55 + armDealt * 0.14 + deltaKill * (26.0 + cb)) * valW[uidD];
        if (dfnAlly && sHP[uidD] <= dfn.getHitpointsMax() * 0.25)
        {
            local isDisp = (dfn.getFaction() == ::Const.Faction.PlayerAnimals && !::BGP.Champion.isGuard(dfn));
            local isEtGuard = (::BGP.Champion.isGuard(dfn) && isEternalChampRoute);
            if (!isDisp && !isEtGuard)
                evStep *= 1.45;
        }
        return atk.isAlliedWith(_root) ? (evStep * weight) : (-evStep * weight);
    };

    // Step 0: Bellman-clean state transition `s -> s'` (`weight = 0.0` so immediate R_0 is never double-counted!)
    if (_candTarget != null && !::MSU.isNull(_candTarget) && (_candTarget.getID() in surv) && _candSkill != null && _nRootSwings > 0)
    {
        local ed0 = this.computeSkillExpectedDamage(_root, _candSkill, _candTarget, _candTile);
        applySoftHitState(_root, _candTarget, ed0.OnHitRawHP, ed0.OnHitArm, ed0.HitF, _nRootSwings, 0.0, simHP, simArm, surv, simOvw, unactedSet);
    }

    local fowAmbushEV = 0.0;
    if (this.FeatureSwitches.FoWLocalRollout && this.FeatureSwitches.FoWParticles)
    {
        local stateF = this.battleState();
        if (stateF.BeliefParticles != null)
        {
            foreach (fp in stateF.BeliefParticles)
            {
                if (fp.IsRanged || fp.Weight < 0.45) continue;
                local dFP = _candTile.getDistanceTo(fp.Tile);
                if (dFP <= fp.Reach + 1)
                {
                    local scrFP = false;
                    for (local dn = 0; dn < 6; ++dn)
                    {
                        if (!_candTile.hasNextTile(dn)) continue;
                        local nbF = _candTile.getNextTile(dn);
                        if (nbF.IsOccupiedByActor)
                        {
                            local occF = nbF.getEntity();
                            if (occF != null && occF.getID() != rootID && occF.isAlive() && occF.isAlliedWith(_root)
                                && (::BGP.hasShield(occF) || occF.getFaction() == ::Const.Faction.PlayerAnimals)
                                && nbF.getDistanceTo(fp.Tile) <= dFP)
                            {
                                scrFP = true;
                                break;
                            }
                        }
                    }
                    if (!scrFP)
                    {
                        local phFP = ::Math.maxf(0.05, ::Math.minf(0.85, (62.0 - simMDef[rootID]) * 0.01));
                        local ehpFP = 22.0 * fp.Threat;
                        local earmFP = ::Math.minf(simArm[rootID], 30.0 * fp.Threat);
                        fowAmbushEV -= (phFP * ehpFP * 0.55 + phFP * earmFP * 0.14) * valW[rootID] * gamma * fp.Weight * 0.65;
                        break;
                    }
                }
            }
        }
    }

    local selfRef = this;
    local allowDual = this.FeatureSwitches.DualTargetRollout && !this.isStepOverBudget65(_root);

    local runContinuation = null;
    runContinuation = function( startIdx, initDisc, sTile, sHP, sArm, sMDef, sSurv, sOvw, sDist, sNet, sUnact, canSplitEnemy, forcedFirstV, forcedFirstD )
    {
        local evAcc = 0.0;
        local disc = initDisc;
        local splitChecked = !canSplitEnemy;
        for (local ordI = startIdx; ordI < order.len(); ++ordI)
        {
            local uidU = order[ordI];
            if (forcedFirstV == null || ordI > startIdx)
                disc *= gamma;
            if (disc < 0.002)
                break;
            local su = sSurv[uidU];
            if (su <= 0.05)
                continue;
            local u = actors[uidU];
            local tu = sTile[uidU];
            local uSk = selfRef.primaryRolloutSkill(u);
            local mhU = u.getMainhandItem();
            local atkAP = uSk != null ? ::Math.max(1, uSk.getActionPointCost()) : ((mhU != null && mhU.isItemType(::Const.Items.ItemType.TwoHanded)) ? 6 : 4);
            local isRng = u.isArmedWithRangedWeapon() && mhU != null;
            local uNetted = sNet[uidU];
            local reachU = 1;
            local maxDU = 2;
            if (isRng)
            {
                local inZocU = false;
                foreach (vid in liveIDs)
                {
                    if (sSurv[vid] <= 0.20) continue;
                    local vu = actors[vid];
                    if (!vu.isAlliedWith(u) && !vu.isArmedWithRangedWeapon() && tu.getDistanceTo(sTile[vid]) == 1)
                    {
                        inZocU = true;
                        break;
                    }
                }
                if (inZocU)
                {
                    if (uidU in sUnact) delete sUnact[uidU];
                    sOvw[uidU] = 0;
                    sDist[uidU] = false;
                    continue;
                }
                reachU = uSk != null ? uSk.getMaxRange() : 6;
                maxDU = reachU + (uNetted ? 0 : 1);
            }
            else
            {
                reachU = uSk != null ? uSk.getMaxRange() : ::Math.max(1, u.getIdealRange());
                local stepB = uNetted ? 0 : ::Math.max(0, (::Math.min(9, u.getActionPointsMax()) - atkAP) / 2);
                maxDU = reachU + ::Math.min(3, stepB);
            }

            local bestV = null;
            local bestDUV = 99;
            local dualW1 = 1.0;
            if (forcedFirstV != null && ordI == startIdx)
            {
                bestV = forcedFirstV;
                bestDUV = forcedFirstD;
            }
            else
            {
                local bestVSc = -9999.0;
                local secV = null;
                local secVSc = -9999.0;
                local secDUV = 99;
                local isEnemyTurn = !u.isAlliedWith(_root);
                local isLocalFoe = isEnemyTurn && (tu.getDistanceTo(_candTile) <= maxDU + 1 || (_candTarget != null && !::MSU.isNull(_candTarget) && u.getID() == _candTarget.getID()));
                local wantSplit = !splitChecked && isLocalFoe;
                if (isLocalFoe) splitChecked = true;

                foreach (vid in liveIDs)
                {
                    if (sSurv[vid] <= 0.06) continue;
                    local v = actors[vid];
                    if (v.isAlliedWith(u)) continue;
                    local dUV = tu.getDistanceTo(sTile[vid]);
                    if (dUV > maxDU || (isRng && dUV < 2)) continue;
                    local hpRatio = sHP[vid] <= 38.0 ? 1.35 : (sHP[vid] <= v.getHitpointsMax() * 0.55 ? 1.15 : 1.0);
                    local netMult = sNet[vid] ? ((vid in sUnact) ? 1.30 : 1.16) : 1.0;
                    local scV = valW[vid] * hpRatio * netMult - ::Math.max(0, dUV - reachU) * 0.22 - sMDef[vid] * 0.008;
                    if (scV > bestVSc)
                    {
                        if (wantSplit && bestV != null) { secV = bestV; secVSc = bestVSc; secDUV = bestDUV; }
                        bestVSc = scV;
                        bestV = v;
                        bestDUV = dUV;
                    }
                    else if (wantSplit && scV > secVSc)
                    {
                        secVSc = scV;
                        secV = v;
                        secDUV = dUV;
                    }
                }

                if (wantSplit && bestV != null && secV != null && bestVSc > 0.05 && secVSc >= bestVSc * 0.80
                    && (bestV.getID() == rootID || secV.getID() == rootID || (_candTarget != null && !::MSU.isNull(_candTarget) && u.getID() == _candTarget.getID()))
                    && !selfRef.isStepOverBudget65(_root))
                {
                    local highRisk = false;
                    local tDual0 = ::Time.getExactTime();
                    local uMSk = 65.0;
                    try { uMSk = (isRng ? u.getCurrentProperties().getRangedSkill() : u.getCurrentProperties().getMeleeSkill()).tofloat(); } catch (eMS) {}
                    local baseRawHP = 22.0 * valW[uidU];
                    foreach (pairV in [{ V = bestV, D = bestDUV }, { V = secV, D = secDUV }])
                    {
                        local cv = pairV.V;
                        local cvID = cv.getID();
                        if (selfRef.isCasterRole(cv) || selfRef.isRangedRole(cv)) { highRisk = true; break; }
                        local phEst = ::Math.maxf(0.05, ::Math.minf(0.95, (uMSk - sMDef[cvID]) * 0.01));
                        local nswC = (pairV.D <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
                        if (phEst * baseRawHP * nswC > ::Math.maxf(12.0, sHP[cvID] * 0.35))
                        {
                            highRisk = true;
                            break;
                        }
                    }
                    if (highRisk)
                    {
                        ++selfRef.Perf.DualTriggers;
                        local s1 = ::Math.maxf(0.05, bestVSc);
                        local s2 = ::Math.maxf(0.05, secVSc);
                        dualW1 = s1 / (s1 + s2);
                        local dualW2 = 1.0 - dualW1;
                        local secID = secV.getID();
                        local ph2 = ::Math.maxf(0.05, ::Math.minf(0.95, (uMSk - sMDef[secID]) * 0.01));
                        if (sOvw[uidU] > 0)
                            ph2 = ::Math.maxf(0.05, ph2 * ::Math.maxf(0.30, 1.0 - 0.10 * sOvw[uidU]));
                        local dmgMult2 = sDist[uidU] ? 0.65 : 1.0;
                        local ehp2 = baseRawHP * dmgMult2 * dualW2;
                        local earm2 = 28.0 * valW[uidU] * dmgMult2 * dualW2;
                        local nsw2 = (secDUV <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
                        evAcc += applySoftHitState(u, secV, ehp2, earm2, ph2, nsw2, su * disc, sHP, sArm, sSurv, sOvw, sUnact);
                    }
                    selfRef.addStepNetElapsed(_root, tDual0, false);
                }
            }

            if (bestV == null && uNetted)
            {
                sNet[uidU] = false;
            }
            else if (bestV != null)
            {
                local vid = bestV.getID();
                local tv = sTile[vid];
                if (!isRng && bestDUV > reachU)
                {
                    for (local dn = 0; dn < 6; ++dn)
                    {
                        if (!tv.hasNextTile(dn)) continue;
                        local nbV = tv.getNextTile(dn);
                        if (nbV.IsEmpty && tu.getDistanceTo(nbV) <= (maxDU - reachU + 1))
                        {
                            sTile[uidU] = nbV;
                            break;
                        }
                    }
                }
                local ehpU = 18.0;
                local earmU = 25.0;
                local phU = 0.55;
                if (uSk != null)
                {
                    try {
                        local edU = selfRef.computeSkillExpectedDamage(u, uSk, bestV, sTile[uidU]);
                        ehpU = edU.OnHitRawHP;
                        earmU = edU.OnHitArm;
                        phU = edU.HitF;
                    } catch (e) {}
                }
                if (sOvw[uidU] > 0)
                    phU = ::Math.maxf(0.05, phU * ::Math.maxf(0.30, 1.0 - 0.10 * sOvw[uidU]));
                if (sDist[uidU])
                {
                    ehpU *= 0.65;
                    earmU *= 0.65;
                }
                local nswU = (bestDUV <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
                evAcc += applySoftHitState(u, bestV, ehpU * dualW1, earmU * dualW1, phU, nswU, su * disc, sHP, sArm, sSurv, sOvw, sUnact);
            }
            if (uidU in sUnact) delete sUnact[uidU];
            sOvw[uidU] = 0;
            sDist[uidU] = false;
        }
        return evAcc;
    };

    local netEV = fowAmbushEV + runContinuation(0, 1.0, simTile, simHP, simArm, simMDef, surv, simOvw, simDist, simNet, unactedSet, allowDual, null, 99);
    return netEV;
};

F.requestCoprocessorRollout <- function( _actor, _cands, _skill )
{
    if (!this.Rollout.ServerOnline || _cands.len() < 2)
        return;
    try {
        local ts = ::Tactical.State.m.TacticalScreen;
        if (ts == null || ts.m.JSHandle == null) return;
        local units = [];
        local myT = _actor.getTile();
        foreach (fi, fList in ::Tactical.Entities.getAllInstances())
        {
            foreach (u in fList)
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap()) continue;
                local ut = u.getTile();
                if (ut == null || myT.getDistanceTo(ut) > 10) continue;
                if (!u.isAlliedWith(_actor) && (u.isHiddenToPlayer() || !ut.IsVisibleForPlayer)) continue;
                local mh = u.getMainhandItem();
                local uSk = u.getSkills();
                local pList = [];
                if (uSk.hasSkill("perk.duelist")) pList.push("perk.duelist");
                if (uSk.hasSkill("perk.overwhelm")) pList.push("perk.overwhelm");
                if (uSk.hasSkill("perk.dodge")) pList.push("perk.dodge");
                local eList = [];
                if (uSk.hasSkill("effects.net")) eList.push("effects.net");
                if (uSk.hasSkill("effects.distracted")) eList.push("effects.distracted");
                if (uSk.hasSkill("effects.shieldwall")) eList.push("effects.shieldwall");
                local fListOut = [];
                if (u.getFlags().has("undead")) fListOut.push("undead");
                if (this.isCasterRole(u)) fListOut.push("isChief");
                units.push({
                    id = u.getID(),
                    uid = u.getID(),
                    side = u.isAlliedWith(_actor) ? 0 : 1,
                    cls = u.ClassName,
                    x = ut.SquareCoords.X,
                    y = ut.SquareCoords.Y,
                    level = ut.Level,
                    hp = u.getHitpoints(),
                    hp_max = u.getHitpointsMax(),
                    body_arm = u.getArmor(::Const.BodyPart.Body),
                    bArmMax = u.getArmorMax(::Const.BodyPart.Body),
                    head_arm = u.getArmor(::Const.BodyPart.Head),
                    hArmMax = u.getArmorMax(::Const.BodyPart.Head),
                    fat = u.getFatigue(),
                    fat_max = u.getFatigueMax(),
                    ap = u.getActionPoints(),
                    ap_max = u.getActionPointsMax(),
                    mor = u.getMoraleState(),
                    msk = u.getCurrentProperties().getMeleeSkill(),
                    mdef = u.getCurrentProperties().getMeleeDefense(),
                    rsk = u.getCurrentProperties().getRangedSkill(),
                    rdef = u.getCurrentProperties().getRangedDefense(),
                    init = u.getInitiative(),
                    is_2h = mh != null && mh.isItemType(::Const.Items.ItemType.TwoHanded),
                    is_ranged = u.isArmedWithRangedWeapon(),
                    has_shield = ::BGP.hasShield(u),
                    hasBF = uSk.hasSkill("perk.battle_forged"),
                    hasNim = uSk.hasSkill("perk.nimble"),
                    hasQH = uSk.hasSkill("perk.quick_hands"),
                    canRec = uSk.hasSkill("actives.recover"),
                    canInd = uSk.hasSkill("actives.indomitable"),
                    canAdr = uSk.hasSkill("actives.adrenaline"),
                    canNet = uSk.hasSkill("actives.throw_net"),
                    canStun = uSk.hasSkill("actives.knock_out") || uSk.hasSkill("actives.strike_down"),
                    canDis = uSk.hasSkill("actives.disarm"),
                    isRoot = uSk.hasSkill("effects.net") || u.getCurrentProperties().IsRooted,
                    isStun = u.getCurrentProperties().IsStunned,
                    isSW = uSk.hasSkill("effects.shieldwall"),
                    perks = pList,
                    effects = eList,
                    flags = fListOut
                });
            }
        }
        local actions = [];
        local sid = _skill != null ? _skill.getID() : "actives.slash";
        foreach (c in _cands)
        {
            local dTile = ("Swings" in c && "Tile" in c && c.Tile != null) ? c.Tile : myT;
            actions.push({
                kind = dTile.ID != myT.ID ? "move_atk" : "skill",
                skill_id = ("Skill" in c && c.Skill != null) ? c.Skill.getID() : sid,
                target_id = c.Target.getID(),
                target_uid = c.Target.getID(),
                dest_x = dTile.SquareCoords.X,
                dest_y = dTile.SquareCoords.Y
            });
        }
        ts.m.JSHandle.asyncCall("bgpRolloutRequest", {
            round = ::Time.getRound(),
            actor_id = _actor.getID(),
            units = units,
            candidates = actions
        });
    } catch (e) {}
};

// Top-3 melee & throwing/sling target rollout refinement in `ai_attack_default` (Plan A + optional Plan B Coprocessor).
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_default", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline") || !::Autopilot.conf("bgpMicroRollout"))
            return done;
        local isChampGuard = ::BGP.Champion.isGuard(_entity);
        if (!::Autopilot.isUnderAIControl(_entity) && !isChampGuard)
            return done;
        if (_entity.getFlags().has("zombie_minion"))
            return done;
        try {
            local sk = this.m.Skill;
            local curTT = this.m.TargetTile;
            if (sk == null || curTT == null || !curTT.IsOccupiedByActor || sk.m.IsAOE)
                return done;
            local isRngSk = sk.isRanged();
            local primSk = isRngSk ? sk : F.cheapestMeleeSkill(_entity);
            if (primSk == null || (!isRngSk && sk.getID() != primSk.getID()))
                return done;
            local myT = _entity.getTile();
            local minR = sk.getMinRange();
            local maxR = sk.getMaxRange() + (isRngSk ? myT.Level : 0);
            local enemies = F.collectEnemies(_entity, this.getAgent());
            local cands = [];
            foreach (foe in enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = myT.getDistanceTo(ft);
                if (d < minR || d > maxR) continue;
                local usable = false;
                try { usable = sk.isUsableOn(ft, myT); } catch (e2) { usable = false; }
                if (!usable) continue;
                local tv = (isRngSk && ("scoreRangedTarget" in this))
                    ? this.scoreRangedTarget(_entity, foe, sk)
                    : (this.queryTargetValue(_entity, foe, sk) * (sk.getHitchance(foe) * 0.01));
                if (tv > 0.0)
                    cands.push({ Target = foe, Tile = ft, TV = tv });
            }
            if (cands.len() < 2)
                return done;
            cands.sort(@(a, b) b.TV <=> a.TV);
            local maxK = F.isStepOverBudget65(_entity) ? 2 : 3;
            local top3 = [];
            foreach (c in cands)
            {
                if (top3.len() >= maxK) break;
                if (c.TV >= cands[0].TV * 0.85)
                    top3.push(c);
            }
            if (top3.len() < 2)
                return done;

            // Check if Plan B local coprocessor delivered a fresh deep Monte-Carlo evaluation for this actor & round
            local deliv = F.Rollout.CachedDeliver;
            if (F.Rollout.ServerOnline && deliv != null && deliv.round == ::Time.getRound()
                && deliv.actor_id == _entity.getID() && ("scores" in deliv) && deliv.scores.len() == top3.len())
            {
                local meanS = 0.0;
                foreach (sv in deliv.scores) meanS += sv;
                meanS /= deliv.scores.len().tofloat();
                local bestIdx = 0;
                local bestComb = -99999.0;
                for (local i = 0; i < top3.len(); ++i)
                {
                    local multP = 1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, (deliv.scores[i] - meanS) * 0.005));
                    local comb = top3[i].TV * multP;
                    if (comb > bestComb) { bestComb = comb; bestIdx = i; }
                }
                this.m.TargetTile = top3[bestIdx].Tile;
                F.Rollout.CachedDeliver = null;
                return done;
            }
            if (F.Rollout.ServerOnline)
                F.requestCoprocessorRollout(_entity, top3, sk);

            // Plan A: Instant in-engine Bellman-clean continuation micro-rollout (gamma = 0.52)
            local skAP = ::Math.max(1, sk.getActionPointCost());
            local nSw = ::Math.min(2, ::Math.max(1, _entity.getActionPoints() / skAP));
            local evs = [];
            local sumEV = 0.0;
            foreach (c in top3)
            {
                local ev = F.evaluateMicroRollout(_entity, myT, c.Target, sk, nSw);
                evs.push(ev);
                sumEV += ev;
            }
            local meanEV = sumEV / top3.len().tofloat();
            local useAsym = F.FeatureSwitches.AsymRiskScore;
            local tauA = ::Math.maxf(4.0, F.FeatureSwitches.AsymTau);
            local bestTile = top3[0].Tile;
            local bestTot = -99999.0;
            for (local i = 0; i < top3.len(); ++i)
            {
                local roDelta = evs[i] - meanEV;
                local tot = top3[i].TV;
                if (useAsym && top3[i].TV > 0.0)
                {
                    local zA = F.tanhApprox(roDelta / tauA);
                    tot = top3[i].TV * ::Math.exp(0.14 * ::Math.maxf(zA, 0.0) + 0.28 * ::Math.minf(zA, 0.0));
                }
                else
                {
                    tot = top3[i].TV * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDelta * 0.0055)));
                }
                if (tot > bestTot)
                {
                    bestTot = tot;
                    bestTile = top3[i].Tile;
                }
            }
            this.m.TargetTile = bestTile;
        } catch (e) {}
        return done;
    };
});

// Gen 61 Safety Guard on Reforged `ai_rf_passing_step` (generator -> MUST hook `evaluate()`):
// prevent unshielded player brothers from stepping via Passing Step / Gain Ground into >= 2 enemy ZoC or isolated 0-ally flank pockets!
if (::Hooks.hasMod("mod_reforged"))
{
    ::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rf_passing_step", function(q) {
        q.evaluate = @(__original) function( _entity ) {
            local done = __original(_entity);
            if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline") || !::Autopilot.isUnderAIControl(_entity))
                return done;
            try {
                local dest = this.m.TargetTile;
                local sk = this.m.Skill;
                if (dest != null && sk != null && sk.getID() != "actives.footwork" && sk.getID() != "actives.rf_move_under_cover")
                {
                    local dZoc = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    if (!::BGP.hasShield(_entity))
                    {
                        local info = F.assessBattle(_entity, this.getAgent());
                        local exp = F.evaluateTileExposure(_entity, dest, info);
                        if (dZoc >= 3 || (dZoc >= 2 && (_entity.getHitpointsPct() < 0.72 || exp.AdjAllies == 0)))
                        {
                            this.m.TargetTile = null;
                            this.m.Skill = null;
                            this.m.Score = 0;
                        }
                    }
                }
            } catch (e) {}
            return done;
        };
    });
}

// Plan B CoherentUI <-> Squirrel bridge on `TacticalScreen` (pure new `<-` slots -> zero ancestor hook risk!).
::BGP.HooksMod.hook("scripts/ui/screens/tactical/tactical_screen", function(q) {
    q.bgpRolloutSetStatus <- function( _data ) {
        try {
            F.Rollout.ServerOnline = (_data != null && ("online" in _data) && _data.online == true);
        } catch (e) { F.Rollout.ServerOnline = false; }
    };
    q.bgpRolloutDeliver <- function( _data ) {
        try {
            if (_data != null && ("ok" in _data) && _data.ok)
                F.Rollout.CachedDeliver = _data;
        } catch (e) {}
    };
});
