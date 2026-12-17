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
                if (!skill.isUsableOn(ft, dest))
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
            if (plan != null && !this.isBadOpeningProtrusionOrDescent(_actor, plan.Tile, plan.Enemy, info))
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
                        && (info.EngagedBrothers == 0 || spwPot.UnscreenedDist2 >= 1))
                        return { Hold = false, Info = info, StrikePlan = null };
                }
            }
            return { Hold = true, Info = info, StrikePlan = null };
        }
        if (info.EngagedBrothers > 0 || info.FrontlineMinDist <= 2)
            return { Hold = false, Info = info, StrikePlan = null };
        return { Hold = true, Info = info, StrikePlan = null };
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
    function hasThreatBeforeNextTurn( _actor, _enemies )
    {
        local myTile = _actor.getTile();
        local myFatRec = 15;
        try { myFatRec = _actor.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { myFatRec = 15; }
        local myNextIni = _actor.getInitiative() + ::Math.min(_actor.getFatigue(), myFatRec);
        local count = 0;
        local maxHit = 0;
        local urgentThisRound = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            local canReach = (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                || (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1);
            if (!canReach) continue;
            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local eFatRec = 15;
                try { eFatRec = foe.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { eFatRec = 15; }
                local eNextIni = foe.getInitiative() + ::Math.min(foe.getFatigue(), eFatRec);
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

    // Detect whether stepping onto _destTile puts a melee brother at elevation disadvantage below an uphill melee/polearm enemy
    // (or inside an unengaged uphill 2-tile polearm's reach), which locks enemies ON their high ground instead of luring them down.
    function isUphillMeleeTrap( _destTile, _actor, _info )
    {
        local emptyRes = { IsTrap = false, PolearmTrap = false, UphillCount = 0 };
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
            // Always allow peeling an uphill enemy breaching our Mentor, or finishing a critically dying foe.
            if (chiefTile != null && adj.getDistanceTo(chiefTile) <= 2)
                continue;
            if (occ.getHitpoints() <= 24)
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

        return {
            IsTrap = uphillCount > 0,
            PolearmTrap = polearmTrap,
            UphillCount = uphillCount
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
    function computeWaitCrossoverThreats( _actor, _info )
    {
        if (_actor == null || _info == null)
            return 0;
        local hasRel = _actor.getSkills().hasSkill("perk.relentless");
        local iHaveAdr = _actor.getSkills().hasSkill("effects.adrenaline");
        if (hasRel && iHaveAdr)
            return 0;
        local myInit = 0.0;
        try { myInit = _actor.getInitiative().tofloat(); } catch (e) { return 0; }
        local myNextWait = myInit * 0.75;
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
                try { eInit = foe.getInitiative().tofloat(); } catch (e) { continue; }
                if (foe.isWaitActionSpent() && !foe.getSkills().hasSkill("perk.relentless"))
                    eInit *= 0.75;
                if (myNextWait < eInit && eInit < myInit)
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
        local phase1Set = {};
        local totalAfterMe = 0;
        local usedBar = false;

        try {
            local bar = ::Tactical.TurnSequenceBar;
            if (bar != null && ("m" in bar) && ("CurrentEntities" in bar.m) && bar.m.CurrentEntities != null)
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
                if (bro.isWaitActionSpent()) continue;
                if (bro.getMoraleState() == ::Const.MoraleState.Fleeing || bro.getCurrentProperties().IsStunned) continue;
                phase1Allies.push(bro);
                phase1Set[bro.getID()] <- true;
            }
        }

        local phase1Shooters = 0;
        local shootersBeforeSlot = 0;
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
            Phase1Set = phase1Set,
            Phase1Shooters = phase1Shooters,
            ShootersBeforeSlot = shootersBeforeSlot,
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
    function evaluateTacticalWait( _actor, _info, _agent )
    {
        if (_actor == null || _info == null || _info.Enemies.len() == 0)
            return null;
        if (!::Autopilot.isUnderAIControl(_actor) || !::Autopilot.conf("bgpSmartFrontline"))
            return null;
        if (this.isCasterRole(_actor))
            return null;
        if (!this.canMeaningfullyWait(_actor))
            return null;
        // Gen 57: Never spend Wait mid-turn after spending AP (preserves Reforged Tempo, Vigorous Assault, Combo, and Reach!),
        // and never wipe `perk.rf_decisive` stacks once combat starts on Round 2+!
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
            && (_actor.getActionPointsMax() - _actor.getActionPoints()) <= 4
            && ::Time.getRound() <= 4);
        if ((!rngPerchReady && !engagedStepWaitOk && _actor.getActionPoints() < _actor.getActionPointsMax()) || _actor.getActionPoints() < 3
            || _actor.getCurrentProperties().IsStunned
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return null;
        if (::Time.getRound() >= 2 && _actor.getSkills().hasSkill("perk.rf_decisive"))
            return null;
        // Mode 4b (Anti-Riposte Wait): Even during favorable/endgame cleanup (e.g. final surviving Riposting Knight),
        // wait in Phase 1 rather than feeding low-hit melee swings into enemy Riposte (lets Riposte expire or allies soften/surround first).
        if (_actor.getTile() != null
            && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0
            && !this.isRangedRole(_actor)
            && this.allInRangeMeleeBlockedByRiposte(_actor, _info))
        {
            local tbRip = this.inspectTurnBar(_actor, _info);
            if (tbRip.HasAnyoneLeftInPhase1 && tbRip.TotalAfterMe > 0 && !this.canKillActiveTargetNow(_actor, _info))
                return { Reason = "wait_riposte_avoid", Score = 545.0, SuppressMove = true, SuppressAttack = true };
        }
        // Never delay endgame cleanup, routing chases, CRUSHING/FAVORABLE mop-up, or urgent backline rescues/wounded retreats.
        if (::Tactical.Entities.isEnemyRetreating() || _info.IsCrushing
            || (_info.IsFavorable && _info.ActiveEnemies <= 4)
            || (_info.ActiveEnemies <= 2 && !_info.HasUndiscovered && (::Time.getRound() >= 4 || _info.EngagedBrothers > 0 || this.battleState().MeleeJoined))
            || ::Time.getRound() >= 10)
            return null;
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
        if (!tb.HasAnyoneLeftInPhase1 || tb.TotalAfterMe <= 0)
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

        // --- Mode 3 (Gen 90 Step 0.1C): Zero-Risk In-ZoC Surround (+5%/+10%) & Armor-Shred Synergy Wait ---
        // Triggers ONLY when ALL threats before our Phase-2 slot are zero (every in-reach foe already `isTurnDone()`,
        // zero `PreSlotWaitEnemies`, zero unscreened shooters unless shielded, `crossover == 0`, zero bleed/poison/hazard),
        // and an unacted Phase-1 melee ally can close surround (`<= 1` current surrounder) or crack `>= 150` armor first.
        if (inZoC && !isRanged && rnd <= 4
            && tb.PreSlotWaitEnemies.len() == 0
            && (tb.ShootersBeforeSlot == 0 || isShield || this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8))
            && this.computeWaitCrossoverThreats(_actor, _info) == 0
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
                if (myTile.getDistanceTo(ft) <= myReach && ::Math.abs(myTile.Level - ft.Level) <= 1)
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
                local hasSynergyAlly = false;
                foreach (rf in reachFoes)
                {
                    local rft = rf.getTile();
                    local curSurr = rft.getZoneOfControlCountOtherThan(rf.getAlliedFactions());
                    if (curSurr > 1) continue;
                    local needShred = (!selfIsShredder && rf.getArmor(::Const.BodyPart.Body) >= 150);
                    local hcMe = 80;
                    if (cheapestMeleeW != null)
                    {
                        try { hcMe = cheapestMeleeW.getHitchance(rf); } catch (eHC3) {}
                    }
                    local needSurr = (hcMe < 85);
                    if (!needSurr && !needShred) continue;
                    foreach (ally in tb.Phase1Allies)
                    {
                        if (ally.getID() == _actor.getID() || ally.getActionPoints() < 4
                            || this.isRangedRole(ally) || this.isCasterRole(ally)
                            || ally.getCurrentProperties().IsStunned || ally.getCurrentProperties().IsRooted)
                            continue;
                        local aTile = ally.getTile();
                        local dAF = aTile.getDistanceTo(rft);
                        local aw = ally.getMainhandItem();
                        local allyIsShredder = aw != null && (aw.isWeaponType(::Const.Items.WeaponType.Hammer)
                            || aw.isWeaponType(::Const.Items.WeaponType.Mace));
                        if (needShred && allyIsShredder && ally.getActionPoints() >= 6
                            && dAF <= ally.getIdealRange() && ::Math.abs(aTile.Level - rft.Level) <= 1)
                        {
                            hasSynergyAlly = true;
                            break;
                        }
                        if (dAF >= 2 && dAF <= 4)
                        {
                            local hasOpenAdj = false;
                            for (local dd = 0; dd < 6; ++dd)
                            {
                                if (!rft.hasNextTile(dd)) continue;
                                local nb = rft.getNextTile(dd);
                                if (nb.IsEmpty && ::Math.abs(nb.Level - rft.Level) <= 1 && aTile.getDistanceTo(nb) <= ::Math.floor(ally.getActionPoints() / 2))
                                { hasOpenAdj = true; break; }
                            }
                            if (hasOpenAdj && (needSurr || (needShred && allyIsShredder)))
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

        // --- Mode 4 (Gen 57): Safe `inZoC == 0` 2-Tile Polearm Stance-Expiry Wait ---
        // When an unengaged 2-tile Polearm (`!inZoC`) ONLY has `Shieldwall` / `Indomitable` targets within 1-turn reach,
        // at least one adjacent/2-tile target is pinned in allied ZoC and still in Phase 1 (`tb.Phase1Set`, so its stance expires before Phase 2!),
        // zero unacted/pre-slot shooters threaten `myTile` without cover, and waiting costs ZERO Next-Round Initiative crossovers (`crossover == 0`):
        if (!inZoC && !isShield && !isRanged && rnd >= 2 && _actor.getIdealRange() >= 2
            && (tb.ShootersBeforeSlot == 0 || this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8))
            && this.computeWaitCrossoverThreats(_actor, _info) == 0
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

        // --- Mode 1: Round 1 Phase 1 Coordinated Opener Wait (`r1_even_wait = 1.0`) & Gen 53 Outnumbered R2 Tank-First Sync ---
        if (!isShield && !inZoC && rnd == 1 && _info.EngagedBrothers == 0 && _info.EnemyMiasmaPriests == 0)
        {
            local enemyDist2 = false;
            foreach (foe in _info.Enemies)
                if (myTile.getDistanceTo(foe.getTile()) <= 2) { enemyDist2 = true; break; }
            if (!enemyDist2 && (_info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE"))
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
            if (isShield && tb.ShootersBeforeSlot == 0 && (tb.Phase1MeleeUphill > 0 || flatOpenerWait))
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
                local crossCnt = (rnd >= 2) ? this.computeWaitCrossoverThreats(_actor, _info) : 0;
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
        if (skills.hasSkill("racial.champion"))
            score += 2.2;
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
