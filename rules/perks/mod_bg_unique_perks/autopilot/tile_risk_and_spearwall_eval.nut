// Tile risk scoring, spearwall evaluation, flanking/surround geometry, and pre-spearwall screening.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    // Pure O(1) geometric Spearwall trigger potential:
    // Counts only UNENGAGED dangerous melee enemies at dist 2..maxDf (4 normal, 5 charger/beast) that are NOT screened behind
    // a closer allied frontline unit AND have at least one passable empty adjacent hex facing them.
    // Also localizes engaged-ally checks to <= 3 hexes in the same engagement sector and enforces squad-line cohesion.
    function evaluateSpearwallPotential( _actor, _info )
    {
        local origin = _actor.getTile();
        if (origin == null)
            return { UnscreenedTotal = 0, UnscreenedDist2 = 0, UnscreenedChargerDist3 = 0, HasChargerOrBeastThreat = false, OpenFacingHexes = 0, LocalEngagedAllies = 0 };
        local myID = _actor.getID();
        local allies = ("AllAllies" in _info && _info.AllAllies != null) ? _info.AllAllies : _info.Brothers;
        local openFacingHexes = 0;
        local unscreenedTotal = 0;
        local unscreenedDist2 = 0;
        local unscreenedChargerDist3 = 0;
        local hasChargerOrBeastThreat = false;
        local localEngagedAllies = 0;

        local openNbs = [];
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!origin.hasNextTile(dir)) continue;
            local nb = origin.getNextTile(dir);
            if (nb != null && nb.IsEmpty && ::Math.abs(nb.Level - origin.Level) <= 1)
                openNbs.push(nb);
        }
        if (openNbs.len() == 0)
            return { UnscreenedTotal = 0, UnscreenedDist2 = 0, UnscreenedChargerDist3 = 0, HasChargerOrBeastThreat = false, OpenFacingHexes = 0, LocalEngagedAllies = 0 };

        local myMinFoeDist = 99;
        foreach (foe0 in _info.Enemies)
        {
            if (foe0.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft0 = foe0.getTile();
            if (ft0 == null) continue;
            local d0 = origin.getDistanceTo(ft0);
            if (d0 < myMinFoeDist) myMinFoeDist = d0;
        }

        local frontAllies = [];
        local otherMeleeCount = 0;
        local adjMelee1 = 0;
        local nearMelee2 = 0;
        local otherMeleeDistSum = 0.0;
        foreach (ally in allies)
        {
            if (ally == null || !ally.isAlive() || !ally.isPlacedOnMap() || ally.getID() == myID)
                continue;
            if (ally.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local at = ally.getTile();
            if (at == null)
                continue;
            local ad = origin.getDistanceTo(at);
            if (ad <= 3 && at.getZoneOfControlCountOtherThan(ally.getAlliedFactions()) > 0)
            {
                local inSector = false;
                foreach (feS in _info.Enemies)
                {
                    if (!this.isLivePlacedActor(feS) || feS.getMoraleState() == ::Const.MoraleState.Fleeing)
                        continue;
                    local ftS = feS.getTile();
                    local dOrgF = origin.getDistanceTo(ftS);
                    if (dOrgF <= 4 && at.getDistanceTo(ftS) == 1 && ::Math.abs(at.Level - ftS.Level) <= 1)
                    {
                        inSector = true;
                        break;
                    }
                    if (dOrgF >= 2 && dOrgF <= 5 && this.isDangerousMeleeEnemy(feS)
                        && ftS.getZoneOfControlCountOtherThan(feS.getAlliedFactions()) == 0
                        && at.getDistanceTo(ftS) <= dOrgF)
                    {
                        inSector = true;
                        break;
                    }
                }
                if (inSector)
                    ++localEngagedAllies;
            }
            if (this.isRangedRole(ally) || this.isCasterRole(ally))
                continue;
            if (ad <= 4)
                frontAllies.push(at);
            ++otherMeleeCount;
            if (ad <= 1) ++adjMelee1;
            if (ad <= 2) ++nearMelee2;
            local aMinD = 99;
            foreach (foe1 in _info.Enemies)
            {
                if (foe1.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft1 = foe1.getTile();
                if (ft1 == null) continue;
                local d1 = at.getDistanceTo(ft1);
                if (d1 < aMinD) aMinD = d1;
            }
            if (aMinD < 99) otherMeleeDistSum += aMinD.tofloat();
        }

        // Prevent isolated forward Spearwall when the rest of the melee squad is retreating or positioned behind us.
        if (otherMeleeCount >= 2 && myMinFoeDist < 99)
        {
            local avgOtherDist = otherMeleeDistSum / otherMeleeCount.tofloat();
            if (nearMelee2 == 0 || (adjMelee1 == 0 && (avgOtherDist - myMinFoeDist.tofloat()) >= 1.75))
                return { UnscreenedTotal = 0, UnscreenedDist2 = 0, UnscreenedChargerDist3 = 0, HasChargerOrBeastThreat = false, OpenFacingHexes = 0, LocalEngagedAllies = localEngagedAllies };
        }
        else if (otherMeleeCount == 1 && myMinFoeDist < 99)
        {
            if (nearMelee2 == 0 && (otherMeleeDistSum - myMinFoeDist.tofloat()) >= 2.0)
                return { UnscreenedTotal = 0, UnscreenedDist2 = 0, UnscreenedChargerDist3 = 0, HasChargerOrBeastThreat = false, OpenFacingHexes = 0, LocalEngagedAllies = localEngagedAllies };
        }

        local rndSpw = ::Time.getRound();
        local facingUsed = {};
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local ft = foe.getTile();
            if (ft == null)
                continue;
            // Already-engaged enemies in melee ZoC will not walk away into our spearwall.
            if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                continue;
            if (foe.isTurnDone() && rndSpw > 2)
                continue;
            local fSkills = foe.getSkills();
            local isBeast = foe.getFlags().has("beast");
            if (!isBeast)
            {
                try {
                    local clsL = foe.ClassName.tolower();
                    if (clsL.find("unhold") != null || clsL.find("ghoul") != null || clsL.find("nachzehrer") != null
                        || clsL.find("serpent") != null || clsL.find("lindwurm") != null
                        || clsL.find("hyena") != null || clsL.find("spider") != null || clsL.find("direwolf") != null)
                        isBeast = true;
                } catch (eCls) {}
            }
            local isCharger = fSkills.hasSkill("actives.charge")
                || fSkills.hasSkill("actives.line_breaker")
                || fSkills.hasSkill("actives.rf_line_breaker")
                || fSkills.hasSkill("actives.rf_line_breaker_onslaught");
            local isChargerOrBeast = isCharger || isBeast;
            local maxDf = isChargerOrBeast ? 5 : 4;
            local d = origin.getDistanceTo(ft);
            if (d < 2 || d > maxDf)
                continue;

            // Skip enemies screened behind a closer allied frontline blocker ahead of us.
            local screened = false;
            foreach (at in frontAllies)
            {
                if (at.getDistanceTo(ft) < d)
                {
                    screened = true;
                    break;
                }
            }
            if (screened)
                continue;

            // Require at least one passable empty adjacent hex strictly closer to this approaching enemy.
            local hasFacing = false;
            foreach (nb in openNbs)
            {
                local nd = nb.getDistanceTo(ft);
                if (nd < d && (nd > 1 || ::Math.abs(nb.Level - ft.Level) <= 1))
                {
                    hasFacing = true;
                    if (!(nb.ID in facingUsed))
                    {
                        facingUsed[nb.ID] <- true;
                        ++openFacingHexes;
                    }
                }
            }
            if (!hasFacing)
                continue;

            ++unscreenedTotal;
            if (d == 2)
                ++unscreenedDist2;
            if (isChargerOrBeast)
            {
                hasChargerOrBeastThreat = true;
                if (d <= 3)
                    ++unscreenedChargerDist3;
            }
        }

        return {
            UnscreenedTotal = unscreenedTotal,
            UnscreenedDist2 = unscreenedDist2,
            UnscreenedChargerDist3 = unscreenedChargerDist3,
            HasChargerOrBeastThreat = hasChargerOrBeastThreat,
            OpenFacingHexes = openFacingHexes,
            LocalEngagedAllies = localEngagedAllies
        };
    },

    function countLocalUnengagedChargers( _actor, _enemies, _range )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;
            if (!foe.getSkills().hasSkill("actives.charge"))
                continue;
            local ft = foe.getTile();
            if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                continue;
            if (origin.getDistanceTo(ft) <= _range)
                ++n;
        }
        return n;
    },

    // Gen 63 (#4): Check whether an enemy shooter `_foe` can genuinely reach `_targetTile` on its turn this round
    // (`maxRange + sameTurnMoveSteps + elevationBonus + _extraSteps`), filtering out distant map-edge crossbows/archers!
    function canEnemyShooterThreatenTile( _foe, _targetTile, _extraSteps = 0 )
    {
        if (_foe == null || _targetTile == null || !_foe.isArmedWithRangedWeapon())
            return false;
        if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing || _foe.getCurrentProperties().IsStunned)
            return false;
        local ft = _foe.getTile();
        if (ft == null || ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions()) > 0)
            return false;
        local w = _foe.getMainhandItem();
        if (w == null || !this.hasUsableRangedAmmo(_foe, w))
            return false;
        local wInfo = this.inspectWeaponRaw(w);
        local maxR = ::Math.max(2, wInfo.RangeMax);
        local shotAP = 4;
        local foundSk = false;
        foreach (s in _foe.getSkills().m.Skills)
        {
            if (s != null && s.m.IsActive && s.m.IsAttack && s.m.IsRanged && !s.isHidden())
            {
                local sr = s.getMaxRange();
                if (sr > maxR) maxR = sr;
                local sap = s.getActionPointCost();
                if (!foundSk || sap < shotAP) { shotAP = sap; foundSk = true; }
            }
        }
        local unloaded = false;
        try { if (wInfo.IsCrossbowOrGun && ("isLoaded" in w) && !w.isLoaded()) unloaded = true; } catch (e) {}
        if (unloaded)
            shotAP += 4;
        local moveSteps = _foe.getCurrentProperties().IsRooted ? 0 : ::Math.max(0, ((_foe.getActionPoints() - shotAP) / 2).tointeger());
        local elevBonus = (maxR >= 4 && !wInfo.IsCrossbowOrGun) ? ::Math.max(0, ft.Level - _targetTile.Level) : 0;
        return ft.getDistanceTo(_targetTile) <= (maxR + moveSteps + elevBonus + _extraSteps);
    },

    function nearestDangerousMeleeDist( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local d = origin.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    // Check whether a shieldbearer is currently adjacent to a live enemy engaged in melee with Mentor (dist <= 1)
    // and can immediately strike that enemy (so the shieldbearer attacks directly to save Mentor instead of raising Shieldwall).
    function isPeelingMentorMelee( _actor, _info )
    {
        if (!::BGP.hasShield(_actor) || _actor.getHitpointsPct() < 0.40)
            return false;
        local chief = null;
        foreach (bro in _info.Brothers)
        {
            if (this.isCasterRole(bro)) { chief = bro; break; }
        }
        if (chief == null)
            return false;
        local chiefTile = chief.getTile();
        if (chiefTile.getZoneOfControlCountOtherThan(chief.getAlliedFactions()) <= 0)
            return false;
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk == null)
            return false;
        local myTile = _actor.getTile();
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local ft = foe.getTile();
            if (chiefTile.getDistanceTo(ft) <= 1 && ::Math.abs(chiefTile.Level - ft.Level) <= 1
                && myTile.getDistanceTo(ft) <= atk.getMaxRange() && atk.isUsableOn(ft, myTile))
            {
                return true;
            }
        }
        return false;
    },

    // Check whether an engaged shieldbearer should strike before raising Shieldwall.
    // Gen 42: Mathematical Expected-Damage-Saved evaluator for actives.shieldwall.
    // Accounts for:
    //   1) Enemy target selection: enemies attack the lowest-MDef / softest ally in their weapon reach (so if a lower-MDef ally
    //      or Skeleton/OrcYoung stands inside an adjacent enemy's reach, pTarget on our high-MDef shieldbearer drops sharply!).
    //   2) True 5%-95% hit-chance floor/ceiling: if enemy hit chance is ALREADY 5% without Shieldwall, Shieldwall saves 0 damage!
    //   3) Expected swings (AP/fatigue/1H vs 2H/incoming 1-step melee/ranged shooters) x weapon average damage.
    // Convert raw pre-armor weapon hit damage into armor-aware HP-equivalent threat against _actor's live Head/Body armor,
    // Battle Forged, Nimble, and Indomitable/damage-received multipliers (prevents full-armor BF brothers from misreading
    // absorbed armor hits as immediate lethal HP loss while escalating sharply once armor is chipped down!).
    function estimateHitHPEquivalent( _actor, _rawDmg, _directMult, _armMult )
    {
        if (_actor == null || ::MSU.isNull(_actor) || _rawDmg <= 0.0)
            return 0.0;
        local profile=this.getUnitDynamicProfile(_actor);
        if (!profile.Alive) return 0.0;
        local p=profile.Protection, nominal=::Math.maxf(0.0,_rawDmg*p.HP);
        local impact=_rawDmg*::Math.maxf(0.4,_armMult)*p.Wear;
        local direct=::Math.maxf(0.0,::Math.minf(1.0,_directMult*p.Direct)), exp=0.0;
        // A destroyed helmet and an intact coat must not behave like two medium armor bars.
        foreach (head in [false,true])
        {
            local armor=head?p.Head:p.Body, wear=::Math.minf(armor,impact);
            local loss=::Math.maxf(0.0,nominal*direct-(armor-wear)*::Const.Combat.ArmorDirectDamageMitigationMult);
            if (armor<=wear || direct>=1.0) loss+=::Math.maxf(0.0,nominal*(1.0-direct)-wear);
            if (!head && p.Share>0.0) loss-=::Math.minf(p.Mount,loss*p.Share)*0.65;
            local weight=armor>=140?0.22:(armor>=70?0.28:0.35);
            exp+=(head?0.28:0.72)*(loss*p.Phys+wear*weight);
        }
        return exp;
    },

    // A natural rush has its own straight line, cooldown and landing restrictions.
    // Evaluate only visible, currently available threats on the ground.
    function frontierRushLanding( foe, dest, lineOnly = false )
    {
        if (!("PaleSovereign" in ::getroottable()) || !("FH" in ::PaleSovereign)
            || !dest.IsVisibleForPlayer || foe.isTurnDone() || foe.isHiddenToPlayer()
            || !foe.getTile().IsVisibleForPlayer || foe.getCurrentProperties().IsRooted
            || foe.getCurrentProperties().IsStunned || foe.getMoraleState()==::Const.MoraleState.Fleeing
            || foe.isEngagedInMelee()) return null;
        local from=foe.getTile(), dist=from.getDistanceTo(dest);
        if (dist<2 || dist>3 || dest.IsOccupiedByActor && ::PaleSovereign.Flight.isAirborne(dest.getEntity())) return null;
        foreach (key in ["mammoth_wild_charge","rock_unhold_shoulder_ram","orc_scar_pounce"])
        {
            // A leap can land on several different sides of the target.
            if (lineOnly && key=="orc_scar_pounce") continue;
            local sk=foe.getSkills().getSkillByID("actives."+key);
            if (sk==null || sk.isHidden() || sk.isGarbage() || dist<sk.getMinRange()
                || dist>sk.getMaxRange() || !sk.isUsable() || !sk.isAffordable()) continue;
            local stop=::PaleSovereign.FH.rushLanding(foe,dest,key);
            if (stop==null || !stop.IsVisibleForPlayer) continue;
            if (key!="orc_scar_pounce" && dist==3 && !from.getNextTile(from.getDirectionTo(stop)).IsVisibleForPlayer) continue;
            return stop;
        }
        return null;
    },

    function readyFrontierRush( foe, dest )
    {
        return this.frontierRushLanding(foe,dest)!=null;
    },

    function evaluateShieldwallEV( _actor, _sw, _info )
    {
        local empty = { DmgNoSW = 0.0, DmgSaved = 0.0, FocusedThreats = 0, RangedDmgSaved = 0.0 };
        if (_actor == null || _sw == null || _info == null || _info.Enemies.len() == 0)
            return empty;

        local myTile = _actor.getTile();
        local myID = _actor.getID();
        local myInit = 0;
        try { myInit = _actor.getInitiative(); } catch (e) {}
        local myArm = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head) * 0.5;
        local myHP = _actor.getHitpointsPct();

        // Compute true Shieldwall MDef/RDef bonus (base 15, Shield Expert ~19, +5 per adjacent allied Shieldwall).
        local adjSW = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local nt = myTile.getNextTile(d);
            if (!nt.IsOccupiedByActor) continue;
            local occ = nt.getEntity();
            if (occ != null && occ.getID() != myID && occ.isAlive() && occ.isAlliedWith(_actor)
                && occ.getSkills().hasSkill("effects.shieldwall"))
                ++adjSW;
        }
        local swBonus = (_actor.getSkills().hasSkill("perk.shield_expert") ? 19 : 15) + adjSW * 5;

        // Collect all live allied units (Player + PlayerAnimals summons) for enemy target-preference comparison.
        local allAllies = [];
        foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
        {
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(fac))
            {
                if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap())
                    allAllies.push(a);
            }
        }
        local unshieldedAllies = 0;
        foreach (a in allAllies)
            if (a.getID() != myID && !::BGP.hasShield(a)) ++unshieldedAllies;

        local dmgNoSW = 0.0;
        local dmgSaved = 0.0;
        local rangedSaved = 0.0;
        local focusedThreats = 0;

        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap())
                continue;
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;

            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local foeInit = 0;
                try { foeInit = foe.getInitiative(); } catch (e) {}
                if (foeInit > myInit)
                    actsBeforeNext = true;
            }
            if (!actsBeforeNext)
                continue;

            local ft = foe.getTile();
            local dist = myTile.getDistanceTo(ft);
            local isRangedFoe = foe.isArmedWithRangedWeapon();
            local foeZoc = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions());

            // Estimate foe's armor-aware HP-equivalent hit threat & expected swings from live dynamic profile.
            local foeProf = this.getUnitDynamicProfile(foe);
            local hitEqDmg = isRangedFoe
                ? this.estimateHitHPEquivalent(_actor, foeProf.BestRangedHitDmg, foeProf.BestRangedDirect, foeProf.BestRangedArmMult)
                : this.estimateHitHPEquivalent(_actor, foeProf.BestMeleeHitDmg, foeProf.BestMeleeDirect, foeProf.BestMeleeArmMult);
            if (!isRangedFoe && _actor.ClassName != "barbarian_thrall"
                && (foe.getSkills().hasSkill("effects.adrenaline")
                    || foe.ClassName == "barbarian_champion" || foe.ClassName == "barbarian_chosen"
                    || foe.ClassName == "unhold_frost_armored" || foe.ClassName == "unhold_armored"))
            {
                hitEqDmg *= 1.15;
            }
            local is2H = foeProf.Has2HMelee || foeProf.PrimaryMeleeAP >= 6;
            local atkAP = foeProf.PrimaryMeleeAP;
            if (isRangedFoe)
            {
                try {
                    local rw = foe.getMainhandItem();
                    is2H = rw != null && (rw.isWeaponType(::Const.Items.WeaponType.Crossbow) || rw.isWeaponType(::Const.Items.WeaponType.Firearm));
                } catch (e) {}
            }

            if (isRangedFoe)
            {
                local foeRMax = 0;
                foreach (rs in foe.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                {
                    if (rs != null && !rs.isHidden() && rs.isAttack() && rs.isRanged())
                    {
                        local rmx = rs.getMaxRange();
                        if (rmx > foeRMax) foeRMax = rmx;
                    }
                }
                if (foeRMax <= 0)
                {
                    try {
                        local rwR = foe.getMainhandItem();
                        if (rwR != null) foeRMax = rwR.getRangeMax();
                    } catch (eRM) {}
                }
                if (foeRMax <= 0) foeRMax = is2H ? 6 : 7;
                foeRMax += ::Math.max(0, ft.Level - myTile.Level);
                if (foeZoc > 0 || dist > foeRMax) continue;
                local hitNoSW = this.enemyEffectiveHitOn(foe, _actor);
                local hitWithSW = ::Math.max(5, hitNoSW - swBonus);
                local deltaHit = (hitNoSW - hitWithSW) / 100.0;
                if (deltaHit <= 0.0) continue;
                local pTgt = (unshieldedAllies >= 2) ? 0.14 : (unshieldedAllies == 1 ? 0.30 : 0.65);
                if (myHP > 0.85 && myArm >= 180 && unshieldedAllies >= 2 && !_actor.getCurrentProperties().IsRooted)
                    pTgt *= 0.45;
                if (_actor.getCurrentProperties().IsRooted || dist <= 4) pTgt = ::Math.minf(0.80, pTgt + 0.18);
                local shots = is2H ? 1.0 : 1.25;
                local raw = pTgt * shots * hitEqDmg;
                dmgNoSW += raw * (hitNoSW / 100.0);
                local sv = raw * deltaHit;
                dmgSaved += sv;
                rangedSaved += sv;
                continue;
            }

            if (!this.isDangerousMeleeEnemy(foe))
                continue;

            local foeReach = ::Math.max(1, ::Math.max(foe.getIdealRange(), foeProf.MaxMeleeReach));
            if (dist>foeReach+1 && (dist>3 || !this.readyFrontierRush(foe,myTile))) continue;
            if (dist == foeReach + 1 && foeZoc > 0) continue; // Pinned enemy 1 step away cannot step to us.
            if (dist <= foeReach && ::Math.abs(ft.Level - myTile.Level) > 1) continue;

            local hitNoSW = this.enemyEffectiveHitOn(foe, _actor);
            local hitWithSW = ::Math.max(5, hitNoSW - swBonus);
            local deltaHit = (hitNoSW - hitWithSW) / 100.0;
            local myMDef = 0;
            try { myMDef = _actor.getCurrentProperties().getMeleeDefense(); } catch (eMD) {}

            // Compare attractiveness of _actor vs all OTHER allied units inside foe's reach (including 2-tile polearms!).
            // Battle Brothers enemy AI strongly prefers attacking the lowest-MDef / softest target in range.
            local attrMe = hitNoSW + (1.0 - myHP) * 25.0 + (myArm <= 50 ? 18.0 : 0.0) - 10.0;
            local bestOtherAttr = -999.0;
            local comparableOthers = 0;
            local hasMuchSofterInReach = false;
            local checkReach = (dist <= foeReach) ? foeReach : (foeReach + 1);
            local myEhpTot = _actor.getHitpoints() + _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head);
            local check1StepSoft = (dist <= foeReach && _actor.getHitpointsPct() >= 0.80 && foeZoc <= 1);
            local hasSoft1StepDecoy = false;
            foreach (ally in allAllies)
            {
                if (ally.getID() == myID) continue;
                local at = ally.getTile();
                local ad = ft.getDistanceTo(at);
                if (::Math.abs(ft.Level - at.Level) > 1) continue;
                local oHasShield = ::BGP.hasShield(ally);
                local oMDef = 0;
                try { oMDef = ally.getCurrentProperties().getMeleeDefense(); } catch (eOMD) {}
                local allyStance = ally.getSkills().hasSkill("effects.shieldwall") || ally.getSkills().hasSkill("effects.indomitable");
                if (ad > checkReach)
                {
                    if (check1StepSoft && !allyStance && !oHasShield && ad == foeReach + 1 && oMDef + 12 <= myMDef)
                        hasSoft1StepDecoy = true;
                    continue;
                }
                // An enemy already able to hit another ally in immediate reach strongly prefers standing still over stepping to us.
                local reachBonus = (dist > foeReach && ad <= foeReach) ? 22.0 : 0.0;
                local oHit = this.enemyEffectiveHitOn(foe, ally);
                local oArm = ally.getArmor(::Const.BodyPart.Body) + ally.getArmor(::Const.BodyPart.Head) * 0.5;
                local oEhpTot = ally.getHitpoints() + ally.getArmor(::Const.BodyPart.Body) + ally.getArmor(::Const.BodyPart.Head);
                local oSoft = (this.isCasterRole(ally) || this.isRangedRole(ally)) ? 15.0 : 0.0;
                local oShield = oHasShield ? -10.0 : 0.0;
                local mdefGapBonus = (!allyStance && ((!oHasShield && oMDef + 8 <= myMDef) || oMDef + 11 <= myMDef)) ? 22.0 : 0.0;
                if (!allyStance && ad <= checkReach
                    && ((!oHasShield && oMDef + 8 <= myMDef)
                        || oMDef + 11 <= myMDef
                        || oHit >= hitNoSW + 10
                        || (!oHasShield && (oEhpTot + 90) <= myEhpTot && oHit >= hitNoSW + 6)))
                    hasMuchSofterInReach = true;
                local oAttr = oHit + (1.0 - ally.getHitpointsPct()) * 25.0 + (oArm <= 50 ? 18.0 : 0.0) + oSoft + oShield + reachBonus + mdefGapBonus;
                if (oAttr > bestOtherAttr) bestOtherAttr = oAttr;
                if (oAttr >= attrMe - 8.0) ++comparableOthers;
            }
            if (!hasMuchSofterInReach && hasSoft1StepDecoy)
                hasMuchSofterInReach = true;

            local pTgt = 1.0;
            if (hasMuchSofterInReach)
            {
                pTgt = 0.06;
            }
            else if (bestOtherAttr > -900.0)
            {
                local diff = bestOtherAttr - attrMe;
                if (diff >= 28.0) pTgt = 0.08;
                else if (diff >= 14.0) pTgt = 0.25;
                else if (diff >= -8.0) pTgt = 1.0 / (1.0 + comparableOthers);
                else pTgt = 0.85;
            }

            local swings = 1.0;
            if (dist <= foeReach)
            {
                if (atkAP <= 4 && !st.IsExhausted && (!st.CanActThisRound || st.AP >= 8))
                    swings = 2.0;
                else if (st.IsExhausted)
                    swings = 0.65;
            }
            else
            {
                // Incoming unengaged enemy 1 step away can only step + swing once (and may pick another tile).
                swings = st.IsExhausted ? 0.45 : 0.85;
                pTgt *= 0.75;
            }

            local raw = pTgt * swings * hitEqDmg;
            dmgNoSW += raw * (hitNoSW / 100.0);
            local sv = raw * deltaHit;
            dmgSaved += sv;
            if (dist <= foeReach && pTgt >= 0.45 && deltaHit >= 0.08)
                ++focusedThreats;
        }

        return {
            DmgNoSW = dmgNoSW,
            DmgSaved = dmgSaved,
            FocusedThreats = focusedThreats,
            RangedDmgSaved = rangedSaved
        };
    },

    // Gen 42: Estimate expected incoming melee/polearm damage at candidate tile _tile for an unshielded frontliner _actor,
    // explicitly modeling Battle Brothers enemy target selection (lowest-MDef / softest ally in each enemy's reach):
    //   - AggroPullCount: enemies currently hitting a higher-MDef tank whose aggro would jump onto _actor (pTarget >= 0.70)!
    //   - SafeDecoyCount: enemies already locked onto a much softer summon/ally (pTarget <= 0.20) -> safe free surround!
    function estimateTileAggroRisk( _actor, _tile, _info, _ignoreFoeID = -1 )
    {
        local res = { ExpectedDmg = 0.0, AggroPullCount = 0, SafeDecoyCount = 0 };
        if (_actor == null || _tile == null || _info == null || _info.Enemies.len() == 0)
            return res;

        local myID = _actor.getID();
        local myInit = 0;
        try { myInit = _actor.getInitiative(); } catch (e) {}
        local myArm = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head) * 0.5;
        local myHP = _actor.getHitpointsPct();
        local myShield = ::BGP.hasShield(_actor) ? -10.0 : 0.0;

        local allAllies = [];
        foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
        {
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(fac))
            {
                if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap() && a.getID() != myID)
                    allAllies.push(a);
            }
        }

        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap()) continue;
            if (foe.getID() == _ignoreFoeID) continue;
            if (!this.isDangerousMeleeEnemy(foe)) continue;

            local ft = foe.getTile();
            local foeReach = ::Math.max(1, foe.getIdealRange());
            local dist = _tile.getDistanceTo(ft);
            local rush=dist>foeReach && dist<=3 && this.readyFrontierRush(foe,_tile);
            if (!rush && (dist>foeReach || ::Math.abs(ft.Level-_tile.Level)>1)) continue;

            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local foeInit = 0;
                try { foeInit = foe.getInitiative(); } catch (e) {}
                if (foeInit > myInit) actsBeforeNext = true;
            }
            // Gen 45: Even if an enemy already acted in Phase 1 and has lower Initiative (e.g. Phase-2 Duelist stepping into ZoC),
            // stepping adjacent still incurs next-round retaliation at 0.65x weight instead of registering 0.0 risk!
            local turnWeight = actsBeforeNext ? 1.0 : 0.65;

            local hitMe = this.enemyEffectiveHitOn(foe, _actor, _tile);
            local attrMe = hitMe + (1.0 - myHP) * 25.0 + (myArm <= 50 ? 18.0 : 0.0) + myShield;

            local bestOtherAttr = -999.0;
            local comparableOthers = 0;
            local hasTankInReach = false;
            foreach (ally in allAllies)
            {
                local at = ally.getTile();
                if (ft.getDistanceTo(at) > foeReach || ::Math.abs(ft.Level - at.Level) > 1) continue;
                local oHit = this.enemyEffectiveHitOn(foe, ally);
                local oArm = ally.getArmor(::Const.BodyPart.Body) + ally.getArmor(::Const.BodyPart.Head) * 0.5;
                local oSoft = (this.isCasterRole(ally) || this.isRangedRole(ally)) ? 15.0 : 0.0;
                local oIsShield = ::BGP.hasShield(ally);
                if (oIsShield) hasTankInReach = true;
                local oAttr = oHit + (1.0 - ally.getHitpointsPct()) * 25.0 + (oArm <= 50 ? 18.0 : 0.0) + oSoft + (oIsShield ? -10.0 : 0.0);
                if (oAttr > bestOtherAttr) bestOtherAttr = oAttr;
                if (oAttr >= attrMe - 8.0) ++comparableOthers;
            }

            local pTgt = 1.0;
            if (bestOtherAttr > -900.0)
            {
                local diff = bestOtherAttr - attrMe;
                if (diff >= 24.0)
                {
                    pTgt = 0.14;
                    ++res.SafeDecoyCount;
                }
                else if (diff >= 12.0)
                    pTgt = 0.30;
                else if (diff >= -8.0)
                    pTgt = 1.0 / (1.0 + comparableOthers);
                else
                {
                    pTgt = 0.85;
                    if (hasTankInReach) ++res.AggroPullCount;
                }
            }

            local foeProf = this.getUnitDynamicProfile(foe);
            local hitEqDmg = this.estimateHitHPEquivalent(_actor, foeProf.BestMeleeHitDmg, foeProf.BestMeleeDirect, foeProf.BestMeleeArmMult);
            local atkAP = foeProf.PrimaryMeleeAP;
            local swings = (atkAP <= 4 && !st.IsExhausted && (!st.CanActThisRound || st.AP >= 8)) ? 2.0 : (st.IsExhausted ? 0.65 : 1.0);
            res.ExpectedDmg += turnWeight * pTgt * (rush?1.0:swings) * hitEqDmg * (hitMe / 100.0);
        }
        return res;
    },

    function shouldShieldbearerAttackFirst( _actor, _sw, _enemies, _zone )
    {
        if (_zone < 1 || _actor.getHitpointsPct() < 0.48)
            return false;
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk == null)
            return false;
        local apLeft = _actor.getActionPoints() - atk.getActionPointCost() - _sw.getActionPointCost();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local fatLeft = availFat - atk.getFatigueCost() - _sw.getFatigueCost();
        if (apLeft < 0 || fatLeft < 0)
            return false;
        // Reserve Rotation fatigue when standing beside a wounded engaged unshielded ally.
        local rot = _actor.getSkills().getSkillByID("actives.rotation");
        local reserveRotFat = 0;
        if (rot != null && !rot.isHidden() && rot.isUsable())
        {
            local myT = _actor.getTile();
            for (local d = 0; d < 6; ++d)
            {
                if (!myT.hasNextTile(d)) continue;
                local nt = myT.getNextTile(d);
                if (!nt.IsOccupiedByActor) continue;
                local a = nt.getEntity();
                if (a != null && a.getFaction() == ::Const.Faction.Player && a.isAlive() && !::BGP.hasShield(a)
                    && a.getHitpointsPct() <= 0.65 && nt.getZoneOfControlCountOtherThan(a.getAlliedFactions()) > 0)
                {
                    reserveRotFat = rot.getFatigueCost();
                    break;
                }
            }
        }
        if (reserveRotFat > 0 && fatLeft < reserveRotFat)
            return false;

        local origin = _actor.getTile();
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) > atk.getMaxRange() || !atk.isUsableOn(ft, origin))
                continue;
            local hit = 0;
            local expectedHP = 0.0;
            try {
                hit = atk.getHitchance(foe);
                local dmg = atk.getExpectedDamage(foe);
                expectedHP = dmg.HitpointDamage + dmg.DirectDamage;
            } catch (e) {}

            if (expectedHP >= foe.getHitpoints() && hit >= 40)
                return true;
            if (!foe.getSkills().hasSkill("effects.riposte"))
            {
                if (_zone == 1 && hit >= 48 && fatLeft >= 16)
                    return true;
                if (_zone <= 2 && hit >= 58 && fatLeft >= 14)
                    return true;
            }
        }
        return false;
    },

    // Gen 65: Predict whether enemy AI will actively charge into our firing zone on Round 1 (Undead, Orcs, Barbarians, or outgunned camps).
    function enemyWillChargeR1( _info )
    {
        if (_info == null || (("HeavyFogUnknown" in _info) && _info.HeavyFogUnknown) || _info.EnemyMiasmaPriests > 0)
            return false;
        local hasUndisc = ("HasUndiscovered" in _info) && _info.HasUndiscovered;
        if (_info.EnemyChargers >= 2 || (_info.NoEnemyRanged && !hasUndisc))
            return true;
        if (hasUndisc)
            return false;
        return _info.RangedAdvantage && _info.PlayerProjectileRanged > _info.EnemyProjectileRanged + 2.5 && _info.EnemyProjectileRanged <= 4.0;
    },

    // Gen 65 (#1): Generate 1..3 cached public-info belief particles from `ObsEnemies` + `HasUndiscovered` fog/bush frontier.
    function getBeliefParticles( _actor, _info )
    {
        if (!this.FeatureSwitches.FoWParticles || _actor == null || _info == null)
            return [];
        if (!_info.HasUndiscovered && _info.FogDiscovered <= 0)
            return [];
        local state = this.battleState();
        local rnd = ::Time.getRound();
        local bKey = rnd + ":" + _info.Enemies.len() + ":" + _info.DiscoveredAlive + ":" + (_info.HasUndiscovered ? 1 : 0) + ":" + _info.Brothers.len();
        if (state.BeliefCacheKey == bKey && state.BeliefParticles != null)
            return state.BeliefParticles;

        local t0 = ::Time.getExactTime();
        local visSet = {};
        foreach (ve in _info.Enemies) visSet[ve.getID()] <- true;
        local allies = [];
        foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
        {
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(fac))
            {
                if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap())
                    allies.push(a);
            }
        }
        if (allies.len() == 0)
            return [];

        local isFogOrStealth = function( _t ) {
            if (_t == null || !_t.IsEmpty) return false;
            if (_t.IsHidingEntity)
            {
                foreach (al in allies)
                    if (al.getTile().getDistanceTo(_t) <= 1) return false;
                return true;
            }
            return !_t.IsVisibleForPlayer;
        };

        local particles = [];
        foreach (oid, rec in _info.ObsEnemies)
        {
            if (oid in visSet) continue;
            local lst = null;
            try { lst = ::Tactical.getTileSquare(rec.LastSeenX, rec.LastSeenY); } catch (e) { lst = null; }
            if (lst == null) continue;
            local dt = ::Math.max(1, rnd - rec.LastSeenRound);
            local rad = ::Math.min(5, dt * 2);
            local bestFT = null;
            local bestAD = 999;
            local cleared = ("ClearedLastTile" in rec) && rec.ClearedLastTile;
            if (!cleared && isFogOrStealth(lst))
            {
                bestFT = lst;
            }
            else
            {
                foreach (ft in this.tilesInRange(lst, 1, rad))
                {
                    if (!isFogOrStealth(ft)) continue;
                    local dAl = 999;
                    foreach (al in allies)
                    {
                        local da = al.getTile().getDistanceTo(ft);
                        if (da < dAl) dAl = da;
                    }
                    if (dAl < bestAD) { bestAD = dAl; bestFT = ft; }
                }
            }
            if (bestFT != null)
            {
                local wP = ::Math.minf(0.72, 0.72 * ::Math.pow(0.82, dt - 1)) * (cleared ? 0.65 : 1.0);
                if (wP >= 0.22)
                {
                    local thrP = rec.Has2H ? 1.30 : (rec.HasShield ? 0.85 : 1.05);
                    particles.push({ Tile = bestFT, Weight = wP, IsRanged = rec.IsRanged, Reach = rec.IdealRange, Threat = thrP, FromObs = true });
                }
            }
        }

        if (_info.HasUndiscovered && particles.len() < 3)
        {
            local mapSz = ::Tactical.getMapSize();
            local sumX = 0.0, sumY = 0.0;
            foreach (al in allies)
            {
                local sc = al.getTile().SquareCoords;
                sumX += sc.X;
                sumY += sc.Y;
            }
            local avgX = sumX / allies.len().tofloat();
            local avgY = sumY / allies.len().tofloat();
            local enemyEast = avgX < (mapSz.X - 1) * 0.5;
            local fCands = [];
            local seenF = {};
            local probeAllies = [allies[0]];
            if (allies.len() >= 3) probeAllies.push(allies[allies.len() - 1]);
            foreach (al in probeAllies)
            {
                foreach (ft in this.tilesInRange(al.getTile(), 2, 5))
                {
                    if (ft.ID in seenF) continue;
                    seenF[ft.ID] <- true;
                    if (!isFogOrStealth(ft)) continue;
                    local fx = ft.SquareCoords.X;
                    if (enemyEast && fx < avgX + 1.0) continue;
                    if (!enemyEast && fx > avgX - 1.0) continue;
                    local minAD = 99;
                    foreach (al2 in allies)
                    {
                        local d2 = al2.getTile().getDistanceTo(ft);
                        if (d2 < minAD) minAD = d2;
                    }
                    if (minAD < 2 || minAD > 5) continue;
                    local yErr = ::Math.abs(ft.SquareCoords.Y - avgY);
                    local fSc = -minAD * 3.0 - yErr * 0.8 + (ft.IsHidingEntity ? 3.5 : 0.0);
                    fCands.push({ Tile = ft, Sc = fSc });
                }
            }
            fCands.sort(@(a, b) b.Sc <=> a.Sc);
            local baseFW = (rnd <= 2 && _info.Enemies.len() <= 3) ? 0.50 : 0.38;
            foreach (fc in fCands)
            {
                if (particles.len() >= 3) break;
                local tooClose = false;
                foreach (ep in particles)
                    if (fc.Tile.getDistanceTo(ep.Tile) < 4) { tooClose = true; break; }
                if (tooClose) continue;
                local effFW = fc.Tile.IsHidingEntity ? baseFW : (baseFW * 0.75);
                particles.push({ Tile = fc.Tile, Weight = effFW, IsRanged = false, Reach = 1, Threat = 1.05, FromObs = false });
            }
        }

        particles.sort(@(a, b) (b.Weight * b.Threat) <=> (a.Weight * a.Threat));
        if (particles.len() > 3) particles.resize(3);
        state.BeliefCacheKey = bKey;
        state.BeliefParticles = particles;
        this.addStepNetElapsed(_actor, t0, false);
        return particles;
    },

    function fogMeleeExposureAt( _actor, _tile, _info )
    {
        if (!this.FeatureSwitches.FoWParticles || _tile == null)
            return 0.0;
        local parts = this.getBeliefParticles(_actor, _info);
        if (parts.len() == 0)
            return 0.0;
        local risk = 0.0;
        foreach (p in parts)
        {
            if (p.IsRanged) continue;
            local d = _tile.getDistanceTo(p.Tile);
            if (d > p.Reach + 1) continue;
            local screened = false;
            for (local dn = 0; dn < 6; ++dn)
            {
                if (!_tile.hasNextTile(dn)) continue;
                local nb = _tile.getNextTile(dn);
                if (!nb.IsOccupiedByActor) continue;
                local occ = nb.getEntity();
                if (occ != null && occ.getID() != _actor.getID() && occ.isAlive() && occ.isAlliedWith(_actor)
                    && (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                    && nb.getDistanceTo(p.Tile) <= d)
                {
                    screened = true;
                    break;
                }
            }
            if (screened) continue;
            risk += p.Weight * p.Threat * (d <= p.Reach ? 1.0 : 0.55);
        }
        return risk;
    },

    // Gen 91 Step 0.1: True iff _tile is adjacent to an alive allied unit S in active Spearwall
    // and strictly closer than S to a non-fleeing melee enemy E at d(S, E) in 2..4.
    function isAlliedSpearwallKillZoneTile( _actor, _tile, _info )
    {
        if (_actor == null || _tile == null || _info == null)
            return false;
        local myID = _actor.getID();
        local allies = ("AllAllies" in _info && _info.AllAllies != null) ? _info.AllAllies : _info.Brothers;
        foreach (s in allies)
        {
            if (!this.isLivePlacedActor(s) || s.getID() == myID || s.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            if (!s.getSkills().hasSkill("effects.spearwall"))
                continue;
            local st = s.getTile();
            if (st.getDistanceTo(_tile) != 1 || ::Math.abs(_tile.Level - st.Level) > 1)
                continue;
            foreach (foe in _info.Enemies)
            {
                if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                    continue;
                if (this.isRangedRole(foe))
                    continue;
                local ft = foe.getTile();
                local dSE = st.getDistanceTo(ft);
                if (dSE >= 2 && dSE <= 4 && _tile.getDistanceTo(ft) < dSE)
                    return true;
            }
        }
        return false;
    },

    // Gen 91 Step 0.1: True iff _foe is an unengaged melee enemy funneled into an allied Spearwall (d in 2..3)
    // and cannot walk+strike any fragile unshielded ally this turn.
    function isSpearwallFunnelPrey( _actor, _foe, _info )
    {
        if (_actor == null || _foe == null || _info == null)
            return false;
        if (!this.isLivePlacedActor(_foe) || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        if (this.isRangedRole(_foe) || _foe.getIdealRange() > 1)
            return false;
        local fSkills = _foe.getSkills();
        if (fSkills.hasSkill("actives.throw_net") || fSkills.hasSkill("actives.hook") || fSkills.hasSkill("actives.repel"))
            return false;
        local ft = _foe.getTile();
        if (ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions()) > 0)
            return false;

        local myID = _actor.getID();
        local allies = ("AllAllies" in _info && _info.AllAllies != null) ? _info.AllAllies : _info.Brothers;
        local hasFunnelSpearman = false;
        foreach (s in allies)
        {
            if (!this.isLivePlacedActor(s) || s.getID() == myID || s.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            if (!s.getSkills().hasSkill("effects.spearwall"))
                continue;
            local st = s.getTile();
            local dSF = st.getDistanceTo(ft);
            if (dSF < 2 || dSF > 3)
                continue;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!st.hasNextTile(dir)) continue;
                local nb = st.getNextTile(dir);
                if (nb != null && nb.IsEmpty && ::Math.abs(nb.Level - st.Level) <= 1)
                {
                    local dn = nb.getDistanceTo(ft);
                    if (dn < dSF && (dn > 1 || ::Math.abs(nb.Level - ft.Level) <= 1))
                    {
                        hasFunnelSpearman = true;
                        break;
                    }
                }
            }
            if (hasFunnelSpearman)
                break;
        }
        if (!hasFunnelSpearman)
            return false;

        local foeAP = _foe.isTurnDone() ? _foe.getActionPointsMax() : _foe.getActionPoints();
        local hasCharge = fSkills.hasSkill("actives.charge");
        local walkSteps = _foe.getCurrentProperties().IsRooted ? 0 : ::Math.floor(::Math.max(0, foeAP - 4) / 2.0).tointeger();
        local foeReach = walkSteps + 1 + (hasCharge ? 1 : 0);

        foreach (al in _info.Brothers)
        {
            if (!this.isLivePlacedActor(al) || al.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            if (::BGP.hasShield(al))
                continue;
            local isFragileAlly = this.isRangedRole(al) || this.isCasterRole(al) || al.getHitpointsPct() < 0.65
                || (al.getArmor(::Const.BodyPart.Body) + al.getArmor(::Const.BodyPart.Head)) < 180;
            if (isFragileAlly && ft.getDistanceTo(al.getTile()) <= foeReach)
                return false;
        }
        return true;
    },

    // Gen 91 Step 0.1: True iff an unengaged ally within <= 2 hexes is ready to raise Spearwall in R1-R3
    // against an unengaged non-fleeing melee enemy at dist 2..4.
    function hasPreSpearwallYieldAlly( _actor, _info )
    {
        if (_actor == null || _info == null || ::Time.getRound() > 3)
            return false;
        if (_actor.isWaitActionSpent() || _actor.getSkills().hasSkill("actives.spearwall"))
            return false;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;

        local myID = _actor.getID();
        local allies = ("AllAllies" in _info && _info.AllAllies != null) ? _info.AllAllies : _info.Brothers;
        foreach (al in allies)
        {
            if (!this.isLivePlacedActor(al) || al.getID() == myID || al.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            if (al.isTurnDone() || al.getCurrentProperties().IsStunned)
                continue;
            local alTile = al.getTile();
            if (myTile.getDistanceTo(alTile) > 2 || alTile.getZoneOfControlCountOtherThan(al.getAlliedFactions()) > 0)
                continue;
            local alSk = al.getSkills();
            if (!alSk.hasSkill("actives.spearwall") || alSk.hasSkill("effects.spearwall"))
                continue;
            local spwSk = alSk.getSkillByID("actives.spearwall");
            if (spwSk == null || spwSk.isHidden() || !spwSk.isUsable())
                continue;
            if (al.getActionPoints() < 4)
                continue;
            local isUd = al.getFlags().has("undead");
            if (!isUd && al.getFatigueMax() > 0 && (al.getFatigueMax() - al.getFatigue()) < 35)
                continue;
            foreach (foe in _info.Enemies)
            {
                if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                    continue;
                if (this.isRangedRole(foe))
                    continue;
                local ft = foe.getTile();
                if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                    continue;
                local dAF = alTile.getDistanceTo(ft);
                if (dAF >= 2 && dAF <= 4)
                    return true;
            }
        }
        return false;
    },

    // Gen 91 Step 0.1: True iff _tile steps ahead of an unacted Spearwall-ready ally within <= 4 hexes
    // toward an unengaged melee enemy at d(al, E) in 2..4 in R1-R3.
    function isPreSpearwallForwardScreenTile( _actor, _tile, _info )
    {
        if (_actor == null || _tile == null || _info == null || ::Time.getRound() > 3)
            return false;
        if (this.isRangedRole(_actor) || _actor.getSkills().hasSkill("actives.spearwall"))
            return false;

        local myID = _actor.getID();
        local allies = ("AllAllies" in _info && _info.AllAllies != null) ? _info.AllAllies : _info.Brothers;
        foreach (al in allies)
        {
            if (!this.isLivePlacedActor(al) || al.getID() == myID || al.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            if (al.isTurnDone() || al.getCurrentProperties().IsStunned)
                continue;
            local alTile = al.getTile();
            if (_tile.getDistanceTo(alTile) > 4 || alTile.getZoneOfControlCountOtherThan(al.getAlliedFactions()) > 0)
                continue;
            local alSk = al.getSkills();
            if (!alSk.hasSkill("actives.spearwall") || alSk.hasSkill("effects.spearwall"))
                continue;
            local spwSk = alSk.getSkillByID("actives.spearwall");
            if (spwSk == null || spwSk.isHidden() || !spwSk.isUsable())
                continue;
            if (al.getActionPoints() < 4)
                continue;
            local isUd = al.getFlags().has("undead");
            if (!isUd && al.getFatigueMax() > 0 && (al.getFatigueMax() - al.getFatigue()) < 35)
                continue;
            foreach (foe in _info.Enemies)
            {
                if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                    continue;
                if (this.isRangedRole(foe))
                    continue;
                local ft = foe.getTile();
                if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                    continue;
                local dAF = alTile.getDistanceTo(ft);
                if (dAF >= 2 && dAF <= 4 && _tile.getDistanceTo(ft) < dAF)
                    return true;
            }
        }
        return false;
    }
}) F[_k] <- _v;
