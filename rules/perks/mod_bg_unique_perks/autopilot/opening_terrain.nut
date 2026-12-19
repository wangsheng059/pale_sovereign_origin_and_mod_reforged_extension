// Terrain elevation scoring, wounded retreat, opening terrain plans (SEIZE_FORWARD / FALLBACK_REAR), and R1 ranged bait.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    // Unified terrain & elevation tactical scorer: rewards high ground (+10% MAtk/MDef/RAtk per level),
    // penalizes fighting uphill or stepping off high ground, avoids bad terrain (swamp/deep snow),
    // and rewards natural flank protection (trees/rocks/cliffs limiting surround slots).
    function scoreTerrainAdvantage( _actor, _tile, _originTile, _enemies, _role = "melee" )
    {
        if (_tile == null)
            return 0.0;
        local score = 0.0;
        local myLvl = _tile.Level;
        local isRangedOrCaster = (_role == "ranged" || _role == "caster");
        local isTank = (_role == "tank");
        local isFragile = (_role == "dps" && this.isFragileMelee(_actor));

        // 1. Elevation delta against nearby live enemies (within 4 tiles, or nearest enemy if farther).
        local enemyLvlSum = 0.0;
        local enemyCnt = 0;
        local nearestDist = 99;
        local nearestLvl = myLvl;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = _tile.getDistanceTo(ft);
            if (d < nearestDist) { nearestDist = d; nearestLvl = ft.Level; }
            if (d <= 4)
            {
                enemyLvlSum += ft.Level;
                ++enemyCnt;
            }
        }
        local refLvl = enemyCnt > 0 ? (enemyLvlSum / enemyCnt) : ((_enemies.len() == 0 && _originTile != null) ? _originTile.Level.tofloat() : nearestLvl.tofloat());
        local dLvl = myLvl - refLvl;
        if (isRangedOrCaster)
        {
            // Gen 56 Asymmetric elevation mechanics: +10% hit (capped) + +1 range/level uphill vs linear -10%/level downhill!
            if (dLvl > 0.0)
                score += (_role == "ranged") ? (12.0 + ::Math.minf(3.0, dLvl) * 4.5) : (dLvl * 14.0);
            else if (dLvl < 0.0)
                score += dLvl * (_role == "ranged" ? 16.0 : 10.0);
            if (_originTile != null && myLvl < _originTile.Level && nearestDist <= (_role == "ranged" ? 8 : 5))
                score -= (_originTile.Level - myLvl) * (_role == "ranged" ? 16.0 : 8.0);
        }
        else
        {
            // Gen 56 Melee & 2-tile Polearm elevation mechanics: uphill hit bonus caps at +10% (+1 level),
            // and climbing > MaxLevelDifference (default 1) within strike distance makes melee/polearm unable to attack!
            local maxMeleeLvlDiff = 1;
            local mSk = this.cheapestMeleeSkill(_actor);
            if (mSk != null) { try { maxMeleeLvlDiff = mSk.getMaxLevelDifference(); } catch (e) {} }
            if (dLvl > 0.0)
            {
                score += ::Math.minf(maxMeleeLvlDiff.tofloat(), dLvl) * 13.0;
                if (nearestDist <= 2 && ::Math.abs(myLvl - nearestLvl) > maxMeleeLvlDiff)
                    score -= 22.0;
            }
            else if (dLvl < 0.0)
            {
                score += dLvl * (isFragile ? 18.0 : 14.0);
            }
            if (_originTile != null && myLvl < _originTile.Level && nearestDist <= 5)
                score -= (_originTile.Level - myLvl) * 10.0;
        }

        // 2. Bad terrain (Swamp -25% MAtk/MDef, Deep Snow, etc.) & movement AP cost preference.
        if (_tile.IsBadTerrain)
        {
            if (_originTile == null || !_originTile.IsBadTerrain)
                score -= isTank ? 14.0 : 16.0;
            else
                score -= 6.0;
        }
        else if (_originTile != null && _originTile.IsBadTerrain)
        {
            // Strong incentive to step OUT of Swamp / bad terrain onto firm ground!
            score += 10.0;
        }
        try {
            local moveAP = _actor.getActionPointCosts()[_tile.Type];
            if (moveAP >= 3)
                score -= (moveAP - 2) * 2.5;
        } catch (e) {}

        // 3. Natural chokepoint / flank protection (impassable tiles or cliff edges |dLevel| > 1)
        // plus forcing incoming enemies to attack from lower elevation or bad terrain.
        local blockedSides = 0;
        local openExits = 0;
        local hostileBadApproaches = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d))
            {
                ++blockedSides;
                continue;
            }
            local nt = _tile.getNextTile(d);
            if ((!nt.IsEmpty && !nt.IsOccupiedByActor) || ::Math.abs(nt.Level - myLvl) > 1)
            {
                ++blockedSides;
            }
            else
            {
                if (nt.IsEmpty) ++openExits;
                if (nt.Level < myLvl || nt.IsBadTerrain)
                {
                    if (nearestDist <= 5 && enemyCnt > 0)
                        ++hostileBadApproaches;
                }
            }
        }
        if (isTank)
            score += ::Math.min(3, blockedSides) * 5.5 + ::Math.min(3, hostileBadApproaches) * 4.5;
        else if (!isRangedOrCaster)
            score += ::Math.min(3, blockedSides) * 4.0 + ::Math.min(2, hostileBadApproaches) * 3.5;
        else
        {
            score += ::Math.min(2, blockedSides) * 3.0;
            if (openExits == 0)
                score -= 12.0; // Never trap Mentor/ranged in a dead-end corner!
        }

        return score;
    },

    // Check whether an enemy Elite is already pinned by a friendly shieldbearer or undead tank
    // while weaker non-elite enemies are still alive (so fragile 1-tile DPS shouldn't steal Elite aggro off the tank).
    function isElitePinnedByTank( _actor, _foe, _info )
    {
        if (_foe == null || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        if (_foe.getSkills().hasSkill("effects.net") || _foe.getCurrentProperties().IsStunned)
            return false;
        if (_foe.getHitpointsPct() <= 0.45)
            return false;
        if (this.enemyEliteScore(_foe, _info) < 1.5)
            return false;

        // Check if other weaker non-elite active enemies still exist on the field.
        local otherWeakAlive = false;
        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        local ft = _foe.getTile();
        if (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2)
            return false; // Always peel an elite threatening Mentor!
        foreach (e in _info.Enemies)
        {
            if (e.getID() == _foe.getID() || e.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (this.enemyEliteScore(e, _info) < 1.5) { otherWeakAlive = true; break; }
        }
        if (!otherWeakAlive)
            return false;

        // Check if a friendly shieldbearer or undead tank is already pinning this Elite.
        for (local d = 0; d < 6; ++d)
        {
            if (!ft.hasNextTile(d)) continue;
            local nt = ft.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - ft.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ.getID() == _actor.getID() || !occ.isAlive() || !occ.isAlliedWith(_actor)) continue;
            if (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                return true;
        }
        return false;
    },

    // Check whether ANY enemy adjacent to _tile is a full-HP Elite already pinned by our shieldbearer/undead tank.
    function hasAdjacentPinnedElite( _actor, _tile, _info )
    {
        if (_tile == null)
            return false;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nt = _tile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _tile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ.isAlive() && !occ.isAlliedWith(_actor) && this.isElitePinnedByTank(_actor, occ, _info))
                return true;
        }
        return false;
    },

    // Gen 39 Regime-aware wounded retreat:
    //   - PRESSURE (win-first): only critically wounded unshielded melee (<= 30% HP) pull back; Shieldbearers NEVER retreat and hold the line!
    //   - FAVORABLE (survival-first): raise unshielded threshold to <= 44% HP (or armor broken <= 25 & HP <= 58%) AND allow critically wounded
    //     unarmored Shieldbearers (<= 35% HP, armor <= 35, free of ZoC) to rotate behind healthy allies when 3+ healthy fighters can finish cleanup!
    // Pure Expected-Value evaluation for moving a 0-ZoC melee actor into an enemy melee ZoC tile.
    // Mirrors Rust `eval_zoc_entry_trade_ev_rs`: incorporates enemy hit chance (elevation, surround, Shieldwall),
    // expected HP/Armor damage, target survival discount `(1 - p_my_kill)`, smooth collapse hazard `pCollapse`,
    // team surplus multiplier (remains active even in overwhelming mop-up), exhaustion-in-ZoC risk, and
    // same-round Rotation rescue reversal cost (`bgp_rot_rescued_round`). Zero hard HP/armor cutoffs!
    function evaluateZoCEntryTradeEV( _actor, _destTile, _optTarget, _optSkill, _canStrikeAfter, _mvAp, _mvFat, _info )
    {
        local pass = { Allow = true, NetEV = 0.0, EvGain = 0.0, EvCost = 0.0, ExpHPLoss = 0.0, PCollapse = 0.0 };
        if (_actor == null || _destTile == null || _info == null || !("Enemies" in _info) || _info.Enemies == null)
            return pass;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return pass;
        local dz = 0;
        try { dz = _destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()); } catch (eDZ) { dz = 0; }
        if (dz <= 0)
            return pass;
        try {
            if (_actor.getSkills().hasSkill("effects.uc_deathless")) return pass;
        } catch (eUD) {}
        local myTile = null;
        try { if (_actor.isPlacedOnMap()) myTile = _actor.getTile(); } catch (eMT) { myTile = null; }
        local curLvl = myTile != null ? myTile.Level : _destTile.Level;
        local dstLvl = _destTile.Level;
        local sks = _actor.getSkills();
        local hasSh = false;
        try { hasSh = ::BGP.hasShield(_actor); } catch (eSH) {}
        local curAp = 9, fatNow = 0, fatMax = 100;
        try { curAp = _actor.getActionPoints(); } catch (eAP) {}
        try { fatNow = _actor.getFatigue(); fatMax = _actor.getFatigueMax(); } catch (eFat) {}
        local apLeft = ::Math.max(0, curAp - _mvAp);
        local usesFat = true;
        try { usesFat = this.planBUsesFatigue(_actor.getCurrentProperties()); } catch (eUF) {}
        local shMDefB = 0;
        local willSW = false;
        if (hasSh && sks != null && sks.hasSkill("actives.shieldwall") && !sks.hasSkill("effects.shieldwall") && apLeft >= 4
            && (!usesFat || fatMax - fatNow - _mvFat >= 20))
        {
            willSW = true;
            shMDefB = 15;
            try {
                local shItem = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
                if (shItem != null) shMDefB = ::Math.max(15, shItem.getMeleeDefense());
            } catch (eShD) {}
        }
        local myMDef = 0, myInit = 100.0;
        try { myMDef = _actor.getCurrentProperties().getMeleeDefense() + shMDefB; } catch (eMD) {}
        try { myInit = _actor.getInitiative().tofloat(); } catch (eIN) {}
        local myHP = ::Math.maxf(1.0, _actor.getHitpoints().tofloat());
        local myBodyArm = 0;
        try { myBodyArm = _actor.getArmor(::Const.BodyPart.Body); } catch (eBA) {}
        local myPool = myHP + myBodyArm * 0.5;
        local hasUnderdog = (sks != null && sks.hasSkill("perk.underdog"));
        local hasFootwork = (sks != null && sks.hasSkill("actives.footwork"));
        local mySurrPen = hasUnderdog ? 0 : ::Math.max(0, (dz - 1) * 5);

        local priSk = _optSkill;
        if (priSk == null)
            try { priSk = this.primaryRolloutSkill(_actor); } catch (ePS) { priSk = null; }
        local priAp = 4, priFat = 12;
        if (priSk != null)
        {
            try { priAp = priSk.getActionPointCost(); } catch (ePA) {}
            try { priFat = priSk.getFatigueCost(); } catch (ePF) {}
        }

        // 1. Offensive Expected Gain & target survival discount
        local resolvedTgtID = -1;
        local targetSurviveProb = 1.0;
        local evGain = 0.0;
        if (_canStrikeAfter && priSk != null && !_actor.isDisarmed())
        {
            local tgt = _optTarget;
            if (tgt == null)
            {
                local bestSc = -1.0;
                local minR = 1, maxR = 1;
                try { minR = priSk.getMinRange(); maxR = priSk.getMaxRange(); } catch (eRng) {}
                foreach (fe in _info.Enemies)
                {
                    if (fe == null || ::MSU.isNull(fe) || !fe.isAlive() || !fe.isPlacedOnMap() || fe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = fe.getTile();
                    if (ft == null) continue;
                    local dF = _destTile.getDistanceTo(ft);
                    if (dF >= minR && dF <= maxR && ::Math.abs(dstLvl - ft.Level) <= 1)
                    {
                        local scF = (1.0 - fe.getHitpointsPct()) * 30.0 + (fe.isArmedWithRangedWeapon() ? 25.0 : 15.0);
                        if (scF > bestSc) { bestSc = scF; tgt = fe; }
                    }
                }
            }
            if (tgt != null && !::MSU.isNull(tgt) && tgt.isAlive())
            {
                resolvedTgtID = tgt.getID();
                local ed = this.computeSkillExpectedDamage(_actor, priSk, tgt, _destTile);
                local pMyHit = ::Math.maxf(0.05, ::Math.minf(0.95, ed.Hit * 0.01));
                local mySwings = (priAp > 0 && apLeft >= priAp * 2 && (!usesFat || fatMax - fatNow - _mvFat >= priFat * 2)) ? 1.85 : 1.0;
                local tHP = ::Math.maxf(1.0, tgt.getHitpoints().tofloat());
                local pMyKill = 0.0;
                if (ed.OnHitRawHP >= tHP * 0.96)
                    pMyKill = mySwings > 1.5 ? (1.0 - (1.0 - pMyHit) * (1.0 - pMyHit)) : pMyHit;
                else if (mySwings * ed.OnHitRawHP >= tHP * 1.05)
                    pMyKill = ::Math.minf(0.85, pMyHit * pMyHit * 0.85);
                else if (ed.OnHitRawHP >= tHP * 0.78)
                    pMyKill = pMyHit * 0.45;
                targetSurviveProb = ::Math.maxf(0.0, ::Math.minf(1.0, 1.0 - pMyKill));
                local unactAdj = 0;
                local tt = tgt.getTile();
                if (tt != null)
                {
                    for (local d0 = 0; d0 < 6; ++d0)
                    {
                        if (!tt.hasNextTile(d0)) continue;
                        local nb = tt.getNextTile(d0);
                        if (!nb.IsOccupiedByActor) continue;
                        local al = nb.getEntity();
                        if (al != null && !::MSU.isNull(al) && al.isAlive() && al.getID() != _actor.getID()
                            && al.isAlliedWith(_actor) && !al.isTurnDone())
                            ++unactAdj;
                    }
                }
                local isArmBrk = false;
                try { isArmBrk = this.isArmorShredder(_actor); } catch (eAB) {}
                local tgtTotArm = 0;
                try { tgtTotArm = tgt.getArmor(::Const.BodyPart.Body) + tgt.getArmor(::Const.BodyPart.Head); } catch (eTA) {}
                local shredB = (isArmBrk && tgtTotArm >= 180) ? (pMyHit * 10.0) : 0.0;
                local tThreat = 22.0;
                try { if (this.isHeavyMeleeThreat(tgt)) tThreat = 36.0; } catch (eHT) {}
                evGain = mySwings * pMyHit * (ed.OnHitRawHP * 1.25 + ed.OnHitArm * 0.40)
                    + pMyKill * (48.0 + tThreat * 0.55)
                    + shredB + unactAdj * 3.5 + 8.0;
            }
            else
            {
                evGain = hasSh ? (26.0 + (willSW ? 12.0 : 0.0)) : 6.0;
            }
        }
        else
        {
            local pinsUnengaged = false, savesBackline = false, unactShare = 0;
            for (local d0 = 0; d0 < 6; ++d0)
            {
                if (!_destTile.hasNextTile(d0)) continue;
                local nb = _destTile.getNextTile(d0);
                if (!nb.IsOccupiedByActor || ::Math.abs(nb.Level - dstLvl) > 1) continue;
                local fe = nb.getEntity();
                if (fe == null || ::MSU.isNull(fe) || !fe.isAlive() || fe.isAlliedWith(_actor)
                    || fe.getMoraleState() == ::Const.MoraleState.Fleeing || fe.isArmedWithRangedWeapon())
                    continue;
                local eZoc = 0;
                try { eZoc = nb.getZoneOfControlCountOtherThan(fe.getAlliedFactions()); } catch (eEZ) {}
                if (eZoc == 0)
                {
                    pinsUnengaged = true;
                    if ("Brothers" in _info && _info.Brothers != null)
                    {
                        foreach (al in _info.Brothers)
                        {
                            if (al != null && !::MSU.isNull(al) && al.isAlive() && al.getID() != _actor.getID()
                                && (this.isRangedRole(al) || this.isCasterRole(al))
                                && nb.getDistanceTo(al.getTile()) <= 3)
                            { savesBackline = true; break; }
                        }
                    }
                }
                for (local d1 = 0; d1 < 6; ++d1)
                {
                    if (!nb.hasNextTile(d1)) continue;
                    local nb2 = nb.getNextTile(d1);
                    if (!nb2.IsOccupiedByActor) continue;
                    local al2 = nb2.getEntity();
                    if (al2 != null && !::MSU.isNull(al2) && al2.isAlive() && al2.getID() != _actor.getID()
                        && al2.isAlliedWith(_actor) && !al2.isTurnDone())
                        ++unactShare;
                }
            }
            local basePin = hasSh ? (26.0 + (willSW ? 12.0 : 0.0)) : (savesBackline ? 32.0 : (pinsUnengaged ? 20.0 : 6.0));
            evGain = basePin + ::Math.min(3, unactShare) * 3.5;
        }

        // 2. Incoming retaliation expected cost incorporating enemy hit chance & live armor
        local expHPLoss = 0.0, expArmLoss = 0.0, peakHazard = 0.0;
        local nActiveFoes = 0;
        foreach (fe in _info.Enemies)
        {
            if (fe == null || ::MSU.isNull(fe) || !fe.isAlive() || fe.isDying() || !fe.isPlacedOnMap()
                || fe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            ++nActiveFoes;
            if (fe.getCurrentProperties().IsStunned || fe.isDisarmed() || fe.isArmedWithRangedWeapon())
                continue;
            local ft = fe.getTile();
            if (ft == null) continue;
            local df = _destTile.getDistanceTo(ft);
            if (df > 2) continue;
            local dl = ::Math.abs(dstLvl - ft.Level);
            local eMaxR = 1;
            try { eMaxR = ::Math.max(1, fe.getIdealRange()); } catch (eER) {}
            local eSk = this.cheapestMeleeSkill(fe, true);
            local eApCost = 4;
            if (eSk != null) try { eApCost = eSk.getActionPointCost(); } catch (eEA) {}
            local rawSwings = 0.0;
            if (df == 1 && dl <= 1)
                rawSwings = (eApCost <= 4 && (fe.isTurnDone() || fe.getActionPoints() >= 8)) ? 1.65 : 1.0;
            else if (df == 2 && dl <= 1 && eMaxR >= 2)
                rawSwings = 0.95;
            else if (df == 2 && !fe.getCurrentProperties().IsRooted && ft.getZoneOfControlCountOtherThan(fe.getAlliedFactions()) == 0)
                rawSwings = 0.65;
            if (rawSwings <= 0.0) continue;

            local feInit = 90.0;
            try { feInit = fe.getInitiative().tofloat(); } catch (eFI) {}
            local rWeight = (!fe.isTurnDone()) ? 1.0 : ((feInit > myInit - 5.0) ? 0.85 : (hasFootwork ? 0.25 : 0.55));
            if (fe.getID() == resolvedTgtID)
                rawSwings *= targetSurviveProb;
            if (rawSwings <= 0.001) continue;

            local lvlShift = (::Math.max(-1, ::Math.min(1, ft.Level - dstLvl)) - ::Math.max(-1, ::Math.min(1, ft.Level - curLvl))) * 10;
            local eHC = 50;
            local eHP = 24.0, eArm = 18.0;
            if (eSk != null)
            {
                try {
                    local rawH = eSk.getHitchance(_actor);
                    if (rawH > 0)
                        eHC = ::Math.max(5, ::Math.min(95, rawH + lvlShift + mySurrPen - shMDefB));
                    else
                    {
                        local eMSk = fe.getCurrentProperties().getMeleeSkill();
                        local eLvlB = ::Math.max(-1, ::Math.min(1, ft.Level - dstLvl)) * 10;
                        eHC = ::Math.max(5, ::Math.min(95, eMSk + eLvlB + mySurrPen - myMDef));
                    }
                } catch (eHCe) {}
                try {
                    local edE = this.computeSkillExpectedDamage(fe, eSk, _actor, null);
                    eHP = edE.OnHitRawHP;
                    eArm = edE.OnHitArm;
                } catch (eEDE) {
                    try {
                        local exE = eSk.getExpectedDamage(_actor);
                        eHP = (exE.HitpointDamage + exE.DirectDamage).tofloat();
                        eArm = ("ArmorDamage" in exE) ? exE.ArmorDamage.tofloat() : 18.0;
                    } catch (eExE) {}
                }
            }
            else
            {
                try {
                    local eMSk2 = fe.getCurrentProperties().getMeleeSkill();
                    local eLvlB2 = ::Math.max(-1, ::Math.min(1, ft.Level - dstLvl)) * 10;
                    eHC = ::Math.max(5, ::Math.min(95, eMSk2 + eLvlB2 + mySurrPen - myMDef));
                } catch (eM2) {}
            }
            local pEnemyHit = eHC * 0.01;

            local targetShare = 0.95;
            local hasOtherAlly = false, allOtherGE = true;
            for (local d0 = 0; d0 < 6; ++d0)
            {
                if (!ft.hasNextTile(d0)) continue;
                local nbA = ft.getNextTile(d0);
                if (!nbA.IsOccupiedByActor || ::Math.abs(nbA.Level - ft.Level) > 1) continue;
                local al = nbA.getEntity();
                if (al == null || ::MSU.isNull(al) || !al.isAlive() || al.getID() == _actor.getID() || !al.isAlliedWith(_actor)) continue;
                local alMDef = 0, alPool = 60.0;
                try { alMDef = al.getCurrentProperties().getMeleeDefense(); } catch (eAMD) {}
                try { alPool = al.getHitpoints().tofloat() + al.getArmor(::Const.BodyPart.Body) * 0.5; } catch (eAP2) {}
                if (alMDef + 12 <= myMDef && alPool <= myPool)
                {
                    targetShare = 0.40; hasOtherAlly = true; allOtherGE = false; break;
                }
                hasOtherAlly = true;
                if (!(myMDef >= alMDef - 6 && myPool * 4.0 >= alPool * 3.0))
                    allOtherGE = false;
            }
            if (targetShare > 0.50 && hasOtherAlly && allOtherGE)
                targetShare = 0.65;

            local ovf2 = (rawSwings > 1.0 && myBodyArm > 0 && eArm >= myBodyArm * 0.75)
                ? ((rawSwings - 1.0) * pEnemyHit * ::Math.minf(eArm, myBodyArm.tofloat()) * 0.45) : 0.0;
            expHPLoss += rWeight * (rawSwings * pEnemyHit * eHP + ovf2) * targetShare;
            expArmLoss += rWeight * rawSwings * pEnemyHit * eArm * targetShare;
            local pk = rWeight * targetShare * pEnemyHit * (eHP / myHP);
            if (pk > peakHazard) peakHazard = pk;
        }

        local dangerFrac = expHPLoss / myHP;
        local effHaz = ::Math.maxf(dangerFrac, peakHazard * 0.92);
        local pCollapse = ::Math.maxf(0.0, ::Math.minf(1.0, effHaz * effHaz * (0.85 + 0.75 * effHaz)));

        local nLivingAllies = 0, healthyOthers = 0;
        if ("Brothers" in _info && _info.Brothers != null)
        {
            foreach (bro in _info.Brothers)
            {
                if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || bro.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                ++nLivingAllies;
                if (bro.getID() != _actor.getID() && !this.isCasterRole(bro) && bro.getHitpointsPct() > 0.50)
                    ++healthyOthers;
            }
        }
        local forceRatio = nLivingAllies.tofloat() / ::Math.maxf(1.0, nActiveFoes.tofloat());
        local surplusMult = (healthyOthers >= 2)
            ? ::Math.minf(1.65, 1.0 + 0.28 * ::Math.maxf(0.0, ::Math.minf(2.5, forceRatio - 1.1)))
            : 1.0;
        local evCost = pCollapse * (88.0 * surplusMult) + expHPLoss * 0.55 + expArmLoss * 0.12;
        if (!_canStrikeAfter && usesFat && (fatMax - fatNow - _mvFat) < priFat + 8)
            evCost += expHPLoss * 0.45 + pCollapse * 25.0;
        local rescuedThisRound = false;
        try {
            rescuedThisRound = _actor.getFlags().has("bgp_rot_rescued_round")
                && _actor.getFlags().getAsInt("bgp_rot_rescued_round") == ::Time.getRound();
        } catch (eRTR) {}
        if (rescuedThisRound) evCost += 26.0;
        local netEV = evGain - evCost;
        local veto = (evCost > evGain * 1.05) && (pCollapse >= 0.12 || rescuedThisRound) && (healthyOthers >= 1 || rescuedThisRound);
        return { Allow = !veto, NetEV = netEV, EvGain = evGain, EvCost = evCost, ExpHPLoss = expHPLoss, PCollapse = pCollapse };
    },

    function shouldWoundedRetreat( _actor, _info )
    {
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return false;
        local isShield = ::BGP.hasShield(_actor);
        local isFav = (_info != null && ("IsFavorable" in _info) && _info.IsFavorable);
        local hpPct = _actor.getHitpointsPct();
        local bodyArm = _actor.getArmor(::Const.BodyPart.Body);
        local rescuedNow = false;
        try {
            rescuedNow = _actor.getFlags().has("bgp_rot_rescued_round")
                && _actor.getFlags().getAsInt("bgp_rot_rescued_round") == ::Time.getRound();
        } catch (eRW) {}

        local myT = null;
        try { if (_actor.isPlacedOnMap()) myT = _actor.getTile(); } catch (eMTW) { myT = null; }
        local myZoc = myT != null ? myT.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) : 0;

        // Evaluate expected incoming contact hazard (incorporating enemy hit chance & live MDef) instead of rigid HP/armor cutoffs!
        local expThreatHP = 0.0;
        local myHP = ::Math.maxf(1.0, _actor.getHitpoints().tofloat());
        if (myT != null && _info != null && ("Enemies" in _info) && _info.Enemies != null)
        {
            local myMDef = 0;
            try { myMDef = _actor.getCurrentProperties().getMeleeDefense(); } catch (eMDW) {}
            foreach (fe in _info.Enemies)
            {
                if (fe == null || ::MSU.isNull(fe) || !fe.isAlive() || fe.isDying() || !fe.isPlacedOnMap()
                    || fe.getMoraleState() == ::Const.MoraleState.Fleeing
                    || fe.isArmedWithRangedWeapon() || fe.getCurrentProperties().IsStunned || fe.isDisarmed())
                    continue;
                local ft = fe.getTile();
                if (ft == null) continue;
                local dF = myT.getDistanceTo(ft);
                if (dF > 3) continue;
                local eSk = this.cheapestMeleeSkill(fe, true);
                local eHC = 50, eDmg = 24.0;
                if (eSk != null)
                {
                    try {
                        local rH = eSk.getHitchance(_actor);
                        if (rH > 0) eHC = ::Math.max(5, ::Math.min(95, rH));
                        else eHC = ::Math.max(5, ::Math.min(95, fe.getCurrentProperties().getMeleeSkill() - myMDef));
                    } catch (eHW) {}
                    try { eDmg = this.computeSkillExpectedDamage(fe, eSk, _actor, null).OnHitRawHP; }
                    catch (eDW) { try { local ex = eSk.getExpectedDamage(_actor); eDmg = (ex.HitpointDamage + ex.DirectDamage).tofloat(); } catch (eDW2) {} }
                }
                local wD = (dF == 1) ? 1.15 : ((dF == 2) ? 0.70 : 0.35);
                expThreatHP += wD * (eHC * 0.01) * eDmg;
            }
        }
        local threatFrac = expThreatHP / myHP;

        if (!rescuedNow && threatFrac < 0.22)
            return false;
        if (isShield && !rescuedNow)
        {
            if (!isFav && threatFrac < 0.55)
                return false;
            if (threatFrac < 0.38 && (hpPct > 0.35 || bodyArm > 35))
                return false;
        }
        else if (!rescuedNow)
        {
            if (!isFav && _actor.getSkills().hasSkill("perk.battle_forged") && bodyArm >= 100 && threatFrac < 0.45
                && (_actor.getFlags().has("undead") || (hpPct > 0.22 && _actor.getMoraleState() > ::Const.MoraleState.Wavering)))
                return false;
            if (_actor.getIdealRange() >= 2 && myZoc == 0)
            {
                local closeThreat = false;
                foreach (foe in _info.Enemies)
                {
                    if (!this.isDangerousMeleeEnemy(foe)) continue;
                    local ft = foe.getTile();
                    if (myT != null && myT.getDistanceTo(ft) <= 2 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    {
                        closeThreat = true;
                        break;
                    }
                }
                if (!closeThreat)
                    return false;
            }
        }
        if (!isFav && !rescuedNow && ::Time.getRound() >= 14 && threatFrac < 0.45)
            return false;
        local otherFighters = 0;
        foreach (bro in _info.Brothers)
            if (bro.getID() != _actor.getID() && bro.getHitpointsPct() > (isFav ? 0.50 : 0.28) && !this.isCasterRole(bro)) ++otherFighters;
        if (otherFighters < (isShield ? 3 : 2))
            return false;
        local activeEnemies = 0;
        foreach (foe in _info.Enemies)
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing) ++activeEnemies;
        if (!rescuedNow && threatFrac < 0.40 && activeEnemies <= (isFav ? 1 : 2))
            return false;
        return true;
    },

    // Critically wounded unshielded melee bro (<= 28% HP) who is currently free (zoc == 0) retreats behind healthy allies!
    function findWoundedRetreatTile( _behavior, _actor, _info )
    {
        if (!this.shouldWoundedRetreat(_actor, _info))
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local curDist = this.nearestDangerousMeleeDist(_actor, _info.Enemies);
        if (curDist > 4)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 2) return null;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, ap >= 4 ? 2 : 1);
        local bestTile = null;
        local bestScore = 0.0;

        local nearestThreatTile = null;
        local ndBest = 99;
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local d = myTile.getDistanceTo(foe.getTile());
            if (d < ndBest) { ndBest = d; nearestThreatTile = foe.getTile(); }
        }

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID) continue;

            local minD = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
            if (minD <= curDist && minD <= 2) continue;
            local scr = nearestThreatTile != null ? this.countScreenBlockersBetween(dest, _actor, nearestThreatTile) : { Blockers = 0, Strong = 0 };
            local score = (minD - curDist) * 10.0 + scr.Blockers * 14.0 + scr.Strong * 6.0
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "ranged") * 0.4
                - cost.ActionPointsRequired * 0.6;
            if (score > bestScore) { bestScore = score; bestTile = dest; }
        }
        return bestTile;
    },

    function nearestDangerousMeleeDistAt( _tile, _enemies )
    {
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local d = _tile.getDistanceTo(foe.getTile());
            if (d < best) best = d;
        }
        return best;
    },

    // Compute rotation-invariant distance metrics from _tile to all non-fleeing enemies.
    function enemyDistMetricsAt( _tile, _enemies )
    {
        local sum = 0.0;
        local cnt = 0;
        local minD = 99;
        local minMeleeD = 99;
        local nearestFoeLvl = _tile.Level;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = _tile.getDistanceTo(ft);
            sum += d;
            ++cnt;
            if (d < minD) { minD = d; nearestFoeLvl = ft.Level; }
            if (this.isDangerousMeleeEnemy(foe) && d < minMeleeD)
                minMeleeD = d;
        }
        return {
            Avg = cnt > 0 ? (sum / cnt) : 99.0,
            Min = minD,
            MinMelee = minMeleeD,
            NearestLvl = nearestFoeLvl
        };
    },

    // Gen 86.2: Memory-aware enemy distance metrics falling back to remembered `ObsEnemyTiles` when all known enemies temporarily slip into fog.
    function infoEnemyDistMetricsAt( _tile, _info )
    {
        if (_info != null && _info.Enemies.len() > 0)
            return this.enemyDistMetricsAt(_tile, _info.Enemies);
        local sum = 0.0;
        local cnt = 0;
        local minD = 99;
        local minMeleeD = 99;
        local nearestFoeLvl = _tile != null ? _tile.Level : 0;
        if (_tile != null && _info != null && ("ObsEnemyTiles" in _info) && _info.ObsEnemyTiles != null)
        {
            foreach (oe in _info.ObsEnemyTiles)
            {
                local ft = oe.Tile;
                if (ft == null) continue;
                local d = _tile.getDistanceTo(ft);
                sum += d;
                ++cnt;
                if (d < minD) { minD = d; nearestFoeLvl = ft.Level; }
                if (oe.IsDangerousMelee && d < minMeleeD)
                    minMeleeD = d;
            }
        }
        return {
            Avg = cnt > 0 ? (sum / cnt) : 99.0,
            Min = minD,
            MinMelee = minMeleeD,
            NearestLvl = nearestFoeLvl
        };
    },

    // Check whether _tile has at least one walkable adjacent tile within 1 level step (not sealed behind sheer cliffs).
    function isClimbableElevationTile( _tile )
    {
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nt = _tile.getNextTile(d);
            if ((nt.IsEmpty || nt.IsOccupiedByActor) && ::Math.abs(nt.Level - _tile.Level) <= 1)
                return true;
        }
        return false;
    },

    // Gen 41: Company-level Round-1 opening terrain planner.
    // Scans 1-2 hexes ahead and 1-2 hexes behind the initial squad formation to choose coherently between:
    //   - "SEIZE_FORWARD": claim reachable high ground 1-2 tiles ahead before enemies take it;
    //   - "FALLBACK_REAR": pull the entire company back 1-2 tiles onto rear high ground (prioritizing archers/casters)
    //                      when enemy ranged is absent/weaker (or 1-tile ridge step in even-ranged mirrors);
    //   - "NONE": flat ground or we already hold the elevation advantage.
    function evaluateOpeningTerrainPlan( _brothers, _enemies, _rangedAdvantage, _playerRanged, _enemyProjectileRanged,
        _enemyMiasmaPriests, _lightMeleeVolleyRush, _isCrushing, _pub = null )
    {
        local nonePlan = {
            Mode = "NONE",
            SquadBaseLvl = 0.0,
            SquadAvgDist = 99.0,
            FrontAvgDist = 99.0,
            FwdMinAvgDist = 99.0,
            TargetLvl = 0,
            MaxFallbackSteps = 0,
            RearAnchorDist = 99.0,
            FwdCount = 0,
            RearCount = 0,
            FwdTiles = [],
            FwdTileIDs = {},
            RearTileIDs = {}
        };
        if (_brothers.len() == 0 || _enemies.len() == 0)
            return nonePlan;

        local lvlSum = 0.0;
        local avgDistSum = 0.0;
        local frontAvgDist = 99.0;
        local hasMeleeBro = false;
        local hasProjectileRanged = false;
        local broMetrics = [];
        foreach (bro in _brothers)
        {
            local bt = bro.getTile();
            local m = this.enemyDistMetricsAt(bt, _enemies);
            local isProjRng = this.isRangedRole(bro);
            local isRng = isProjRng || this.isCasterRole(bro);
            if (isProjRng) hasProjectileRanged = true;
            if (!isRng)
            {
                hasMeleeBro = true;
                if (m.Avg < frontAvgDist) frontAvgDist = m.Avg;
            }
            lvlSum += bt.Level;
            avgDistSum += m.Avg;
            broMetrics.push({ Bro = bro, Tile = bt, Metrics = m, IsRanged = isRng, IsProjRanged = isProjRng });
        }
        local squadBaseLvl = lvlSum / _brothers.len();
        local squadAvgDist = avgDistSum / _brothers.len();
        if (!hasMeleeBro)
            frontAvgDist = squadAvgDist;

        local pubFb = _pub != null ? _pub : this.updateAndGetPublicHostiles(_brothers.len() > 0 ? _brothers[0] : null, null);
        local heavyFogFb = (pubFb.HasUndiscovered && _enemies.len() <= ::Math.max(4, (_brothers.len() * 55) / 100))
            || (pubFb.DiscoveredAlive >= 8 && _enemies.len() * 100 < pubFb.DiscoveredAlive * 55);
        local hasEternalChamp = false;
        foreach (brC in _brothers)
        {
            if (brC.getSkills().hasSkill("perk.bgp_pale_champion"))
            {
                hasEternalChamp = true;
                break;
            }
        }
        local skelEnemiesFb = 0;
        local enemyChargersFb = 0;
        foreach (efFb in _enemies)
        {
            if (efFb.getFlags().has("skeleton"))
                ++skelEnemiesFb;
            if (efFb.getMoraleState() != ::Const.MoraleState.Fleeing && efFb.getSkills().hasSkill("actives.charge"))
                ++enemyChargersFb;
        }
        local champSkelNoFb = hasEternalChamp && skelEnemiesFb * 2 >= _enemies.len();
        local allowDeepPureMeleeRear = (_enemyProjectileRanged <= 0.01 && _enemyMiasmaPriests == 0
            && !_lightMeleeVolleyRush && !champSkelNoFb && !_isCrushing
            && enemyChargersFb < 3 && squadAvgDist >= 5.5);
        local maxScanR = allowDeepPureMeleeRear ? 4 : 2;

        // Collect deduplicated candidate empty tiles within 1-2 hexes (or up to 4 hexes behind for substantial pure-melee rear ridges).
        local seenTiles = {};
        local fwdTiles = [];
        local fwdTileIDs = {};
        local rearTileIDs = {};
        local fwdScore = 0.0;
        local rearScore = 0.0;
        local fwdCount = 0;
        local rearCount = 0;
        local rearNear2Count = 0;
        local rearDist1Count = 0;
        local rearArcherCount = 0;
        local fwdMaxLvl = 0;
        local rearMaxLvl = 0;
        local fwdMinAvgDist = 99.0;
        local rearDistSum = 0.0;

        foreach (bm in broMetrics)
        {
            local bt = bm.Tile;
            local nearTiles = this.tilesInRange(bt, 1, maxScanR);
            foreach (t in nearTiles)
            {
                if (t.ID in seenTiles) continue;
                seenTiles[t.ID] <- true;
                if (!t.IsEmpty || t.IsBadTerrain) continue;
                if (t.Level <= squadBaseLvl + 0.25) continue;
                if (!this.isClimbableElevationTile(t)) continue;

                // Measure closest brother distance (overall, melee, and ranged) & closest climbable brother elevation.
                local minBroDist = 99;
                local minRangedDist = 99;
                local minBroLvl = 99;
                local bestBroAvg = squadAvgDist;
                local bestBroMin = 99;
                foreach (bm2 in broMetrics)
                {
                    local d = bm2.Tile.getDistanceTo(t);
                    if (d < minBroDist)
                    {
                        minBroDist = d;
                        minBroLvl = bm2.Tile.Level;
                        bestBroAvg = bm2.Metrics.Avg;
                        bestBroMin = bm2.Metrics.Min;
                    }
                    if (bm2.IsProjRanged && d < minRangedDist)
                        minRangedDist = d;
                }
                if (minBroDist > maxScanR) continue;
                if (t.Level <= minBroLvl) continue; // Only count tiles that actually elevate a nearby brother!
                if (minBroDist == 1 && ::Math.abs(t.Level - minBroLvl) > 1) continue;

                local tm = this.enemyDistMetricsAt(t, _enemies);
                local deltaFwd = bestBroAvg - tm.Avg;
                local elevGain = t.Level - squadBaseLvl;

                // Forward high ground: strictly 1-2 hexes toward the enemy, reachable before enemies already sit on it.
                if (deltaFwd > 0.35 && minBroDist <= 2 && tm.MinMelee >= 3 && tm.Min >= minBroDist + 1)
                {
                    fwdTiles.push(t);
                    fwdTileIDs[t.ID] <- t.Level;
                    ++fwdCount;
                    if (t.Level > fwdMaxLvl) fwdMaxLvl = t.Level;
                    if (tm.Avg < fwdMinAvgDist) fwdMinAvgDist = tm.Avg;
                    local contestW = (tm.Min <= 8) ? 1.30 : 1.05;
                    local stepW = (minBroDist == 1) ? 1.15 : 0.90;
                    fwdScore += elevGain * contestW * stepW;
                }
                // Rear high ground: 1-2 hexes (or up to 4 hexes for wide pure-melee rear ridges) behind our line.
                else if (deltaFwd < -0.35 && tm.Min >= bestBroMin)
                {
                    rearTileIDs[t.ID] <- t.Level;
                    ++rearCount;
                    if (minBroDist <= 2) ++rearNear2Count;
                    if (minBroDist == 1) ++rearDist1Count;
                    if (t.Level > rearMaxLvl) rearMaxLvl = t.Level;
                    rearDistSum += tm.Avg;
                    local archerBonus = (minRangedDist <= 2) ? 1.35 : 1.0;
                    if (minRangedDist <= 2) ++rearArcherCount;
                    local stepW = (minBroDist == 1) ? 1.15 : ((minBroDist == 2) ? 0.90 : 0.72);
                    rearScore += elevGain * archerBonus * stepW;
                }
            }
        }

        // Eligibility for whole-squad rear fallback:
        //   - Full rear fallback when enemy is visible (or small pure-melee camp <= 5 discovered) and genuinely has NO ranged or weaker ranged than us!
        //   - Never fallback-turtle in even-ranged standoffs or large heavy Fog of War armies where retreating surrenders center map control!
        local smallPureMeleeFogBypass = (_enemies.len() >= 1 && pubFb.DiscoveredAlive <= 5
            && _enemyProjectileRanged <= 0.01 && _enemyMiasmaPriests == 0 && enemyChargersFb < 3);
        local fogBlocksFb = heavyFogFb && !smallPureMeleeFogBypass;
        local canFallbackFull = !fogBlocksFb && !champSkelNoFb && !_isCrushing && _enemyMiasmaPriests == 0 && !_lightMeleeVolleyRush
            && (_enemyProjectileRanged <= 0.01 || (_rangedAdvantage && _playerRanged > _enemyProjectileRanged + 1.5));
        local canFallbackStep1 = false;

        local smallBand = _brothers.len() <= 6;
        local hasValidFwd = fwdCount >= (smallBand ? 1 : 2) || (fwdCount >= 1 && fwdMaxLvl >= squadBaseLvl + 1.5);
        // Require a genuine rear ridge (>=2 tiles within 2 hexes, or >=4 tiles within 4 hexes in pure melee) OR a rear elevated perch behind a projectile archer.
        local hasValidRear = (canFallbackFull && (rearNear2Count >= 2 || (allowDeepPureMeleeRear && rearCount >= 4) || (hasProjectileRanged && rearArcherCount >= 1)))
            || canFallbackStep1;

        if (!hasValidFwd && !hasValidRear)
            return nonePlan;

        local chosenMode = "NONE";
        if (hasValidFwd && !hasValidRear)
            chosenMode = "SEIZE_FORWARD";
        else if (!hasValidFwd && hasValidRear)
            chosenMode = "FALLBACK_REAR";
        else
        {
            // Both forward and rear ridges exist: prefer seizing forward high ground to deny it to the enemy
            // unless rear ridge is substantially higher/wider (especially behind our archers).
            if (fwdScore >= rearScore * 0.85 || fwdMaxLvl > rearMaxLvl)
                chosenMode = "SEIZE_FORWARD";
            else
                chosenMode = "FALLBACK_REAR";
        }

        return {
            Mode = chosenMode,
            SquadBaseLvl = squadBaseLvl,
            SquadAvgDist = squadAvgDist,
            FrontAvgDist = frontAvgDist,
            FwdMinAvgDist = fwdMinAvgDist < 99.0 ? fwdMinAvgDist : (frontAvgDist - 1.0),
            TargetLvl = chosenMode == "SEIZE_FORWARD" ? fwdMaxLvl : rearMaxLvl,
            MaxFallbackSteps = canFallbackFull ? 2 : 1,
            RearAnchorDist = rearCount > 0 ? (rearDistSum / rearCount) : (squadAvgDist + 1.5),
            FwdCount = fwdCount,
            RearCount = rearCount,
            FwdTiles = fwdTiles,
            FwdTileIDs = fwdTileIDs,
            RearTileIDs = rearTileIDs
        };
    },

    // Compute non-Lone-Wolf allied melee formation centroid anchor tile and nearest backline-to-enemy distance.
    function getMeleeFormationAnchor( _actor, _info )
    {
        local res = { Tile = null, Count = 0, MinBacklineFoeDist = 99 };
        if (_actor == null || _info == null || _info.Brothers.len() == 0)
            return res;
        local myID = _actor.getID();
        local meleeTiles = [];
        local sx = 0.0;
        local sy = 0.0;
        foreach (bro in _info.Brothers)
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap() || bro.getID() == myID)
                continue;
            local bt = bro.getTile();
            if (bt == null)
                continue;
            if (this.isRangedRole(bro) || this.isCasterRole(bro))
            {
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local d = bt.getDistanceTo(foe.getTile());
                    if (d < res.MinBacklineFoeDist) res.MinBacklineFoeDist = d;
                }
                continue;
            }
            if (bro.getSkills().hasSkill("perk.lone_wolf"))
                continue;
            meleeTiles.push(bt);
            sx += bt.SquareCoords.X.tofloat();
            sy += bt.SquareCoords.Y.tofloat();
        }
        res.Count = meleeTiles.len();
        if (res.Count < 2)
            return res;
        local cx = sx / res.Count.tofloat();
        local cy = sy / res.Count.tofloat();
        local bestSq = 999999.0;
        foreach (mt in meleeTiles)
        {
            local dx = mt.SquareCoords.X.tofloat() - cx;
            local dy = mt.SquareCoords.Y.tofloat() - cy;
            local d2 = dx * dx + dy * dy;
            if (d2 < bestSq)
            {
                bestSq = d2;
                res.Tile = mt;
            }
        }
        return res;
    },

    // Gen 41.2: Summarize our current high-ground frontline anchor (brothers holding elevated ground or claimed R1 FwdTiles).
    function getHighGroundAnchorInfo( _info )
    {
        local res = { HasAnchor = false, AnchorLvl = 0, BaseLvl = 0, FrontAvgDist = 99.0, AnchorTiles = [] };
        if (_info == null || _info.Brothers.len() == 0
            || (_info.Enemies.len() == 0 && (!("ObsEnemyTiles" in _info) || _info.ObsEnemyTiles.len() == 0)))
            return res;
        local minBroLvl = 99;
        local maxMeleeLvl = -99;
        foreach (bro in _info.Brothers)
        {
            local bt = bro.getTile();
            if (bt.Level < minBroLvl) minBroLvl = bt.Level;
            if (!this.isRangedRole(bro) && !this.isCasterRole(bro) && bt.Level > maxMeleeLvl)
                maxMeleeLvl = bt.Level;
        }
        res.BaseLvl = minBroLvl < 99 ? minBroLvl : 0;
        if (("SquadMinLvl" in _info) && _info.SquadMinLvl < res.BaseLvl)
            res.BaseLvl = _info.SquadMinLvl;
        local plan = _info.OpeningPlan;
        local refBase = (plan != null && plan.Mode == "SEIZE_FORWARD") ? plan.SquadBaseLvl : res.BaseLvl.tofloat();
        if (maxMeleeLvl > refBase + 0.25)
        {
            res.HasAnchor = true;
            res.AnchorLvl = maxMeleeLvl;
            foreach (bro in _info.Brothers)
            {
                if (this.isRangedRole(bro) || this.isCasterRole(bro)) continue;
                local bt = bro.getTile();
                if (bt.Level > refBase + 0.25)
                {
                    res.AnchorTiles.push(bt);
                    local m = this.infoEnemyDistMetricsAt(bt, _info);
                    if (m.Avg < res.FrontAvgDist) res.FrontAvgDist = m.Avg;
                }
            }
        }
        if (plan != null && plan.Mode == "SEIZE_FORWARD" && ::Time.getRound() <= 2 && plan.FwdTiles.len() > 0)
        {
            res.HasAnchor = true;
            if (plan.TargetLvl > res.AnchorLvl) res.AnchorLvl = plan.TargetLvl;
            foreach (ft in plan.FwdTiles)
            {
                res.AnchorTiles.push(ft);
                local m = this.infoEnemyDistMetricsAt(ft, _info);
                if (m.Avg < res.FrontAvgDist) res.FrontAvgDist = m.Avg;
            }
        }
        return res;
    },

    // Gen 41.2: Enforce High-Ground Point & Refused-Flank discipline on Rounds 1-2 while HoldLine is active
    // (strictly gated by _info.HoldLine so it NEVER blocks Orc charger brawls, Noble mirrors, or active melee once joined!):
    //   1) Forbid elevated brothers from walking DOWN off high ground to chase unengaged non-lethal enemies while holding line.
    //   2) Forbid flat-ground wing brothers from lunging forward to protrude ahead of/equal to our high-ground anchor
    //      against unengaged enemies (which otherwise pulls enemy aggro off our high ground onto flat ground!).
    function isBadOpeningProtrusionOrDescent( _actor, _destTile, _targetFoe, _info )
    {
        if (_actor == null || _destTile == null || _info == null)
            return false;
        local rnd = ::Time.getRound();
        local hgLock = ("HoldingHighGroundDef" in _info) && _info.HoldingHighGroundDef;
        if (rnd > 2 && !hgLock)
            return false;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if ((_info.ActiveEnemies <= 2 && !_info.HasUndiscovered && !hgLock && rnd > 2) || ::Tactical.Entities.isEnemyRetreating() || this.hasBacklineBreach(_info))
            return false;

        local myTile = _actor.getTile();
        if (_destTile.ID == myTile.ID || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;

        // Always allow chasing fleeing enemies, executing dying enemies (<= 25 HP), killing enemy casters,
        // or rescuing an adjacent wounded (<= 50% HP) / surrounded (zoc >= 2) ally!
        local foeEngaged = false;
        if (_targetFoe != null && !::MSU.isNull(_targetFoe) && _targetFoe.isAlive() && _targetFoe.isPlacedOnMap())
        {
            if (_targetFoe.getMoraleState() == ::Const.MoraleState.Fleeing || _targetFoe.getHitpoints() <= 25)
                return false;
            local fs = _targetFoe.getSkills();
            if (fs.hasSkill("actives.raise_undead") || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
                || fs.hasSkill("actives.hex") || fs.hasSkill("actives.root"))
                return false;
            local ft = _targetFoe.getTile();
            foeEngaged = ft.getZoneOfControlCountOtherThan(_targetFoe.getAlliedFactions()) > 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!ft.hasNextTile(d)) continue;
                local nt = ft.getNextTile(d);
                if (!nt.IsOccupiedByActor) continue;
                local occ = nt.getEntity();
                if (occ != null && occ.isAlive() && occ.isAlliedWith(_actor) && occ.getID() != _actor.getID())
                {
                    if (occ.getHitpointsPct() <= 0.50 || nt.getZoneOfControlCountOtherThan(occ.getAlliedFactions()) >= 2)
                        return false;
                }
            }
        }

        // Gen 91 Step 2: Veto R1 pre-shield solo protrusion when an unshielded low-MDef (< 22) 1-tile melee striker
        // steps into walk+strike reach of >= 2 unacted enemy melee units while >= 2 allied shieldbearers are unengaged.
        if (!foeEngaged && rnd == 1 && _info.EngagedBrothers == 0
            && !::BGP.hasShield(_actor) && _actor.getIdealRange() == 1)
        {
            local myMdefR1 = 0;
            try { myMdefR1 = _actor.getCurrentProperties().getMeleeDefense(); } catch (eMD1) {}
            if (myMdefR1 < 22)
            {
                local unengShieldAllies = 0;
                foreach (broS in _info.Brothers)
                {
                    if (!this.isLivePlacedActor(broS) || broS.getID() == _actor.getID()
                        || broS.getMoraleState() == ::Const.MoraleState.Fleeing)
                        continue;
                    if (::BGP.hasShield(broS) && !this.isRangedRole(broS) && !this.isCasterRole(broS)
                        && broS.getTile().getZoneOfControlCountOtherThan(broS.getAlliedFactions()) == 0)
                        ++unengShieldAllies;
                }
                if (unengShieldAllies >= 2)
                {
                    local unactedMeleeThreats = 0;
                    foreach (foeT in _info.Enemies)
                    {
                        if (!this.isLivePlacedActor(foeT) || foeT.isTurnDone()) continue;
                        if (this.canEnemyMeleeThreatenTile(foeT, _destTile))
                        {
                            ++unactedMeleeThreats;
                            if (unactedMeleeThreats >= 2)
                                return true;
                        }
                    }
                }
            }
        }

        // Strict HoldLine gate: guarantees RangedAdvantage && EnemyChargers < 3 && EnemyMiasmaPriests == 0 && !MeleeJoined && !StallBroken && !IsCrushing!
        if (!_info.HoldLine)
            return false;

        // Case 1 (Rounds 1-2 HoldLine): Do not step DOWN off high ground we currently hold while enemy walks into us!
        if (_destTile.Level < myTile.Level && !foeEngaged)
        {
            local minEnemyLvl = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                if (myTile.getDistanceTo(ft) <= 6 && ft.Level < minEnemyLvl)
                    minEnemyLvl = ft.Level;
            }
            if (minEnemyLvl < myTile.Level)
                return true;
        }

        // Case 2 (Rounds 1-2 HoldLine): Do not protrude a flat-ground wing brother ahead of / level with our high-ground anchor
        // to engage an unengaged enemy on flat ground, and Gen 63 (#6A) never lunge forward into an isolated solo StrikePlan
        // (`adjAllies == 0` or protruding > 1.25 hexes ahead of our unengaged melee line) to chase a single vanguard scout!
        if (!foeEngaged)
        {
            local anchor = this.getHighGroundAnchorInfo(_info);
            if (anchor.HasAnchor && myTile.Level < anchor.AnchorLvl && _destTile.Level < anchor.AnchorLvl)
            {
                local dm = this.infoEnemyDistMetricsAt(_destTile, _info);
                local cm = this.infoEnemyDistMetricsAt(myTile, _info);
                if (dm.Avg < cm.Avg - 0.15 && dm.Avg < anchor.FrontAvgDist + 0.75)
                    return true;
            }
            if (_info.EngagedBrothers == 0 && _info.ActiveEnemies >= 4 && _actor.getIdealRange() == 1)
            {
                local adjAlliesDest = 0;
                for (local d0 = 0; d0 < 6; ++d0)
                {
                    if (!_destTile.hasNextTile(d0)) continue;
                    local nt0 = _destTile.getNextTile(d0);
                    if (!nt0.IsOccupiedByActor || ::Math.abs(nt0.Level - _destTile.Level) > 1) continue;
                    local occ0 = nt0.getEntity();
                    if (occ0 != null && occ0.getID() != _actor.getID() && occ0.isAlive() && occ0.isAlliedWith(_actor))
                        ++adjAlliesDest;
                }
                if (adjAlliesDest == 0 && _info.Brothers.len() >= 3)
                    return true;
                local frontMeleeAvg = 99.0;
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    local bm = this.infoEnemyDistMetricsAt(bro.getTile(), _info);
                    if (bm.Avg < frontMeleeAvg) frontMeleeAvg = bm.Avg;
                }
                local dm2 = this.infoEnemyDistMetricsAt(_destTile, _info);
                if (frontMeleeAvg < 90.0 && dm2.Avg < frontMeleeAvg - 1.25)
                    return true;
            }
        }
        return false;
    },

    // Gen 41: Per-brother execution of the Round 1-2 Opening Terrain Plan ("SEIZE_FORWARD" or "FALLBACK_REAR").
    function findOpeningTerrainTile( _behavior, _actor, _info, _canWait )
    {
        if (_info == null || _info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE")
            return null;
        if (::Time.getRound() > 2 || _info.EngagedBrothers > 0 || _info.StallBroken)
            return null;
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (_behavior.hasNegativeTileEffect(myTile, _actor))
            return null;

        local plan = _info.OpeningPlan;
        local mode = plan.Mode;
        local isShield = ::BGP.hasShield(_actor);
        local isCaster = this.isCasterRole(_actor);
        local isRanged = this.isRangedRole(_actor);
        local isPolearm = (!isShield && !isCaster && !isRanged && _actor.getIdealRange() >= 2);
        local role = isShield ? "tank" : (isCaster ? "caster" : (isRanged ? "ranged" : "dps"));

        local curMetrics = this.infoEnemyDistMetricsAt(myTile, _info);
        if (mode == "SEIZE_FORWARD")
        {
            if (curMetrics.MinMelee <= 2)
                return null;
            if ((isRanged || isCaster) && curMetrics.MinMelee <= 3)
                return null;
            if (!isRanged && !isCaster && this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
                return null;
        }
        else
        {
            // In FALLBACK_REAR, a slow unengaged frontliner (zoc == 0) whose enemies closed to dist 2
            // MUST still be allowed to step 1-2 tiles BACK to rejoin the retreating squad (instead of charging forward alone!).
            if (curMetrics.MinMelee <= 1)
                return null;
            if ((isRanged || isCaster) && curMetrics.MinMelee <= 2)
                return null;
            if (!isRanged && !isCaster && ::Time.getRound() >= 2 && this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
                return null;
        }

        // If already standing on high ground at or above the target elevation, hold it cleanly!
        if (mode == "SEIZE_FORWARD" && myTile.Level >= plan.TargetLvl && myTile.Level > plan.SquadBaseLvl + 0.25)
            return null;
        if (mode == "FALLBACK_REAR" && myTile.Level >= plan.TargetLvl && myTile.Level > plan.SquadBaseLvl + 0.25
            && curMetrics.Avg >= plan.SquadAvgDist + 0.35)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        local reserveFat = 0;
        if (isShield && (_info.EnemyProjectileRanged >= 3.0 || curMetrics.MinMelee <= 5))
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
            {
                reserveAP = sw.getActionPointCost();
                reserveFat = sw.getFatigueCost();
            }
        }
        local maxMoveAP = ::Math.min(ap - reserveAP, isCaster ? 5 : 6);
        // If an archer already has a live shot from myTile, still allow a 1-tile hill climb that keeps enough AP to shoot!
        if (isRanged && maxMoveAP > 3)
        {
            local cheapestShot = 99;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                local sc = s.getActionPointCost();
                if (sc < cheapestShot) cheapestShot = sc;
            }
            if (cheapestShot < 99 && ap - cheapestShot >= 3)
                maxMoveAP = ::Math.min(maxMoveAP, ap - cheapestShot);
        }
        if (maxMoveAP < 2)
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local maxSteps = (mode == "FALLBACK_REAR") ? plan.MaxFallbackSteps : 2;
        if (maxMoveAP < 4) maxSteps = 1;
        local candidates = this.tilesInRange(myTile, 1, maxSteps);

        // Precompute whether any brother already climbed onto elevated ground (for frontline bridging in SEIZE_FORWARD)
        // and whether an unacted 1-tile frontliner stands near the hill (so 2-tile polearms don't steal front-lip tiles).
        local elevatedAllies = [];
        local unactedFrontliners = [];
        local unactedRearAllyBlocking = false;
        local curAdjElevatedAlly = false;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            local bt = bro.getTile();
            local bd = myTile.getDistanceTo(bt);
            local broRng = this.isRangedRole(bro) || this.isCasterRole(bro);
            if (bt.Level > plan.SquadBaseLvl + 0.25)
            {
                local eaAdj = 0;
                for (local d = 0; d < 6; ++d)
                {
                    if (!bt.hasNextTile(d)) continue;
                    local nt = bt.getNextTile(d);
                    if (nt.IsOccupiedByActor && nt.getEntity().isAlive() && nt.getEntity().isAlliedWith(_actor))
                        ++eaAdj;
                }
                elevatedAllies.push({ Bro = bro, Tile = bt, IsRanged = broRng, AdjAllies = eaAdj });
                if (bd <= 1) curAdjElevatedAlly = true;
            }
            if (!broRng && !bro.isTurnDone() && (::BGP.hasShield(bro) || bro.getIdealRange() <= 1))
                unactedFrontliners.push(bt);
            if (mode == "FALLBACK_REAR" && !bro.isTurnDone() && bd <= 2)
            {
                local bm = this.infoEnemyDistMetricsAt(bt, _info);
                if (bm.Avg > curMetrics.Avg + 0.35)
                    unactedRearAllyBlocking = true;
            }
        }

        // Check if any enemy polearm is within 3 tiles (to prevent unshielded melee stepping into R1-R2 polearm range).
        local hasEnemyPolearmNear = false;
        foreach (foe in _info.Enemies)
        {
            if (this.isDangerousMeleeEnemy(foe) && foe.getIdealRange() >= 2 && myTile.getDistanceTo(foe.getTile()) <= 5)
            {
                hasEnemyPolearmNear = true;
                break;
            }
        }

        local bestTile = null;
        local bestScore = 0.0;
        local bestClimbs = false;
        local broCount = _info.Brothers.len();
        local isLWOpen = _actor.getSkills().hasSkill("perk.lone_wolf");
        local mAnchorOpen = (!isRanged && !isCaster && !isLWOpen) ? this.getMeleeFormationAnchor(_actor, _info) : null;
        local curAncDOpen = (mAnchorOpen != null && mAnchorOpen.Tile != null) ? myTile.getDistanceTo(mAnchorOpen.Tile) : 0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;

            local dm = this.infoEnemyDistMetricsAt(dest, _info);
            local deltaFwd = curMetrics.Avg - dm.Avg;
            local climbs = dest.Level > myTile.Level;
            if (mAnchorOpen != null && mAnchorOpen.Count >= 2 && mAnchorOpen.Tile != null)
            {
                local dstAncD = dest.getDistanceTo(mAnchorOpen.Tile);
                if (dstAncD > 4 && dstAncD > curAncDOpen)
                    continue;
            }

            // Count ALL allied brothers nearby (works for tiny 3-bro early-game bands as well as 20-bro armies!).
            local nearAny2 = 0;
            local nearAny3 = 0;
            local adjAllies = 0;
            local adjElevated = 0;
            local adjIsolatedElevated = 0;
            local adjElevatedBackliner = 0;
            local openExits = 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!dest.hasNextTile(d)) continue;
                local nt = dest.getNextTile(d);
                if (nt.IsEmpty && ::Math.abs(nt.Level - dest.Level) <= 1) ++openExits;
                if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - dest.Level) <= 1)
                {
                    local occ = nt.getEntity();
                    if (occ.getID() != _actor.getID() && occ.isAlive() && occ.isAlliedWith(_actor))
                        ++adjAllies;
                }
            }
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID()) continue;
                local bd = dest.getDistanceTo(bro.getTile());
                if (bd <= 2) ++nearAny2;
                if (bd <= 3) ++nearAny3;
            }
            foreach (ea in elevatedAllies)
            {
                local ed = dest.getDistanceTo(ea.Tile);
                if (ed <= 1)
                {
                    ++adjElevated;
                    if (ea.AdjAllies == 0) ++adjIsolatedElevated;
                    if (ea.IsRanged) ++adjElevatedBackliner;
                }
            }
            if ((isRanged || isCaster) && openExits == 0) continue;

            if (mode == "SEIZE_FORWARD")
            {
                // Safety: never walk into enemy melee strike range or uphill traps during opening ridge grab.
                if (isRanged || isCaster)
                {
                    if (!climbs) continue;
                    if (dm.MinMelee < 5) continue;
                    if (dm.Avg < plan.FrontAvgDist - 0.10) continue; // Archers/Mentor never step AHEAD of our melee line!
                }
                else if (isShield)
                {
                    if (dm.MinMelee < 3) continue;
                }
                else
                {
                    local minSafeD = (climbs && dest.Level > dm.NearestLvl && !hasEnemyPolearmNear) ? 3 : 4;
                    if (dm.MinMelee < minSafeD) continue;
                    if (isPolearm && dm.Avg < plan.FrontAvgDist - 0.15)
                    {
                        // Yield front-lip hill tiles to any unacted 1-tile frontliner within 2 tiles of dest so Row-2 polearms stay behind Row 1!
                        local frontClaim = false;
                        foreach (ft in unactedFrontliners)
                            if (ft.getDistanceTo(dest) <= 2) { frontClaim = true; break; }
                        if (frontClaim) continue;
                    }
                }
                local upTrap = this.isUphillMeleeTrap(dest, _actor, _info);
                if (upTrap.IsTrap || upTrap.PolearmTrap) continue;

                // Must either directly climb onto high ground OR (sturdy melee only) bridge up 1 tile to support an ISOLATED elevated climber!
                local isBridge = (!isRanged && !isCaster && !climbs && !curAdjElevatedAlly
                    && (isShield || !this.isFragileMelee(_actor))
                    && dest.Level >= myTile.Level && deltaFwd > 0.35 && adjIsolatedElevated >= 1 && plan.FwdCount >= 2);
                if (!climbs && !isBridge) continue;
                if (climbs && deltaFwd < -0.50 && !isRanged && !isCaster) continue; // Don't retreat when plan is SEIZE_FORWARD.
                if (broCount > 2 && nearAny2 == 0) continue;

                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                    continue;
                if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                    continue;

                local sc = 0.0;
                if (climbs)
                {
                    sc = (dest.Level - myTile.Level) * 34.0
                        + ((dest.ID in plan.FwdTileIDs) ? 16.0 : 4.0)
                        + ::Math.min(2, adjAllies) * 7.0
                        + ::Math.min(2, adjElevated) * 6.0
                        + (deltaFwd > 0.35 ? 8.0 : 0.0)
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.45
                        - cost.ActionPointsRequired * 0.8;
                }
                else
                {
                    // Cohesion bridge: step up 1 tile to anchor flank beside an ally who climbed onto the ridge.
                    sc = 14.0 + ::Math.min(2, adjElevated) * 10.0 + ::Math.min(2, adjAllies) * 6.0
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.35
                        - cost.ActionPointsRequired * 1.0;
                }
                if (this.FeatureSwitches.OpeningSlotMatch)
                    sc += this.openingSlotBiasAt(_actor, dest, _info);
                if (sc > bestScore) { bestScore = sc; bestTile = dest; bestClimbs = climbs; }
            }
            else if (mode == "FALLBACK_REAR")
            {
                // Never step DOWN off high ground or step toward the enemy during rear fallback.
                if (dest.Level < myTile.Level) continue;
                if (deltaFwd > -0.30 && !climbs) continue;
                if (dm.Min < curMetrics.Min) continue; // Never back up into a flanker!
                // Cap retreat depth to rear anchor ridge (or 1-2 tiles behind initial squad line) so company reaches 3-4 hex rear hills in R1-R2 without running to map edge.
                local maxRearAvg = ::Math.maxf(plan.SquadAvgDist + plan.MaxFallbackSteps + 0.85, plan.RearAnchorDist + 0.50);
                if (dm.Avg > (climbs ? (maxRearAvg + 1.0) : maxRearAvg)) continue;
                if (isShield && _actor.getHitpointsPct() > 0.65 && mAnchorOpen != null && mAnchorOpen.MinBacklineFoeDist < 99
                    && dm.Min > curMetrics.Min && dm.Min > mAnchorOpen.MinBacklineFoeDist && adjElevatedBackliner == 0)
                    continue;
                if (broCount > 2 && ((isRanged || isCaster) ? (nearAny3 == 0) : (nearAny2 == 0))) continue;

                if (isRanged || isCaster)
                {
                    // Archers/Casters strongly prioritize climbing onto the rear ridge (or shifting 1 step back with the squad).
                    if (!climbs && myTile.Level > plan.SquadBaseLvl + 0.25) continue;
                }
                else
                {
                    // Melee/Shields step back onto the rear high ground OR onto the cohesive front lip screening elevated archers!
                    if (curMetrics.Avg >= plan.RearAnchorDist - 0.15 && !climbs) continue;
                }

                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                    continue;
                if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                    continue;

                local sc = 0.0;
                if (climbs)
                {
                    sc = (dest.Level - myTile.Level) * 36.0
                        + ((dest.ID in plan.RearTileIDs) ? 14.0 : 6.0)
                        + ::Math.min(2, adjAllies) * 6.0
                        + ::Math.min(2, adjElevated) * 6.0
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.45
                        - cost.ActionPointsRequired * 0.7;
                    if (isRanged || isCaster)
                        sc += 12.0 + ::Math.min(2, openExits) * 2.5;
                    else
                        sc += ::Math.min(2, adjElevatedBackliner) * 8.0;
                }
                else
                {
                    // Cohesive line shift back to match rear ridge (keeps frontliners screening elevated archers instead of stranded downhill!).
                    local backDist = dm.Avg - curMetrics.Avg;
                    sc = 14.0 + ::Math.minf(2.0, backDist) * 7.0
                        + ::Math.min(2, adjElevatedBackliner) * 12.0
                        + ::Math.min(2, adjElevated) * 8.0
                        + ::Math.min(2, adjAllies) * 6.5
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.35
                        - cost.ActionPointsRequired * 0.9;
                }
                if (this.FeatureSwitches.OpeningSlotMatch)
                    sc += this.openingSlotBiasAt(_actor, dest, _info);
                if (sc > bestScore) { bestScore = sc; bestTile = dest; bestClimbs = climbs; }
            }
        }

        if (bestTile != null)
        {
            if (this.FeatureSwitches.OpeningSlotMatch)
            {
                local sp = this.getOpeningSlotPlan(_info);
                if ((_actor.getID() in sp.Assigned) && sp.Assigned[_actor.getID()] == bestTile.ID)
                    ++this.Perf.SlotMatches;
            }
            return { Tile = bestTile, WaitForRear = false, Climbs = bestClimbs, Score = bestClimbs ? 680.0 : 590.0 };
        }

        // Gen 41.2: Refused-Flank Wing Tuck during SEIZE_FORWARD (strictly when HoldLine is active — no enemy ranged superiority or Orc charger rush!):
        // If this brother is a flat-ground front-row wing brother NOT directly adjacent to the forward high-ground shoulder
        // (or protruding as close to the enemy as the hill), tuck 1 tile back/inward behind our high-ground point so enemies
        // funnel straight uphill into our high-ground brothers instead of swarming an exposed flat wing!
        if (mode == "SEIZE_FORWARD" && ::Time.getRound() == 1
            && _info.HoldLine
            && !isRanged && !isCaster && !isPolearm
            && myTile.Level <= plan.SquadBaseLvl + 0.25
            && curMetrics.Avg <= plan.FrontAvgDist + 0.55)
        {
            local minDistToHill = 99;
            foreach (ht in plan.FwdTiles)
            {
                local hd = myTile.getDistanceTo(ht);
                if (hd < minDistToHill) minDistToHill = hd;
            }
            if (minDistToHill >= 2 || curMetrics.Avg <= plan.FwdMinAvgDist + 0.45)
            {
                local tuckCands = this.tilesInRange(myTile, 1, 1);
                local bestTuck = null;
                local bestTuckScore = 0.0;
                foreach (dest in tuckCands)
                {
                    if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
                    if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
                    if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
                    if (dest.Level < myTile.Level) continue;
                    local dm = this.infoEnemyDistMetricsAt(dest, _info);
                    if (dm.Avg <= curMetrics.Avg + 0.35 || dm.Min < curMetrics.Min) continue;
                    if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                    local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                    if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles != 1 || cost.ActionPointsRequired > maxMoveAP)
                        continue;
                    if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                        continue;

                    local adjA = 0;
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!dest.hasNextTile(d)) continue;
                        local nt = dest.getNextTile(d);
                        if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - dest.Level) <= 1)
                        {
                            local occ = nt.getEntity();
                            if (occ.getID() != _actor.getID() && occ.isAlive() && occ.isAlliedWith(_actor))
                                ++adjA;
                        }
                    }
                    if (broCount > 2 && adjA == 0) continue;
                    local destDistToHill = 99;
                    foreach (ht in plan.FwdTiles)
                    {
                        local hd = dest.getDistanceTo(ht);
                        if (hd < destDistToHill) destDistToHill = hd;
                    }
                    local inwardGain = (minDistToHill < 99 && destDistToHill < 99) ? (minDistToHill - destDistToHill) : 0;
                    local sc = 12.0 + (dm.Avg - curMetrics.Avg) * 6.0
                        + inwardGain * 14.0
                        + ::Math.min(3, adjA) * 8.0
                        + (dest.Level - myTile.Level) * 20.0
                        - cost.ActionPointsRequired * 0.8;
                    if (sc > bestTuckScore) { bestTuckScore = sc; bestTuck = dest; }
                }
                if (bestTuck != null)
                    return { Tile = bestTuck, WaitForRear = false, Climbs = false, Score = 585.0 };
            }
        }

        // In FALLBACK_REAR, if a fast Row-1 melee bro is temporarily blocked by an unacted Row-2 ally behind them,
        // wait in Phase 1 so Row 2 vacates onto the rear hill first, then step back cleanly in Phase 2!
        if (mode == "FALLBACK_REAR" && !isRanged && !isCaster && _canWait && ap >= 4
            && unactedRearAllyBlocking && myTile.Level <= plan.SquadBaseLvl + 0.25)
        {
            return { Tile = null, WaitForRear = true, Climbs = false, Score = 565.0 };
        }
        return null;
    },

    // Gen 86.1: Cohesive High-Ground Line Regroup — pull flat-ground brothers protruding ahead of our elevated ridge back onto/beside elevated allies.
    function findHighGroundRegroupTile( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || !("HoldingHighGroundDef" in _info) || !_info.HoldingHighGroundDef)
            return null;
        if (_actor.getCurrentProperties().IsRooted
            || (_info.Enemies.len() == 0 && (!("ObsEnemyTiles" in _info) || _info.ObsEnemyTiles.len() == 0)))
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (myTile.Level >= _info.SquadMinLvl + 1)
            return null;

        local elevTiles = [];
        local elevDistSum = 0.0;
        local curDistToElev = 99;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            local bt = bro.getTile();
            if (bt.Level >= _info.SquadMinLvl + 1)
            {
                elevTiles.push(bt);
                elevDistSum += this.infoEnemyDistMetricsAt(bt, _info).Avg;
                local de = myTile.getDistanceTo(bt);
                if (de < curDistToElev) curDistToElev = de;
            }
        }
        if (elevTiles.len() == 0)
            return null;
        local elevAvgEnemyDist = elevDistSum / elevTiles.len().tofloat();
        local myMetrics = this.infoEnemyDistMetricsAt(myTile, _info);
        if (myMetrics.Avg >= elevAvgEnemyDist - 0.50 && curDistToElev < 2)
            return null;
        // Never interrupt a non-protruding same-turn strike (though isBadOpeningProtrusionOrDescent blocks flat protrusions).
        local isCaster = this.isCasterRole(_actor);
        local isRanged = this.isRangedRole(_actor);
        if (!isCaster && !isRanged && _info.Enemies.len() > 0)
        {
            local sp = this.findSameTurnStrikePlan(_actor, _info.Enemies);
            if (sp != null && !this.isBadOpeningProtrusionOrDescent(_actor, sp.Tile, sp.Enemy, _info))
                return null;
        }

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = (isCaster && ::Time.getRound() == 1 && ap >= 8) ? 4 : 0;
        local maxMoveAP = ::Math.min(ap - reserveAP, 6);
        if (maxMoveAP < 2)
            return null;
        local maxSteps = maxMoveAP >= 4 ? 2 : 1;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (dest.Level < myTile.Level) continue;

            local climbs = dest.Level >= _info.SquadMinLvl + 1;
            local dm = this.infoEnemyDistMetricsAt(dest, _info);
            local newDistToElev = 99;
            foreach (et in elevTiles)
            {
                local de = dest.getDistanceTo(et);
                if (de < newDistToElev) newDistToElev = de;
            }
            if (!climbs && !(newDistToElev < curDistToElev && dm.Avg > myMetrics.Avg + 0.25 && dm.Min >= myMetrics.Min))
                continue;
            if (climbs && dm.Min < myMetrics.Min && dm.Min <= 2)
                continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                continue;

            local adjElev = 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!dest.hasNextTile(d)) continue;
                local nt = dest.getNextTile(d);
                if (nt.IsOccupiedByActor && nt.Level >= _info.SquadMinLvl + 1 && nt.getEntity().isAlliedWith(_actor))
                    ++adjElev;
            }
            local sc = (climbs ? 42.0 : 14.0)
                + (curDistToElev - newDistToElev) * 12.0
                + ::Math.minf(2.5, ::Math.maxf(0.0, dm.Avg - myMetrics.Avg)) * 6.0
                + ::Math.min(2, adjElev) * 8.0
                - cost.ActionPointsRequired * 0.8;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        if (bestTile != null)
            return { Tile = bestTile, Score = 552.0 };
        return null;
    },

    // High-ground front-crest shield anchor: while HoldingHighGroundDef is active, let an elevated Shieldbearer
    // step 1-2 tiles onto the front edge of the high ground (strictly dest.Level >= SquadMinLvl + 1 && dest.Level >= myTile.Level)
    // in front of elevated non-shielded/ranged allies so shields hold the ridge crest rather than stepping downhill.
    function findHighGroundCrestShieldTile( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || !("HoldingHighGroundDef" in _info) || !_info.HoldingHighGroundDef)
            return null;
        if (!::BGP.hasShield(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        if (_info.Enemies.len() == 0 && (!("ObsEnemyTiles" in _info) || _info.ObsEnemyTiles.len() == 0))
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (myTile.Level < _info.SquadMinLvl + 1)
            return null;

        local myMetrics = this.infoEnemyDistMetricsAt(myTile, _info);
        local exposedVips = [];
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (::BGP.hasShield(bro) && !this.isRangedRole(bro) && !this.isCasterRole(bro)) continue;
            local bt = bro.getTile();
            if (bt.Level < _info.SquadMinLvl + 1) continue;
            if (myTile.getDistanceTo(bt) > 3) continue;
            local bm = this.infoEnemyDistMetricsAt(bt, _info);
            if (bm.Min <= myMetrics.Min + 0.5 || bm.Avg <= myMetrics.Avg + 0.35)
                exposedVips.push({ Tile = bt, Metrics = bm, Ranged = (this.isRangedRole(bro) || this.isCasterRole(bro)) });
        }
        if (exposedVips.len() == 0)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local maxMoveAP = ::Math.min(4, ap >= 6 ? ap - 2 : ap);
        if (maxMoveAP < 2)
            return null;
        local maxSteps = maxMoveAP >= 4 ? 2 : 1;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (dest.Level < _info.SquadMinLvl + 1 || dest.Level < myTile.Level) continue;

            local dm = this.infoEnemyDistMetricsAt(dest, _info);
            if (dm.Min < 3) continue;
            local screened = 0.0;
            foreach (vp in exposedVips)
            {
                if (dest.getDistanceTo(vp.Tile) <= 2 && dm.Avg < vp.Metrics.Avg - 0.25)
                    screened += vp.Ranged ? 18.0 : 12.0;
            }
            if (screened <= 0.0) continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                continue;

            local sc = screened + (dest.Level - myTile.Level) * 14.0 + ::Math.maxf(0.0, myMetrics.Avg - dm.Avg) * 6.0 - cost.ActionPointsRequired * 0.8;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        if (bestTile != null)
            return { Tile = bestTile, Score = 588.0 };
        return null;
    },

    // Gen 43 + Gen 70 (P1v2): Round-1 Phase-1 Ranged-Bait Doctrine.
    // Under G70R1ShieldBait, triggers whenever enemy ranged >= 2.0 and >= player ranged (outside FALLBACK_REAR),
    // counting both Phase-1 and waited Phase-2 enemy shooters; Shieldbearers step 1-2 safe hexes into VIP arrow-screen
    // lanes then Wait (raising Shieldwall in Phase 2), while unshielded melee Wait when enemy ranged >= 4.0 and not HoldLine.
    function isRangedBaitPhase1Active( _info, _actor )
    {
        if (_info == null || _actor == null || ::Time.getRound() != 1)
            return false;
        if (_info.IsCrushing || _info.EngagedBrothers > 0 || _info.StallBroken || _info.EnemyMiasmaPriests > 0)
            return false;
        if (_actor.getActionPoints() < 4 || !::Tactical.TurnSequenceBar.canEntityWait(_actor))
            return false;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;
        if (this.nearestDangerousMeleeDistAt(myTile, _info.Enemies) <= 3)
            return false;
        if (this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return false;

        if (this.FeatureSwitches.G70R1ShieldBait)
        {
            if (("HoldingHighGroundDef" in _info) && _info.HoldingHighGroundDef)
                return false;
            if (_info.OpeningPlan != null && _info.OpeningPlan.Mode == "FALLBACK_REAR")
                return false;
            if (_info.EnemyProjectileRanged < 2.0 || _info.EnemyProjectileRanged < _info.PlayerProjectileRanged)
                return false;
            local _t0 = ::Time.getExactTime();
            local closeChg = this.countLocalUnengagedChargers(_actor, _info.Enemies, 6);
            local tbG70 = this.inspectTurnBar(_actor, _info);
            local unactedShooters = 0;
            foreach (foe in tbG70.Phase1Enemies)
            {
                if (foe.isArmedWithRangedWeapon() && this.hasUsableRangedAmmo(foe, foe.getMainhandItem()))
                    ++unactedShooters;
            }
            foreach (foe in tbG70.PreSlotWaitEnemies)
            {
                if (foe.isArmedWithRangedWeapon() && this.hasUsableRangedAmmo(foe, foe.getMainhandItem()))
                    ++unactedShooters;
            }
            local activeRes = false;
            if (!_info.HoldLine && closeChg < 3)
            {
                if (::BGP.hasShield(_actor))
                    activeRes = (unactedShooters > 0 || _info.EnemyProjectileRanged >= 4.0);
                else
                    activeRes = (unactedShooters > 0 && _info.EnemyProjectileRanged >= 4.0);
            }
            else if (_info.HoldLine && closeChg < 2)
            {
                if (::BGP.hasShield(_actor))
                    activeRes = (unactedShooters > 0 || _info.EnemyProjectileRanged >= 4.0);
            }
            this.addStepNetElapsed(_actor, _t0);
            return activeRes;
        }

        if (_info.HoldLine || _info.EnemyChargers >= 3)
            return false;
        if (_info.EnemyProjectileRanged < 4.0 || _info.EnemyProjectileRanged <= _info.PlayerProjectileRanged + 2.0)
            return false;
        local tb = this.inspectTurnBar(_actor, _info);
        return tb.Phase1Shooters > 0;
    },

    // Controlled 1-2 tile forward bait step for Shieldbearers in Round 1 Phase 1 (spending <= 4 AP, keeping >= 4 AP
    // so after Waiting in Phase 1 they can raise Shieldwall or advance with the melee wave in Phase 2).
    function findRangedBaitStepTile( _behavior, _actor, _info )
    {
        if (!::BGP.hasShield(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local useG70 = this.FeatureSwitches.G70R1ShieldBait;
        if (useG70 && this.isStepOverBudget65(_actor))
            return null;
        local _t0 = useG70 ? ::Time.getExactTime() : 0.0;
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local curMetrics = this.infoEnemyDistMetricsAt(myTile, _info);
        local minAllowCur = useG70 ? 4 : 5;
        if (curMetrics.MinMelee < minAllowCur)
        {
            if (useG70) this.addStepNetElapsed(_actor, _t0);
            return null;
        }
        local maxSteps = (useG70 && (_info.HoldLine || curMetrics.MinMelee <= 4)) ? 1 : 2;
        local maxMoveAP = ::Math.min(maxSteps == 1 ? 2 : 4, ap - 4);
        if (maxMoveAP < 2)
        {
            if (useG70) this.addStepNetElapsed(_actor, _t0);
            return null;
        }
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();

        local nearShTile = null;
        local screenVips = [];
        local minSafeMD = 3;
        if (useG70)
        {
            local bestShD = 99;
            local hasFastChg = false;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = myTile.getDistanceTo(ft);
                if (foe.isArmedWithRangedWeapon() && this.hasUsableRangedAmmo(foe, foe.getMainhandItem()))
                {
                    if (d < bestShD) { bestShD = d; nearShTile = ft; }
                }
                else if (d <= 7)
                {
                    local isWolf = false;
                    try { isWolf = foe.ClassName.find("wolfrider") != null; } catch (e) {}
                    if (isWolf || foe.getSkills().hasSkill("actives.charge"))
                        hasFastChg = true;
                }
            }
            if (hasFastChg)
                minSafeMD = 4;
            if (nearShTile != null)
            {
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID()) continue;
                    if (this.isCasterRole(bro) || this.isRangedRole(bro) || !::BGP.hasShield(bro))
                        screenVips.push(bro);
                }
            }
        }

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local scoredCands = [];

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (dest.Level < myTile.Level) continue;
            local dm = this.enemyDistMetricsAt(dest, _info.Enemies);
            if (dm.MinMelee < minSafeMD) continue;
            if (dm.Avg >= curMetrics.Avg - 0.35 && dest.Level <= myTile.Level) continue;
            local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphill.IsTrap || uphill.PolearmTrap) continue;

            local estSteps = myTile.getDistanceTo(dest);
            if (estSteps > maxSteps) continue;
            local estAP = estSteps * 2 + ::Math.max(0, dest.Level - myTile.Level);
            if (estAP > maxMoveAP) continue;

            local adjSh = 0;
            for (local dS = 0; dS < 6; ++dS)
            {
                if (!dest.hasNextTile(dS)) continue;
                local ntS = dest.getNextTile(dS);
                if (ntS.IsOccupiedByActor && ::Math.abs(ntS.Level - dest.Level) <= 1)
                {
                    local occS = ntS.getEntity();
                    if (occS != null && !::MSU.isNull(occS) && occS.getID() != _actor.getID() && occS.isAlive() && occS.isAlliedWith(_actor) && ::BGP.hasShield(occS))
                        ++adjSh;
                }
            }
            local fwdGain = curMetrics.Avg - dm.Avg;
            local scrB = 0.0;
            if (useG70 && nearShTile != null && screenVips.len() > 0)
            {
                local dtSh = dest.getDistanceTo(nearShTile);
                foreach (vp in screenVips)
                {
                    local vpt = vp.getTile();
                    if (dest.getDistanceTo(vpt) <= 3 && dtSh < vpt.getDistanceTo(nearShTile))
                        scrB += this.isCasterRole(vp) ? 14.0 : 4.0;
                }
                if (scrB > 20.0) scrB = 20.0;
            }
            local sc = fwdGain * 14.0
                + (estSteps == 2 ? 8.0 : 2.0)
                + (dest.Level - myTile.Level) * 24.0
                + ::Math.min(2, adjSh) * 7.0
                + (useG70 ? scrB : (this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "tank") * 0.45))
                - estAP * 0.4;
            if (sc > 0.0)
                scoredCands.push({ Tile = dest, Score = sc });
        }
        local bestTile = null;
        if (scoredCands.len() > 0)
        {
            scoredCands.sort(@(a, b) b.Score <=> a.Score);
            local lim = ::Math.min(3, scoredCands.len());
            for (local ci = 0; ci < lim; ++ci)
            {
                local candT = scoredCands[ci].Tile;
                if (!navigator.findPath(myTile, candT, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                if (cost.IsComplete && cost.End != null && cost.End.ID == candT.ID && cost.Tiles <= maxSteps && cost.ActionPointsRequired <= maxMoveAP)
                {
                    bestTile = candT;
                    break;
                }
            }
        }
        if (useG70)
            this.addStepNetElapsed(_actor, _t0);
        return bestTile;
    },

    // Gen 70 (P6v3) + Gen 86.1: Flat-ground Round-1 squad-wide 2-tile retreat kite.
    // Disabled when online Plan B is active (avoid Plan A/B tug-of-war); when offline, latched strictly ONCE at Round-1 start
    // so mid-round fog reveals can NEVER flip retreat ON halfway through Round 1!
    function isFlatRetreatKiteR1Active( _info )
    {
        local state = this.battleState();
        if (this.Rollout.ServerOnline)
        {
            state.FlatRetreatR1Latched = false;
            state.FlatRetreatR1Decided = true;
            return false;
        }
        if (!this.FeatureSwitches.G70FlatRetreatKite || _info == null || ::Time.getRound() != 1)
        {
            state.FlatRetreatR1Latched = false;
            return false;
        }
        if (_info.EngagedBrothers > 0 || _info.EnemyMiasmaPriests > 0 || _info.EnemyChargers >= 3
            || this.hasBacklineBreach(_info) || _info.IsCrushing || _info.ActiveEnemies <= 0 || !_info.NoEnemyRanged)
        {
            state.FlatRetreatR1Latched = false;
            return false;
        }
        // Strictly forbid flipping from false -> true mid-Round-1 once initial R1 evaluation was made!
        if (state.FlatRetreatR1Decided)
            return state.FlatRetreatR1Latched;

        state.FlatRetreatR1Decided = true;
        state.FlatRetreatR1Latched = false;
        if (_info.HeavyFogUnknown || _info.HasUndiscovered)
            return false;
        if (_info.OpeningPlan != null && _info.OpeningPlan.Mode != "NONE")
            return false;
        if (_info.Brothers.len() < 3 || _info.FrontlineMinDist <= 2)
            return false;

        local eXSum = 0.0;
        local eCnt = 0;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (foe.getSkills().hasSkill("actives.raise_undead"))
                return false;
            eXSum += foe.getTile().SquareCoords.X.tofloat();
            ++eCnt;
        }
        if (eCnt <= 0)
            return false;

        local bXSum = 0.0;
        foreach (bro in _info.Brothers)
            bXSum += bro.getTile().SquareCoords.X.tofloat();
        local avgEX = eXSum / eCnt.tofloat();
        local avgBX = bXSum / _info.Brothers.len().tofloat();
        local mapW = ::Tactical.getMapSize().X;
        if (avgEX > avgBX)
        {
            if (avgBX < 4.0) return false;
        }
        else
        {
            if (avgBX > mapW - 5.0) return false;
        }
        state.FlatRetreatR1Latched = true;
        return true;
    },

    // Compute R1 flat-ground retreat step (or ShootFirst=true for ranged units with ap >= shootAP + 4).
    // Mentor preserves Unleash(3) + FreeSummon(4) = 7 AP when both needed (1-tile retreat), else retreats 2 tiles keeping 4 AP Summon!
    function findFlatRetreatKitePlan( _behavior, _actor, _info )
    {
        if (!this.FeatureSwitches.G70FlatRetreatKite || _actor == null || _info == null)
            return null;
        if (this.isStepOverBudget65(_actor))
            return null;
        if (_actor.getFaction() != ::Const.Faction.Player || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (!this.isFlatRetreatKiteR1Active(_info))
            return null;

        local _t0 = ::Time.getExactTime();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFlags().has("undead") ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
        local isCaster = this.isCasterRole(_actor);
        local isRanged = this.isRangedRole(_actor);

        // 1. Ranged unit with enough AP to shoot AND still retreat 2 tiles (`ap >= shootAP + 4`): yield so AttackBow shoots first!
        if (isRanged && _actor.isArmedWithRangedWeapon())
        {
            local mainW = _actor.getMainhandItem();
            local loadedOk = true;
            if (mainW != null)
            {
                try { if ("isLoaded" in mainW && !mainW.isLoaded()) loadedOk = false; } catch (e) {}
            }
            if (loadedOk && mainW != null && this.hasUsableRangedAmmo(_actor, mainW))
            {
                local canShootThenRet = false;
                foreach (sk in _actor.getSkills().m.Skills)
                {
                    if (!sk.isAttack() || !sk.isRanged() || sk.isHidden() || !sk.isUsable() || !sk.isAffordable())
                        continue;
                    if (ap < sk.getActionPointCost() + 4 || availFat < sk.getFatigueCost() + 8)
                        continue;
                    local minR = sk.getMinRange();
                    local maxR = sk.getMaxRange();
                    foreach (foe in _info.Enemies)
                    {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        if (foe.getFlags().has("ghost") || foe.ClassName == "ghost" || foe.ClassName == "rf_banshee") continue;
                        local ft = foe.getTile();
                        local dE = myTile.getDistanceTo(ft);
                        if (dE < minR || dE > maxR + ::Math.max(0, myTile.Level - ft.Level)) continue;
                        local okUse = false;
                        try { okUse = sk.isUsableOn(ft, myTile); } catch (e2) { okUse = false; }
                        if (okUse)
                        {
                            canShootThenRet = true;
                            break;
                        }
                    }
                    if (canShootThenRet) break;
                }
                if (canShootThenRet)
                {
                    this.addStepNetElapsed(_actor, _t0);
                    return { ShootFirst = true, WaitForRear = false, Tile = null };
                }
            }
        }

        // 2. Retreat step AP/Fatigue budget:
        //    - Melee non-caster/non-ranged allow up to 6 AP for 2 tiles so 3-AP tundra/snow/brush never strands individual brothers!
        //    - Mentor strictly reserves Unleash + Free Summon AP.
        local maxMoveAP = (isRanged || isCaster) ? ::Math.min(4, ap) : ::Math.min(6, ap);
        local maxSteps = 2;
        if (isCaster)
        {
            local needUnl = false;
            try {
                if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isChief(_actor))
                {
                    local unlSk = _actor.getSkills().getSkillByID("actives.unleash_companion");
                    local pet = ::PaleSovereign.mainPet();
                    needUnl = unlSk != null && !unlSk.isHidden() && unlSk.isUsable() && unlSk.isAffordable()
                        && pet != null && ::Autopilot.conf("paleAutoChampion") && !::PaleSovereign.isDeployed(pet);
                }
            } catch (e3) {}
            local totalFree = 0;
            foreach (sid in ["actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
            {
                local sSk = _actor.getSkills().getSkillByID(sid);
                if (sSk != null && !sSk.isHidden())
                {
                    try { totalFree += ::Math.max(0, sSk.getFreeUses() - sSk.m.FreeUsed); } catch (e4) {}
                }
            }
            local hasFreeSum = totalFree > 0;
            local reqCastAP = (needUnl ? 3 : 0) + (hasFreeSum ? 4 : 0);
            maxMoveAP = ::Math.min(6, ap - reqCastAP);
            maxSteps = maxMoveAP >= 4 ? 2 : 1;
            local fatRes = hasFreeSum ? 22 : 10;
            availFat = ::Math.max(0, availFat - fatRes);
        }

        if (maxMoveAP < 2 || availFat < 4)
        {
            this.addStepNetElapsed(_actor, _t0);
            return null;
        }

        local curMetrics = this.infoEnemyDistMetricsAt(myTile, _info);
        // Never allow melee frontliners to retreat strictly BEHIND an already-turn-done Caster/Ranged VIP (leaving them exposed in front!).
        // Also detect whether an unacted rear ally is temporarily blocking our retreat path.
        local maxDoneVipAvg = 999.0;
        local unactedRearBlocking = false;
        if (!isCaster && !isRanged)
        {
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID()) continue;
                local bt = bro.getTile();
                if ((this.isCasterRole(bro) || this.isRangedRole(bro)) && bro.isTurnDone())
                {
                    local vm = this.enemyDistMetricsAt(bt, _info.Enemies);
                    if (vm.Avg < maxDoneVipAvg) maxDoneVipAvg = vm.Avg;
                }
                if (!bro.isTurnDone() && myTile.getDistanceTo(bt) <= 2)
                {
                    local bm = this.enemyDistMetricsAt(bt, _info.Enemies);
                    if (bm.Avg > curMetrics.Avg + 0.35)
                        unactedRearBlocking = true;
                }
            }
        }

        local mapW = ::Tactical.getMapSize().X;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local scoredCands = [];

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (dest.Level < myTile.Level) continue;
            local dx = dest.SquareCoords.X;
            if (dx <= 0 || dx >= mapW - 1) continue;
            local estSteps = myTile.getDistanceTo(dest);
            if (estSteps > maxSteps) continue;

            local dm = this.enemyDistMetricsAt(dest, _info.Enemies);
            local gainD = dm.Avg - curMetrics.Avg;
            local minGain = (estSteps == 1) ? 0.55 : 0.85;
            if (gainD < minGain || dm.Min < curMetrics.Min)
                continue;
            if (!isCaster && !isRanged && maxDoneVipAvg < 900.0 && dm.Avg > maxDoneVipAvg + 0.35)
                continue;

            if (isCaster)
            {
                local emptyAdj = 0;
                for (local d0 = 0; d0 < 6; ++d0)
                {
                    if (!dest.hasNextTile(d0)) continue;
                    local nt0 = dest.getNextTile(d0);
                    if (nt0.IsEmpty && ::Math.abs(nt0.Level - dest.Level) <= 1)
                        ++emptyAdj;
                }
                if (emptyAdj < 2) continue;
            }

            local adjAl = 0;
            for (local d1 = 0; d1 < 6; ++d1)
            {
                if (!dest.hasNextTile(d1)) continue;
                local nt1 = dest.getNextTile(d1);
                if (nt1.IsOccupiedByActor)
                {
                    local occ = nt1.getEntity();
                    if (occ != null && !::MSU.isNull(occ) && occ.getID() != _actor.getID() && occ.isAlive() && occ.isAlliedWith(_actor))
                        ++adjAl;
                }
            }
            local destStepAP = this.stepMoveCostO1(_actor, myTile, dest).AP;
            local estAP = (estSteps == 1) ? destStepAP : (destStepAP * estSteps);
            if (estAP > maxMoveAP + 1) continue;
            local sc = gainD * 18.0
                + (dest.Level - myTile.Level) * 16.0
                + ::Math.min(2, adjAl) * 4.0
                - ::Math.abs(dest.SquareCoords.Y - myTile.SquareCoords.Y) * 1.2
                - estAP * 0.4;
            if (sc > 0.0)
                scoredCands.push({ Tile = dest, Score = sc });
        }
        local bestTile = null;
        if (scoredCands.len() > 0)
        {
            scoredCands.sort(@(a, b) b.Score <=> a.Score);
            local lim = ::Math.min(8, scoredCands.len());
            for (local ci = 0; ci < lim; ++ci)
            {
                local candT = scoredCands[ci].Tile;
                if (!navigator.findPath(myTile, candT, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                if (cost.IsComplete && cost.End != null && cost.End.ID == candT.ID && cost.Tiles <= maxSteps && cost.ActionPointsRequired <= maxMoveAP)
                {
                    bestTile = candT;
                    break;
                }
            }
        }
        this.addStepNetElapsed(_actor, _t0);
        if (bestTile != null)
            return { ShootFirst = false, WaitForRear = false, Tile = bestTile };
        if (unactedRearBlocking && ::Tactical.TurnSequenceBar.canEntityWait(_actor))
            return { ShootFirst = false, WaitForRear = true, Tile = null };
        return null;
    },

    // Proactive terrain repositioning when holding/waiting (climb high ground within 1-2 tiles, leave Swamp/bad terrain,
    // or anchor beside chokepoints/shieldbearers instead of sitting idle on poor ground).
    // Gen 44 + Gen 63 (#11): Check whether a ranged actor currently has ANY worthwhile (>= 20% hit, non-ghost) usable & affordable shot from their current tile,
    // so 5%-hitchance Geists/Banshees or heavily obstructed Shieldwall skeletons never trap archers/crossbows in place!
    function hasRangedShotAvailable( _actor, _enemies )
    {
        if (_actor == null || _enemies == null || _enemies.len() == 0)
            return false;
        local myTile = _actor.getTile();
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
            local minR = s.getMinRange();
            local maxR = s.getMaxRange();
            foreach (foe in _enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                if (foe.getFlags().has("ghost") || foe.ClassName == "ghost" || foe.ClassName == "rf_banshee") continue;
                local ft = foe.getTile();
                local d = myTile.getDistanceTo(ft);
                if (d < minR || d > maxR || !s.isUsableOn(ft, myTile)) continue;
                return true;
            }
        }
        return false;
    },

    // Gen 65 (#2): Soft-Biased Opening Team Slot Assignment (`<= 16 x 6`, Greedy + 1-pass 2-opt swap + Mentor summon hex reservation).
    function getOpeningSlotPlan( _info )
    {
        local emptyPlan = { Assigned = {}, OwnerOfTile = {}, ReservedSummon = {}, BridgeTiles = {} };
        if (!this.FeatureSwitches.OpeningSlotMatch || _info == null || ::Time.getRound() > 2)
            return emptyPlan;
        local hasObsSlot = ("ObsEnemyTiles" in _info) && _info.ObsEnemyTiles != null && _info.ObsEnemyTiles.len() > 0;
        if (_info.EngagedBrothers > 0 || (_info.Enemies.len() == 0 && !hasObsSlot) || _info.Brothers.len() == 0)
            return emptyPlan;
        local minOpenED = 99;
        // Gen 72 Perf + Gen 86.2 ObsEnemies fallback: Pre-extract non-fleeing enemy tiles & IsDmgMelee once per call, and memoize enemyDistMetricsAt by tile ID.
        local enData = [];
        if (_info.Enemies.len() > 0)
        {
            foreach (e0 in _info.Enemies)
            {
                if (e0.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                enData.push({ Tile = e0.getTile(), IsDmgMelee = F.isDangerousMeleeEnemy(e0) });
            }
        }
        else if (hasObsSlot)
        {
            foreach (oe0 in _info.ObsEnemyTiles)
            {
                if (oe0.Tile != null)
                    enData.push({ Tile = oe0.Tile, IsDmgMelee = oe0.IsDangerousMelee });
            }
        }
        local enCnt = enData.len();
        if (enCnt == 0)
            return emptyPlan;
        foreach (bro in _info.Brothers)
        {
            local bt0 = bro.getTile();
            foreach (ed0 in enData)
            {
                local d0 = bt0.getDistanceTo(ed0.Tile);
                if (d0 < minOpenED) minOpenED = d0;
            }
        }
        if (minOpenED > 11 && _info.Enemies.len() > 0)
            return emptyPlan;
        local skelCntS = 0;
        local hasEtChamp = false;
        foreach (e in _info.Enemies) if (e.getFlags().has("skeleton")) ++skelCntS;
        foreach (bro in _info.Brothers) if (bro.getSkills().hasSkill("perk.bgp_pale_champion")) { hasEtChamp = true; break; }
        if (hasEtChamp && _info.Enemies.len() > 0 && skelCntS * 2 >= _info.Enemies.len())
            return emptyPlan;

        local state = this.battleState();
        local rnd = ::Time.getRound();
        local sKey = rnd + ":" + _info.Enemies.len() + ":" + _info.FogDiscovered + ":" + _info.Brothers.len();
        if (state.SlotPlanRound == rnd && state.SlotPlan != null && ("Key" in state.SlotPlan) && state.SlotPlan.Key == sKey)
            return state.SlotPlan;

        local t0 = ::Time.getExactTime();
        local reservedSummon = {};
        local chief = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chief = bro; break; }
        if (chief == null)
            return emptyPlan;
        if (chief != null)
        {
            local hotTile = null;
            local hotD = 999;
            local cTile = chief.getTile();
            foreach (edH in enData)
            {
                local d = cTile.getDistanceTo(edH.Tile);
                if (d < hotD) { hotD = d; hotTile = edH.Tile; }
            }
            if (hotTile != null)
            {
                local cNbs = [];
                for (local dn = 0; dn < 6; ++dn)
                {
                    if (!cTile.hasNextTile(dn)) continue;
                    local nb = cTile.getNextTile(dn);
                    if (nb.IsEmpty && ::Math.abs(nb.Level - cTile.Level) <= 1)
                        cNbs.push({ ID = nb.ID, Sc = nb.getDistanceTo(hotTile) - nb.Level * 0.5 });
                }
                cNbs.sort(@(a, b) a.Sc <=> b.Sc);
                for (local k = 0; k < ::Math.min(2, cNbs.len()); ++k)
                    reservedSummon[cNbs[k].ID] <- true;
            }
        }

        local baseLvl = (_info.OpeningPlan != null) ? _info.OpeningPlan.SquadBaseLvl : 0.0;
        local frontAvg = (_info.OpeningPlan != null && _info.OpeningPlan.FrontAvgDist < 90.0) ? _info.OpeningPlan.FrontAvgDist : 8.0;
        local mode = (_info.OpeningPlan != null) ? _info.OpeningPlan.Mode : "NONE";

        local nonCasters = [];
        foreach (bro in _info.Brothers)
        {
            if (this.isCasterRole(bro)) continue;
            local prio = this.isRangedRole(bro) ? 0 : (::BGP.hasShield(bro) ? 1 : (bro.getIdealRange() >= 2 ? 2 : 3));
            nonCasters.push({ Bro = bro, Prio = prio });
            if (nonCasters.len() >= 16) break;
        }
        nonCasters.sort(@(a, b) a.Prio <=> b.Prio);

        local candMap = {};
        local utilLookup = {};
        local dmCache = {};
        local getDM = function( _t ) {
            local tid = _t.ID;
            if (tid in dmCache)
                return dmCache[tid];
            local sum = 0.0;
            local minD = 99;
            local minMeleeD = 99;
            local nearestFoeLvl = _t.Level;
            foreach (ed in enData)
            {
                local ft = ed.Tile;
                local d = _t.getDistanceTo(ft);
                sum += d;
                if (d < minD) { minD = d; nearestFoeLvl = ft.Level; }
                if (ed.IsDmgMelee && d < minMeleeD)
                    minMeleeD = d;
            }
            local res = {
                Avg = enCnt > 0 ? (sum / enCnt) : 99.0,
                Min = minD,
                MinMelee = minMeleeD,
                NearestLvl = nearestFoeLvl
            };
            dmCache[tid] <- res;
            return res;
        };
        foreach (entry in nonCasters)
        {
            local br = entry.Bro;
            local bid = br.getID();
            local bt = br.getTile();
            local isRng = this.isRangedRole(br);
            local isSh = ::BGP.hasShield(br);
            local isPole = !isSh && br.getIdealRange() >= 2;
            local isLWSlot = br.getSkills().hasSkill("perk.lone_wolf");
            local mAncSlot = (!isRng && !isLWSlot) ? this.getMeleeFormationAnchor(br, _info) : null;
            local curAncDSlot = (mAncSlot != null && mAncSlot.Tile != null) ? bt.getDistanceTo(mAncSlot.Tile) : 0;

            local evalU = function( _t, _steps ) {
                local dm = getDM(_t);
                local uSc = 0.0;
                if (_t.IsBadTerrain) uSc -= 18.0;
                if (_t.ID in reservedSummon) uSc -= 24.0;
                if (mAncSlot != null && mAncSlot.Count >= 2 && mAncSlot.Tile != null)
                {
                    local dstAncS = _t.getDistanceTo(mAncSlot.Tile);
                    if (dstAncS > 4 && dstAncS > curAncDSlot)
                        uSc -= 30.0;
                }
                local lvlGain = ::Math.maxf(0.0, _t.Level - baseLvl);
                if (isRng)
                {
                    uSc += lvlGain * 38.0;
                    if (dm.MinMelee < 4) uSc -= 25.0;
                    else if (dm.MinMelee >= 5 && dm.MinMelee <= 8) uSc += 8.0;
                    if (dm.Avg < frontAvg - 0.15) uSc -= 22.0;
                }
                else if (isSh)
                {
                    uSc += lvlGain * 26.0;
                    if (mode == "SEIZE_FORWARD" && _info.OpeningPlan != null && (_t.ID in _info.OpeningPlan.FwdTileIDs)) uSc += 14.0;
                    else if (mode == "FALLBACK_REAR" && _info.OpeningPlan != null && (_t.ID in _info.OpeningPlan.RearTileIDs)) uSc += 10.0;
                }
                else if (isPole)
                {
                    uSc += lvlGain * 23.0;
                    if (dm.Avg < frontAvg - 0.10) uSc -= 14.0;
                }
                else
                {
                    uSc += lvlGain * 22.0;
                    if (dm.MinMelee < 3) uSc -= 18.0;
                }
                return uSc - _steps * 1.4;
            };

            local stayU = evalU(bt, 0);
            utilLookup[bid + ":" + bt.ID] <- stayU;
            local rawC = [];
            foreach (ct in this.tilesInRange(bt, 1, isRng ? 1 : 2))
            {
                if (!ct.IsEmpty || ct.ID == bt.ID) continue;
                if (ct.getZoneOfControlCountOtherThan(br.getAlliedFactions()) > 0) continue;
                local dBt = bt.getDistanceTo(ct);
                if (dBt == 1 && ::Math.abs(ct.Level - bt.Level) > br.getMaxTraversibleLevels()) continue;
                local uVal = evalU(ct, dBt);
                if (uVal > stayU + 3.0)
                    rawC.push({ Tile = ct, ID = ct.ID, U = uVal });
            }
            rawC.sort(@(a, b) b.U <=> a.U);
            if (rawC.len() > 5) rawC.resize(5);
            rawC.push({ Tile = bt, ID = bt.ID, U = stayU });
            foreach (rc in rawC)
                utilLookup[bid + ":" + rc.ID] <- rc.U;
            candMap[bid] <- rawC;
        }

        local assigned = {};
        local assignedTileObj = {};
        local taken = {};
        foreach (entry in nonCasters)
        {
            local br = entry.Bro;
            local bid = br.getID();
            local bt = br.getTile();
            local chosenT = bt;
            foreach (rc in candMap[bid])
            {
                if (rc.ID == bt.ID || !(rc.ID in taken))
                {
                    chosenT = rc.Tile;
                    break;
                }
            }
            assigned[bid] <- chosenT.ID;
            assignedTileObj[bid] <- chosenT;
            if (chosenT.ID != bt.ID)
                taken[chosenT.ID] <- true;
        }

        local nNC = nonCasters.len();
        for (local i = 0; i < nNC; ++i)
        {
            local u1 = nonCasters[i].Bro.getID();
            local t1 = assigned[u1];
            for (local j = i + 1; j < nNC; ++j)
            {
                local u2 = nonCasters[j].Bro.getID();
                local t2 = assigned[u2];
                if (t1 == t2) continue;
                local k12 = u1 + ":" + t2;
                local k21 = u2 + ":" + t1;
                if ((k12 in utilLookup) && (k21 in utilLookup))
                {
                    local curS = utilLookup[u1 + ":" + t1] + utilLookup[u2 + ":" + t2];
                    local swpS = utilLookup[k12] + utilLookup[k21];
                    if (swpS > curS + 1.0)
                    {
                        local tmpObj = assignedTileObj[u1];
                        assignedTileObj[u1] = assignedTileObj[u2];
                        assignedTileObj[u2] = tmpObj;
                        assigned[u1] = t2;
                        assigned[u2] = t1;
                        t1 = t2;
                    }
                }
            }
        }

        local ownerOfTile = {};
        local bridgeTiles = {};
        foreach (entry in nonCasters)
        {
            local br = entry.Bro;
            local bid = br.getID();
            local bt = br.getTile();
            local dst = assignedTileObj[bid];
            if (dst.ID != bt.ID)
            {
                ownerOfTile[dst.ID] <- br;
                if (bt.getDistanceTo(dst) == 2)
                {
                    local mids = [];
                    local maxTrav = br.getMaxTraversibleLevels();
                    for (local d0 = 0; d0 < 6; ++d0)
                    {
                        if (!bt.hasNextTile(d0)) continue;
                        local m = bt.getNextTile(d0);
                        if (m.IsEmpty && m.getDistanceTo(dst) == 1
                            && ::Math.abs(m.Level - bt.Level) <= maxTrav && ::Math.abs(dst.Level - m.Level) <= maxTrav)
                            mids.push(m.ID);
                    }
                    if (mids.len() == 1)
                        bridgeTiles[mids[0]] <- br;
                }
            }
        }

        local outPlan = {
            Key = sKey,
            Assigned = assigned,
            OwnerOfTile = ownerOfTile,
            ReservedSummon = reservedSummon,
            BridgeTiles = bridgeTiles
        };
        state.SlotPlanRound = rnd;
        state.SlotPlan = outPlan;
        this.addStepNetElapsed(nonCasters.len() > 0 ? nonCasters[0].Bro : null, t0, true);
        return outPlan;
    },

    function openingSlotBiasAt( _actor, _tile, _info )
    {
        if (!this.FeatureSwitches.OpeningSlotMatch || _actor == null || _tile == null || _info == null || ::Time.getRound() > 2)
            return 0.0;
        local sp = this.getOpeningSlotPlan(_info);
        local bias = 0.0;
        local aid = _actor.getID();
        local tid = _tile.ID;
        if (!this.isCasterRole(_actor) && (tid in sp.ReservedSummon))
            bias -= 18.0;
        if ((aid in sp.Assigned) && sp.Assigned[aid] == tid && tid != _actor.getTile().ID)
        {
            bias += 9.0;
        }
        else if (tid in sp.OwnerOfTile)
        {
            local ow = sp.OwnerOfTile[tid];
            if (ow != null && !::MSU.isNull(ow) && ow.getID() != aid && ow.isAlive() && !ow.isTurnDone()
                && !ow.getCurrentProperties().IsStunned && ow.getMoraleState() != ::Const.MoraleState.Fleeing)
                bias -= 11.0;
        }
        if (tid in sp.BridgeTiles)
        {
            local bow = sp.BridgeTiles[tid];
            if (bow != null && !::MSU.isNull(bow) && bow.getID() != aid && bow.isAlive() && !bow.isTurnDone())
                bias -= 10.0;
        }
        return bias;
    }
}) F[_k] <- _v;
