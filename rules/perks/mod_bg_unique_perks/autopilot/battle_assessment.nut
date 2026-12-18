// Unit dynamic profiles, battlefield assessment, threat counters, and Shieldwall / aggro EV.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    function navSettings( _entity, _navigator )
    {
        local s = _navigator.createSettings();
        s.ActionPointCosts = _entity.getActionPointCosts();
        s.FatigueCosts = _entity.getFatigueCosts();
        s.FatigueCostFactor = 1.0;
        s.ActionPointCostPerLevel = _entity.getLevelActionPointCost();
        s.FatigueCostPerLevel = _entity.getLevelFatigueCost();
        s.MaxLevelDifference = _entity.getMaxTraversibleLevels();
        s.AllowZoneOfControlPassing = false;
        s.ZoneOfControlCost = ::Const.AI.Behavior.ZoneOfControlAPPenalty;
        s.AlliedFactions = _entity.getAlliedFactions();
        s.Faction = _entity.getFaction();
        return s;
    },

    // Estimate visible enemy offensive danger (weapons, skills, perks, Shieldwall state) for hotspot targeting.
    function foeOffenseThreat( _foe )
    {
        if (_foe == null || ::MSU.isNull(_foe)) return 0.5;
        local cp = _foe.getCurrentProperties();
        local bestDmg = (cp.getRegularDamageAverage() > 0 ? cp.getRegularDamageAverage().tofloat() : 35.0);
        local mh = _foe.getMainhandItem();
        local is2H = false;
        if (mh != null)
        {
            try {
                local avgW = (mh.getDamageMin() + mh.getDamageMax()) * 0.5;
                if (avgW > bestDmg) bestDmg = avgW;
                is2H = mh.isItemType(::Const.Items.ItemType.TwoHanded) && !::BGP.hasShield(_foe);
            } catch (e) {}
        }
        local isRanged = _foe.isArmedWithRangedWeapon();
        local skVal = ::Math.max(cp.getMeleeSkill(), isRanged ? cp.getRangedSkill() : 0);
        local thr = (bestDmg / 55.0) * (skVal / 68.0);
        if (is2H) thr *= 1.28;
        if (isRanged) thr *= 1.24;
        local fs = _foe.getSkills();
        if (fs.hasSkill("perk.berserk") || fs.hasSkill("perk.killing_frenzy")) thr *= 1.14;
        if (this.FeatureSwitches.EliteVolleyFocus)
        {
            if (fs.hasSkill("actives.fire_handgonne")) thr *= 1.38;
            else if (fs.hasSkill("actives.throw_daze_bomb") || fs.hasSkill("actives.throw_fire_bomb")) thr *= 1.28;
            else if (fs.hasSkill("actives.root") || fs.hasSkill("actives.insect_swarm")
                || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")) thr *= 1.25;
        }
        if (fs.hasSkill("effects.shieldwall") && ::BGP.hasShield(_foe)) thr *= 0.58;
        return ::Math.maxf(0.35, ::Math.minf(2.40, thr));
    },

    // Gen 58: Identify the frontline's highest-threat enemy hotspot with continuous frontline-distance decay
    // so distant map-edge enemies never outweigh the active spearhead / frontline breach pressuring our brothers!
    function computeFrontlineThreatHotspot( _originTile, _enemyTiles, _brothers = null )
    {
        local bros = _brothers != null ? _brothers : ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
        local frontBros = [];
        local vips = [];
        foreach (b in bros)
        {
            if (b == null || ::MSU.isNull(b) || !b.isAlive() || b.isDying() || !b.isPlacedOnMap()) continue;
            if (this.isCasterRole(b) || this.isRangedRole(b)) vips.push(b);
            else frontBros.push(b);
        }
        local bestTile = null;
        local bestScore = -1.0;
        if (_enemyTiles != null)
        {
            foreach (et in _enemyTiles)
            {
                if (et == null || !et.IsOccupiedByActor) continue;
                local foe = et.getEntity();
                if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying()) continue;
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing && bestTile != null) continue;
                local offThr = this.foeOffenseThreat(foe) + (foe.getSkills().hasSkill("racial.champion") ? 0.75 : 0.0);
                local clump = 0.0;
                foreach (et2 in _enemyTiles)
                {
                    if (et2 != null && et2.ID != et.ID && et2.getDistanceTo(et) <= 2)
                        clump += 0.40;
                }
                local pressure = 0.0;
                local minFbDist = 99;
                foreach (fb in frontBros)
                {
                    local bt = fb.getTile();
                    local d = et.getDistanceTo(bt);
                    if (d < minFbDist) minFbDist = d;
                    if (d <= 2)
                    {
                        local bz = bt.getZoneOfControlCountOtherThan(fb.getAlliedFactions());
                        pressure += 1.2 + ::Math.max(0, bz - 1) * 1.25 + (1.0 - fb.getHitpointsPct()) * 2.0;
                    }
                }
                local minVipDist = 99;
                foreach (vp in vips)
                {
                    local d = et.getDistanceTo(vp.getTile());
                    if (d < minVipDist) minVipDist = d;
                }
                if (minVipDist <= 5)
                    pressure += (6 - minVipDist) * 1.5;
                local origD = _originTile != null ? _originTile.getDistanceTo(et) : minFbDist;
                local effD = ::Math.min(minFbDist, ::Math.max(1, origD - 2));
                local proxMult = 6.0 / (2.5 + effD * 1.05);
                local sc = (offThr * 1.5 + clump + pressure) * proxMult;
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) sc *= 0.25;
                if (sc > bestScore)
                {
                    bestScore = sc;
                    bestTile = et;
                }
            }
        }
        return {
            Tile = bestTile,
            Score = bestScore,
            DistFromOrigin = (_originTile != null && bestTile != null) ? _originTile.getDistanceTo(bestTile) : 99
        };
    },

    function isRangedRole( _actor )
    {
        // If a former ranged brother switched to a melee weapon after running completely out of all ranged ammo, treat them as melee!
        local curMain = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain != null && !curMain.isItemType(::Const.Items.ItemType.RangedWeapon) && !this.hasAnyRangedAmmoLeft(_actor))
            return false;
        if ("_autopilot" in _actor.m && _actor.m._autopilot.ranged && !_actor.m._autopilot.throwing)
            return true;
        return _actor.isArmedWithRangedWeapon() && !("_autopilot" in _actor.m && _actor.m._autopilot.throwing);
    },

    function isCasterRole( _actor )
    {
        local skills = _actor.getSkills();
        return skills.hasSkill("actives.bgp_necro_raise") || skills.hasSkill("actives.raise_undead")
            || skills.hasSkill("actives.pale_summon_zombie") || skills.hasSkill("actives.pale_summon_skeleton")
            || skills.hasSkill("actives.horror") || skills.hasSkill("actives.miasma")
            || skills.hasSkill("actives.root") || skills.hasSkill("actives.insect_swarm");
    },

    function hasUsableRangedAmmo( _actor, _weapon )
    {
        if (_weapon == null)
            return false;
        local maxAmmo = 0;
        local curAmmo = 0;
        try { maxAmmo = _weapon.getAmmoMax(); curAmmo = _weapon.getAmmo(); } catch (e) { maxAmmo = 0; curAmmo = 0; }
        if (maxAmmo > 0)
            return curAmmo > 0;
        // Loaded crossbow / handgonne still has 1 chambered shot even when quiver hits 0.
        local loaded = false;
        try { if ("isLoaded" in _weapon) loaded = _weapon.isLoaded(); } catch (e) {}
        if (loaded)
            return true;
        local isBow = false, isCrossbow = false, isFirearm = false, isMusical = false;
        try {
            isBow = _weapon.isWeaponType(::Const.Items.WeaponType.Bow);
            isCrossbow = _weapon.isWeaponType(::Const.Items.WeaponType.Crossbow);
            isFirearm = _weapon.isWeaponType(::Const.Items.WeaponType.Firearm);
            isMusical = _weapon.isWeaponType(::Const.Items.WeaponType.Musical);
        } catch (e) {}
        if (isMusical)
            return false;
        // Slings / staves that do not consume ammo quivers have infinite ammo.
        if (!isBow && !isCrossbow && !isFirearm)
            return true;
        local wantType = null;
        try {
            if (isBow) wantType = ::Const.Items.AmmoType.Arrows;
            else if (isCrossbow) wantType = ::Const.Items.AmmoType.Bolts;
            else if (isFirearm) wantType = ::Const.Items.AmmoType.Powder;
        } catch (e) { wantType = null; }
        // Bow/crossbow/handgonne uses separate ammo slot; check ammo slot & matching backpack quivers.
        local items = _actor.getItems();
        local ammoItem = items.getItemAtSlot(::Const.ItemSlot.Ammo);
        if (ammoItem != null)
        {
            local a = 0;
            local aType = null;
            try { a = ammoItem.getAmmo(); aType = ammoItem.getAmmoType(); } catch (e) { a = 0; }
            if (a > 0 && (wantType == null || aType == null || aType == wantType))
                return true;
        }
        foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi == null || bi.getSlotType() != ::Const.ItemSlot.Ammo) continue;
            local ba = 0;
            local bType = null;
            try { ba = bi.getAmmo(); bType = bi.getAmmoType(); } catch (e) { ba = 0; }
            if (ba > 0 && (wantType == null || bType == null || bType == wantType))
                return true;
        }
        return false;
    },

    // Return true if _actor still has ANY usable ranged weapon ammo anywhere (equipped weapon, chamber, ammo slot, or backpack quivers/throwing bundles).
    function hasAnyRangedAmmoLeft( _actor )
    {
        local items = _actor.getItems();
        local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain != null && curMain.isItemType(::Const.Items.ItemType.RangedWeapon) && this.hasUsableRangedAmmo(_actor, curMain))
            return true;
        foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi != null && bi.isItemType(::Const.Items.ItemType.RangedWeapon) && this.hasUsableRangedAmmo(_actor, bi))
                return true;
        }
        return false;
    },

    // Late-battle out-of-ammo melee join: when an archer/crossbowman has 0 ranged ammo left anywhere,
    // has a backup melee weapon and healthy HP (>= 45%), and enemies are wounded/routing/late-battle, switch to melee and help surround!
    function shouldOutOfAmmoJoinMelee( _actor, _info )
    {
        if (this.isCasterRole(_actor) || _actor.getHitpointsPct() < 0.45)
            return false;
        if (this.hasAnyRangedAmmoLeft(_actor))
            return false;
        local curMain = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        local hasMelee = (curMain != null && !curMain.isItemType(::Const.Items.ItemType.RangedWeapon))
            || (this.findBestBagMeleeWeapon(_actor) != null);
        if (!hasMelee)
            return false;
        if (::Tactical.Entities.isEnemyRetreating())
            return true;
        local activeEnemies = 0;
        local fleeingEnemies = 0;
        local woundedOrStripped = 0;
        local engagedEnemies = 0;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            {
                ++fleeingEnemies;
                continue;
            }
            ++activeEnemies;
            local maxArm = foe.getArmorMax(::Const.BodyPart.Body);
            local stripped = maxArm >= 40 && foe.getArmor(::Const.BodyPart.Body) <= maxArm * 0.25;
            if (foe.getHitpointsPct() <= 0.70 || stripped
                || foe.getCurrentProperties().IsStunned || foe.getSkills().hasSkill("effects.net"))
                ++woundedOrStripped;
            if (foe.getTile().getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                ++engagedEnemies;
        }
        if (activeEnemies == 0 || fleeingEnemies >= activeEnemies)
            return true;
        local rnd = ::Time.getRound();
        if (rnd >= 5 && (woundedOrStripped * 2 >= activeEnemies || activeEnemies <= 5 || (engagedEnemies >= 2 && woundedOrStripped >= 2)))
            return true;
        if (rnd >= 8 && woundedOrStripped >= 1)
            return true;
        return false;
    },

    // Safely extract raw weapon item parameters (including inherited prototype `m` fields on named/modded items).
    function inspectWeaponRaw( _w )
    {
        local res = {
            IsMelee = false,
            IsRanged = false,
            Is2H = false,
            IsThrowing = false,
            IsBow = false,
            IsFirearm = false,
            IsCrossbowOrGun = false,
            DmgMin = 0,
            DmgMax = 0,
            AvgDmg = 0.0,
            ArmorMult = 1.0,
            DirectMult = 0.25,
            RangeMax = 1,
            AccBonus = 0
        };
        if (_w == null)
            return res;
        try { res.IsMelee = _w.isItemType(::Const.Items.ItemType.MeleeWeapon); } catch (e) {}
        try { res.IsRanged = _w.isItemType(::Const.Items.ItemType.RangedWeapon); } catch (e) {}
        try { res.Is2H = _w.isItemType(::Const.Items.ItemType.TwoHanded); } catch (e) {}
        try { res.IsThrowing = _w.isWeaponType(::Const.Items.WeaponType.Throwing) || (res.IsRanged && _w.isItemType(::Const.Items.ItemType.Ammo)); } catch (e) {}
        try { res.IsBow = _w.isWeaponType(::Const.Items.WeaponType.Bow); } catch (e) {}
        try { res.IsFirearm = _w.isWeaponType(::Const.Items.WeaponType.Firearm); } catch (e) {}
        try { res.IsCrossbowOrGun = _w.isWeaponType(::Const.Items.WeaponType.Crossbow) || res.IsFirearm; } catch (e) {}
        try { res.DmgMin = _w.m.RegularDamage; res.DmgMax = _w.m.RegularDamageMax; } catch (e) {}
        if (res.DmgMax <= 0)
        {
            try { res.DmgMin = _w.getDamageMin(); res.DmgMax = _w.getDamageMax(); } catch (e) {}
        }
        res.AvgDmg = (res.DmgMin + res.DmgMax) * 0.5;
        try { res.ArmorMult = _w.m.ArmorDamageMult; } catch (e) {}
        try { res.DirectMult = _w.m.DirectDamageMult; } catch (e) {}
        try { res.RangeMax = _w.getRangeMax(); } catch (e) { try { res.RangeMax = _w.m.RangeMax; } catch (e2) {} }
        try { res.AccBonus = _w.m.AdditionalAccuracy; } catch (e) {}
        return res;
    },

    // Build and cache a live, transparent capability profile for any visible unit (friend or foe) from publicly visible
    // TacticalTooltip information: live Attributes, StatusEffects & TemporaryInjuries, Perks, ActiveSkills, EquippedItems, and BagItems.
    function getUnitDynamicProfile( _unit )
    {
        local emptyProf = {
            Alive = false,
            CombatPower = 0.0,
            EffectiveEHP = 1.0,
            OffenseScore = 0.0,
            MeleeThreat = 0.0,
            RangedThreatScore = 0.0,
            KitScore = 0.0,
            BestMeleeHitDmg = 35.0,
            BestMeleeDirect = 0.25,
            BestMeleeArmMult = 1.0,
            BestRangedHitDmg = 35.0,
            BestRangedDirect = 0.30,
            BestRangedArmMult = 0.85,
            PrimaryMeleeAP = 4,
            MaxMeleeReach = 1,
            Has2HMelee = false,
            HasShield = false,
            HasBagShield = false,
            HasNet = false,
            HasTacticalPot = false,
            HasQuickSwap = false,
            HasProjectileRanged = false,
            IsCaster = false,
            IsCommandSupport = false,
            InjuryCount = 0
        };
        if (_unit == null || ::MSU.isNull(_unit) || !_unit.isAlive() || _unit.isDying() || !_unit.isPlacedOnMap())
            return emptyProf;
        local morale = _unit.getMoraleState();
        if (morale == ::Const.MoraleState.Fleeing)
            return emptyProf;

        local state = this.battleState();
        local curRnd = ::Time.getRound();
        if (!("UnitProfileRound" in state) || state.UnitProfileRound != curRnd)
        {
            state.UnitProfileRound <- curRnd;
            state.UnitProfileCache <- {};
            state.EnemyFieldAvg <- null;
        }
        local items = _unit.getItems();
        local mh = items != null ? items.getItemAtSlot(::Const.ItemSlot.Mainhand) : null;
        local oh = items != null ? items.getItemAtSlot(::Const.ItemSlot.Offhand) : null;
        local hp = _unit.getHitpoints();
        local bodyArm = _unit.getArmor(::Const.BodyPart.Body);
        local headArm = _unit.getArmor(::Const.BodyPart.Head);
        local ap = _unit.getActionPoints();
        local fat = _unit.getFatigue();
        local uKey = curRnd + ":" + _unit.getID() + ":" + hp + ":" + bodyArm + ":" + headArm
            + ":" + ap + ":" + fat + ":" + morale
            + ":" + (mh != null ? mh.getID() : "-") + ":" + (oh != null ? oh.getID() : "-");
        if ("UnitProfileCache" in state && (uKey in state.UnitProfileCache))
            return state.UnitProfileCache[uKey];

        local skills = _unit.getSkills();
        local cp = _unit.getCurrentProperties();
        local msk = 50, rsk = 40, mdef = 0, rdef = 0, brav = 45;
        local dmgTotMult = 1.0, meleeMult = 1.0, rangedMult = 1.0, armDmgMult = 1.0;
        local dirAdd = 0.0, dirMeleeAdd = 0.0, dirRangedAdd = 0.0, dirMult = 1.0;
        local recvMult = 1.0;
        local stunned = false, rooted = false;
        local propDmgMin = 0, propDmgMax = 0;
        try {
            msk = cp.getMeleeSkill();
            rsk = cp.getRangedSkill();
            mdef = cp.getMeleeDefense();
            rdef = cp.getRangedDefense();
            brav = cp.getBravery();
            stunned = cp.IsStunned;
            rooted = cp.IsRooted;
            dmgTotMult = cp.DamageTotalMult * cp.DamageRegularMult;
            meleeMult = cp.MeleeDamageMult * dmgTotMult;
            rangedMult = cp.RangedDamageMult * dmgTotMult;
            armDmgMult = cp.DamageArmorMult;
            dirAdd = cp.DamageDirectAdd;
            try { dirMeleeAdd = cp.DamageDirectMeleeAdd; } catch (e2) {}
            try { dirRangedAdd = cp.DamageDirectRangedAdd; } catch (e2) {}
            dirMult = cp.DamageDirectMult;
            recvMult = ::Math.maxf(0.22, cp.DamageReceivedTotalMult * cp.DamageReceivedRegularMult);
            propDmgMin = cp.DamageRegularMin;
            propDmgMax = cp.DamageRegularMax;
        } catch (e) {}

        local hasQuickSwap = skills.hasSkill("perk.quick_hands") || skills.hasSkill("perk.rf_hybridization");
        local hasBerserk = skills.hasSkill("perk.berserk");
        local hasDuelist = skills.hasSkill("perk.duelist");
        local hasVA = skills.hasSkill("perk.rf_vigorous_assault");
        local hasBF = skills.hasSkill("perk.battle_forged");
        local hasUnderdog = skills.hasSkill("perk.underdog");
        local hasNineLives = skills.hasSkill("perk.nine_lives");
        local hasShield = ::BGP.hasShield(_unit);
        local hasBagShield = false;
        local hasNet = skills.hasSkill("actives.throw_net");
        local hasTacticalPot = false;
        local injCnt = 0;
        try { injCnt = skills.getAllSkillsOfType(::Const.SkillType.TemporaryInjury).len(); } catch (e) {}

        local function isTacticalToolID( _id ) {
            if (_id == null) return { Net = false, Pot = false };
            local isN = (_id == "tool.throwing_net" || _id == "tool.reinforced_throwing_net");
            local isP = (_id.find("bomb") != null || _id.find("flask") != null || _id.find("pot") != null);
            return { Net = isN, Pot = isP };
        };
        if (oh != null)
        {
            local tid = null;
            try { tid = oh.getID(); } catch (e) {}
            local tc = isTacticalToolID(tid);
            if (tc.Net) hasNet = true;
            if (tc.Pot) hasTacticalPot = true;
        }

        // Evaluate equipped Mainhand + all Backpack items (weapons, throwing bundles, shields, nets, bombs/pots).
        local mhInfo = this.inspectWeaponRaw(mh);
        local bestMeleeDmg = 0.0;
        local bestMeleeDirect = 0.25;
        local bestMeleeArmMult = 1.0;
        local primaryMeleeAP = 4;
        local maxMeleeReach = ::Math.max(1, _unit.getIdealRange());
        local has2HMelee = false;
        local meleeFromBagOnly = false;

        if (mh != null && mhInfo.IsMelee)
        {
            local eqAvg = (propDmgMax > 0) ? ((propDmgMin + propDmgMax) * 0.5 * meleeMult) : (mhInfo.AvgDmg * meleeMult);
            if (!mhInfo.Is2H && oh == null && propDmgMax <= mhInfo.DmgMax)
                eqAvg *= 1.25;
            bestMeleeDmg = ::Math.maxf(20.0, eqAvg);
            bestMeleeDirect = ::Math.maxf(0.0, ::Math.minf(1.0, (mhInfo.DirectMult + dirAdd + dirMeleeAdd) * dirMult));
            bestMeleeArmMult = ::Math.maxf(0.4, mhInfo.ArmorMult * armDmgMult);
            primaryMeleeAP = mhInfo.Is2H ? 6 : 4;
            if (mhInfo.RangeMax > maxMeleeReach) maxMeleeReach = mhInfo.RangeMax;
            if (mhInfo.Is2H) has2HMelee = true;
        }
        else if (mh == null)
        {
            // Unarmed / natural monster attack (Unhold, Lindwurm, Ghoul, Direwolf, Geist, etc.) reads directly from CurrentProperties!
            local natAvg = (propDmgMin + propDmgMax) * 0.5 * meleeMult;
            if (natAvg > 5.0)
            {
                bestMeleeDmg = natAvg;
                bestMeleeDirect = ::Math.maxf(0.15, ::Math.minf(1.0, (0.30 + dirAdd + dirMeleeAdd) * dirMult));
                bestMeleeArmMult = ::Math.maxf(0.5, armDmgMult);
                primaryMeleeAP = (_unit.getActionPointsMax() >= 8 && natAvg < 65.0) ? 4 : 6;
            }
        }

        local mainRangedScore = 0.0;
        local bagRangedScore = 0.0;
        local bestRangedHitDmg = 35.0;
        local bestRangedDirect = 0.30;
        local bestRangedArmMult = 0.85;
        local hasMainProj = false;
        local hasBagProj = false;

        local self = this;
        local function scoreRangedWeapon( _rw, _rwInfo, _inBag ) {
            if (_rw == null || !_rwInfo.IsRanged || !self.hasUsableRangedAmmo(_unit, _rw))
                return 0.0;
            local rawAvg = (_inBag || propDmgMax <= 0)
                ? (_rwInfo.AvgDmg * rangedMult)
                : ((propDmgMin + propDmgMax) * 0.5 * rangedMult);
            if (rawAvg <= 1.0) rawAvg = 35.0;
            local dPen = ::Math.maxf(0.10, ::Math.minf(1.0, (_rwInfo.DirectMult + dirAdd + dirRangedAdd + (_rwInfo.IsThrowing && hasDuelist ? 0.25 : 0.0)) * dirMult));
            if (!_inBag || rawAvg > bestRangedHitDmg)
            {
                bestRangedHitDmg = rawAvg;
                bestRangedDirect = dPen;
                bestRangedArmMult = ::Math.maxf(0.4, _rwInfo.ArmorMult * armDmgMult);
            }
            local effAcc = rsk + _rwInfo.AccBonus;
            local accFactor = ::Math.maxf(0.45, ::Math.minf(1.26, (effAcc - 25.0) / 50.0));
            local dmgFactor = ::Math.maxf(0.55, ::Math.minf(1.28, (rawAvg * (0.65 + 0.55 * dPen)) / 62.0));
            local baseR = _rwInfo.IsThrowing ? 0.95 : ((_rwInfo.IsFirearm && _rwInfo.RangeMax <= 3) ? 0.70 : (_rwInfo.IsCrossbowOrGun ? 2.35 : 2.15));
            if (!_rwInfo.IsThrowing && _rwInfo.IsBow && ap >= 8)
                baseR += 0.15;
            local sc = baseR * accFactor * dmgFactor;
            if (_inBag)
                sc *= hasQuickSwap ? 0.85 : 0.52;
            return sc;
        };

        if (mh != null && mhInfo.IsRanged)
        {
            mainRangedScore = scoreRangedWeapon(mh, mhInfo, false);
            if (mainRangedScore > 0.05) hasMainProj = true;
        }

        if (items != null)
        {
            foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
            {
                if (bi == null) continue;
                local bid = null;
                try { bid = bi.getID(); } catch (e) {}
                local tc = isTacticalToolID(bid);
                if (tc.Net) hasNet = true;
                if (tc.Pot) hasTacticalPot = true;
                local isSh = false;
                try { isSh = bi.isItemType(::Const.Items.ItemType.Shield); } catch (e) {}
                if (isSh) hasBagShield = true;

                local bwInfo = this.inspectWeaponRaw(bi);
                if (bwInfo.IsMelee)
                {
                    local swapMult = hasQuickSwap ? 0.92 : 0.74;
                    local bDmg = bwInfo.AvgDmg * meleeMult * (!bwInfo.Is2H ? (hasDuelist ? 1.25 : 1.15) : 1.0) * swapMult;
                    if (bDmg > bestMeleeDmg)
                    {
                        bestMeleeDmg = bDmg;
                        bestMeleeDirect = ::Math.maxf(0.0, ::Math.minf(1.0, (bwInfo.DirectMult + (hasDuelist && !bwInfo.Is2H ? 0.25 : 0.0) + dirAdd + dirMeleeAdd) * dirMult));
                        bestMeleeArmMult = ::Math.maxf(0.4, bwInfo.ArmorMult * armDmgMult);
                        primaryMeleeAP = bwInfo.Is2H ? 6 : 4;
                        meleeFromBagOnly = !(mh != null && mhInfo.IsMelee);
                    }
                    if (bwInfo.Is2H && hasQuickSwap) has2HMelee = true;
                    if (bwInfo.RangeMax > maxMeleeReach && hasQuickSwap) maxMeleeReach = bwInfo.RangeMax;
                }
                if (bwInfo.IsRanged)
                {
                    local brs = scoreRangedWeapon(bi, bwInfo, true);
                    if (brs > bagRangedScore) bagRangedScore = brs;
                    if (brs > 0.05) hasBagProj = true;
                }
            }
        }
        if (bestMeleeDmg <= 1.0)
            bestMeleeDmg = 28.0 * meleeMult;

        local rangedThreat = ::Math.maxf(mainRangedScore, bagRangedScore);
        if (mainRangedScore > 0.5 && bagRangedScore > 0.5 && hasQuickSwap)
            rangedThreat += 0.25;

        // Status, fatigue, injury, and morale condition multipliers.
        local maxFat = ::Math.max(1, _unit.getFatigueMax());
        local remFat = ::Math.max(0, maxFat - fat);
        local isExhausted = (maxFat >= 50 && fat >= 25 && (remFat <= 18 || fat.tofloat() / maxFat.tofloat() >= 0.85));
        local condMult = 1.0;
        if (stunned) condMult *= 0.45;
        if (rooted || skills.hasSkill("effects.net")) condMult *= 0.78;
        if (isExhausted) condMult *= 0.80;
        if (injCnt > 0) condMult *= ::Math.maxf(0.68, 1.0 - 0.09 * injCnt);
        if (morale == ::Const.MoraleState.Confident) condMult *= 1.12;
        else if (morale > ::Const.MoraleState.Confident) condMult *= 1.04;
        else if (morale == ::Const.MoraleState.Wavering) condMult *= 0.78;
        else if (morale == ::Const.MoraleState.Breaking) condMult *= 0.52;
        if (skills.hasSkill("effects.possessed_undead") || skills.hasSkill("effects.bgp_necro_infusion"))
            condMult *= 1.22;

        rangedThreat *= condMult;

        // Effective Survivability (live HP + live Head/Body armor with Battle Forged / Nimble / Indomitable / MDef / Nine Lives).
        local nmbMult = 1.0;
        local nmb = skills.getSkillByID("perk.nimble");
        if (nmb != null)
        {
            try { nmbMult = ::Math.maxf(0.38, ::Math.minf(1.0, nmb.getChance())); } catch (e) { nmbMult = 0.50; }
        }
        local effHP = hp.tofloat() / ::Math.maxf(0.22, recvMult * nmbMult);
        local bfMit = hasBF ? ::Math.maxf(0.38, 1.0 - 0.0005 * (bodyArm + headArm)) : 1.0;
        local effArm = (bodyArm * 0.68 + headArm * 0.32) / bfMit;
        local evadeMult = 1.0 + ::Math.maxf(-0.12, ::Math.minf(0.85, mdef * 0.013))
            + (hasUnderdog ? 0.08 : 0.0)
            + (hasNineLives ? 0.12 : 0.0)
            + (skills.hasSkill("effects.riposte") ? 0.10 : 0.0);
        local effectiveEHP = ::Math.maxf(25.0, (effHP + effArm * 0.82) * evadeMult * (stunned ? 0.55 : 1.0));

        // Dynamic Offensive & Tactical Kit Score (V1.5.0 7-AP aware swing count + active Shieldwall offense discount).
        local maxAP = _unit.getActionPointsMax();
        local canDoubleSwing = (primaryMeleeAP <= 4 && maxAP >= primaryMeleeAP * 2);
        local canStepAndSwing = (maxAP >= primaryMeleeAP + 2);
        local swings = canDoubleSwing ? (isExhausted ? 1.0 : 1.72)
            : (canStepAndSwing ? (isExhausted ? 0.72 : 1.05) : (isExhausted ? 0.62 : 0.85));
        if (hasBerserk) swings += 0.20;
        if (hasVA) swings += 0.12;
        if (ap >= 12) swings += 0.45;
        local mskFactor = ::Math.maxf(0.28, ::Math.minf(1.45, (msk - 18.0) / 58.0));
        local penFactor = 0.65 + 0.55 * bestMeleeDirect + 0.18 * ::Math.maxf(-0.25, ::Math.minf(0.60, bestMeleeArmMult - 1.0));
        local swOffMult = skills.hasSkill("effects.shieldwall") ? 0.62 : 1.0;
        local meleeOff = bestMeleeDmg * swings * mskFactor * penFactor * (meleeFromBagOnly ? 0.72 : 1.0) * swOffMult * condMult;
        local rangedOff = rangedThreat * 30.0;

        local isCaster = false;
        foreach (sid in this.EnemyCasterSkills)
        {
            if (skills.hasSkill(sid)) { isCaster = true; break; }
        }
        if (!isCaster && (skills.hasSkill("actives.bgp_necro_raise") || skills.hasSkill("actives.pale_summon_zombie")
            || skills.hasSkill("actives.pale_summon_skeleton") || skills.hasSkill("actives.bgp_corpse_explosion")))
            isCaster = true;

        local isCommandSupport = skills.hasSkill("actives.rally_the_troops") || skills.hasSkill("actives.barbarian_drum")
            || skills.hasSkill("actives.drums_of_war")
            || skills.hasSkill("actives.warcry") || skills.hasSkill("actives.rf_command")
            || skills.hasSkill("actives.rf_hold_steady") || skills.hasSkill("perk.captain")
            || skills.hasSkill("perk.inspiring_presence") || skills.hasSkill("effects.rf_faction_banner");

        local kitScore = 0.0;
        if (isCaster) kitScore += 46.0;
        if (skills.hasSkill("actives.ghastly_touch")) kitScore += 38.0;
        if (isCommandSupport) kitScore += 22.0;
        if (hasNet) kitScore += 15.0;
        if (hasTacticalPot) kitScore += 12.0;
        if (skills.hasSkill("actives.charge") || skills.hasSkill("actives.line_breaker") || skills.hasSkill("actives.rf_pummel"))
            kitScore += 14.0;
        if (skills.hasSkill("actives.hook") || skills.hasSkill("actives.repel") || skills.hasSkill("actives.strike_down") || skills.hasSkill("actives.knock_out"))
            kitScore += 10.0;
        if (skills.hasSkill("actives.footwork") || skills.hasSkill("actives.rf_move_under_cover") || skills.hasSkill("actives.rotation"))
            kitScore += 9.0;
        if (skills.hasSkill("actives.taunt") || skills.hasSkill("actives.adrenaline"))
            kitScore += 7.0;
        if (maxMeleeReach >= 2)
            kitScore += 10.0;
        kitScore *= condMult;

        local offenseScore = ::Math.maxf(meleeOff, rangedOff) + kitScore;
        local meleeThreat = meleeOff / 52.0;
        local combatPower = ::Math.maxf(0.18, (effectiveEHP / 215.0) * 0.38 + (offenseScore / 78.0) * 0.62);

        local prof = {
            Alive = true,
            CombatPower = combatPower,
            EffectiveEHP = effectiveEHP,
            OffenseScore = offenseScore,
            MeleeThreat = meleeThreat,
            RangedThreatScore = rangedThreat,
            KitScore = kitScore,
            BestMeleeHitDmg = bestMeleeDmg,
            BestMeleeDirect = bestMeleeDirect,
            BestMeleeArmMult = bestMeleeArmMult,
            BestRangedHitDmg = bestRangedHitDmg,
            BestRangedDirect = bestRangedDirect,
            BestRangedArmMult = bestRangedArmMult,
            PrimaryMeleeAP = primaryMeleeAP,
            MaxMeleeReach = maxMeleeReach,
            Has2HMelee = has2HMelee,
            HasShield = hasShield,
            HasBagShield = hasBagShield,
            HasNet = hasNet,
            HasTacticalPot = hasTacticalPot,
            HasQuickSwap = hasQuickSwap,
            HasProjectileRanged = (hasMainProj || (hasBagProj && hasQuickSwap)),
            IsCaster = isCaster,
            IsCommandSupport = isCommandSupport,
            InjuryCount = injCnt
        };
        if ("UnitProfileCache" in state)
            state.UnitProfileCache[uKey] <- prof;
        return prof;
    },

    function unitRangedScore( _actor, _isEnemy )
    {
        if (::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying() || !_actor.isPlacedOnMap())
            return 0.0;
        if (_actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return 0.0;
        local skills = _actor.getSkills();
        local prof = this.getUnitDynamicProfile(_actor);
        if (_isEnemy)
        {
            foreach (sid in this.EnemyCasterSkills)
            {
                if (skills.hasSkill(sid))
                    return ::Math.maxf(2.5, prof.RangedThreatScore);
            }
        }
        local score = prof.RangedThreatScore;
        if (!_isEnemy && score < 1.0)
        {
            // Only true ranged spells count; pale_corpse_shot is shared by all Scourge melee bros and must not inflate ranged score.
            if (skills.hasSkill("actives.pale_weaken") || skills.hasSkill("actives.pale_arrow_rain"))
                score = 1.0;
        }
        return score;
    },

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
    },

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
        local bodyArm = _actor.getArmor(::Const.BodyPart.Body);
        local headArm = _actor.getArmor(::Const.BodyPart.Head);
        local effArm = bodyArm * 0.72 + headArm * 0.28;
        local skills = _actor.getSkills();
        local bfMult = skills.hasSkill("perk.battle_forged")
            ? ::Math.maxf(0.38, 1.0 - 0.0005 * (bodyArm + headArm))
            : 1.0;
        local nmbMult = 1.0;
        local nmb = skills.getSkillByID("perk.nimble");
        if (nmb != null)
        {
            try { nmbMult = ::Math.maxf(0.38, ::Math.minf(1.0, nmb.getChance())); } catch (e) { nmbMult = 0.50; }
        }
        local recvMult = 1.0;
        try {
            local cp = _actor.getCurrentProperties();
            recvMult = ::Math.maxf(0.25, cp.DamageReceivedTotalMult * cp.DamageReceivedRegularMult);
        } catch (e) {}

        local rawArmImpact = _rawDmg * ::Math.maxf(0.4, _armMult) * bfMult * recvMult;
        local armHit = ::Math.minf(effArm, rawArmImpact);
        local remArm = ::Math.maxf(0.0, effArm - armHit);
        local brokeFrac = (effArm <= 0.0) ? 1.0 : ::Math.maxf(0.0, 1.0 - effArm / ::Math.maxf(1.0, rawArmImpact));
        local overflowHP = _rawDmg * brokeFrac;
        local throughHP = (brokeFrac < 1.0) ? ::Math.maxf(0.0, _rawDmg * _directMult - remArm * 0.10) : 0.0;
        local realHPLoss = ::Math.minf(_rawDmg, throughHP + overflowHP) * nmbMult * recvMult;
        local armWeight = (effArm >= 140.0) ? 0.22 : (effArm >= 70.0 ? 0.28 : 0.35);
        return realHPLoss + armHit * armWeight;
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

        // Effective damage mitigation multiplier on _actor (Battle Forged heavy armor / Nimble reduce effective threat slightly).
        local mitMult = 1.0;
        if (_actor.getSkills().hasSkill("perk.battle_forged") && _actor.getArmor(::Const.BodyPart.Body) >= 150)
            mitMult = 0.78;
        else if (_actor.getSkills().hasSkill("perk.nimble") && _actor.getHitpointsPct() > 0.50)
            mitMult = 0.72;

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
            if (dist > foeReach + 1) continue;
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

        local mitMult = 1.0;
        if (_actor.getSkills().hasSkill("perk.battle_forged") && _actor.getArmor(::Const.BodyPart.Body) >= 150)
            mitMult = 0.78;
        else if (_actor.getSkills().hasSkill("perk.nimble") && myHP > 0.50)
            mitMult = 0.72;

        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap()) continue;
            if (foe.getID() == _ignoreFoeID) continue;
            if (!this.isDangerousMeleeEnemy(foe)) continue;

            local ft = foe.getTile();
            local foeReach = ::Math.max(1, foe.getIdealRange());
            local dist = _tile.getDistanceTo(ft);
            if (dist > foeReach || ::Math.abs(ft.Level - _tile.Level) > 1) continue;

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
            res.ExpectedDmg += turnWeight * pTgt * swings * hitEqDmg * (hitMe / 100.0);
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
