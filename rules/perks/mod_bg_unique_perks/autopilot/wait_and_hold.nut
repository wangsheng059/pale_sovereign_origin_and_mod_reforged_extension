// Hold-line discipline, first-strike guards, turn-bar crossover analysis, and tactical Wait evaluation.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    function findSameTurnStrikePlan( _actor, _enemies )
    {
        local skill = this.cheapestMeleeSkill(_actor, true);
        if (skill == null)
            return null;
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local atkAP = skill.getActionPointCost();
        local atkFat = skill.getFatigueCost();
        local minRange = skill.getMinRange();
        local maxRange = skill.getMaxRange();

        // Already in strike range without moving (unless Reach-2 unshielded standing on an enemy Split/Reap ray, where we prefer a 1-step off-axis strike!).
        local standingPlan = null;
        local checkAoER2 = (maxRange >= 2 && !::BGP.hasShield(_actor));
        local curAoERiskS = checkAoER2 ? this.evaluateEnemyAoEReach2Risk(_actor, myTile, { Enemies = _enemies }) : 0.0;
        if (ap >= atkAP && availFat >= atkFat)
        {
            foreach (foe in _enemies)
            {
                if (skill.isUsableOn(foe.getTile(), myTile))
                {
                    standingPlan = { Tile = myTile, Enemy = foe, Skill = skill, APAfter = ap, EffAP = atkAP };
                    break;
                }
            }
            if (standingPlan != null && curAoERiskS < 34.0)
                return standingPlan;
        }
        // Allow up to +2 AP optimistic move budget when movement-discount perks (Vigorous Assault / Vanquisher) exist.
        local skills = _actor.getSkills();
        local hasMoveDiscount = skills.hasSkill("perk.rf_vigorous_assault") || skills.hasSkill("perk.rf_vanquisher");
        local optimisticMinAP = hasMoveDiscount ? ::Math.max(1, atkAP - 2) : atkAP;
        local moveAPBudget = ap - optimisticMinAP;
        if (moveAPBudget < 2 || _actor.getCurrentProperties().IsRooted)
            return standingPlan;

        local maxSteps = ::Math.max(1, (moveAPBudget / 2).tointeger()) + 1;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestPlan = null;
        local bestScore = -9999.0;

        foreach (foe in _enemies)
        {
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) > maxRange + maxSteps)
                continue;
            local ring = this.tilesInRange(ft, minRange, maxRange);
            foreach (dest in ring)
            {
                if (!dest.IsEmpty || dest.ID == myTile.ID)
                    continue;
                // Avoid stepping into ZoC for 2-tile weapons.
                if (maxRange >= 2 && dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
                    continue;
                // Pre-move check must NOT rely on target.IsVisibleForEntity (baked at old myTile inside vanilla isUsableOn).
                local whLegal = true;
                try {
                    local whMaxLvl = 4;
                    try { whMaxLvl = skill.m.MaxLevelDifference; } catch (eWML) {}
                    local whVisNeed = true;
                    try { whVisNeed = skill.m.IsVisibleTileNeeded; } catch (eWVN) {}
                    if (::Math.abs(dest.Level - ft.Level) > whMaxLvl
                        || !skill.onVerifyTarget(dest, ft)
                        || (whVisNeed && !dest.hasLineOfSightTo(ft, _actor.getCurrentProperties().getVision())))
                    {
                        whLegal = false;
                    }
                } catch (eWHL) {
                    whLegal = skill.isUsableOn(ft, dest);
                }
                if (!whLegal)
                    continue;
                if (!navigator.findPath(myTile, dest, settings, 0))
                    continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID)
                    continue;
                local eff = this.previewSkillCostsAfterMove(_actor, skill, cost);
                local apAfter = ap - cost.ActionPointsRequired;
                if (apAfter < eff.AP || availFat - cost.FatigueRequired < eff.Fat)
                    continue;
                local dstAoES = checkAoER2 ? this.evaluateEnemyAoEReach2Risk(_actor, dest, { Enemies = _enemies }) : 0.0;
                local score = 10.0 + (eff.Bonus ? 2.5 : 0.0) + (dest.Level - ft.Level) * 2.0 - cost.ActionPointsRequired * 0.35
                    - dstAoES * 0.35
                    - (dest.IsBadTerrain ? 1.5 : 0.0) - (dest.Properties.Effect != null && dest.Properties.Effect.IsPositive == false ? 6.0 : 0.0);
                if (score > bestScore)
                {
                    bestScore = score;
                    bestPlan = { Tile = dest, Enemy = foe, Skill = skill, APAfter = apAfter, EffAP = eff.AP };
                }
            }
        }
        return bestPlan != null ? bestPlan : standingPlan;
    },

    function tilesInRange( _center, _minRange, _maxRange )
    {
        local visited = {};
        visited[_center.ID] <- 0;
        local queue = [_center];
        local out = [];
        for (local i = 0; i < queue.len(); ++i)
        {
            local cur = queue[i];
            local d = visited[cur.ID];
            if (d >= _minRange)
                out.push(cur);
            if (d >= _maxRange)
                continue;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!cur.hasNextTile(dir))
                    continue;
                local nxt = cur.getNextTile(dir);
                if (!(nxt.ID in visited))
                {
                    visited[nxt.ID] <- d + 1;
                    queue.push(nxt);
                }
            }
        }
        return out;
    },

    // Check if any live melee enemy is breaching within 2 tiles of our Mentor or a ranged backliner.
    function hasBacklineBreach( _info )
    {
        foreach (bro in _info.Brothers)
        {
            if (!this.isCasterRole(bro) && !this.isRangedRole(bro)) continue;
            local bt = bro.getTile();
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                if (bt.getDistanceTo(foe.getTile()) <= 2)
                    return true;
            }
        }
        return false;
    },

    // Against melee-only enemies with NO ranged weapons (no bows/crossbows/slings/javelins) and NO Miasma/Horror priests,
    // never walk an unengaged melee brother into enemy melee strike range (dist == 1, or dist == 2 of an unengaged enemy)
    // without enough AP left to strike first! Let the enemy spend their AP closing in so WE strike first.
    function isGivingMeleeFirstStrike( _actor, _destTile, _info, _apAfter, _effAtkAP )
    {
        if (!_info.NoEnemyRanged || _destTile == null)
            return false;
        // Gen 63: Strictly an opening pre-clash rule (Rounds 1-3 before melee joins) so 7-AP 2H brothers never stall in mid-game!
        if (::Time.getRound() > 3 || _info.EngagedBrothers > 0 || this.battleState().MeleeJoined)
            return false;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        local myTile = _actor.getTile();
        if (_destTile.ID == myTile.ID || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;
        if (this.isContestedForwardHighGroundForTank(_actor, _destTile, myTile, _info))
            return false;
        local reqAP = _effAtkAP != null ? _effAtkAP : 4;
        if (_effAtkAP == null)
        {
            local atk = this.cheapestMeleeSkill(_actor, true);
            if (atk != null) reqAP = atk.getActionPointCost();
        }
        if (_apAfter >= reqAP)
            return false;

        // Allow peeling any enemy threatening Mentor or a ranged backliner (<= 2 tiles), locking down enemy casters, or chasing fleeing enemies.
        local dangerousAdj = false;
        local steppingIntoUnengaged2 = false;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            local nd = _destTile.getDistanceTo(ft);
            if (nd <= 1 && ::Math.abs(_destTile.Level - ft.Level) <= 1)
            {
                local fs = foe.getSkills();
                if (fs.hasSkill("actives.raise_undead") || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
                    || fs.hasSkill("actives.hex") || fs.hasSkill("actives.root") || fs.hasSkill("actives.sleep"))
                    return false;
                local foePinned = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0;
                foreach (bro in _info.Brothers)
                {
                    if (!this.isCasterRole(bro) && !this.isRangedRole(bro)) continue;
                    local bd = ft.getDistanceTo(bro.getTile());
                    if (bd <= 1 || (bd == 2 && (!foePinned || this.isCasterRole(bro))))
                        return false;
                }
                if (this.isDangerousMeleeEnemy(foe))
                    dangerousAdj = true;
            }
            else if (nd == 2 && this.isDangerousMeleeEnemy(foe)
                && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                && nd < myTile.getDistanceTo(ft))
            {
                steppingIntoUnengaged2 = true;
            }
        }
        return dangerousAdj || steppingIntoUnengaged2;
    },

    function shouldActorHold( _actor, _agent )
    {
        local info = this.assessBattle(_actor, _agent);
        if (!info.HoldLine)
            return { Hold = false, Info = info, StrikePlan = null };
        if (_actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return { Hold = false, Info = info, StrikePlan = null };
        if (this.hasBacklineBreach(info))
            return { Hold = false, Info = info, StrikePlan = null };
        if (!this.isRangedRole(_actor) && !this.isCasterRole(_actor))
        {
            // Per-brother first-strike check: only break Hold for brothers who can ACTUALLY strike this turn (or shieldbearers raising Spearwall),
            // instead of globally releasing the whole squad to charge into Zombies when one enemy touches dist 2!
            // Gen 41.2: Never break Hold on R1-R2 for a flat-ground wing lunge that protrudes ahead of our high-ground anchor,
            // or for walking DOWN off high ground against an unengaged non-lethal enemy!
            local plan = this.findSameTurnStrikePlan(_actor, info.Enemies);
            if (plan != null && (!this.isBadOpeningProtrusionOrDescent(_actor, plan.Tile, plan.Enemy, info)
                || this.isContestedForwardHighGroundForTank(_actor, plan.Tile, _actor.getTile(), info)))
                return { Hold = false, Info = info, StrikePlan = plan };
            if (::BGP.hasShield(_actor) && !_actor.getSkills().hasSkill("effects.spearwall")
                && info.FrontlineMinDist <= 4
                && !this.isFlatRetreatKiteR1Active(info) && !this.isOpeningFallbackActiveFor(_actor, info))
            {
                local spw = _actor.getSkills().getSkillByID("actives.spearwall");
                if (spw != null && !spw.isHidden() && spw.isUsable() && spw.isAffordable()
                    && this.countLocalUnengagedChargers(_actor, info.Enemies, 5) <= 1)
                {
                    local spwPot = this.evaluateSpearwallPotential(_actor, info);
                    if (spwPot.OpenFacingHexes >= 1 && spwPot.UnscreenedTotal >= 2
                        && (spwPot.LocalEngagedAllies == 0 || spwPot.UnscreenedDist2 >= 1 || spwPot.UnscreenedChargerDist3 >= 1))
                        return { Hold = false, Info = info, StrikePlan = null };
                }
            }
            if (this.isShieldAntiLagR1(_actor, info)
                && !this.isFlatRetreatKiteR1Active(info) && !this.isOpeningFallbackActiveFor(_actor, info))
                return { Hold = false, Info = info, StrikePlan = null };
            return { Hold = true, Info = info, StrikePlan = null };
        }
        if (info.EngagedBrothers > 0 || info.FrontlineMinDist <= 2)
            return { Hold = false, Info = info, StrikePlan = null };
        return { Hold = true, Info = info, StrikePlan = null };
    },

    // Pure-EV check: True iff _actor is a shielded frontliner stepping uphill onto forward high ground
    // (0-ZoC R1-R2 crest within 2..=3 hexes of lower melee foes, or 4 hexes of unacted AP>=7 foes;
    // or dz >= 1 crest strictly above all adjacent melee foes, gated by `evaluateZoCEntryTradeEV` with zero hard dz<=2 or HP% cutoffs).
    function isContestedForwardHighGroundForTank( _actor, _destTile, _myTile = null, _info = null )
    {
        if (_actor == null || _destTile == null)
            return false;
        if (!::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        local myTile = _myTile != null ? _myTile : _actor.getTile();
        if (myTile == null || _destTile.Level <= myTile.Level)
            return false;
        local foes = null;
        if (_info != null && ("Enemies" in _info) && _info.Enemies != null)
        {
            foes = _info.Enemies;
        }
        else
        {
            foes = [];
            try {
                local allInst = ::Tactical.Entities.getAllInstances();
                foreach (facIdx, lst in allInst)
                {
                    if (lst == null || lst.len() == 0) continue;
                    foreach (e in lst)
                    {
                        if (this.isLivePlacedActor(e) && !e.isAlliedWith(_actor)
                            && !e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer)
                            foes.push(e);
                    }
                }
            } catch (eScan) {}
        }
        local dZoc = _destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        if (dZoc == 0)
        {
            if (::Time.getRound() > 2)
                return false;
            foreach (foe in foes)
            {
                if (!this.isLivePlacedActor(foe) || foe.isAlliedWith(_actor)
                    || foe.getMoraleState() == ::Const.MoraleState.Fleeing
                    || this.isRangedRole(foe) || foe.isArmedWithRangedWeapon())
                    continue;
                local ft = foe.getTile();
                if (ft == null || ft.Level >= _destTile.Level) continue;
                local dDest = _destTile.getDistanceTo(ft);
                if (dDest >= myTile.getDistanceTo(ft)) continue;
                local fAp = 0;
                try { fAp = foe.getActionPoints(); } catch (eFAp) {}
                local fUnactedFree = false;
                try {
                    fUnactedFree = !foe.isTurnDone() && !foe.getCurrentProperties().IsStunned
                        && !foe.getCurrentProperties().IsRooted
                        && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                        && fAp >= 7;
                } catch (eFU) {}
                if ((dDest >= 2 && dDest <= 3) || (dDest == 4 && fUnactedFree))
                    return true;
            }
            return false;
        }
        local nLowerAdj = 0;
        local anyEqOrHigherAdj = false;
        for (local d = 0; d < 6; ++d)
        {
            if (!_destTile.hasNextTile(d)) continue;
            local nt = _destTile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _destTile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ != null && !::MSU.isNull(occ) && occ.isAlive() && !occ.isDying()
                && !occ.isAlliedWith(_actor) && occ.getMoraleState() != ::Const.MoraleState.Fleeing
                && !this.isRangedRole(occ))
            {
                if (_destTile.Level > nt.Level)
                    ++nLowerAdj;
                else
                    anyEqOrHigherAdj = true;
            }
        }
        if (nLowerAdj == 0 || (dZoc > 2 && anyEqOrHigherAdj))
            return false;
        local infoEv = (_info != null && ("Enemies" in _info)) ? _info : { Enemies = foes, Brothers = [] };
        local stepEst = myTile.getDistanceTo(_destTile);
        return this.evaluateZoCEntryTradeEV(_actor, _destTile, null, null, false, stepEst * 2 + 1, stepEst * 4 + 2, infoEv).Allow;
    },

    // Gen 91 Step 0.1 / Step 2: Suppress passive R1 opener Wait for a shielded frontliner when an unacted enemy melee
    // contests a reachable forward empty hill (2..=4 hexes below it), OR when enemies are within <= 5 hexes / engaged
    // and a nearby unshielded melee striker already waited or out-initiatives the tank (unless yielding for Spearwall).
    function isShieldAntiLagR1( _actor, _info )
    {
        if (_actor == null || _info == null || ::Time.getRound() != 1)
            return false;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;
        if (!::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (this.hasPreSpearwallYieldAlly(_actor, _info))
            return false;
        local myMinFoeDist = 99;
        local activeFoeTiles = [];
        local activeMeleeFoes = [];
        foreach (foe in _info.Enemies)
        {
            if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            activeFoeTiles.push(ft);
            if (!this.isRangedRole(foe) && !foe.isArmedWithRangedWeapon())
                activeMeleeFoes.push({ Actor = foe, Tile = ft });
            local dF = myTile.getDistanceTo(ft);
            if (dF < myMinFoeDist) myMinFoeDist = dF;
        }
        // Direct contested-crest anti-lag: if a reachable forward empty elevated hill within 1..3 hexes has an
        // unacted enemy melee contester within 2..=4 hexes below it, seize it immediately without waiting for nearby allies.
        if (activeMeleeFoes.len() > 0 && !_actor.getCurrentProperties().IsRooted && _actor.getActionPoints() >= 3)
        {
            foreach (tH in this.tilesInRange(myTile, 1, 3))
            {
                if (tH == null || !tH.IsEmpty || tH.Level <= myTile.Level)
                    continue;
                if (tH.Level - myTile.Level > myTile.getDistanceTo(tH))
                    continue;
                if (tH.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) != 0)
                    continue;
                foreach (mf in activeMeleeFoes)
                {
                    local fAct = mf.Actor;
                    local ftH = mf.Tile;
                    if (ftH.Level >= tH.Level) continue;
                    local dTH = tH.getDistanceTo(ftH);
                    if (dTH >= 2 && dTH <= 4 && dTH < myTile.getDistanceTo(ftH))
                    {
                        local fUnact = false;
                        try { fUnact = !fAct.isTurnDone() && !fAct.getCurrentProperties().IsStunned && !fAct.getCurrentProperties().IsRooted; } catch (eFU2) {}
                        if (fUnact)
                            return true;
                    }
                }
            }
        }
        local mdef = 0;
        local myInit = 0;
        local totArm = 0;
        try { mdef = _actor.getCurrentProperties().getMeleeDefense(); } catch (eMD) {}
        try { myInit = _actor.getInitiative(); } catch (eIn) {}
        try { totArm = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head); } catch (eArm) {}
        if (!(mdef >= 24 || (mdef >= 22 && totArm >= 220)) || _actor.getHitpointsPct() < 0.72)
            return false;
        local hasNearEnemy = (("EngagedBrothers" in _info) && _info.EngagedBrothers >= 1);
        if (!hasNearEnemy && myMinFoeDist <= 5)
            hasNearEnemy = true;
        if (!hasNearEnemy && activeFoeTiles.len() > 0)
        {
            foreach (t in this.tilesInRange(myTile, 1, 3))
            {
                if (t == null || !t.IsEmpty || t.Level <= myTile.Level)
                    continue;
                if (t.Level - myTile.Level > myTile.getDistanceTo(t))
                    continue;
                local tMinDist = 99;
                foreach (ft in activeFoeTiles)
                {
                    local dt = t.getDistanceTo(ft);
                    if (dt < tMinDist) tMinDist = dt;
                }
                if (tMinDist < myMinFoeDist)
                {
                    hasNearEnemy = true;
                    break;
                }
            }
        }
        if (!hasNearEnemy)
            return false;
        local myID = _actor.getID();
        foreach (al in _info.Brothers)
        {
            if (!this.isLivePlacedActor(al) || al.getID() == myID || al.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            if (::BGP.hasShield(al) || this.isRangedRole(al) || this.isCasterRole(al))
                continue;
            if (myTile.getDistanceTo(al.getTile()) > 3)
                continue;
            local alInit = 0;
            try { alInit = al.getInitiative(); } catch (eAI) {}
            if (al.isWaitActionSpent() || alInit > myInit + 10)
                return true;
        }
        return false;
    },

    // Compute true walk+strike reach of an unacted / pre-slot enemy melee unit against _targetTile.
    function canEnemyMeleeThreatenTile( _foe, _targetTile )
    {
        if (!this.isLivePlacedActor(_foe) || _targetTile == null)
            return false;
        if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing || _foe.getCurrentProperties().IsStunned)
            return false;
        if (_foe.isArmedWithRangedWeapon())
        {
            local w = _foe.getMainhandItem();
            if (w != null && !w.isItemType(::Const.Items.ItemType.Ammo))
                return false;
        }
        local fSkills = _foe.getSkills();
        if (fSkills.hasSkill("actives.raise_undead") || fSkills.hasSkill("actives.root") || fSkills.hasSkill("actives.hex"))
            return false;
        local isDisarmed = false;
        try { isDisarmed = _foe.isDisarmed() || fSkills.hasSkill("effects.disarmed"); } catch (eDis) {}
        if (isDisarmed)
            return false;
        local ft = _foe.getTile();
        if (ft == null)
            return false;
        local d = ft.getDistanceTo(_targetTile);
        if (d>=2 && d<=3 && this.readyFrontierRush(_foe,_targetTile)) return true;
        local foeProf = this.getUnitDynamicProfile(_foe);
        local fAtk = this.cheapestMeleeSkill(_foe, true);
        local foeReach = ::Math.max(1, ::Math.max(_foe.getIdealRange(), foeProf.MaxMeleeReach));
        if (fAtk != null && fAtk.getMaxRange() > foeReach)
            foeReach = fAtk.getMaxRange();
        if (fSkills.hasSkill("actives.hook") || fSkills.hasSkill("actives.repel"))
            foeReach = ::Math.max(2, foeReach);
        if (d <= foeReach && ::Math.abs(_targetTile.Level - ft.Level) <= 1)
            return true;
        if (_foe.getCurrentProperties().IsRooted)
            return false;
        local foeAP = _foe.getActionPoints();
        local foeAtkAP = (fAtk != null) ? ::Math.max(3, fAtk.getActionPointCost()) : ::Math.max(4, foeProf.PrimaryMeleeAP);
        local hasCharge = fSkills.hasSkill("actives.charge") && foeAP >= 5;
        local hasVA = fSkills.hasSkill("perk.rf_vigorous_assault");
        local foeZoc = ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions());
        if (foeZoc == 0)
        {
            local walkSteps = ::Math.floor(::Math.max(0, foeAP - foeAtkAP) / 2.0).tointeger();
            local trueReach = walkSteps + foeReach + (hasCharge ? 1 : 0) + (hasVA && foeAtkAP <= 4 && foeAP >= 9 ? 1 : 0);
            return d <= trueReach;
        }
        if (fSkills.hasSkill("actives.footwork") && foeAP >= foeAtkAP + 3)
        {
            local fwSteps = ::Math.floor(::Math.max(0, foeAP - 3 - foeAtkAP) / 2.0).tointeger();
            return d <= (fwSteps + foeReach);
        }
        return false;
    },

    function hasUnactedShieldAlly( _actor, _info )
    {
        // Gen 52: Restrict Phase-1 opener yield strictly to Round 1 when our summoner Mentor still has Round-1 summons/Lich
        // to deploy first (never freeze Round 2+ Billmen/Greatswords behind unacted shieldbearers!).
        if (::Time.getRound() != 1 || _info.EngagedBrothers > 0)
            return false;
        local myTile = _actor.getTile();
        foreach (foe in _info.Enemies)
        {
            if (myTile.getDistanceTo(foe.getTile()) <= 2)
                return false;
        }
        foreach (ally in _info.Brothers)
        {
            if (ally.getID() == _actor.getID() || ally.isTurnDone() || ally.getActionPoints() < 4)
                continue;
            if (this.isCasterRole(ally) && ally.getTile().getDistanceTo(myTile) <= 6)
            {
                local sk = ally.getSkills();
                foreach (sid in ["actives.unleash_companion", "actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
                {
                    local s = sk.getSkillByID(sid);
                    if (s != null && !s.isHidden() && s.isUsable() && s.isAffordable())
                        return true;
                }
            }
        }
        return false;
    },

    function isFragileMelee( _actor )
    {
        if (::BGP.hasShield(_actor))
            return false;
        local skills = _actor.getSkills();
        // High-HP bruisers / Berserker Rage units (e.g. 250-HP Orc Berserkers) are NOT fragile low-HP glass cannons while healthy.
        if (_actor.getHitpointsPct() > 0.45 && (_actor.getHitpointsMax() >= 150 || skills.hasSkill("effects.berserker_rage")))
            return false;
        local hasDefPerk = skills.hasSkill("perk.battle_forged") || skills.hasSkill("perk.nimble");
        local mdef = _actor.getCurrentProperties().getMeleeDefense();
        local bodyArm = _actor.getArmor(::Const.BodyPart.Body);
        return mdef < 20 || !hasDefPerk || bodyArm < 80 || _actor.getHitpointsPct() <= 0.50;
    },

    // Read live effective enemy combat attributes, real-time fatigue headroom, and current-round turn order / remaining AP.
    function enemyLiveStats( _foe )
    {
        local msk = 50, mdef = 0, rsk = 40, rdef = 0, curFat = 0, maxFat = 100;
        local turnDone = false, ap = 9, turnsUntil = 99;
        local stunned = false, fleeing = false;
        try {
            local p = _foe.getCurrentProperties();
            msk = p.getMeleeSkill();
            mdef = p.getMeleeDefense();
            rsk = p.getRangedSkill();
            rdef = p.getRangedDefense();
            stunned = p.IsStunned;
        } catch (e) {}
        try {
            curFat = _foe.getFatigue();
            maxFat = _foe.getFatigueMax();
        } catch (e) {}
        try {
            turnDone = _foe.isTurnDone();
            ap = _foe.getActionPoints();
            fleeing = (_foe.getMoraleState() == ::Const.MoraleState.Fleeing);
            if (!turnDone)
                turnsUntil = ::Tactical.TurnSequenceBar.getTurnsUntilActive(_foe.getID());
        } catch (e) {}
        local remFat = ::Math.max(0, maxFat - curFat);
        local fatPct = maxFat > 0 ? (curFat.tofloat() / maxFat.tofloat()) : 0.0;
        // Requiring curFat >= 25 cleanly excludes zero-fatigue undead (Ancient Dead / Zombies) who never stam out.
        local isExhausted = (maxFat >= 50 && curFat >= 25 && (remFat <= 18 || fatPct >= 0.85));
        local canActThisRound = (!turnDone && ap >= 4 && !stunned && !fleeing);
        return {
            MSk = msk,
            MDef = mdef,
            RSk = rsk,
            RDef = rdef,
            CurFat = curFat,
            MaxFat = maxFat,
            RemFat = remFat,
            FatPct = fatPct,
            IsExhausted = isExhausted,
            TurnDone = turnDone,
            AP = ap,
            TurnsUntil = turnsUntil,
            CanActThisRound = canActThisRound
        };
    },

    // Compute relative effective hit chance (5-95%) of _foe hitting _defender, factoring live skill-vs-defense delta,
    // real-time surround bonus (checking Underdog / Backstabber), and elevation difference.
    function enemyEffectiveHitOn( _foe, _defender, _atTile = null )
    {
        if (_foe == null || _defender == null || ::MSU.isNull(_foe) || ::MSU.isNull(_defender))
            return 50;
        local ft = _foe.getTile();
        local dt = _atTile != null ? _atTile : _defender.getTile();
        local fp = _foe.getCurrentProperties();
        local dp = _defender.getCurrentProperties();
        local hBonus = (ft != null && dt != null) ? (ft.Level - dt.Level) * 10 : 0;
        if (_foe.isArmedWithRangedWeapon())
        {
            local w = _foe.getMainhandItem();
            if (w == null || !w.isItemType(::Const.Items.ItemType.Ammo))
                return ::Math.max(5, ::Math.min(95, fp.getRangedSkill() - dp.getRangedDefense() + hBonus));
        }
        local surround = 0;
        if (dt != null && !_defender.getSkills().hasSkill("perk.underdog"))
        {
            local adjHostiles = 0;
            local foeAlreadyAdj = false;
            for (local d = 0; d < 6; ++d)
            {
                if (!dt.hasNextTile(d)) continue;
                local nt = dt.getNextTile(d);
                if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - dt.Level) > 1) continue;
                local occ = nt.getEntity();
                if (occ != null && !::MSU.isNull(occ) && occ.isAlive() && !occ.isDying() && !occ.isAlliedWith(_defender)
                    && occ.getMoraleState() != ::Const.MoraleState.Fleeing && !occ.getCurrentProperties().IsStunned)
                {
                    ++adjHostiles;
                    if (occ.getID() == _foe.getID()) foeAlreadyAdj = true;
                }
            }
            if (!foeAlreadyAdj) ++adjHostiles;
            local perSurr = _foe.getSkills().hasSkill("perk.backstabber") ? 10 : 5;
            surround = ::Math.max(0, adjHostiles - 1) * perSurr;
        }
        return ::Math.max(5, ::Math.min(95, fp.getMeleeSkill() - dp.getMeleeDefense() + surround + hBonus));
    },

    // Evaluate an enemy's relative threat against the player squad it is ACTUALLY threatening (plus company average melee skill).
    function enemySquadThreat( _foe, _info = null )
    {
        local bros = (_info != null && "Brothers" in _info) ? _info.Brothers : ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
        local ft = _foe.getTile();
        local isRangedFoe = _foe.isArmedWithRangedWeapon();
        local maxReach = isRangedFoe ? 8 : ::Math.max(2, _foe.getIdealRange() + 1);
        local maxHit = 0;
        local nearestBro = null;
        local nearestDist = 99;
        local mskSum = 0;
        local mskCnt = 0;
        foreach (bro in bros)
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || bro.isDying() || !bro.isPlacedOnMap()) continue;
            if (!this.isCasterRole(bro) && !this.isRangedRole(bro))
            {
                try { mskSum += bro.getCurrentProperties().getMeleeSkill(); ++mskCnt; } catch (e) {}
            }
            local d = ft.getDistanceTo(bro.getTile());
            if (d < nearestDist) { nearestDist = d; nearestBro = bro; }
            if (d <= maxReach)
            {
                local h = this.enemyEffectiveHitOn(_foe, bro);
                if (this.isCasterRole(bro) || this.isRangedRole(bro) || bro.getHitpointsPct() <= 0.50)
                    h = ::Math.min(95, h + 10);
                if (h > maxHit) maxHit = h;
            }
        }
        if (maxHit == 0 && nearestBro != null)
            maxHit = this.enemyEffectiveHitOn(_foe, nearestBro);
        local avgAllyMSk = mskCnt > 0 ? (mskSum / mskCnt) : 72;
        return { MaxHit = maxHit, AvgAllyMSk = avgAllyMSk };
    },

    // Check how many dangerous melee/reach enemies can actually attack _actor BEFORE _actor's next turn starts
    // (either still able to act this round, OR faster Initiative next round with non-trivial hit chance).
    // Optional integration points supplied by the cavalry and flight modules.
    function sameMeleeLayer( _actor, _foe ) { return true; },
    function riderThreatBeforeTurn( _actor, _foe ) { return false; },
    function netValueFactor( _actor, _foe ) { return 1.0; },

    // The turn bar sorts before personal recovery. When the actor has already
    // waited, TurnOrderInitiative includes the penalty exactly once.
    function projectedTurnOrder( actor, extraFatigue = 0, defer = false )
    {
        local now = actor.getTurnOrderInitiative();
        if (now <= -100000 || (extraFatigue <= 0 && !defer)) return now;
        local p = actor.getCurrentProperties(), spent = actor.isWaitActionSpent();
        local cost = p.FatigueEffectMult > 0.0
            ? ::Math.min(::Math.max(0,actor.getFatigueMax()-actor.getFatigue()),::Math.max(0,extraFatigue)) : 0;
        local delta = cost * p.FatigueToInitiativeRate;
        if (spent)
        {
            local raw = actor.getInitiative() + p.InitiativeForTurnOrderAdditional;
            if ((raw * p.InitiativeAfterWaitMult).tointeger() == now)
                return ((raw - delta) * p.InitiativeAfterWaitMult).tointeger();
            return (now - delta * p.InitiativeAfterWaitMult).tointeger();
        }
        return ((now - delta) * (defer ? p.InitiativeAfterWaitMult : 1.0)).tointeger();
    },

    function hasThreatBeforeNextTurn( _actor, _enemies )
    {
        local myTile = _actor.getTile();
        local myNextIni = _actor.getTurnOrderInitiative();
        local count = 0;
        local maxHit = 0;
        local urgentThisRound = 0;
        foreach (foe in _enemies)
        {
            if (this.riderThreatBeforeTurn(_actor, foe))
            {
                ++count;
                if (!foe.isTurnDone()) ++urgentThisRound;
                maxHit = ::Math.max(maxHit, this.enemyEffectiveHitOn(foe, _actor));
                continue;
            }
            if (!this.isDangerousMeleeEnemy(foe) || !this.sameMeleeLayer(_actor, foe)) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            local canReach = (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                || (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1);
            if (!canReach) continue;
            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local eNextIni = foe.getTurnOrderInitiative();
                if (eNextIni >= myNextIni - 2 || foe.getSkills().hasSkill("effects.adrenaline"))
                    actsBeforeNext = true;
            }
            if (!actsBeforeNext) continue;
            local effHit = this.enemyEffectiveHitOn(foe, _actor);
            if (effHit >= 18 || this.isHeavyMeleeThreat(foe, _actor))
            {
                ++count;
                if (st.CanActThisRound) ++urgentThisRound;
                if (effHit > maxHit) maxHit = effHit;
            }
        }
        return { Count = count, MaxHit = maxHit, UrgentThisRound = urgentThisRound };
    },

    // Identify brothers whose equipped weapon excels at stripping heavy armor (Hammers, 2H Maces, Heavy Crossbows, Throwing Axes).
    function isArmorShredder( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return false;
        local w = _actor.getMainhandItem();
        if (w == null)
            return false;
        try {
            if (w.isWeaponType(::Const.Items.WeaponType.Hammer))
                return true;
            if (w.isWeaponType(::Const.Items.WeaponType.Mace) && w.isItemType(::Const.Items.ItemType.TwoHanded))
                return true;
            if (w.isWeaponType(::Const.Items.WeaponType.Axe) && (w.isItemType(::Const.Items.ItemType.TwoHanded) || w.isWeaponType(::Const.Items.WeaponType.Throwing)))
                return true;
            if (w.isWeaponType(::Const.Items.WeaponType.Crossbow) || w.isWeaponType(::Const.Items.WeaponType.Firearm))
                return true;
        } catch (e) {}
        local sk = _actor.getSkills();
        return sk.hasSkill("actives.smite") || sk.hasSkill("actives.shatter") || sk.hasSkill("actives.destroy_armor") || sk.hasSkill("actives.crush_armor");
    },

    // Identify melee brothers whose damage scales massively AFTER armor is stripped (Cleavers, Swords, Spears, Daggers, Polearms).
    function isFleshBurstWeapon( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (this.isArmorShredder(_actor))
            return false;
        local w = _actor.getMainhandItem();
        if (w == null)
            return false;
        try {
            return w.isWeaponType(::Const.Items.WeaponType.Cleaver)
                || w.isWeaponType(::Const.Items.WeaponType.Sword)
                || w.isWeaponType(::Const.Items.WeaponType.Spear)
                || w.isWeaponType(::Const.Items.WeaponType.Dagger)
                || w.isWeaponType(::Const.Items.WeaponType.Polearm);
        } catch (e) {}
        return false;
    },

    // Tier 5: Shieldbearer Knock-Back Dislodge & High-Ground Seizure with strict Kill-First > Push boundaries.
    function canShieldDislodgeAndSeizeHighGround( _actor, _destTile, _hillTile, _occ, _info )
    {
        local noRes = { CanDislodge = false, SelfClimb = false, AllySeize = false };
        if (_actor == null || _destTile == null || _hillTile == null || _occ == null || _info == null)
            return noRes;

        // Tier 4 endgame mop-up mutual exclusion.
        if (_info.IsCrushing || _info.ActiveEnemies <= 2)
            return noRes;

        // Dislodge role and geometry legality.
        if (!::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return noRes;
        if (_destTile.getDistanceTo(_hillTile) != 1 || _hillTile.Level != _destTile.Level + 1)
            return noRes;

        local mySkills = _actor.getSkills();
        local kbSk = mySkills.getSkillByID("actives.knock_back");
        if (kbSk == null || kbSk.isHidden() || !kbSk.isUsable())
            return noRes;

        // Tier 1 ranged / caster mutual exclusion.
        local occSkills = _occ.getSkills();
        if (_occ.isArmedWithRangedWeapon()
            || occSkills.hasSkill("actives.raise_undead") || occSkills.hasSkill("actives.horror")
            || occSkills.hasSkill("actives.miasma") || occSkills.hasSkill("actives.hex")
            || occSkills.hasSkill("actives.root") || occSkills.hasSkill("actives.sleep"))
            return noRes;

        // Fleeing, stunned, immune, rooted, or Indomitable checks.
        local fCp = _occ.getCurrentProperties();
        if (_occ.getMoraleState() == ::Const.MoraleState.Fleeing || fCp.IsStunned)
            return noRes;
        local isImmKB = false;
        local isOccRooted = false;
        try { isImmKB = fCp.IsImmuneToKnockBackAndGrab; } catch (eImmKB) {}
        try { isOccRooted = fCp.IsRooted; } catch (eOccRt) {}
        if (isImmKB || isOccRooted || occSkills.hasSkill("effects.indomitable"))
            return noRes;

        // Multi-ally surround mutual exclusion (other living allies adjacent to _hillTile within |deltaLvl| <= 1).
        local allySurr = 0;
        for (local da = 0; da < 6; ++da)
        {
            if (!_hillTile.hasNextTile(da)) continue;
            local at = _hillTile.getNextTile(da);
            if (!at.IsOccupiedByActor || ::Math.abs(at.Level - _hillTile.Level) > 1) continue;
            local ae = at.getEntity();
            if (ae != null && !::MSU.isNull(ae) && ae.isAlive() && !ae.isDying()
                && ae.isAlliedWith(_actor) && ae.getID() != _actor.getID())
                ++allySurr;
        }
        if (allySurr >= 2)
            return noRes;

        // Estimate remaining AP and fatigue headroom at _destTile.
        local myTile = _actor.getTile();
        local estMoveAp = (myTile == null || myTile.ID == _destTile.ID) ? 0
            : (myTile.getDistanceTo(_destTile) * 2 + ::Math.max(0, _destTile.Level - myTile.Level));
        local apAtDest = _actor.getActionPoints() - estMoveAp;
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local kbAp = 4;
        local kbFat = 15;
        try { kbAp = kbSk.getActionPointCost(); } catch (eKbAp) {}
        try { kbFat = kbSk.getFatigueCost(); } catch (eKbFat) {}
        if (apAtDest < kbAp || availFat < kbFat)
            return noRes;

        // Tier 2 Kill-First mutual exclusion (always kill directly rather than pushing).
        local occHp = _occ.getHitpoints();
        local occHpPct = 1.0;
        try { occHpPct = _occ.getHitpointsPct(); } catch (eOccPct) {}
        if (occHp <= 28 || occHpPct <= 0.35)
            return noRes;

        local atk = null;
        try { atk = this.cheapestMeleeSkill(_actor, true); } catch (eAtkD) {}
        local nSwings = 0;
        local expDmg1 = 0.0;
        if (atk != null)
        {
            local atkAp = ::Math.max(1, atk.getActionPointCost());
            local atkFat = 0;
            try { atkFat = atk.getFatigueCost(); } catch (eAtkFat) {}
            local apSwings = apAtDest > 0 ? ::Math.floor(apAtDest.tofloat() / atkAp.tofloat()).tointeger() : 0;
            local fatSwings = (atkFat > 0) ? ::Math.floor(::Math.max(0, availFat).tofloat() / atkFat.tofloat()).tointeger() : apSwings;
            nSwings = ::Math.min(apSwings, fatSwings);
            try {
                if ("computeSkillExpectedDamage" in this)
                    expDmg1 = this.computeSkillExpectedDamage(_actor, atk, _occ, _destTile).OnHitRawHP;
                else
                {
                    local dExp = atk.getExpectedDamage(_occ);
                    expDmg1 = dExp.HitpointDamage + dExp.DirectDamage;
                }
            } catch (eExp1) {
                try {
                    local dExp2 = atk.getExpectedDamage(_occ);
                    expDmg1 = dExp2.HitpointDamage + dExp2.DirectDamage;
                } catch (eExp2) {}
            }
        }
        if (nSwings >= 1 && expDmg1 * 0.88 * nSwings >= occHp * 0.85)
            return noRes;

        // Tier 3 Outclassed Soft Target mutual exclusion (chunk/kill soft outclassed enemy directly).
        local myMsk = 60;
        local myMdef = 10;
        try {
            local mp = _actor.getCurrentProperties();
            myMsk = mp.getMeleeSkill();
            myMdef = mp.getMeleeDefense();
        } catch (eMySt) {}
        local foeMsk = 60;
        local foeMdef = 10;
        try {
            foeMsk = fCp.getMeleeSkill();
            foeMdef = fCp.getMeleeDefense();
        } catch (eFoeSt) {}
        local hcUsUp = ::Math.max(5, ::Math.min(95, myMsk + allySurr * 5 - 10 - foeMdef));
        local hcFoeDown = ::Math.max(5, ::Math.min(95, foeMsk + 10 - myMdef));
        local bodyArm = 0;
        try { bodyArm = _occ.getArmor(::Const.BodyPart.Body); } catch (eBA) {}
        if (((hcUsUp >= 68 && hcFoeDown <= 28) || (hcUsUp - hcFoeDown >= 35))
            && nSwings >= 1
            && (occHp <= 45 || bodyArm <= 50 || expDmg1 * 0.88 * nSwings >= occHp * 0.50))
            return noRes;

        // Find push destination behind _hillTile relative to _destTile (straight-back first, then adjacent back dirs).
        local dirPush = _destTile.getDirectionTo(_hillTile);
        local pushDirs = [dirPush, (dirPush + 5) % 6, (dirPush + 1) % 6];
        local pushTile = null;
        foreach (pd in pushDirs)
        {
            if (!_hillTile.hasNextTile(pd)) continue;
            local bt = _hillTile.getNextTile(pd);
            if (bt != null && bt.getDistanceTo(_destTile) > 1 && bt.IsEmpty && ::Math.abs(bt.Level - _hillTile.Level) <= 1)
            {
                pushTile = bt;
                break;
            }
        }
        // Must push strictly off the hill onto lower elevation, never into allied ranged/caster/crit-wounded units.
        if (pushTile == null || pushTile.Level >= _hillTile.Level)
            return noRes;
        for (local dp = 0; dp < 6; ++dp)
        {
            if (!pushTile.hasNextTile(dp)) continue;
            local ptAdj = pushTile.getNextTile(dp);
            if (!ptAdj.IsOccupiedByActor || ::Math.abs(ptAdj.Level - pushTile.Level) > 1) continue;
            local pa = ptAdj.getEntity();
            if (pa != null && !::MSU.isNull(pa) && pa.isAlive() && !pa.isDying() && pa.isAlliedWith(_actor))
            {
                local paHpPct = 1.0;
                try { paHpPct = pa.getHitpointsPct(); } catch (ePaHp) {}
                if (this.isRangedRole(pa) || this.isCasterRole(pa) || paHpPct <= 0.40)
                    return noRes;
            }
        }

        // Uphill Knock Back hit chance gate (+25 base bonus, require >= 60%).
        local hcKb = 0;
        if (myTile != null && myTile.ID == _destTile.ID)
        {
            try { hcKb = kbSk.getHitchance(_occ); }
            catch (eHcKb) { hcKb = ::Math.max(5, ::Math.min(95, myMsk + 25 + allySurr * 5 - 10 - foeMdef)); }
        }
        else
        {
            hcKb = ::Math.max(5, ::Math.min(95, myMsk + 25 + allySurr * 5 - 10 - foeMdef));
        }
        if (hcKb < 60)
            return noRes;

        // High-Ground Seizure Gate A: SelfClimb (no other living melee enemy ZoC on _destTile, not rooted, no active stance, AP & Fat).
        local otherEnemyZocOnDest = false;
        for (local dz = 0; dz < 6; ++dz)
        {
            if (!_destTile.hasNextTile(dz)) continue;
            local zt = _destTile.getNextTile(dz);
            if (!zt.IsOccupiedByActor || ::Math.abs(zt.Level - _destTile.Level) > 1) continue;
            local ze = zt.getEntity();
            if (ze != null && !::MSU.isNull(ze) && ze.isAlive() && !ze.isDying()
                && !ze.isAlliedWith(_actor) && ze.getID() != _occ.getID())
            {
                local zHasZoc = true;
                try { zHasZoc = ze.hasZoneOfControl(); } catch (eZHz) {}
                local zStun = false;
                try { zStun = ze.getCurrentProperties().IsStunned; } catch (eZSt) {}
                if (zHasZoc && !ze.isArmedWithRangedWeapon() && !zStun && ze.getMoraleState() != ::Const.MoraleState.Fleeing)
                {
                    otherEnemyZocOnDest = true;
                    break;
                }
            }
        }
        local actorRooted = false;
        try { actorRooted = _actor.getCurrentProperties().IsRooted; } catch (eActRt) {}
        local hasActiveStance = mySkills.hasSkill("effects.spearwall") || mySkills.hasSkill("effects.shieldwall") || mySkills.hasSkill("effects.riposte");
        local climbApNeed = mySkills.hasSkill("perk.pathfinder") ? 2 : 3;
        local selfClimb = !otherEnemyZocOnDest && !actorRooted && !hasActiveStance
            && (apAtDest - kbAp >= climbApNeed) && (availFat >= kbFat + 8);

        // High-Ground Seizure Gate B: AllySeize (fastest eligible unacted melee ally beats fastest unacted enemy able to reclaim _hillTile).
        local allySeize = false;
        if (!selfClimb)
        {
            local bestAllyInit = -9999;
            foreach (bro in _info.Brothers)
            {
                if (!this.isLivePlacedActor(bro) || bro.getID() == _actor.getID()) continue;
                if (bro.isTurnDone() || bro.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                if (this.isRangedRole(bro) || this.isCasterRole(bro)) continue;
                local bCp = bro.getCurrentProperties();
                local bRooted = false;
                try { bRooted = bCp.IsRooted; } catch (eBRt) {}
                if (bCp.IsStunned || bRooted) continue;
                local bt = bro.getTile();
                if (bt == null) continue;
                local bd = bt.getDistanceTo(_hillTile);
                if (bd < 1 || bd > 3 || bro.getActionPoints() < bd * 2 + 1) continue;
                // Must be free of enemy ZoC once _occ moves from _hillTile to pushTile.
                if (bt.getDistanceTo(pushTile) == 1 && ::Math.abs(bt.Level - pushTile.Level) <= 1) continue;
                local broPinned = false;
                for (local db = 0; db < 6; ++db)
                {
                    if (!bt.hasNextTile(db)) continue;
                    local bnt = bt.getNextTile(db);
                    if (!bnt.IsOccupiedByActor || ::Math.abs(bnt.Level - bt.Level) > 1) continue;
                    local be = bnt.getEntity();
                    if (be != null && !::MSU.isNull(be) && be.isAlive() && !be.isDying()
                        && !be.isAlliedWith(_actor) && be.getID() != _occ.getID())
                    {
                        local beZoc = true;
                        try { beZoc = be.hasZoneOfControl(); } catch (eBeZ) {}
                        local beStun = false;
                        try { beStun = be.getCurrentProperties().IsStunned; } catch (eBeS) {}
                        if (beZoc && !be.isArmedWithRangedWeapon() && !beStun && be.getMoraleState() != ::Const.MoraleState.Fleeing)
                        {
                            broPinned = true;
                            break;
                        }
                    }
                }
                if (broPinned) continue;
                local bInit = 0;
                try { bInit = bro.getInitiative(); } catch (eBIn) {}
                local bWaited = false;
                try { bWaited = bro.isWaitActionSpent(); } catch (eBWt) {}
                local effBInit = bInit - (bWaited ? 500 : 0);
                if (effBInit > bestAllyInit) bestAllyInit = effBInit;
            }

            if (bestAllyInit > -9999)
            {
                local bestFoeInit = -9999;
                // Check whether _occ itself can climb back onto _hillTile from pushTile before our ally acts.
                if (!_occ.isTurnDone() && _occ.getActionPoints() >= 3)
                {
                    local pushHasAllyZoc = false;
                    for (local dpz = 0; dpz < 6; ++dpz)
                    {
                        if (!pushTile.hasNextTile(dpz)) continue;
                        local pzt = pushTile.getNextTile(dpz);
                        if (!pzt.IsOccupiedByActor || ::Math.abs(pzt.Level - pushTile.Level) > 1) continue;
                        local pze = pzt.getEntity();
                        if (pze != null && !::MSU.isNull(pze) && pze.isAlive() && !pze.isDying()
                            && pze.isAlliedWith(_actor) && pze.getID() != _actor.getID())
                        {
                            local pzeZoc = true;
                            try { pzeZoc = pze.hasZoneOfControl(); } catch (ePzZ) {}
                            if (pzeZoc) { pushHasAllyZoc = true; break; }
                        }
                    }
                    if (!pushHasAllyZoc)
                    {
                        local occInit = 0;
                        try { occInit = _occ.getInitiative(); } catch (eOIn) {}
                        local occWaited = false;
                        try { occWaited = _occ.isWaitActionSpent(); } catch (eOWt) {}
                        local effOInit = occInit - (occWaited ? 500 : 0);
                        if (effOInit > bestFoeInit) bestFoeInit = effOInit;
                    }
                }
                // Check other unacted, unengaged enemies within 3 hexes of _hillTile.
                foreach (ef in _info.Enemies)
                {
                    if (!this.isLivePlacedActor(ef) || ef.getID() == _occ.getID()) continue;
                    if (ef.isTurnDone() || ef.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local efCp = ef.getCurrentProperties();
                    local efRooted = false;
                    try { efRooted = efCp.IsRooted; } catch (eEfR) {}
                    if (efCp.IsStunned || efRooted) continue;
                    local eft = ef.getTile();
                    if (eft == null) continue;
                    local fd = eft.getDistanceTo(_hillTile);
                    if (fd < 1 || fd > 3 || ef.getActionPoints() < fd * 2 + 1) continue;
                    // Check whether ef is unengaged after _actor stands at _destTile.
                    if (eft.getDistanceTo(_destTile) == 1 && ::Math.abs(eft.Level - _destTile.Level) <= 1) continue;
                    local efPinned = false;
                    for (local def = 0; def < 6; ++def)
                    {
                        if (!eft.hasNextTile(def)) continue;
                        local ent = eft.getNextTile(def);
                        if (!ent.IsOccupiedByActor || ::Math.abs(ent.Level - eft.Level) > 1) continue;
                        local ee = ent.getEntity();
                        if (ee != null && !::MSU.isNull(ee) && ee.isAlive() && !ee.isDying()
                            && ee.isAlliedWith(_actor) && ee.getID() != _actor.getID())
                        {
                            local eeZoc = true;
                            try { eeZoc = ee.hasZoneOfControl(); } catch (eEeZ) {}
                            if (eeZoc) { efPinned = true; break; }
                        }
                    }
                    if (efPinned) continue;
                    local fInit = 0;
                    try { fInit = ef.getInitiative(); } catch (eFIn) {}
                    local fWaited = false;
                    try { fWaited = ef.isWaitActionSpent(); } catch (eFWt) {}
                    local effFInit = fInit - (fWaited ? 500 : 0);
                    if (effFInit > bestFoeInit) bestFoeInit = effFInit;
                }
                allySeize = (bestAllyInit > bestFoeInit);
            }
        }

        return {
            CanDislodge = (selfClimb || allySeize),
            SelfClimb = selfClimb,
            AllySeize = allySeize
        };
    },

    // Detect whether stepping onto _destTile puts a melee brother at elevation disadvantage below an uphill melee/polearm enemy
    // (or inside an unengaged uphill 2-tile polearm's reach), which locks enemies ON their high ground instead of luring them down.
    function isUphillMeleeTrap( _destTile, _actor, _info )
    {
        local emptyRes = { IsTrap = false, PolearmTrap = false, UphillCount = 0, EmptyHillTrap = false };
        if (_destTile == null || _actor == null || _info == null)
            return emptyRes;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return emptyRes;
        // Anti-stall & endgame overrides: push hills if enemies camped for >=2 rounds, stall broke, enemy out-shoots us
        // (enemies with ranged superiority on a hill will NEVER walk down — standing at the foot with 8 AP eats free volleys!),
        // or cleaning up <=3 holdouts.
        if (_info.HillCampStall || _info.StallBroken || _info.IsCrushing
            || (_info.IsFavorable && _info.ActiveEnemies <= 5) || ::Time.getRound() >= 9
            || _info.EnemyProjectileRanged > _info.PlayerRanged + 2.0
            || _info.ActiveEnemies <= 3 || ::Tactical.Entities.isEnemyRetreating())
            return emptyRes;

        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }

        local atkUp = null;
        try { atkUp = this.cheapestMeleeSkill(_actor, true); } catch (eAtkUp) {}
        local myMskUp = 60;
        local myMdefUp = 10;
        try {
            local mpUp = _actor.getCurrentProperties();
            myMskUp = mpUp.getMeleeSkill();
            myMdefUp = mpUp.getMeleeDefense();
        } catch (eMyStUp) {}

        local uphillCount = 0;
        local polearmTrap = false;
        for (local d = 0; d < 6; ++d)
        {
            if (!_destTile.hasNextTile(d)) continue;
            local adj = _destTile.getNextTile(d);
            if (!adj.IsOccupiedByActor || adj.Level <= _destTile.Level || ::Math.abs(adj.Level - _destTile.Level) > 1)
                continue;
            local occ = adj.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.isAlliedWith(_actor))
                continue;
            if (occ.getMoraleState() == ::Const.MoraleState.Fleeing || occ.getCurrentProperties().IsStunned)
                continue;
            // Pinning pure ranged units or hostile casters on high ground is desirable; only avoid locking MELEE/POLEARM enemies onto high ground!
            if (occ.isArmedWithRangedWeapon()) continue;
            local os = occ.getSkills();
            if (os.hasSkill("actives.raise_undead") || os.hasSkill("actives.horror") || os.hasSkill("actives.miasma")
                || os.hasSkill("actives.hex") || os.hasSkill("actives.root") || os.hasSkill("actives.sleep"))
                continue;
            if (!this.isDangerousMeleeEnemy(occ)) continue;
            // Always allow peeling an uphill enemy breaching our Mentor, or finishing/overmatching weak, disarmed, or outclassed foes.
            if (chiefTile != null && adj.getDistanceTo(chiefTile) <= 2)
                continue;
            local occHpPct = 1.0;
            try { occHpPct = occ.getHitpointsPct(); } catch (eHpPct) {}
            local occDisarmed = false;
            try { occDisarmed = occ.isDisarmed() || os.hasSkill("effects.disarmed"); } catch (eDisUp) {}
            local occUndead = false;
            try { occUndead = occ.getFlags().has("undead"); } catch (eUdUp) {}
            if (occ.getHitpoints() <= 28 || occHpPct <= 0.45 || occDisarmed
                || (!occUndead && occ.getMoraleState() <= ::Const.MoraleState.Wavering))
                continue;
            local expDmgUp = 0.0;
            if (atkUp != null)
            {
                try {
                    if ("computeSkillExpectedDamage" in this)
                        expDmgUp = this.computeSkillExpectedDamage(_actor, atkUp, occ, _destTile).OnHitRawHP;
                    else
                    {
                        local dUp = atkUp.getExpectedDamage(occ);
                        expDmgUp = dUp.HitpointDamage + dUp.DirectDamage;
                    }
                } catch (eDmgUp) {
                    try {
                        local dUp2 = atkUp.getExpectedDamage(occ);
                        expDmgUp = dUp2.HitpointDamage + dUp2.DirectDamage;
                    } catch (eDmgUp2) {}
                }
            }
            if (expDmgUp * 0.88 >= occ.getHitpoints() * 0.85)
                continue;
            local foeMskUp = 60;
            local foeMdefUp = 10;
            try {
                local fpUp = occ.getCurrentProperties();
                foeMskUp = fpUp.getMeleeSkill();
                foeMdefUp = fpUp.getMeleeDefense();
            } catch (eFoeStUp) {}
            local allySurrUp = 0;
            for (local da = 0; da < 6; ++da)
            {
                if (!adj.hasNextTile(da)) continue;
                local at = adj.getNextTile(da);
                if (!at.IsOccupiedByActor || ::Math.abs(at.Level - adj.Level) > 1) continue;
                local ae = at.getEntity();
                if (ae != null && !::MSU.isNull(ae) && ae.isAlive() && !ae.isDying()
                    && ae.isAlliedWith(_actor) && ae.getID() != _actor.getID())
                    ++allySurrUp;
            }
            local hcUsUp = ::Math.max(5, ::Math.min(95, myMskUp + allySurrUp * 5 - 10 - foeMdefUp));
            local hcFoeDown = ::Math.max(5, ::Math.min(95, foeMskUp + 10 - myMdefUp));
            if ((hcUsUp >= 68 && hcFoeDown <= 28) || (hcUsUp - hcFoeDown >= 35))
                continue;
            local disRes = this.canShieldDislodgeAndSeizeHighGround(_actor, _destTile, adj, occ, _info);
            if (disRes.CanDislodge && (disRes.SelfClimb || disRes.AllySeize))
                continue;
            ++uphillCount;
        }

        // Also detect stepping within 2 tiles below an unengaged uphill polearm/reach-2 enemy (should stay 3 tiles away!).
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon() || foe.getIdealRange() < 2)
                continue;
            local ft = foe.getTile();
            if (ft.Level <= _destTile.Level || ::Math.abs(ft.Level - _destTile.Level) > 1)
                continue;
            if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                continue;
            if (_destTile.getDistanceTo(ft) <= 2)
            {
                polearmTrap = true;
                break;
            }
        }

        // Detect stepping onto a low-ground tile directly below an empty uphill crest that an unengaged active non-ranged foe
        // can claim (within <= 3 hexes if unacted with >= 7 AP, else <= 2 hexes), regardless of destination ZoC unless executing an immediate lethal kill.
        local hasImmediateLethal = false;
        if (_destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0 && atkUp != null)
        {
            local myT = _actor.getTile();
            local minStepAP = (myT != null && myT.ID != _destTile.ID) ? myT.getDistanceTo(_destTile) * 2 : 0;
            local atkCost = 4;
            try { atkCost = atkUp.getActionPointCost(); } catch (eAC) {}
            if (_actor.getActionPoints() - minStepAP >= atkCost)
            {
                for (local dL = 0; dL < 6; ++dL)
                {
                    if (!_destTile.hasNextTile(dL)) continue;
                    local adjL = _destTile.getNextTile(dL);
                    if (!adjL.IsOccupiedByActor || ::Math.abs(adjL.Level - _destTile.Level) > 1) continue;
                    local occL = adjL.getEntity();
                    if (occL == null || ::MSU.isNull(occL) || !occL.isAlive() || occL.isDying() || occL.isAlliedWith(_actor)) continue;
                    if (occL.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local expDmgL = 0.0;
                    try {
                        if ("computeSkillExpectedDamage" in this)
                            expDmgL = this.computeSkillExpectedDamage(_actor, atkUp, occL, _destTile).OnHitRawHP;
                        else
                        {
                            local dLRes = atkUp.getExpectedDamage(occL);
                            expDmgL = dLRes.HitpointDamage + dLRes.DirectDamage;
                        }
                    } catch (eDL1) {
                        try {
                            local dLRes2 = atkUp.getExpectedDamage(occL);
                            expDmgL = dLRes2.HitpointDamage + dLRes2.DirectDamage;
                        } catch (eDL2) {}
                    }
                    if (occL.getHitpoints() <= 28 || expDmgL * 0.88 >= occL.getHitpoints() * 0.85)
                    {
                        hasImmediateLethal = true;
                        break;
                    }
                }
            }
        }
        local emptyHillTrap = false;
        if (!hasImmediateLethal)
        {
            for (local d = 0; d < 6; ++d)
            {
                if (!_destTile.hasNextTile(d)) continue;
                local adj = _destTile.getNextTile(d);
                if (!adj.IsEmpty || adj.Level != _destTile.Level + 1) continue;
                foreach (foe in _info.Enemies)
                {
                    if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon() || this.isRangedRole(foe) || foe.getCurrentProperties().IsStunned)
                        continue;
                    local ft = foe.getTile();
                    if (ft == null) continue;
                    local maxReachHill = (!foe.isTurnDone() && foe.getActionPoints() >= 7) ? 3 : 2;
                    if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                        && adj.getDistanceTo(ft) <= maxReachHill && ::Math.abs(adj.Level - ft.Level) <= 1)
                    {
                        emptyHillTrap = true;
                        break;
                    }
                }
                if (emptyHillTrap) break;
            }
        }

        return {
            IsTrap = uphillCount > 0,
            PolearmTrap = polearmTrap,
            UphillCount = uphillCount,
            EmptyHillTrap = emptyHillTrap
        };
    },

    // Reforged `turn_sequence_bar.canEntityWait` returns `!isWaitActionSpent()` even when `_actor` is the LAST entity in `CurrentEntities`
    // (where Waiting changes zero turn order in the current round while still inflicting `0.75x` Next-Round Initiative and `onWaitTurn()` resets!).
    // Require at least one other alive, non-done entity after `_actor` in `CurrentEntities`.
    function canMeaningfullyWait( _actor )
    {
        if (_actor == null || !::Tactical.TurnSequenceBar.canEntityWait(_actor))
            return false;
        try {
            local bar = ::Tactical.TurnSequenceBar;
            local seq = null;
            if (bar != null)
            {
                try { seq = bar.m.CurrentEntities; } catch (eW1) {}
                if (seq == null || seq.len() == 0)
                {
                    try { seq = bar.m.AllEntities; } catch (eW2) {}
                }
            }
            if (seq != null && seq.len() > 0)
            {
                local myID = _actor.getID();
                local foundMe = false;
                foreach (e in seq)
                {
                    if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap())
                        continue;
                    if (e.getID() == myID)
                    {
                        foundMe = true;
                        continue;
                    }
                    if (foundMe && !e.isTurnDone()
                        && (e.isAlliedWith(_actor) || (!e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer)))
                        return true;
                }
                if (foundMe)
                {
                    // Reforged perk.rf_second_wind: Waiting recovers AP up to min(4, apMax) even as last entity in queue.
                    try {
                        if (!_actor.isWaitActionSpent() && _actor.getSkills().hasSkill("perk.rf_second_wind")
                            && _actor.getActionPoints() < ::Math.min(4, _actor.getActionPointsMax()))
                            return true;
                    } catch (eSW) {}
                    if (::Time.getRound() <= 2)
                    {
                        local pubW = this.updateAndGetPublicHostiles(_actor, null);
                        if (pubW.HasUndiscovered || pubW.FogDiscovered > 0)
                            return true;
                    }
                    return false;
                }
            }
        } catch (e) {}
        return true;
    },

    // Compute how many nearby (`d <= 4`) dangerous melee enemies `_actor` currently outspeeds in Next Round Phase 1
    // who would OVERTAKE `_actor` if `_actor` spends Wait (`0.75x` `InitiativeAfterWaitMult`, bypassed by `perk.relentless`),
    // plus Gen 64 `effects.adrenaline` preemption (`d <= 3`) which bypasses `perk.relentless` unless `_actor` also has Adrenaline!
    function computeWaitCrossoverThreats( _actor, _info, extraFatigue = 0 )
    {
        if (_actor == null || _info == null)
            return 0;
        local hasRel = _actor.getSkills().hasSkill("perk.relentless");
        local iHaveAdr = _actor.getSkills().hasSkill("effects.adrenaline");
        if (hasRel && iHaveAdr)
            return 0;
        local myInit = this.projectedTurnOrder(_actor,extraFatigue);
        local myNextWait = this.projectedTurnOrder(_actor,extraFatigue,true);
        local myTile = _actor.getTile();
        local crossovers = 0;
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon())
                continue;
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;
            local dFoe = myTile.getDistanceTo(foe.getTile());
            if (dFoe > 4)
                continue;
            if (!iHaveAdr && dFoe <= 3 && foe.getSkills().hasSkill("effects.adrenaline"))
            {
                ++crossovers;
                continue;
            }
            if (!hasRel)
            {
                local eInit = 0.0;
                try { eInit = foe.getTurnOrderInitiative().tofloat(); } catch (e) { continue; }
                if (myNextWait <= eInit && eInit < myInit)
                    ++crossovers;
            }
        }
        return crossovers;
    },

    // Inspect live TurnSequenceBar.m.CurrentEntities (with safe fallback) to see BOTH:
    //   1) Phase-1 units (`!isWaitActionSpent()`) whose stances expire before Phase 2, AND
    //   2) Earlier Phase-2 waiters (`isWaitActionSpent()`) who STILL act BEFORE our post-Wait FIFO slot!
    function inspectTurnBar( _actor, _info )
    {
        local myTile = _actor.getTile();
        local myID = _actor.getID();
        local phase1Enemies = [];
        local phase1Allies = [];
        local preSlotWaitEnemies = [];
        local earlierAllies = [];
        local phase1Set = {};
        local totalAfterMe = 0;
        local usedBar = false;

        try {
            local bar = ::Tactical.TurnSequenceBar;
            if (bar != null && bar.m.CurrentEntities != null)
            {
                local list = bar.m.CurrentEntities;
                local foundMe = false;
                foreach (e in list)
                {
                    if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap())
                        continue;
                    if (e.getID() == myID)
                    {
                        foundMe = true;
                        continue;
                    }
                    if (!foundMe || e.isTurnDone()) continue;
                    local isVisEntity = e.isAlliedWith(_actor) || (!e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer);
                    if (!isVisEntity) continue;
                    ++totalAfterMe;
                    if (e.getMoraleState() == ::Const.MoraleState.Fleeing || e.getCurrentProperties().IsStunned)
                        continue;
                    if (e.isWaitActionSpent())
                    {
                        if (!e.isAlliedWith(_actor))
                            preSlotWaitEnemies.push(e);
                        else
                            earlierAllies.push(e);
                        continue;
                    }
                    if (e.isAlliedWith(_actor))
                        phase1Allies.push(e);
                    else
                        phase1Enemies.push(e);
                    phase1Set[e.getID()] <- true;
                }
                usedBar = foundMe;
            }
        } catch (e) { usedBar = false; }

        if (!usedBar)
        {
            // A weak reference can expire mid-read. Do not count a prefix twice.
            phase1Enemies.clear();
            phase1Allies.clear();
            preSlotWaitEnemies.clear();
            earlierAllies.clear();
            phase1Set.clear();
            totalAfterMe = 0;
            foreach (foe in _info.Enemies)
            {
                if (foe.isTurnDone()) continue;
                ++totalAfterMe;
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned) continue;
                if (foe.isWaitActionSpent())
                {
                    preSlotWaitEnemies.push(foe);
                    continue;
                }
                phase1Enemies.push(foe);
                phase1Set[foe.getID()] <- true;
            }
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == myID || bro.isTurnDone()) continue;
                ++totalAfterMe;
                if (bro.getMoraleState() == ::Const.MoraleState.Fleeing || bro.getCurrentProperties().IsStunned) continue;
                if (bro.isWaitActionSpent()) { earlierAllies.push(bro); continue; }
                phase1Allies.push(bro);
                phase1Set[bro.getID()] <- true;
            }
        }

        local phase1Shooters = 0;
        local shootersBeforeSlot = 0;
        local meleeBeforeSlot = 0;
        local phase1MeleeNear = 0;
        local phase1MeleeUphill = 0;
        local phase1MeleeAdj = 0;
        foreach (foe in phase1Enemies)
        {
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (foe.isArmedWithRangedWeapon())
            {
                // Gen 63 (#4): Only count ShootersBeforeSlot if the shooter can genuinely reach `myTile` this turn,
                // while Phase1Shooters allows +5 hexes so R1 Ranged-Bait still holds melee back out of bow/bolt reach!
                if (this.canEnemyShooterThreatenTile(foe, myTile, 5))
                    ++phase1Shooters;
                if (this.canEnemyShooterThreatenTile(foe, myTile, 0))
                    ++shootersBeforeSlot;
            }
            if (this.canEnemyMeleeThreatenTile(foe, myTile))
                ++meleeBeforeSlot;
            if (this.isDangerousMeleeEnemy(foe))
            {
                if (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                    ++phase1MeleeAdj;
                else if (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                    ++phase1MeleeAdj;
                if (d >= 2 && d <= 4 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    ++phase1MeleeNear;
                if (d >= 2 && d <= 5 && ft.Level > myTile.Level && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    ++phase1MeleeUphill;
            }
        }
        foreach (foe in preSlotWaitEnemies)
        {
            if (this.canEnemyShooterThreatenTile(foe, myTile, 0))
                ++shootersBeforeSlot;
            if (this.canEnemyMeleeThreatenTile(foe, myTile))
                ++meleeBeforeSlot;
        }

        local phase1ShieldAllies = 0;
        local rnd = ::Time.getRound();
        foreach (ally in phase1Allies)
        {
            if (ally.getActionPoints() < 4 || ally.getCurrentProperties().IsRooted) continue;
            local dist = ally.getTile().getDistanceTo(myTile);
            if (dist > 6) continue;
            if (::BGP.hasShield(ally) && ally.getTile().getZoneOfControlCountOtherThan(ally.getAlliedFactions()) == 0)
            {
                ++phase1ShieldAllies;
            }
            else if (rnd == 1 && this.isCasterRole(ally))
            {
                local sk = ally.getSkills();
                foreach (sid in ["actives.unleash_companion", "actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
                {
                    local s = sk.getSkillByID(sid);
                    if (s != null && !s.isHidden() && s.isUsable() && s.isAffordable())
                    {
                        ++phase1ShieldAllies;
                        break;
                    }
                }
            }
        }

        return {
            Phase1Enemies = phase1Enemies,
            Phase1Allies = phase1Allies,
            PreSlotWaitEnemies = preSlotWaitEnemies,
            EarlierAllies = earlierAllies,
            Phase1Set = phase1Set,
            Phase1Shooters = phase1Shooters,
            ShootersBeforeSlot = shootersBeforeSlot,
            MeleeBeforeSlot = meleeBeforeSlot,
            Phase1MeleeNear = phase1MeleeNear,
            Phase1MeleeUphill = phase1MeleeUphill,
            Phase1MeleeAdj = phase1MeleeAdj,
            Phase1ShieldAllies = phase1ShieldAllies,
            TotalAfterMe = totalAfterMe,
            HasAnyoneLeftInPhase1 = (phase1Enemies.len() + phase1Allies.len()) > 0
        };
    },

    // Check whether _actor can execute a likely lethal kill right now (never delay an immediate kill!).
    function canKillActiveTargetNow( _actor, _info )
    {
        local myTile = _actor.getTile();
        if (this.isRangedRole(_actor))
        {
            local bestRng = null;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local d = myTile.getDistanceTo(ft);
                    if (d < s.getMinRange() || d > s.getMaxRange() + ::Math.max(0, myTile.Level - ft.Level) || !s.isUsableOn(ft, myTile)) continue;
                    try {
                        local hit = s.getHitchance(foe);
                        local dmg = s.getExpectedDamage(foe);
                        if (hit >= 45 && dmg.HitpointDamage + dmg.DirectDamage >= foe.getHitpoints())
                            return true;
                    } catch (e) {}
                }
            }
            return false;
        }
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk == null) return false;
        local minR = atk.getMinRange();
        local maxR = atk.getMaxRange();
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < minR || d > maxR || !atk.isUsableOn(ft, myTile)) continue;
            try {
                local hit = atk.getHitchance(foe);
                local dmg = atk.getExpectedDamage(foe);
                if (hit >= 45 && dmg.HitpointDamage + dmg.DirectDamage >= foe.getHitpoints())
                    return true;
            } catch (e) {}
        }
        return false;
    },

    // Find a safe uphill-bait stand-off tile: stay dist >= 2 from uphill 1-tile melee enemies and dist >= 3 from uphill 2-tile polearms,
    // retaining Shieldwall AP/Fatigue on Shieldbearers so uphill enemies descend off high ground instead of getting pinned with +10% elevation bonus!
    function findUphillBaitTile( _behavior, _actor, _info )
    {
        if (_info == null || _info.HillCampStall || _info.StallBroken || _info.IsCrushing
            || (_info.IsFavorable && _info.ActiveEnemies <= 5) || ::Time.getRound() >= 9
            || _info.EnemyProjectileRanged > _info.PlayerRanged + 2.0
            || _info.ActiveEnemies <= 3 || ::Tactical.Entities.isEnemyRetreating())
            return null;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (this.hasBacklineBreach(_info))
            return null;

        local isShield = ::BGP.hasShield(_actor);
        // Gather nearby unengaged uphill melee/polearm enemies (within 6 tiles and higher than our elevation).
        local uphillFoes = [];
        local hasFlatReachableTarget = false;
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon()) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (ft.Level <= myTile.Level && d <= 3)
            {
                hasFlatReachableTarget = true;
            }
            if (ft.Level > myTile.Level && d <= 6 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
            {
                uphillFoes.push(foe);
            }
        }
        // If there is already a reachable equal/lower-elevation melee target, engage that target normally instead of baiting!
        if (uphillFoes.len() == 0 || hasFlatReachableTarget)
            return null;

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

        // Helper check: is tile _t safely on or outside the uphill stand-off perimeter (dist >= 2 vs 1-tile, dist >= 3 vs polearm)?
        local function checkPerimeter( _t ) {
            local onExactRing = false;
            local nearestUphill = 99;
            foreach (foe in uphillFoes)
            {
                local ft = foe.getTile();
                if (ft.Level <= _t.Level) continue; // Matched or exceeded enemy's hill — even better!
                local reqDist = foe.getIdealRange() >= 2 ? 3 : 2;
                local d = _t.getDistanceTo(ft);
                if (d < reqDist)
                    return { Safe = false, Exact = false, Nearest = d };
                if (d == reqDist)
                    onExactRing = true;
                if (d < nearestUphill)
                    nearestUphill = d;
            }
            return { Safe = true, Exact = onExactRing, Nearest = nearestUphill };
        };

        local curCheck = checkPerimeter(myTile);
        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }

        // If we are ALREADY standing safely on the exact dist-2 / dist-3 bait perimeter (not in bad terrain/hazard), hold right here!
        if (curCheck.Safe && curCheck.Exact && !myTile.IsBadTerrain && !_behavior.hasNegativeTileEffect(myTile, _actor))
        {
            return {
                Tile = myTile,
                HoldHere = true,
                NeedsShieldwall = isShield && (_info.EnemyProjectileRanged >= 2.0 || curCheck.Nearest <= 3)
            };
        }

        if (moveAPBudget < 2)
        {
            if (curCheck.Safe && curCheck.Nearest <= 4)
                return { Tile = myTile, HoldHere = true, NeedsShieldwall = isShield && _info.EnemyProjectileRanged >= 2.0 };
            return null;
        }

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, 2);
        local bestTile = null;
        local bestScore = -999.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;

            local chk = checkPerimeter(dest);
            if (!chk.Safe) continue;
            // Must either step onto the exact bait ring, climb to match hill elevation, or get closer to the ring.
            local climbs = dest.Level > myTile.Level;
            if (!chk.Exact && !climbs && chk.Nearest >= curCheck.Nearest)
                continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, moveAPBudget, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > 2 || cost.ActionPointsRequired > moveAPBudget)
                continue;
            if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            if (!isShield && exp.AdjAllies == 0 && exp.NearAllies2 < 2)
                continue;

            local distGain = chk.Nearest < 99 ? (curCheck.Nearest - chk.Nearest) : 2;
            local sc = (chk.Exact ? 26.0 : 12.0)
                + distGain * 8.0
                + (dest.Level - myTile.Level) * 14.0
                + ::Math.min(2, exp.AdjAllies) * 9.0
                + ::Math.min(2, exp.AdjShieldAllies) * (isShield ? 7.0 : 10.0)
                + ::Math.min(3, exp.NearAllies2) * 3.0
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, isShield ? "tank" : "dps") * 0.65
                - cost.ActionPointsRequired * 0.6;
            if (!isShield && this.hasRangedCoverAt(dest, _actor, _info.Enemies, 8))
                sc += 10.0;
            if (isShield && chiefTile != null && dest.getDistanceTo(chiefTile) <= 4)
                sc += 5.0;
            if (sc > bestScore) { bestScore = sc; bestTile = dest; }
        }

        if (bestTile != null)
            return { Tile = bestTile, HoldHere = false, NeedsShieldwall = isShield && (_info.EnemyProjectileRanged >= 2.0 || curCheck.Nearest <= 4) };
        if (curCheck.Safe && curCheck.Nearest <= 4)
            return { Tile = myTile, HoldHere = true, NeedsShieldwall = isShield && _info.EnemyProjectileRanged >= 2.0 };
        return null;
    },

    // Unified Initiative & Turn-Order Tactical Wait evaluator (Phase 1 -> Phase 2 coordination):
    //   1) wait_tank_opener: R1-R3 unshielded melee yields Phase 1 to unacted Shieldbearers / R1 Mentor summoner.
    //   2) wait_uphill_or_firststrike: Shieldbearers (after enemy shooters acted) and non-striking melee wait for slower/uphill enemies to descend & burn AP first.
    //   3) wait_surround_focus / wait_combo_inzoc: fast DPS waits for slower tanks/summons to build surround OR armor-shredders (Hammer/2H Mace/Xbow) to strip armor first, then piles on in Phase 2!
    //   4) wait_buff_expire: wait out an unacted enemy's expiring Shieldwall / Riposte / Spearwall before striking.
    //   5) wait_ranged_range: fast ranged bro with no enemy currently in weapon range waits for slower Phase-1 enemies to step into range.
    // This is a local preference, not the legality gate for a private command.
    function losesWaitWindow( actor )
    {
        local sk = actor.getSkills();
        foreach (id in ["effects.rf_sprint", "effects.rf_between_the_eyes", "effects.rf_cheap_trick",
            "effects.bleeding", "effects.spider_poison", "effects.goblin_poison"])
            if (sk.hasSkill(id)) return true;
        foreach (id in ["actives.reload_bolt", "actives.reload_handgonne"])
        {
            local reload = sk.getSkillByID(id);
            if (reload != null && !reload.isHidden() && reload.isUsable() && reload.isAffordable()) return true;
        }
        local exploit = sk.getSkillByID("perk.rf_exploit_opening");
        if (exploit != null && !exploit.isHidden()) return true;
        local decisive = sk.getSkillByID("perk.rf_decisive");
        if (decisive != null && decisive.m.Stacks > 0) return true;
        local tempo = sk.getSkillByID("perk.rf_tempo");
        if (tempo != null && tempo.m.HasCarriedOverInitiative && tempo.m.Stacks > 0) return true;
        local opp = sk.getSkillByID("perk.rf_opportunist");
        if (opp != null && opp.m.IsPrimed) return true;
        foreach (id in ["perk.rf_combo", "perk.rf_double_strike", "perk.rf_vanquisher", "perk.rf_swift_stabs"])
        {
            local p = sk.getSkillByID(id);
            if (p != null && p.m.IsInEffect) return true;
        }
        local va = sk.getSkillByID("perk.rf_vigorous_assault");
        if (va != null && va.m.NumTilesMoved > 0) return true;
        local tile = actor.getTile();
        return tile != null && tile.Properties.Effect != null && tile.Properties.Effect.Type != null;
    },

    // Require a visible, mobile opponent to be able to enter a usable
    // skill's range. Preserve immediate shots, summons and rescue actions.
    function waitForApproach( actor, info, tb, caster )
    {
        local here = actor.getTile();
        if (tb.MeleeBeforeSlot > 0 || tb.ShootersBeforeSlot > 0 || actor.getHitpointsPct() < 0.55
            || here.getZoneOfControlCountOtherThan(actor.getAlliedFactions()) > 0
            || this.computeWaitCrossoverThreats(actor, info) != 0) return null;
        local possible = false, chain = false;
        foreach (s in actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        {
            if (s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
            local sid = s.getID();
            if (["actives.pale_summon_skeleton", "actives.pale_summon_zombie", "actives.bgp_necro_raise",
                "actives.raise_undead", "actives.bgp_necro_infusion", "actives.possess_undead",
                "actives.bgp_corpse_explosion", "actives.pale_mounted_charge", "actives.rally_the_troops"].find(sid) != null)
                return null;
            local spell = ["actives.horror", "actives.miasma", "actives.root", "actives.insect_swarm",
                "actives.pale_weaken", "actives.pale_soul_strike"].find(sid) != null;
            if (!s.isAttack() && !spell) continue;
            local range = s.getMaxRange();
            if (range < 1) continue;
            foreach (foe in info.Enemies)
            {
                if (foe.isHiddenToPlayer() || !foe.getTile().IsVisibleForPlayer) continue;
                local target = foe.getTile(), d = here.getDistanceTo(target);
                local reach = range + (s.isRanged() ? ::Math.max(0, here.Level - target.Level) : 0);
                if (d >= s.getMinRange() && d <= reach && s.isUsableOn(target, here)) return null;
                if (d <= reach || !(foe.getID() in tb.Phase1Set) || foe.isArmedWithRangedWeapon()
                    || foe.getCurrentProperties().IsRooted || foe.getMoraleState() == ::Const.MoraleState.Fleeing
                    || target.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0
                    || !this.sameMeleeLayer(actor, foe) || 2 * (d - reach) > foe.getActionPoints()) continue;
                if (caster && !spell) continue;
                if (!caster && !s.isRanged() && (d > reach + 3 || s.getActionPointCost() < 5)) continue;
                local after = this.projectedTurnOrder(actor,s.getFatigueCost(),true);
                local ahead = after > foe.getTurnOrderInitiative();
                if (!caster && !s.isRanged() && !ahead) continue;
                possible = true;
                if (ahead) chain = true;
            }
        }
        if (!possible) return null;
        return { Reason = chain ? "wait_next_initiative" : "wait_target_approach",
            Score = 510.0, SuppressMove = true, SuppressAttack = false };
    },

    // A one-AP unit can still gain a real action, even at the back of the
    // queue. Never block cheap movement, an active skill or pending help.
    function idleOnePointWait( actor )
    {
        if (actor.getActionPoints() != 1 || actor.isWaitActionSpent()
            || actor.getSkills().hasSkill("perk.rf_second_wind")) return false;
        local here = actor.getTile(), prices = actor.getActionPointCosts();
        for (local d=0; d<6; ++d)
        {
            if (!here.hasNextTile(d)) continue;
            local tile = here.getNextTile(d);
            // An occupied tile may clear before the second phase.
            if (prices[tile.Type] <= 1) return false;
        }
        foreach (skill in actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
            if (!skill.isHidden() && skill.getActionPointCost() <= 1 && skill.isUsable() && skill.isAffordable())
                return false;
        if (!actor.getFlags().has("undead")) return true;
        local queue = ::Tactical.TurnSequenceBar.m.CurrentEntities;
        if (queue == null || queue.len() == 0) return false;
        foreach (ally in queue)
        {
            if (ally == null || ::MSU.isNull(ally) || !ally.isAlive() || ally.isDying() || !ally.isPlacedOnMap()
                || ally.getID() == actor.getID() || !ally.isAlliedWith(actor) || ally.isTurnDone()
                || ally.getCurrentProperties().IsStunned || ally.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            foreach (id in ["actives.possess_undead","actives.bgp_necro_infusion"])
            {
                if (id == "actives.bgp_necro_infusion" && actor.getSkills().hasSkill("effects.bgp_necro_infusion")) continue;
                if (id == "actives.possess_undead" && (actor.getSkills().hasSkill("effects.possessed_undead")
                    || ally.getSkills().hasSkill("effects.possessing_undead"))) continue;
                local skill = ally.getSkills().getSkillByID(id);
                if (skill != null && !skill.isHidden() && skill.getActionPointCost() <= ally.getActionPoints()
                    && here.getDistanceTo(ally.getTile()) <= skill.getMaxRange()) return false;
            }
        }
        return true;
    },

    // Native engage behaviors have their own waiting path. Do not suppress
    // a movement score, a private order, a player command or an enemy turn.
    function skipIdleEngageWait( actor, behavior )
    {
        if (actor.getActionPoints() != 1) return false;
        if (actor.getFaction() == ::Const.Faction.Player)
        {
            if (!::Autopilot.isUnderAIControl(actor)) return false;
        }
        else if (actor.getFaction() != ::Const.Faction.PlayerAnimals || actor.isPlayerControlled()) return false;
        if (!::Autopilot.conf("bgpSmartFrontline")) return false;
        local waiting = false;
        try { waiting = behavior.m.IsWaitingBeforeMove; } catch (e) { return false; }
        return waiting && this.idleOnePointWait(actor);
    },

    function waitForSecondWindStrike( actor, info )
    {
        local ap = actor.getActionPoints(), cap = ::Math.min(4, actor.getActionPointsMax());
        if (ap >= cap || actor.isWaitActionSpent() || !actor.getSkills().hasSkill("perk.rf_second_wind"))
            return null;
        local queue = ::Tactical.TurnSequenceBar.m.CurrentEntities;
        if (queue == null || queue.len() == 0) return null;
        foreach (u in queue)
            if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap()
                && u.getID() != actor.getID() && !u.isTurnDone()
                && (u.isAlliedWith(actor) || (!u.isHiddenToPlayer() && u.getTile().IsVisibleForPlayer))) return null;
        local skill = this.cheapestMeleeSkill(actor,true);
        if (skill == null || skill.getActionPointCost() <= ap || skill.getActionPointCost() > cap
            || skill.getFatigueCost() > actor.getFatigueMax() - actor.getFatigue()) return null;
        local here = actor.getTile();
        foreach (foe in info.Enemies)
        {
            if (!foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap() || foe.isHiddenToPlayer()
                || !foe.getTile().IsVisibleForPlayer || !this.sameMeleeLayer(actor,foe)) continue;
            local tile = foe.getTile(), dist = here.getDistanceTo(tile);
            if (dist < skill.getMinRange() || dist > skill.getMaxRange()
                || (dist == 1 && foe.getSkills().hasSkill("effects.riposte"))) continue;
            // isUsableOn also checks current AP. Verify geometry and target
            // without granting resources. The real attack is picked afresh.
            try {
                if (::Math.abs(tile.Level - here.Level) > skill.m.MaxLevelDifference
                    || !skill.onVerifyTarget(here,tile)
                    || (skill.m.IsVisibleTileNeeded && !here.hasLineOfSightTo(tile,actor.getCurrentProperties().getVision())))
                    continue;
            } catch (err) { continue; }
            return { Reason="wait_second_wind_strike", Score=545.0, SuppressMove=true, SuppressAttack=false };
        }
        return null;
    },

    function evaluateTacticalWait( _actor, _info, _agent )
    {
        if (_actor == null || _info == null || _info.Enemies.len() == 0)
            return null;
        if (!::Autopilot.isUnderAIControl(_actor) || !::Autopilot.conf("bgpSmartFrontline"))
            return null;
        if (!this.canMeaningfullyWait(_actor) || this.losesWaitWindow(_actor))
            return null;
        if (_actor.getActionPoints() < 4 && !_actor.getCurrentProperties().IsStunned
            && _actor.getMoraleState() != ::Const.MoraleState.Fleeing)
        {
            local extraStrike = this.waitForSecondWindStrike(_actor,_info);
            if (extraStrike != null) return extraStrike;
        }
        local caster = this.isCasterRole(_actor);
        // Gen 65 (`OpeningSlotMatch`): Ranged shooters who just climbed a 1-step opening high-ground perch on Round 1
        // while keeping full shooting AP MAY still Wait in Phase 1 for charging enemies to close distance!
        local hasMentor = false;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { hasMentor = true; break; }
        local rngPerchReady = this.FeatureSwitches.OpeningSlotMatch && hasMentor && ::Time.getRound() == 1 && this.isRangedRole(_actor)
            && ("BGP_PerchRound" in _actor.m) && _actor.m.BGP_PerchRound == 1 && _actor.getActionPoints() >= 4;
        local cheapestMeleeW = this.isRangedRole(_actor) ? null : this.cheapestMeleeSkill(_actor);
        local engagedStepWaitOk = (!this.isRangedRole(_actor)
            && _actor.getTile() != null
            && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0
            && cheapestMeleeW != null
            && _actor.getActionPoints() >= cheapestMeleeW.getActionPointCost()
            && cheapestMeleeW.isUsable() && cheapestMeleeW.isAffordable());
        local partial = !rngPerchReady && !engagedStepWaitOk && _actor.getActionPoints() < _actor.getActionPointsMax();
        if (_actor.getActionPoints() < 3
            || _actor.getCurrentProperties().IsStunned
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return null;
        // Mode 4b (Anti-Riposte Wait): Even during favorable/endgame cleanup (e.g. final surviving Riposting Knight),
        // wait in Phase 1 rather than feeding low-hit melee swings into enemy Riposte (lets Riposte expire or allies soften/surround first).
        if (!caster && _actor.getTile() != null
            && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0
            && !this.isRangedRole(_actor)
            && this.allInRangeMeleeBlockedByRiposte(_actor, _info))
        {
            local tbRip = this.inspectTurnBar(_actor, _info);
            if (tbRip.HasAnyoneLeftInPhase1 && tbRip.TotalAfterMe > 0 && !this.canKillActiveTargetNow(_actor, _info))
                return { Reason = "wait_riposte_avoid", Score = 545.0, SuppressMove = true, SuppressAttack = true };
        }
        // Do not slow down retreating enemies or abandon an urgent rescue.
        if (::Tactical.Entities.isEnemyRetreating())
            return null;
        // An already-spent armored opponent can still be worth setting up.
        // In cleanup only allow the strict, directly usable ally strike below.
        local cleanup = _info.IsCrushing || (_info.IsFavorable && _info.ActiveEnemies <= 4)
            || (_info.ActiveEnemies <= 2 && !_info.HasUndiscovered && (::Time.getRound() >= 4 || _info.EngagedBrothers > 0 || this.battleState().MeleeJoined))
            || ::Time.getRound() >= 10;
        if (cleanup && (!engagedStepWaitOk || caster)) return null;
        if (this.hasBacklineBreach(_info) || this.shouldWoundedRetreat(_actor, _info))
            return null;
        // Gen 70 (P6v3): Yield R1 tactical Wait while flat-ground retreat kite is active (matches Python execution order).
        if (this.FeatureSwitches.G70FlatRetreatKite && ::Time.getRound() == 1 && this.isFlatRetreatKiteR1Active(_info))
            return null;
        // Never wait when already holding Shieldwall/Spearwall/Indomitable active, or when `perk.rf_exploit_opening` has a live counter-window!
        if (_actor.getSkills().hasSkill("effects.shieldwall") || _actor.getSkills().hasSkill("effects.spearwall")
            || _actor.getSkills().hasSkill("effects.indomitable"))
            return null;
        local expOpenSk = _actor.getSkills().getSkillByID("perk.rf_exploit_opening");
        if (expOpenSk != null && !expOpenSk.isHidden())
            return null;

        local tb = this.inspectTurnBar(_actor, _info);
        if ((!tb.HasAnyoneLeftInPhase1 && tb.EarlierAllies.len() == 0) || tb.TotalAfterMe <= 0)
            return null;
        // Never pass up a likely immediate lethal kill!
        if (this.canKillActiveTargetNow(_actor, _info))
            return null;

        local myTile = _actor.getTile();
        local myZocCnt = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local inZoC = myZocCnt > 0;
        local isShield = ::BGP.hasShield(_actor);
        local isRanged = this.isRangedRole(_actor);
        local rnd = ::Time.getRound();
        if (caster || partial || (isRanged && rnd > 1))
            return this.waitForApproach(_actor, _info, tb, caster);
        if (!inZoC && !isRanged && !isShield && (rnd > 1 || tb.Phase1ShieldAllies == 0) && cheapestMeleeW != null
            && cheapestMeleeW.getActionPointCost() >= 5)
        {
            local timing = this.waitForApproach(_actor, _info, tb, false);
            if (timing != null) return timing;
        }

        // --- Mode 3 (Gen 90 Step 0.1C + Step 2): In-ZoC Surround (+5%/+10%) & Armor-Shred Synergy Wait ---
        // Strict zero-risk path: zero pre-slot melee threats, crossover == 0, shooters zero/screened (or engaged & healthy/armored),
        // zero bleed/poison/hazard, and an unacted Phase-1 melee ally can close surround or crack >= 150 armor first.
        // Relaxed R1-R2 surround path: when all currently adjacent/in-reach enemies are already isTurnDone(), allow distant d>=2
        // unengaged MeleeBeforeSlot enemies or crossover <= 1 if curSurr == 1 && hcMe <= 62 and an unacted Phase-1 melee ally sits 2..4 hexes away.
        local mode3HealthyEngaged = inZoC && _actor.getHitpoints() >= 60 && _actor.getHitpointsPct() >= 0.65
            && (_actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head)) >= 120;
        local strikeFat = cheapestMeleeW != null && cheapestMeleeW.isAffordable() ? cheapestMeleeW.getFatigueCost() : 0;
        local crossover3 = this.computeWaitCrossoverThreats(_actor, _info, strikeFat);
        local strictMode3 = (tb.MeleeBeforeSlot == 0 && crossover3 == 0);
        local allowRelaxedMode3 = false;
        if (!strictMode3 && inZoC && !isRanged && rnd <= 2 && crossover3 <= 1)
        {
            allowRelaxedMode3 = true;
            foreach (foeR3 in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foeR3) || foeR3.isArmedWithRangedWeapon() || foeR3.getCurrentProperties().IsStunned)
                    continue;
                local ftR3 = foeR3.getTile();
                if (ftR3 == null) continue;
                local foeReach3 = ::Math.max(1, foeR3.getIdealRange());
                try {
                    local fpR3 = this.getUnitDynamicProfile(foeR3);
                    if (fpR3.MaxMeleeReach > foeReach3) foeReach3 = fpR3.MaxMeleeReach;
                } catch (eFP3) {}
                local dR3 = myTile.getDistanceTo(ftR3);
                if (dR3 <= foeReach3 && ::Math.abs(myTile.Level - ftR3.Level) <= 1 && !foeR3.isTurnDone())
                {
                    allowRelaxedMode3 = false;
                    break;
                }
            }
        }
        if (inZoC && !isRanged && cheapestMeleeW != null && cheapestMeleeW.isAffordable()
            && (strictMode3 || allowRelaxedMode3)
            && (tb.ShootersBeforeSlot == 0 || isShield || mode3HealthyEngaged || this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8))
            && !_actor.getSkills().hasSkill("effects.bleeding")
            && !_actor.getSkills().hasSkill("effects.spider_poison")
            && !_actor.getSkills().hasSkill("effects.goblin_poison")
            && !(myTile.Properties.Effect != null && myTile.Properties.Effect.Type != null))
        {
            local myReach = _actor.getIdealRange();
            local reachFoes = [];
            local allSafeDone = true;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                if (this.sameMeleeLayer(_actor, foe) && myTile.getDistanceTo(ft) <= myReach
                    && ::Math.abs(myTile.Level - ft.Level) <= 1 && cheapestMeleeW.isUsableOn(ft, myTile))
                {
                    reachFoes.push(foe);
                    if (!foe.isTurnDone())
                    {
                        allSafeDone = false;
                        break;
                    }
                }
            }
            if (reachFoes.len() > 0 && allSafeDone)
            {
                local mhW = _actor.getMainhandItem();
                local selfIsShredder = mhW != null && (mhW.isWeaponType(::Const.Items.WeaponType.Hammer)
                    || mhW.isWeaponType(::Const.Items.WeaponType.Mace));
                // Flaws to Fangs gives the next attack extra accuracy only.
                // Take the window if no enemy can act before us, no kill is
                // available now and a usable attack has room below the cap.
                local link = _actor.getSkills().getSkillByID("effects.bgp_command_link");
                if (strictMode3 && tb.ShootersBeforeSlot == 0 && link != null && link.m.Flaws
                    && link.m.WaitRound != ::BGP.getRound() && link.hasAny(::BGP.FlawsCoward)) {
                    local pending = false, best = 0;
                    foreach (foe in _info.Enemies)
                        if (!foe.isTurnDone() && !foe.isHiddenToPlayer() && foe.getTile().IsVisibleForPlayer)
                            pending = true;
                    if (!pending) {
                        foreach (foe in reachFoes)
                            best = ::Math.max(best,cheapestMeleeW.getHitchance(foe));
                        if (best > 0 && best <= 80)
                            return { Reason = "wait_command_link", Score = 530.0, SuppressMove = true, SuppressAttack = true };
                    }
                }
                local hasSynergyAlly = false;
                foreach (rf in reachFoes)
                {
                    local rft = rf.getTile();
                    local curSurr = rft.getZoneOfControlCountOtherThan(rf.getAlliedFactions());
                    if (!strictMode3 && curSurr != 1) continue;
                    local needShred = (!selfIsShredder && rf.getArmor(::Const.BodyPart.Body) >= 150);
                    local hcMe = 80;
                    if (cheapestMeleeW != null)
                    {
                        try { hcMe = cheapestMeleeW.getHitchance(rf); } catch (eHC3) {}
                    }
                    if (!strictMode3 && hcMe > 62) continue;
                    local needSurr = curSurr <= 1 && (strictMode3 ? (hcMe < 85) : (hcMe <= 62));
                    if (!needSurr && (!strictMode3 || !needShred)) continue;
                    local helpers = clone tb.Phase1Allies;
                    helpers.extend(tb.EarlierAllies);
                    foreach (ally in helpers)
                    {
                        if (ally.getID() == _actor.getID() || ally.getActionPoints() < 4
                            || ally.isTurnDone() || !this.sameMeleeLayer(ally, rf)
                            || this.isRangedRole(ally) || this.isCasterRole(ally)
                            || ally.getCurrentProperties().IsStunned || ally.getCurrentProperties().IsRooted)
                            continue;
                        local aTile = ally.getTile();
                        local dAF = aTile.getDistanceTo(rft);
                        local aw = ally.getMainhandItem();
                        local allyIsShredder = aw != null && (aw.isWeaponType(::Const.Items.WeaponType.Hammer)
                            || aw.isWeaponType(::Const.Items.WeaponType.Mace));
                        local hitSkill = this.cheapestMeleeSkill(ally);
                        if (strictMode3 && needShred && allyIsShredder && hitSkill != null
                            && hitSkill.isUsable() && hitSkill.isAffordable() && hitSkill.isUsableOn(rft, aTile)
                            && dAF <= hitSkill.getMaxRange() && ::Math.abs(aTile.Level - rft.Level) <= 1)
                        {
                            hasSynergyAlly = true;
                            break;
                        }
                        if (!cleanup && dAF >= 2 && dAF <= 4)
                        {
                            local hasOpenAdj = false;
                            for (local dd = 0; dd < 6; ++dd)
                            {
                                if (!rft.hasNextTile(dd)) continue;
                                local nb = rft.getNextTile(dd);
                                if (nb.IsEmpty && ::Math.abs(nb.Level - rft.Level) <= 1 && aTile.getDistanceTo(nb) <= ::Math.floor(ally.getActionPoints() / 2))
                                { hasOpenAdj = true; break; }
                            }
                            if (hasOpenAdj && (needSurr || (strictMode3 && needShred && allyIsShredder
                                && hitSkill != null && ally.getActionPoints() >= 2 * (dAF - 1) + hitSkill.getActionPointCost())))
                            {
                                hasSynergyAlly = true;
                                break;
                            }
                        }
                    }
                    if (hasSynergyAlly) break;
                }
                if (hasSynergyAlly)
                    return { Reason = "wait_combo_inzoc", Score = 530.0, SuppressMove = true, SuppressAttack = true };
            }
        }

        if (cleanup || !tb.HasAnyoneLeftInPhase1) return null;
        // --- Mode 4 (Gen 57): Safe `inZoC == 0` 2-Tile Polearm Stance-Expiry Wait ---
        // When an unengaged 2-tile Polearm (`!inZoC`) ONLY has `Shieldwall` / `Indomitable` targets within 1-turn reach,
        // at least one adjacent/2-tile target is pinned in allied ZoC and still in Phase 1 (`tb.Phase1Set`, so its stance expires before Phase 2!),
        // zero unacted/pre-slot shooters threaten `myTile` without cover, and waiting costs ZERO Next-Round Initiative crossovers (`crossover == 0`):
        if (!inZoC && !isShield && !isRanged && rnd >= 2 && _actor.getIdealRange() >= 2
            && (tb.ShootersBeforeSlot == 0 || this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8))
            && this.computeWaitCrossoverThreats(_actor, _info, strikeFat) == 0
            && (!_actor.getSkills().hasSkill("actives.reap") || this.findBestReapPlan(null, _actor, _info) == null))
        {
            local atkP = this.cheapestMeleeSkill(_actor);
            if (atkP != null)
            {
                local minRP = atkP.getMinRange();
                local maxRP = atkP.getMaxRange();
                local hasPinnedExpiring = false;
                local hasOpenReachable = false;
                local inReachCnt = 0;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local d = myTile.getDistanceTo(ft);
                    if (d > maxRP + 1) continue;
                    local fs = foe.getSkills();
                    local holdsStance = fs.hasSkill("effects.shieldwall") || fs.hasSkill("effects.indomitable");
                    if (!holdsStance)
                    {
                        hasOpenReachable = true;
                        break;
                    }
                    if (d >= minRP && d <= maxRP && atkP.isUsableOn(ft, myTile))
                    {
                        ++inReachCnt;
                        if ((foe.getID() in tb.Phase1Set) && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                            hasPinnedExpiring = true;
                    }
                }
                if (inReachCnt > 0 && hasPinnedExpiring && !hasOpenReachable)
                    return { Reason = "wait_polearm_stance_expire", Score = 535.0, SuppressMove = true, SuppressAttack = true };
            }
        }

        // --- Mode 5: Round 1 Phase 1 Ranged waiting when NO active enemy is inside weapon firing range yet ---
        // Gen 52 (`ranged_hold_fire_lane = 0.0`, `r1_even_wait = 1.0`): Wait ONLY on Round 1 Phase 1!
        // From Phase 2 of Round 1 and Round 2+, let Vanilla `ai_engage_ranged` step forward into Crossbow/Bow range and shoot!
        if (isRanged)
        {
            if (rnd != 1 || inZoC || tb.Phase1Enemies.len() == 0)
                return null;
            if (this.nearestLiveBacklineThreatDist(_actor, _info.Enemies) <= 3)
                return null;
            local hasAnyTargetInRange = false;
            local bestHitNow = 0;
            local minTargetDist = 99;
            local canKillNow = false;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                local maxR = s.getMaxRange();
                local minR = s.getMinRange();
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local d = myTile.getDistanceTo(ft);
                    if (d >= minR && d <= maxR + ::Math.max(0, myTile.Level - ft.Level) && s.isUsableOn(ft, myTile))
                    {
                        hasAnyTargetInRange = true;
                        if (d < minTargetDist) minTargetDist = d;
                        if (this.FeatureSwitches.OpeningSlotMatch)
                        {
                            local hc = 0;
                            try {
                                hc = s.getHitchance(foe);
                                if (hc > bestHitNow) bestHitNow = hc;
                                local dmg = s.getExpectedDamage(foe);
                                if ((dmg.HitpointDamage + dmg.DirectDamage) * 1.10 >= foe.getHitpoints() && hc >= 35)
                                    canKillNow = true;
                            } catch (e) {}
                        }
                    }
                }
            }
            if (!hasAnyTargetInRange)
                return { Reason = "wait_ranged_range", Score = 460.0, SuppressMove = true, SuppressAttack = false };
            local nearM = this.nearestDangerousMeleeDistAt(myTile, _info.Enemies);
            if (this.FeatureSwitches.OpeningSlotMatch && hasMentor && !_actor.getSkills().hasSkill("perk.rf_decisive")
                && this.enemyWillChargeR1(_info) && nearM >= 4 && nearM <= 10
                && !canKillNow && bestHitNow < 58 && minTargetDist >= 6)
            {
                local mhR = _actor.getMainhandItem();
                local isBow2Shot = mhR != null && mhR.isWeaponType(::Const.Items.WeaponType.Bow) && _actor.getActionPoints() >= 8 && bestHitNow >= 48;
                if (!isBow2Shot)
                    return { Reason = "wait_ranged_charge", Score = 560.0, SuppressMove = true, SuppressAttack = true };
            }
            return null;
        }

        // --- Pre-Spearwall Initiative Yield Wait (Rounds 1-3) ---
        if (!inZoC && rnd <= 3 && !_actor.isWaitActionSpent() && this.hasPreSpearwallYieldAlly(_actor, _info))
            return { Reason = "wait_yield_spearwall", Score = 525.0, SuppressMove = true, SuppressAttack = false };

        // --- Mode 3b: Round 1 Phase 1 Shield-First Opening Wait for Unshielded 1-Tile Melee ---
        // Unshielded 1-tile melee (including 4-AP 1H Warhammer/Cleaver Duelists) waits for nearby unacted Phase-1
        // shieldbearers when zero allies are engaged yet, so shield tanks occupy direct contact hexes first!
        if (!inZoC && !isShield && !isRanged && rnd == 1
            && _actor.getIdealRange() == 1
            && !_actor.getSkills().hasSkill("perk.lone_wolf")
            && _info.EngagedBrothers == 0)
        {
            foreach (allyS1 in tb.Phase1Allies)
            {
                if (allyS1.getID() == _actor.getID() || allyS1.isTurnDone() || allyS1.isWaitActionSpent()
                    || allyS1.getActionPoints() < 6 || !::BGP.hasShield(allyS1)
                    || this.isRangedRole(allyS1) || this.isCasterRole(allyS1)
                    || allyS1.getCurrentProperties().IsStunned || allyS1.getCurrentProperties().IsRooted)
                    continue;
                local aTileS1 = allyS1.getTile();
                if (aTileS1 != null && myTile.getDistanceTo(aTileS1) <= 4)
                    return { Reason = "wait_r1_shield_first", Score = 535.0, SuppressMove = true, SuppressAttack = true };
            }
        }

        // --- Mode 1: Round 1 Phase 1 Coordinated Opener Wait (`r1_even_wait = 1.0`) & Gen 53 Outnumbered R2 Tank-First Sync ---
        if (!isShield && !inZoC && rnd == 1 && _info.EngagedBrothers == 0 && _info.EnemyMiasmaPriests == 0)
        {
            local enemyDist2 = false;
            foreach (foe in _info.Enemies)
                if (myTile.getDistanceTo(foe.getTile()) <= 2) { enemyDist2 = true; break; }
            if (!enemyDist2 && tb.Phase1ShieldAllies > 0 && (_info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE"))
                return { Reason = "wait_tank_opener", Score = 510.0, SuppressMove = true, SuppressAttack = false };
        }
        // Gen 54.1 (`outnum_tank_sync`): When outnumbered (<= 70% enemy headcount, e.g. 9v20) on Round 2 Phase 1 before our human frontline engages,
        // unshielded 1-tile frontliners without a same-turn strike yield Phase 1 if an unacted Shieldbearer or Lich King stands within 4 tiles!
        if (!isShield && _actor.getIdealRange() == 1 && !inZoC && rnd == 2 && _info.EngagedBrothers == 0 && _info.EnemyMiasmaPriests == 0
            && _info.Brothers.len() <= _info.ActiveEnemies * 0.70)
        {
            local minFoeD = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local d = myTile.getDistanceTo(foe.getTile());
                if (d < minFoeD) minFoeD = d;
            }
            if (minFoeD >= 3 && this.findSameTurnStrikePlan(_actor, _info.Enemies) == null)
            {
                local hasUnactedTank = (tb.Phase1ShieldAllies > 0);
                if (!hasUnactedTank)
                {
                    foreach (ally in _info.Brothers)
                    {
                        if (ally.getID() != _actor.getID() && !ally.isTurnDone() && ::BGP.hasShield(ally) && myTile.getDistanceTo(ally.getTile()) <= 4)
                        {
                            hasUnactedTank = true;
                            break;
                        }
                    }
                }
                if (!hasUnactedTank)
                {
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                    {
                        if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap() && !u.isTurnDone()
                            && u.getHitpointsMax() >= 150 && myTile.getDistanceTo(u.getTile()) <= 4)
                        {
                            hasUnactedTank = true;
                            break;
                        }
                    }
                }
                if (hasUnactedTank)
                    return { Reason = "wait_outnum_tank_sync", Score = 508.0, SuppressMove = true, SuppressAttack = false };
            }
        }

        // Reach-2 Turn-Order Sync Wait (`wait_reach2_turn_sync`, Rounds 1-3 Phase 1):
        // Faster unshielded Polearms & Bannermen wait before stepping forward when no standing target exists
        // and either an unacted Shieldbearer within 4 tiles has yet to form the front line, OR advancing would
        // expose them at unscreened dist == 2 in front of an unengaged, unacted dangerous enemy melee unit!
        if (!inZoC && !isShield && !isRanged && !this.isCasterRole(_actor) && _actor.getIdealRange() >= 2
            && rnd <= 3 && (tb.ShootersBeforeSlot < 2 || this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8)))
        {
            local atkR2 = this.cheapestMeleeSkill(_actor, true);
            local canHitStanding = (atkR2 != null && atkR2.isAffordable() && this.hasAdjacentTarget(_actor, atkR2, _info.Enemies));
            if (!canHitStanding)
            {
                local hasUnactedShieldNear = false;
                foreach (ally in _info.Brothers)
                {
                    if (ally.getID() != _actor.getID() && !ally.isTurnDone() && !ally.isWaitActionSpent()
                        && ::BGP.hasShield(ally) && myTile.getDistanceTo(ally.getTile()) <= 4)
                    {
                        hasUnactedShieldNear = true;
                        break;
                    }
                }
                local strikeR2 = this.findSameTurnStrikePlan(_actor, _info.Enemies);
                local strikeTileExposed = false;
                if (strikeR2 != null && strikeR2.Tile != null)
                {
                    foreach (foe in _info.Enemies)
                    {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.isTurnDone()) continue;
                        if (!this.isDangerousMeleeEnemy(foe)) continue;
                        local ft = foe.getTile();
                        if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0) continue;
                        if (strikeR2.Tile.getDistanceTo(ft) == 2 && ::Math.abs(strikeR2.Tile.Level - ft.Level) <= 1
                            && this.countScreenBlockersBetween(strikeR2.Tile, _actor, ft).Blockers == 0)
                        {
                            strikeTileExposed = true;
                            break;
                        }
                    }
                }
                local hasUnactedMeleeApproach = false;
                if (strikeR2 == null)
                {
                    foreach (foe in _info.Enemies)
                    {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.isTurnDone()) continue;
                        if (!this.isDangerousMeleeEnemy(foe)) continue;
                        local ft = foe.getTile();
                        if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0) continue;
                        local df = myTile.getDistanceTo(ft);
                        if (df >= 3 && df <= 5)
                        {
                            hasUnactedMeleeApproach = true;
                            break;
                        }
                    }
                }
                if ((strikeR2 == null && (hasUnactedShieldNear || hasUnactedMeleeApproach)) || strikeTileExposed)
                    return { Reason = "wait_reach2_turn_sync", Score = 522.0, SuppressMove = true, SuppressAttack = false };
            }
        }

        // --- Mode 2: Uphill & Pure-Melee First-Strike Bait Wait (with Pre-Slot Shooter & Self Next-Round Crossover Checks!) ---
        if (!inZoC && !_info.HillCampStall && !_info.StallBroken)
        {
            local flatOpenerWait = (rnd == 1 && _info.EnemyMiasmaPriests == 0 && _info.EngagedBrothers == 0
                && (_info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE"));
            local antiLagTankR1 = this.isShieldAntiLagR1(_actor, _info);
            if (isShield && !antiLagTankR1 && tb.ShootersBeforeSlot == 0 && (tb.Phase1MeleeUphill > 0 || flatOpenerWait))
            {
                local strikeNow = this.findSameTurnStrikePlan(_actor, _info.Enemies);
                local hasPinnedStrike = false;
                if (strikeNow != null && strikeNow.Enemy != null && strikeNow.Enemy.getTile().getZoneOfControlCountOtherThan(strikeNow.Enemy.getAlliedFactions()) > 0)
                    hasPinnedStrike = true;
                if (!hasPinnedStrike && !_info.LightMeleeVolleyRush)
                    return { Reason = "wait_shield_read", Score = 520.0, SuppressMove = true, SuppressAttack = false };
            }

            // Unshielded melee waits past Round 1 against uphill enemies, pure melee-only camps (`NoEnemyRanged`),
            // or Gen 59 (`zombie_7ap_wait_infuse`) when a 7-AP 2H frontliner (`apMax - atkAP < 2`, e.g. `p6` 2H Hammer Zombie)
            // has unacted Phase-1 melee enemies 2-3 tiles away who can step into `dist 1` and eat an immediate Phase-2 6-AP smash!
            local atk7 = !isShield ? this.cheapestMeleeSkill(_actor) : null;
            local is7APNoStepStrike = !isShield && atk7 != null
                && (_actor.getActionPointsMax() - atk7.getActionPointCost() < 2)
                && (_actor.getActionPoints() - atk7.getActionPointCost() < 2)
                && tb.Phase1MeleeNear > 0
                && (tb.ShootersBeforeSlot <= 1 || _actor.getArmor(::Const.BodyPart.Body) >= 140);
            if (!isShield && (tb.Phase1MeleeUphill > 0 || (_info.NoEnemyRanged && tb.Phase1MeleeNear > 0) || is7APNoStepStrike))
            {
                local crossCnt = this.computeWaitCrossoverThreats(_actor, _info);
                local safeNextOrder = is7APNoStepStrike ? (crossCnt == 0) : ((crossCnt == 0) || (crossCnt == 1 && _actor.getHitpointsPct() >= 0.72));
                local exposedToVolley = (_info.LightMeleeVolleyRush || tb.ShootersBeforeSlot >= 2)
                    && !this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8);
                if (safeNextOrder && !exposedToVolley && this.findSameTurnStrikePlan(_actor, _info.Enemies) == null)
                    return { Reason = "wait_firststrike_bait", Score = 515.0, SuppressMove = true, SuppressAttack = false };
            }
        }

        return null;
    },

    // Compute cached per-round live field averages (EffectiveEHP & OffenseScore) across all visible active enemies
    // so elite / glass-cannon / heavy-melee thresholds adapt dynamically to early, mid, and endgame compositions.
    function getEnemyFieldAverages( _info = null )
    {
        local state = this.battleState();
        local curRnd = ::Time.getRound();
        local list = null;
        if (_info != null && "Enemies" in _info)
        {
            list = _info.Enemies;
        }
        else
        {
            list = [];
            foreach (fi, fList in ::Tactical.Entities.getAllInstances())
            {
                if (fList.len() == 0 || fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals)
                    continue;
                foreach (e in fList)
                {
                    if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap()) continue;
                    if (e.isHiddenToPlayer() || !e.getTile().IsVisibleForPlayer) continue;
                    list.push(e);
                }
            }
        }
        local hCnt = list.len();
        if ("EnemyFieldAvg" in state && state.EnemyFieldAvg != null
            && state.EnemyFieldAvg.Round == curRnd && state.EnemyFieldAvg.Hostiles == hCnt)
        {
            return state.EnemyFieldAvg;
        }
        local sumEHP = 0.0, sumOff = 0.0, cnt = 0;
        foreach (e in list)
        {
            if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || e.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ep = this.getUnitDynamicProfile(e);
            if (!ep.Alive) continue;
            sumEHP += ep.EffectiveEHP;
            sumOff += ep.OffenseScore;
            ++cnt;
        }
        local liveEHP = cnt > 0 ? ::Math.maxf(90.0, sumEHP / cnt) : 220.0;
        local liveOff = cnt > 0 ? ::Math.maxf(35.0, sumOff / cnt) : 62.0;
        // Anchor battle reference on the largest observed roster (usually Round 1) so late-round survivor bias
        // (when weak trash mobs die first leaving only elites) never misclassifies surviving heavy elites as "below average"!
        if (!("InitialEnemyRef" in state) || state.InitialEnemyRef == null || cnt > state.InitialEnemyRef.Count)
        {
            state.InitialEnemyRef <- { Count = cnt, AvgEHP = liveEHP, AvgOff = liveOff };
        }
        local ref = state.InitialEnemyRef;
        local blendEHP = (ref != null && ref.Count > 0) ? (ref.AvgEHP * 0.72 + liveEHP * 0.28) : liveEHP;
        local blendOff = (ref != null && ref.Count > 0) ? (ref.AvgOff * 0.72 + liveOff * 0.28) : liveOff;
        local res = {
            Round = curRnd,
            Hostiles = hCnt,
            Count = cnt,
            AvgEHP = blendEHP,
            AvgOff = blendOff
        };
        state.EnemyFieldAvg <- res;
        return res;
    },

    // Continuous enemy elite threat rating computed dynamically from live visible stats, perks, status effects,
    // equipped + backpack weapons, relative hit/evasion vs our squad, and field-relative survivability/offense.
    function enemyEliteScore( _foe, _info = null )
    {
        if (!this.isDangerousMeleeEnemy(_foe))
            return 0.0;
        local prof = this.getUnitDynamicProfile(_foe);
        if (!prof.Alive)
            return 0.0;
        local avg = this.getEnemyFieldAverages(_info);
        local skills = _foe.getSkills();
        local st = this.enemyLiveStats(_foe);
        local sq = this.enemySquadThreat(_foe, _info);

        local score = 0.0;
        if (skills.hasSkill("racial.champion") || _foe.getFlags().has("FH_Boss"))
            score += 2.2;
        if (skills.hasSkill("actives.orc_ironscar_slam") || skills.hasSkill("actives.fh_ancestor_chop")
            || skills.hasSkill("actives.fh_skull_crush") || skills.hasSkill("actives.mammoth_stomp")
            || skills.hasSkill("actives.rock_unhold_quake") || skills.hasSkill("actives.orc_reaver_hook_slash"))
            score += 0.65;
        local offRatio = prof.OffenseScore / avg.AvgOff;
        if (offRatio >= 1.15)
            score += ::Math.minf(1.55, (offRatio - 0.90) * 1.35);
        if (prof.Has2HMelee && prof.MaxMeleeReach <= 1)
            score += 0.85;
        else if (prof.Has2HMelee)
            score += 0.45;
        if (prof.MeleeThreat >= 1.45)
            score += ::Math.minf(1.20, (prof.MeleeThreat - 1.15) * 1.10);
        if (skills.hasSkill("actives.charge") || skills.hasSkill("actives.line_breaker")
            || skills.hasSkill("actives.warcry") || skills.hasSkill("actives.adrenaline")
            || skills.hasSkill("effects.berserker_rage"))
            score += 0.75;

        // Relative offensive threat (foe.MSk - ally.MDef + surround) & relative evasiveness (our avg MSk - foe.MDef) + turn order.
        if (sq.MaxHit >= 65) score += 0.95;
        else if (sq.MaxHit >= 48) score += 0.50;
        else if (sq.MaxHit <= 22) score -= 0.35;
        if (sq.AvgAllyMSk - st.MDef <= 45) score += 0.45;
        if (st.CanActThisRound && st.TurnsUntil <= 3) score += 0.30;
        if (st.IsExhausted) score -= 0.45;

        // Continuous effective survivability contribution relative to the active enemy lineup.
        local ehpRatio = prof.EffectiveEHP / avg.AvgEHP;
        if (ehpRatio >= 1.22)
            score += ::Math.minf(1.75, (ehpRatio - 1.0) * 1.35);
        else if (ehpRatio <= 0.68 && !prof.HasShield)
            score -= 0.25;

        return ::Math.maxf(0.0, score);
    },

    // Identify fragile high-threat / glass-cannon / vulnerable targets dynamically from live EHP, shield status, and offensive/kit power.
    function isFragileHighThreat( _foe, _info = null )
    {
        if (::MSU.isNull(_foe) || !_foe.isAlive() || _foe.isDying() || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        local skills = _foe.getSkills();
        if (skills.hasSkill("effects.net") || _foe.getCurrentProperties().IsStunned)
            return true;
        local prof = this.getUnitDynamicProfile(_foe);
        if (prof.IsCaster || skills.hasSkill("actives.ghastly_touch") || _foe.ClassName == "ghost" || _foe.ClassName == "rf_banshee")
            return true;
        if (skills.hasSkill("effects.berserker_rage"))
            return true;
        local avg = this.getEnemyFieldAverages(_info);
        if (!prof.HasShield)
        {
            if (_foe.getHitpointsPct() <= 0.55 || prof.EffectiveEHP <= 145.0 || _foe.getArmor(::Const.BodyPart.Body) <= 45)
                return true;
            if (prof.EffectiveEHP <= avg.AvgEHP * 0.92
                && (prof.OffenseScore >= avg.AvgOff * 0.82 || prof.HasProjectileRanged || prof.Has2HMelee || prof.IsCommandSupport))
                return true;
        }
        return false;
    },

    // Count friendly melee/shield/undead allies standing physically between _tile and _threatTile (providing ZoC screen).
    function countScreenBlockersBetween( _tile, _actor, _threatTile )
    {
        local dist = _tile.getDistanceTo(_threatTile);
        local blockers = 0;
        local strongBlockers = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nt = _tile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _tile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ.getID() == _actor.getID() || !occ.isAlive() || !occ.isAlliedWith(_actor)) continue;
            if (this.isCasterRole(occ) || this.isRangedRole(occ)) continue;
            if (nt.getDistanceTo(_threatTile) < dist)
            {
                ++blockers;
                if (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                    ++strongBlockers;
            }
        }
        return { Blockers = blockers, Strong = strongBlockers };
    }
}) F[_k] <- _v;
