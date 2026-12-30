// Navigation settings, weapon inspection, dynamic unit tactical profiles, and role/ammo classification.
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
        local cp = _unit.getCurrentProperties(), skills = _unit.getSkills();
        local mounted = "PaleSovereign" in ::getroottable() ? ::PaleSovereign.Mounts.getState(_unit) : null;
        local steed = mounted!=null && mounted.Riding && mounted.Record!=null ? mounted.Record : null;
        local uKey = curRnd + ":" + _unit.getID() + ":" + hp + ":" + bodyArm + ":" + headArm
            + ":" + ap + ":" + fat + ":" + morale + ":" + cp.IsRooted + ":" + cp.IsStunned
            + ":" + skills.m.Skills.len() + ":" + _unit.getTile().ID
            + ":" + (steed==null?"-":steed.Mount+"."+steed.Dur+"."+steed.ArmorVal+"."+::PaleSovereign.Flight.isAirborne(_unit))
            + ":" + (mh != null ? mh.getID() : "-") + ":" + (oh != null ? oh.getID() : "-");
        if ("UnitProfileCache" in state && (uKey in state.UnitProfileCache))
            return state.UnitProfileCache[uKey];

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

        // Frontier beasts set the damage on their natural actives, not on a weapon.
        if (mh==null && "PaleSovereign" in ::getroottable() && "FH" in ::PaleSovereign)
        {
            foreach (key in ["mammoth_wild_sweep","rock_unhold_smash","bog_unhold_mire_slam"])
            {
                local natural=skills.getSkillByID("actives."+key);
                if (natural==null || natural.isGarbage() || natural.isHidden()) continue;
                local def=::PaleSovereign.FH.Actions[key], roll=def[9];
                local avg=(roll[0]+roll[1])*0.5*meleeMult;
                if (avg<=bestMeleeDmg) continue;
                bestMeleeDmg=avg; bestMeleeDirect=roll[3]; bestMeleeArmMult=roll[2];
                primaryMeleeAP=::Math.max(1,natural.getActionPointCost());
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
        local defense=A.defenseFactors(skills);
        local resist=1.0, armorFactor=defense.Wear;
        if ("Elemental" in ::getroottable() && ::Elemental.enabled())
            resist=1.0-::Elemental.percent(::Elemental.sheet(_unit),0)*0.01;
        local effHP=hp.tofloat()/::Math.maxf(0.20,recvMult*defense.HP*resist);
        local bfMit=hasBF ? ::Math.maxf(0.38,1.0-0.0005*(bodyArm+headArm)) : 1.0;
        local effArm=(bodyArm*0.68+headArm*0.32)/::Math.maxf(0.22,bfMit*armorFactor);
        local share=0;
        if (steed!=null && steed.Dur>0)
        {
            share=::PaleSovereign.Mounts.shareOf(mounted.Family.ID,mounted.Rider,steed.Mount,steed);
            // A rider's head is never covered by the mount. Limit the gain to
            // damage the rider could actually share before falling.
            effHP+=::Math.minf(steed.Dur+0.35*steed.ArmorVal,effHP*0.68*share/::Math.maxf(1.0,100-share));
        }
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
            || skills.hasSkill("perk.inspiring_presence") || skills.hasSkill("effects.rf_faction_banner")
            || skills.hasSkill("actives.fh_skald_song") || skills.hasSkill("actives.pale_fh_khan_warcry")
            || skills.hasSkill("actives.fh_scar_roar") || skills.hasSkill("actives.fh_blood_roar")
            || skills.hasSkill("actives.fh_wyvern_howl") || skills.hasSkill("actives.pale_fh_vizier_decree")
            || skills.hasSkill("actives.pale_fh_marshal_rally") || skills.hasSkill("actives.pale_conqueror_imperial_edict");

        local kitScore = 0.0;
        if (isCaster) kitScore += 46.0;
        if (skills.hasSkill("actives.mammoth_wild_charge") || skills.hasSkill("actives.rock_unhold_shoulder_ram")
            || skills.hasSkill("actives.orc_scar_pounce") || skills.hasSkill("actives.pale_beast_charge")) kitScore+=13;
        if (skills.hasSkill("actives.mammoth_stomp") || skills.hasSkill("actives.rock_unhold_quake")
            || skills.hasSkill("actives.pale_flamewing_breath") || skills.hasSkill("actives.pale_conqueror_obelisk_cleave")) kitScore+=19;
        if (skills.hasSkill("actives.pale_giant_spider_web")) kitScore+=14;
        if (steed!=null && mounted.Family.Charge!=null) kitScore+=11;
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
            Protection = {
                Body=bodyArm, Head=headArm, Phys=resist, HP=defense.HP*cp.DamageReceivedTotalMult*cp.DamageReceivedRegularMult,
                Wear=armorFactor*bfMit*cp.DamageReceivedTotalMult*cp.DamageReceivedArmorMult,
                Direct=cp.DamageReceivedDirectMult, Share=share*0.01, Mount=steed==null?0:steed.Dur
            },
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
    }
}) F[_k] <- _v;
