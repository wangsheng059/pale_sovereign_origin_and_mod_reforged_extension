// Plan B JSON for cavalry: mounts, the marks they leave on others, and racial resistances.
// Keys are read by `MountState::from_json` (tools/headless_bb_rs/src/state/mount.rs).
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Order matches Rust `Hide::from_code` indices.
F.RacialHides <- ["racial.skeleton", "racial.alp", "racial.golem", "racial.schrat", "racial.serpent"];

F.jsonFields <- function( _fields )
{
    local out = "";
    foreach (key, value in _fields)
    {
        local kind = typeof value;
        if (kind == "array")
        {
            local list = "";
            foreach (i, entry in value)
                list += (i ? "," : "") + entry;
            value = "[" + list + "]";
        }
        else if (kind == "string")
            value = "\"" + value + "\"";
        else if (kind == "bool")
            value = value ? 1 : 0;
        out += (out == "" ? "\"" : ",\"") + key + "\":" + value;
    }
    return out;
};

F.serializeResistancesJson <- function( _actor, _skills, _properties )
{
    local out = "";
    foreach (i, id in this.RacialHides)
        if (_skills.hasSkill(id))
        {
            out = ",\"rcR\":" + (i + 1);
            break;
        }
    if (_properties.DamageReceivedFireMult != 1.0)
        out += ",\"fireM\":" + _properties.DamageReceivedFireMult;
    // Bonus bravery against mental attacks; Tier-3 prayer aura (+12) is computed dynamically by position in Rust.
    local kind = ::Const.MoraleCheckType.MentalAttack, resolve = _actor.getBravery(), aura = _skills.getSkillByID("effects.pale_crusader_aura_receiver");
    local add = _properties.MoraleCheckBravery[kind] - (aura != null && aura.m.ActiveTier == 3 ? 12 : 0);
    local mental = _skills.hasSkill("effects.pale_crusader_cleansed_zeal") ? 999 : (resolve + add) * _properties.MoraleCheckBraveryMult[kind] - resolve;
    if (mental != 0)
        out += ",\"brvM\":" + ::Math.minf(999, mental);
    return out;
};

// `_graveKnight`: an active Necropolis Knight's `effects.pale_necropolis_ride` skill on the board, or `null` if absent.
F.serializeMountJson <- function( _actor, _skills, _properties, _graveKnight )
{
    if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign))
        return "";
    local M = ::PaleSovereign.Mounts, out = {};
    this.captureMountMarks(_actor, _skills, _graveKnight, out);
    if (M.isVanillaWolfrider(_actor))
        out.wlf <- true;
    local state = M.getState(_actor);
    if (state != null)
    {
        local spectral = state.Rider == "spectral" ? _skills.getSkillByID("effects.pale_spectral_ride") : null;
        local isGathering = !state.Riding && spectral != null && spectral.m.Dissipated && !spectral.m.Recondensed;
        if (isGathering)
            out.rfT <- ::Math.max(1, 3 - spectral.m.DissipateTurnsWaited);
        if (state.Riding || isGathering)
        {
            this.captureMount(M, _actor, state, out);
            this.captureRide(M, _actor, state, _skills, _properties, out);
            this.captureCharge(M, _actor, state, out);
            this.captureOtherFooting(M, _actor, state, _properties, out);
        }
        else if (state.Dismounted && _actor.getActionPoints() <= 0)
            out.unh <- true;   // Unhorsed this turn: AP only recovers on the next round.
    }
    return out.len() == 0 ? "" : ",\"mt\":{" + this.jsonFields(out) + "}";
};

F.captureMountMarks <- function( _actor, _skills, _graveKnight, _out )
{
    foreach (key, id in { nm = "effects.pale_mount_nightmare_haunt_status", dw = "effects.pale_mount_frost_fang_status", uni = "effects.pale_mount_holy_charge_status", vn = "effects.pale_mount_serpent_venom_status" })
    {
        local mark = _skills.getSkillByID(id);
        if (mark == null || mark.isGarbage())
            continue;
        _out[key] <- mark.m.Turns;
        if (key == "vn")
            _out.vnR <- ::Math.max(0, mark.m.VenomRound);
    }
    local bleed = _skills.getSkillByID("effects.pale_mounted_bleed");
    if (bleed != null && !bleed.isGarbage())
    {
        _out.bl <- bleed.m.Damage;
        _out.blT <- bleed.m.TurnsLeft;
        _out.blR <- bleed.m.LastRound;
    }
    // Rider-only collision traits must survive a dismount, including a defender on foot.
    local rider = 0;
    foreach (bit, key in ["skel_tight_rein", "sb_knight_old_steed", "zombie_bulwark_mass", "ghost_phase_ride"])
        if (_skills.hasSkill("trait.pale_"+key)) rider = rider | (1 << bit);
    if (rider != 0) _out.uRide <- rider;
    if (_skills.hasSkill("effects.pale_mount_holy_aura_status"))
        _out.hol <- true;
    if (_skills.hasSkill("effects.pale_necropolis_ride"))
        _out.nec <- true;
    if (_graveKnight != null && _graveKnight.isLargeMonster(_actor))
        _out.big <- true;
    local ride = _skills.getSkillByID("perk.pale_sb_death_ride");
    if (ride != null && !ride.m.Used)
        _out.dR <- true;
    local charge = _skills.getSkillByID("effects.pale_death_charge");
    if (charge != null && charge.m.ChargeReady)
        _out.dC <- true;
};

// Spec Addendum 2 (#128): Unified `SizeClass` lookup across all 14 mount families (37 ground + 26 flying).
F.getPlanBMountSizeValue <- function( _mountID, _familyID = "" )
{
    local rt = ::getroottable();
    if ("PaleSovereign" in rt && ::PaleSovereign != null && "Flight" in ::PaleSovereign)
    {
        try {
            local sz = ::PaleSovereign.Flight.getMountSizeValue(_mountID);
            if (sz != null && sz > 0)
                return sz.tointeger();
        } catch (eMSz) {}
    }
    if (_familyID=="mammoth") return _mountID=="war_mammoth" || _mountID=="dread_war_mammoth"?11:9;
    if (_mountID == "bone_dragon")
        return 11;
    if (_mountID == "hellwolf_king" || _mountID == "wyvern_young")
        return 7;
    if (_mountID == "wyvern_tamed" || _mountID == "undead_wyvern" || _mountID == "nether_bone_wyvern"
        || _mountID == "tamed_gryphon" || _mountID == "royal_gryphon" || _mountID == "sanctum_gryphon"
        || _mountID == "undead_gryphon" || _mountID == "dread_gryphon")
        return 9;
    if (_familyID == "spider")
        return 3;
    if (_familyID == "wolf" || _familyID == "hyena" || _familyID == "hellhound" || _familyID == "vulture" || _familyID == "giant_bat" || _familyID == "bat")
        return 5;
    if (_familyID == "wyvern" || _familyID == "gryphon")
        return 9;
    // `horse`, `camel`, `boar`, `serpent`, `pegasus`, `raptor` (`eagle`) default to Large (7).
    return 7;
};

F.isPlanBFlyingFamilyID <- function( _familyID )
{
    return _familyID == "wyvern" || _familyID == "pegasus" || _familyID == "gryphon"
        || _familyID == "raptor" || _familyID == "eagle" || _familyID == "vulture"
        || _familyID == "giant_bat" || _familyID == "bat";
};

F.captureMount <- function( _m, _actor, _state, _out )
{
    local mount = _state.Mount, family = _state.Family, record = _state.Record, armor = _m.getArmorDef(_state);
    _out.id <- mount.ID;
    _out.fam <- family.ID;
    _out.sz <- this.getPlanBMountSizeValue(mount.ID, family.ID);
    _out.tier <- mount.Tier;
    _out.und <- mount.Undead || _state.Rider == "spectral";
    _out.rk <- _state.Rider == "spectral" ? 2 : (_state.Rider == "ghost" ? 1 : 0);
    _out.lt <- _m.isLight(_actor);
    local perks = 0;
    foreach (bit, perk in ["Combat", "Archery", "Trample", "Wheel", "Hooves"])
        if (_m.hasPerk(_actor, perk))
            perks = perks | (1 << bit);
    _out.pk <- perks;
    _out.dur <- record.Dur;
    _out.durM <- record.DurMax;
    _out.load <- _m.getLoadWeight(_actor);
    _out.fat <- _state.MountFat;
    _out.fatM <- _state.MountFatMax;
    // Broken shields and thrown nets reduce load weight: send zero-load base cap and per-weight slope for dynamic recalculation.
    local isUndead = mount.Undead || _state.Rider == "spectral";
    local traits = _m.Traits, stats = traits.index(record).Stats;
    _out.fatB <- [_m.calcMountFatigueMax(record.Mount, record.Armor, 0, _state.Rider == "spectral", _m.isChampRecord(record), record),
        traits.weightCoeff(record, isUndead), _m.MountFatMinMax];
    _out.fatR <- _state.MountFatRec;
    _out.mountBlood <- _m.isChampRecord(record) ? [5,3,3,5] : [0,0,0,0];
    if (family.ID=="mammoth")
    {
        local bits=0;
        foreach (i,key in ["siege_tusks","worn_tusks","winter_fleece","old_knee"])
            if (traits.hasTrait(record,key)) bits=bits | (1<<i);
        if (record.Armor=="mammoth_hide_war_harness") bits=bits | 16;
        if (record.Armor=="mammoth_iron_spiked_barding") bits=bits | 32;
        _out.mmG <- bits;
    }
    _out.shell <- record.Armor == "giant_spider_chitin_armor";
    _out.lightRule <- _m.getEffectiveMountProps(record.Mount).Light;
    _out.limitWeight <- _m.getEffectiveMountProps(record.Mount).LimitWeight;
    _out.sh <- _m.shareOf(family.ID, _state.Rider, mount.ID, record);
    local breathCost=traits.costDelta(_actor,"Breath");
    if (breathCost!=0) _out.tBreath <- breathCost;
    _out.rL <- mount.RangedLossMult;
    _out.skP <- mount.SkeletalPiercingResist;
    _out.fL <- mount.FireLossMult * (1.0 + traits.sumStat(record, "Fire") * 0.01);
    _out.rch <- family.Reach;
    local seat = _m.oldSaddle(_actor);
    _out.jolt <- traits.jolt(record, family, true) + seat;
    // Send only nonzero deltas needed when the preview changes layer, direction or barding.
    foreach (key in ["Jolt", "Charge", "RiderCharge", "Ram", "Straight", "AirRam", "Dive", "DiveMass",
                     "Physical", "Slash", "Intercept", "Wear", "Direct", "Pull", "PullLoss"])
        if (key in stats && stats[key] != 0) _out["t"+key] <- stats[key];
    if (seat!=0) _out.tJolt <- traits.sumStat(record,"Jolt") + seat;
    _out.rtf <- family.RangedTaxFree;
    _out.bog <- mount.BogTolerance > 0;
    _out.wR <- family.WheelRange;
    _out.noD <- mount.NoDaze;
    _out.kAp <- mount.KeepAP;
    _out.tmp <- _state.Temporary;
    _out.ini <- family.Initiative + (armor == null ? 0 : armor.Initiative) + traits.initiative(record, armor);
    local pull = _m.pullRule(_state);
    _out.pT <- pull.Threshold;
    _out.pL <- pull.Loss;
    if (armor == null)
        return;
    _out.sad <- record.ArmorVal;
    _out.sadW <- _m.ArmorClasses[armor.Class].MountFatPenalty;
    _out.sdCharge <- armor.ChargeFatigue;
    _out.blk <- armor.BlocksSpears;
    _out.imA <- armor.ID == "ironmane_boar_armor";
    _out.bls <- armor.ID == "blessed_barding" && record.ArmorVal > 0;
};

F.captureRide <- function( _m, _actor, _state, _skills, _properties, _out )
{
    local round = ::Time.getRound(), turn = _state.Turn, racial = _skills.getSkillByID(_m.RacialID);
    _out.on <- _state.Riding;
    _out.exp <- _state.Exposed;
    _out.mov <- turn.Moved;
    _out.ref <- turn.Refunded;
    _out.dis <- turn.Disengaged;
    _out.whl <- turn.Wheeled;
    _out.chg <- turn.Charged;
    _out.hnt <- turn.HuntUsed;
    _out.sht <- turn.ShotUsed;
    // Newly raised mounts cannot charge on the round they are raised (Spectral Charge is exempt).
    _out.cd <- _m.chargeCooldownLeft(_state, _actor);
    if (_state.Rider != "spectral" && "RaisedNoChargeRound" in _state && _state.RaisedNoChargeRound != null && round <= _state.RaisedNoChargeRound)
        _out.cd = ::Math.max(1, _out.cd);
    _out.wh <- _state.WheelUntil == null ? 0 : ::Math.max(0, _state.WheelUntil - round + 1);
    foreach (key, tile in { st = turn.StartTile, ot = turn.OwnTile })
        if (tile != null)
            _out[key] <- [tile.SquareCoords.X, tile.SquareCoords.Y];
    if (racial != null && _state.Riding)
    {
        _out.bR <- racial.m.AppliedReach;
        _out.bD <- racial.m.AppliedDefense;
    }
    if ("PaleMountPerkArmor" in _properties)
    {
        _out.pA <- _properties.PaleMountPerkArmor;
        _out.pH <- _properties.PaleMountPerkHP;
        _out.pD <- _properties.PaleMountPerkDirect;
    }
    local bite = _skills.getSkillByID("actives.pale_mount_bite"), fangs = _skills.getSkillByID("actives.pale_mount_serpent_bite");
    if (bite != null)
    {
        _out.bit <- ::Math.max(0, bite.getMaxNormalUses() - bite.m.UsesThisTurn);
        _out.fb <- bite.hasFreeBiteAvailable();
        _out.fbU <- _out.fb || bite.m.FreeBiteUsedRound == round || "HellwolfFreeUsedRound" in _state && _state.HellwolfFreeUsedRound == round;
    }
    else if (fangs != null)
        _out.bit <- ::Math.max(0, 1 - fangs.m.UsesThisTurn);
    local web = _skills.getSkillByID("actives.pale_mount_web");
    if (web != null)
    {
        _out.web <- ::Math.max(0, web.getMaxUses() - web.getUsesUsed());
        _out.webC <- web.getCooldownLeft();
        _out.webMax <- web.getMaxUses();
        _out.webPoison <- _m.poisonWeb(_state);
    }
    local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (weapon != null && weapon.getID() in _m.LightCrossbows)
        _out.lxb <- true;
    // Mounted ranged attacks add +25% fatigue (floored): export foot-to-mounted shot fatigue ratio.
    if (weapon != null && weapon.isItemType(::Const.Items.ItemType.RangedWeapon))
        foreach (shot in weapon.getSkills())
            if (shot.isAttack() && shot.isRanged() && shot.m.FatigueCost > 0)
            {
                _out.shR <- 1.0 - ::Math.floor(shot.m.FatigueCost * 0.2) / shot.m.FatigueCost.tofloat();
                break;
            }
};

F.captureCharge <- function( _m, _actor, _state, _out )
{
    local charge = _state.Family.Charge, mount = _state.Mount;
    if (charge == null)
        return;
    _out.ram <- charge.Ram;
    if (mount.ExtraRam != null && (mount.ID != "nightmare" || _m.Content.isNightBattle()))
        _out.ramX <- mount.ExtraRam;
    local swing = _m.getChargeAttack(_actor);
    if (swing != null)
        _out.swA <- swing.getBaseValue("ActionPointCost");
    _out.cR <- _m.chargeRange(_state);
    _out.cT <- charge.Turn == "any" ? 2 : (charge.Turn == "last" ? 1 : 0);
    local flags = 0;
    foreach (bit, key in ["IgnoreSpearwall", "IgnoreZoneOfControl", "IgnorePushback", "Forest", "Swamp", "Stagger", "Bleed", "Chill", "StunOnBlock", "TurnDowngrades"])
        if (charge[key])
            flags = flags | (1 << bit);
    _out.cF <- flags;
    _out.cZ <- charge.PassZones + mount.PassZones + (_m.hasPerk(_actor, "Hooves") ? 1 : 0);
    _out.cTr <- charge.TrampleMin;
    _out.cP <- charge.Push;
    _out.cA <- charge.ArmorDamageMult;
    _out.cAp <- charge.AP;
    // Keep the base quote so that a future launch uses its own tile.
    _out.cMf <- _m.chargeCost(_state, _state.Family.ID=="mammoth"?null:_actor).MountFatigue;
    _out.cCd <- _m.chargeCooldownOf(_state, _actor);
    if (_m.getActiveArmor(_state) == null)
        return;
    // Bare-mount charge range and fatigue once saddle armor breaks to 0.
    local bare = clone _state;
    bare.Record = clone _state.Record;
    bare.Record.ArmorVal = 0;
    _out.cRb <- _m.chargeRange(bare);
    _out.cMfb <- _m.chargeCost(bare).MountFatigue;
};

// Footing movement table after dismounting (or spectral recondensation), matching `actor.getActionPointCosts` / `getFatigueCosts`.
F.captureOtherFooting <- function( _m, _actor, _state, _properties, _out )
{
    local saved = _state.Riding ? _state.SavedMovement : null;
    local ap = saved != null ? saved.AP : _actor.m.ActionPointCosts, fatigue = saved != null ? saved.Fatigue : _actor.m.FatigueCosts;
    local shift = _state.Riding ? _m.MountFatStepRelief : -_m.MountFatStepRelief;
    local types = [], count = ::Math.min(12, ::Math.min(ap.len(), fatigue.len()));
    for (local i = 0; i < count; ++i)
    {
        types.push(::Math.max(1, (ap[i] + _properties.MovementAPCostAdditional) * _properties.MovementAPCostMult).tointeger());
        local mult=_properties.MovementFatigueCostMult*(_m.duneStep(_actor,i)?0.8:1.0);
        types.push(::Math.max(0, ::Math.round((fatigue[i] + _properties.MovementFatigueCostAdditional + shift) * mult).tointeger()));
    }
    if (count < 7)
        return;
    _out.ftTy <- types;
    _out.ftMv <- [types[4], types[5], types[8], types[9], types[12], types[13]];
    _out.ftLv <- _actor.getLevelFatigueCost();
};

// ------------------------- Lances (`state/lance.rs`) -------------------------
F.lanceFields <- function( _m, _actor, _lance )
{
    local item = _lance instanceof ::WeakTableRef ? _lance.get() : _lance;
    local out = { c = item.getCondition(), w = _m.getLanceChargeWear(_actor), s = _m.getLanceShieldDamageRange(item) };
    if (::PaleSovereign.isConsecratedItem(item))
        out.h <- true;
    if ("IsPaleNetherLance" in item.m && item.m.IsPaleNetherLance)
        out.n <- true;
    return "{" + this.jsonFields(out) + "}";
};

// Bagged weapons do not attach active skills; map primary attack by weapon category: [Type, Fatigue, HitBonus, DamageBits, IgnoresShield, MasteryProp].
F.MainAttackByType <- [
    ["Sword", 10, 5, 34, 0, "IsSpecializedInSwords"],
    ["Cleaver", 12, 0, 2, 0, "IsSpecializedInCleavers"],
    ["Axe", 13, 0, 2, 0, "IsSpecializedInAxes"],
    ["Flail", 13, 0, 4, 1, "IsSpecializedInFlails"],
    ["Hammer", 14, 0, 68, 0, "IsSpecializedInHammers"],
    ["Mace", 13, 0, 4, 0, "IsSpecializedInMaces"],
    ["Spear", 10, 10, 8, 0, "IsSpecializedInSpears"],
    ["Dagger", 7, 0, 8, 0, "IsSpecializedInDaggers"]
];

// Weapons whose `onEquip` overrides category default primary attack costs: [AP, Fatigue] by script name (named weapons look up `BaseItemScript`).
F.MainAttackByScript <- {
    ancient_spear = [4, 8], boar_spear = [4, 9], militia_spear = [4, 8], goblin_spear = [3, 8], goedendag = [5, 15],
    antler_cleaver = [4, 10], butchers_cleaver = [4, 9], falx = [4, 10], scramasax = [4, 11],
    bludgeon = [4, 11], claw_club = [4, 11], light_southern_mace = [4, 12], morning_star = [4, 12], nomad_mace = [4, 11],
    wooden_stick = [4, 10], broken_ancient_sword = [4, 8], falchion = [4, 9], saif = [4, 8], scimitar = [4, 9],
    shortsword = [4, 8], goblin_falchion = [3, 8], goblin_notched_blade = [3, 8], hand_axe = [4, 12], hatchet = [4, 10],
    military_pick = [4, 13], pickaxe = [4, 12], reinforced_wooden_flail = [4, 12], wooden_flail = [4, 11],
    dagger = [4, 6], knife = [4, 5],
    longsword = [6, 13], rhomphaia = [6, 13], warbrand = [6, 13], rf_greatsword = [5, 12], rf_two_handed_falchion = [6, 11],
    two_handed_saif = [6, 14], two_handed_mace = [6, 14], two_handed_wooden_hammer = [6, 13], two_handed_wooden_flail = [5, 13],
    rf_battle_axe = [4, 15], woodcutters_axe = [5, 15], hooked_blade = [6, 14], broken_bladed_pike = [6, 14], pitchfork = [6, 12], warfork = [6, 12],
    rf_reinforced_wooden_poleflail = [6, 13]
};

// Named weapon rolls modify item `DirectDamageMult`, whereas primary attack skills read the base item prototype's `DirectDamageMult`.
F.BaseDirect <- {};
F.getBaseDirect <- function( _item )
{
    if (!(_item.ClassNameHash in this.BaseDirect))
        this.BaseDirect[_item.ClassNameHash] <- ::new(::IO.scriptFilenameByHash(_item.ClassNameHash)).m.DirectDamageMult;
    return this.BaseDirect[_item.ClassNameHash];
};

// `[AP, Fatigue, HitBonus, MaxRange, DirectPct, DamageBits (matching skSlots), IgnoresShield]`; AP excludes mounted tax, Fatigue matches `skFatRaw`.
F.spareSkillRows <- function( _isLance, _item, _properties, _skills )
{
    local own = _item.m.FatigueOnSkillUse;
    if (own > 0 && _properties.IsProficientWithHeavyWeapons)
        own = 0;
    local lasting = _properties.FatigueEffectMult / this.trackedFatigueMult(_skills);
    local tired = @(_base, _mastered) ::Math.max(0, _base + own) * (_mastered ? ::Const.Combat.WeaponSpecFatigueMult : 1.0) * lasting;
    local direct = ::Math.round((_isLance ? _item.m.DirectDamageMult : this.getBaseDirect(_item)) * 100).tointeger();
    if (_isLance)
    {
        local mastered = _properties.IsSpecializedInSpears;
        return "[[4," + tired(14, mastered) + ",0,2," + direct + ",137,0],[4," + tired(12, mastered) + ",10,1," + direct + ",137,0]]";
    }
    local heavy = _item.isItemType(::Const.Items.ItemType.TwoHanded), fatigue = 13, hit = 0, damage = 4, ignoresShield = 0, mastered = false;
    foreach (row in this.MainAttackByType)
        if (_item.isWeaponType(::Const.Items.WeaponType[row[0]]))
        {
            fatigue = row[1];
            hit = row[2];
            damage = row[3];
            ignoresShield = row[4];
            mastered = _properties[row[5]];
            break;
        }
    local script = _item.ClassName;
    try { if (_item.m.BaseItemScript != null) script = split(_item.m.BaseItemScript, "/").top(); } catch (e) {}
    local cost = script in this.MainAttackByScript ? this.MainAttackByScript[script] : [heavy ? 6 : 4, heavy ? 15 : fatigue];
    local ap = cost[0] - (heavy && _properties.IsSpecializedInPolearms && _item.getRangeMax() == 2 ? 1 : 0);
    return "[[" + ap + "," + tired(cost[1], mastered) + "," + hit + "," + _item.getRangeMax() + "," + direct + "," + (damage | 129) + "," + ignoresShield + "]]";
};

F.weaponTypeBits <- function( _item )
{
    local bits = 0;
    foreach (bit, type in ["Polearm", "Cleaver", "Mace", "Hammer", "Sword", "Spear", "Flail", "Firearm", "Dagger", "Axe"])
        if (_item.isWeaponType(::Const.Items.WeaponType[type]))
            bits = bits | (1 << bit);
    return bits;
};

// `lnc`: equipped mainhand lance. `spr`: bag backup weapon selected by `mounts_ai.nut::evaluateLanceSwitch`, encoded as deltas vs mainhand.
F.serializeLanceJson <- function( _actor, _properties )
{
    if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign))
        return "";
    local M = ::PaleSovereign.Mounts, main = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (main == null || main == -1 || !main.isItemType(::Const.Items.ItemType.MeleeWeapon))
        return "";
    local held = M.isLance(main), out = held ? ",\"lnc\":" + this.lanceFields(M, _actor, main) : "";
    local spare = held ? M.AI.findBestBagBackupMelee(_actor) : (M.isMounted(_actor) ? M.AI.findIntactBagLance(_actor) : null);
    if (spare == null || _actor.getFlags().has("FH_Close"))
        return out;
    // Bagged weapons count at half stamina weight when `special.bag_fatigue` is active.
    local bagged = @(_item) _actor.getSkills().hasSkill("special.bag_fatigue") ? _item.getStaminaModifier() / 2 : 0;
    local resolve = @(_item) "PaleBraveryBonus" in _item.m ? _item.m.PaleBraveryBonus : 0;
    local fields = {
        g = [spare.m.RegularDamage - main.m.RegularDamage, spare.m.RegularDamageMax - main.m.RegularDamageMax,
            spare.m.ArmorDamageMult / ::Math.maxf(0.01, main.m.ArmorDamageMult), (spare.m.DirectDamageAdd - main.m.DirectDamageAdd) * 100,
            spare.m.Reach - main.m.Reach, spare.m.ChanceToHitHead - main.m.ChanceToHitHead,
            spare.getStaminaModifier() + bagged(main) - main.getStaminaModifier() - bagged(spare),
            resolve(spare) - resolve(main)],
        t = this.weaponTypeBits(spare),
        id = spare.getInstanceID(),
        dmg = main.m.RegularDamage + main.m.RegularDamageMax,
        friendly = M.AI.isFriendlyAIRider(_actor) ? 1 : 0,
        h2 = spare.isItemType(::Const.Items.ItemType.TwoHanded)
    };
    out += ",\"spr\":{" + this.jsonFields(fields) + ",\"sk\":" + this.spareSkillRows(!held, spare, _properties, _actor.getSkills())
        + (held ? "" : ",\"l\":" + this.lanceFields(M, _actor, spare)) + "}";
    // Keep the actual item class separate from inferred primary attack rows.
    out += ",\"sprClass\":\"" + spare.ClassName + "\"";
    if (_actor.getID() in M.AI.LanceSwitchRound)
        out += ",\"lncSw\":" + M.AI.LanceSwitchRound[_actor.getID()];
    return out;
};

// Order matches Rust `LanceRules::from_json`.
F.lanceRulesJson <- function( _m )
{
    return ",\"lncR\":[" + _m.LanceChargeDmgPerTile * 0.01 + "," + _m.LanceChargeDirectPerTile * 0.01 + "," + _m.LanceChargeArmorPerTile * 0.01
        + "," + _m.LanceCloseHitPenalty + "," + _m.LanceCloseDmgMult + "," + _m.LanceFootAPAdd + "," + _m.LanceFootHitPenalty
        + "," + _m.LanceFootDmgMult + "," + _m.LancePokeFootDmgMult + "]";
};

// Actor IDs already braced, pincered, or morale-checked by cavalry hooves on the current round.
F.serializeCavalryRoundJson <- function()
{
    if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !::PaleSovereign.Mounts.Battle.HasRiders)
        return "";
    local battle = ::PaleSovereign.Mounts.Battle, round = ::Time.getRound(), marks = {};
    foreach (key, rounds in { b = battle.BraceRounds, p = battle.PincerRounds, s = battle.MoraleRounds })
    {
        local ids = [];
        foreach (id, used in rounds)
            if (used == round)
                ids.push(id);
        if (ids.len() > 0)
            marks[key] <- ids;
    }
    return this.lanceRulesJson(::PaleSovereign.Mounts) + (marks.len() == 0 ? "" : ",\"cavR\":{" + this.jsonFields(marks) + "}");
};

// V6.3 offline channel snapshot. Sheet.Raw already includes the general
// magic bonus. Keep the raw columns so penetration is applied before caps.
F.channelWeaponJson <- function( actor, item )
{
    if (!("Elemental" in ::getroottable()) || !::Elemental.enabled() || item == null || ::MSU.isNull(item)
        || !item.isItemType(::Const.Items.ItemType.Weapon)) return "[]";
    local E=::Elemental, id=item.getID(), flags=E.storeGetFlags(item), w=::Const.Items.WeaponType;
    local hammer=item.isWeaponType(w.Hammer), heavy=hammer || item.isWeaponType(w.Mace) || item.isWeaponType(w.Flail);
    local bits=(hammer?1:0) | (heavy && E.has(actor,"perk.sundering_strikes")?2:0)
        | (id=="weapon.pale_fh_skullsplitter_hammer"?4:0) | (id=="weapon.pale_fh_sun_bow"?8:0)
        | (id=="weapon.moonblade"?16:0) | (id=="weapon.pale_fh_tide_crossbow"?32:0)
        | (item.isWeaponType(w.Throwing)?64:0);
    local out="["+bits+","+E.flag(flags,"PaleOilUses");
    foreach (withOil in [true,false])
    {
        local parts=E.fixedChannels(item,actor,withOil);
        out+=",["+parts.len();
        foreach (part in parts) out+=","+part.Col+","+part.Lo+","+part.Hi+","+part.Undead;
        out+="]";
        if (E.flag(flags,"PaleOilUses")==0) break;
    }
    return out+"]";
};

F.channelSnapshotJson <- function( actor, visibleIDs=null )
{
    if (!("Elemental" in ::getroottable()) || !::Elemental.enabled()) return "";
    local E=::Elemental, S=::PaleSovereign, M=S.Mounts, sh=E.sheet(actor), skills=actor.getSkills();
    local items=actor.getItems(), sl=::Const.ItemSlot, hand=items.getItemAtSlot(sl.Mainhand);
    local armor=E.equipped(actor,sl.Body), cloak=armor==null?null : ::BBFusion.upgrade(armor);
    local raw=clone sh.Raw, immune=0, bonus=array(8,0), layers=array(6,0), sources=array(6,-1), ticked=0;
    local near=E.nearMaster(actor), shield=E.has(actor,"perk.shield_expert");
    local bulwark=E.has(actor,"perk.rf_bulwark"), round=::Time.getRound();
    local strength=function(id)
    {
        local sk=skills.getSkillByID("effects."+id);
        if (!E.valid(sk) || sk.isGarbage()) return [0,0,0];
        return [sk.m.Strength,sk.m.Duration,sk.m.StartRound==round?1:0];
    };
    local rock=strength("fh_rock_fracture"), fracture=strength("fh_fracture"), freeze=strength("fh_frozen");
    // Peel out situational sources that must be recomputed after a move,
    // armor loss, expiration or stance change.
    if (rock[1]) raw[0]+=15;
    if (bulwark && actor.getArmor(::Const.BodyPart.Head)+actor.getArmor(::Const.BodyPart.Body)>=300) raw[0]-=4;
    local magic=(near?6:0)+(shield && E.has(actor,"effects.shieldwall")?8:0);
    for (local col=0;col<8;++col)
    {
        if (sh.Immune[col]) immune=immune | (1<<col);
        if (col>0) raw[col]-=magic;
        bonus[col]=E.bonus(actor,null,col,"direct")-(near && (col==3 || col==7)?15:0);
        if (col<2) continue;
        local eff=skills.getSkillByID("effects."+E.Status[col]);
        if (!E.valid(eff) || eff.isGarbage()) continue;
        foreach (i,life in eff.m.Layers) layers[col-2]=layers[col-2] | (life<<(2*i));
        local origin=eff.m.Source;
        if (E.valid(origin) && visibleIDs!=null && origin.getID() in visibleIDs)
            sources[col-2]=origin.getID();
        if (eff.m.TickRound==round) ticked=ticked | (1<<col);
    }
    local state=M.getState(actor);
    local info={
        key=sh.Key, embers=E.has(actor,"racial.fh_embers"), raw=raw, cap=sh.Cap, imm=immune, bonus=bonus, layers=layers, sources=sources, tick=ticked,
        fracture=fracture, rock=rock[1], frozen=freeze, min=E.minimumDamage(),
        undead=E.undead(actor), holy=E.holyTarget(actor), boss=actor.getFlags().has("FH_Boss"),
        link=E.has(actor,"perk.rf_soul_link"), shield=shield, bulwark=bulwark, master=E.has(actor,"perk.bgp_necro_mastery"),
        grand=E.has(actor,"perk.bgp_necro_grandmaster"), mastery=E.has(actor,"perk.elem_mastery"),
        hammer=E.has(actor,"perk.mastery.hammer"), warm=E.has(actor,"effects.rf_warmth_potion") || E.has(actor,"effects.warmth_potion"),
        cloak=E.valid(cloak) && cloak.getID()=="armor_upgrade.frost_eagle_cloak",
        flesh=E.has(actor,"perk.pale_ud_undying_flesh"), hold=E.has(actor,"perk.hold_out"),
        petrified=E.has(actor,"effects.pale_gargoyle_petrified"), light=E.has(actor,"effects.pale_crusader_light_shield"),
        guarded=E.has(actor,"effects.pale_guard_shield"), soul33=E.has(actor,"trait.pale_soul_33"),
        soul36=E.has(actor,"trait.pale_soul_36"), necroRate=E.has(actor,"trait.pale_soul_38") ? 12 :
            S.isActive() && S.hasEnchant("imperial") && (S.isUndead(actor) || S.isSoulbound(actor)) ? 10 : 0
    };
    // The sheet already includes the penalty. Only subsequent hits can lose it.
    if (E.metalArmor(armor)) info.bodyMetal <- true;
    // Read the once-per-round ledger without consuming any trigger.
    local used=0;
    foreach (i,keys in [["native","oath"],["sunbow"],["moon"],["bite","acidbite","frost"],["eagle"],["bat"],["teleport"]])
        foreach (k in keys) if (!E.once(actor,k,false)) used=used | (1<<i);
    if (used!=0) info.used <- used;
    foreach (i,id in ["effects.acid","effects.holy_water"])
    {
        local vial=skills.getSkillByID(id);
        if (!E.valid(vial) || vial.isGarbage()) continue;
        if (!("vials" in info))
        {
            info.vials <- [0,0];
            info.vialTick <- 0;
            info.vialSources <- [-1,-1];
        }
        info.vials[i]=vial.m.TurnsLeft;
        if (vial.m.LastRoundApplied==round) info.vialTick=info.vialTick | (1<<i);
        if ("FHVial" in vial.m && E.valid(vial.m.FHVial) && E.valid(vial.m.FHVial.Owner))
        {
            local oid=vial.m.FHVial.Owner.getID();
            if (visibleIDs!=null && oid in visibleIDs) info.vialSources[i]=oid;
        }
    }
    local dent=skills.getSkillByID("effects.rf_dented_armor");
    if (E.valid(dent) && "FHExpiry" in dent.m && !("FHOriginal" in dent.m))
        info.dent <- ::Math.max(0,dent.m.FHExpiry-round);
    if (sh.NativeFire!=null) info.nativeFire <- [sh.NativeFire,sh.Base[2]];
    if (state!=null && state.Riding && state.Record.Dur>0)
    {
        local m=E.mountSheet(state);
        info.mount <- m.Raw;
        info.mountUndead <- state.Mount.Undead;
        info.shell <- M.giantShellIntact(state);
        info.scales <- M.Traits.hasTrait(state.Record,"serpent_old_scales");
        info.delicate <- M.Traits.hasTrait(state.Record,"pegasus_delicate");
        info.dryShell <- M.Traits.hasTrait(state.Record,"spider_dry_shell");
        info.metal <- E.MetalSaddles.find(state.Record.Armor)!=null && state.Record.ArmorVal>0;
        info.boneArmor <- state.Record.Armor=="nether_bone_mammoth_barding" && state.Record.ArmorVal>0;
    }
    local id=actor.getID()+".freeze";
    if (id in E.RoundUses) info.lastFreeze <- E.RoundUses[id];
    return ",\"el\":{"+this.jsonFields(info)+",\"weapon\":"+this.channelWeaponJson(actor,hand)+"}";
};

// Mirror the Reforged weapon group and tier rules without equipping a real
// item, firing hooks, consuming RNG, or removing a learned perk.
F.weaponGrantPlan <- function(actor)
{
    local skills=actor.getSkills(), master=skills.getSkillByID("perk.rf_weapon_master");
    if (master==null || ::MSU.isNull(master) || master.isGarbage()) return null;
    local plan={old=[], groups=[], tiers=[false,false,false]}, tree=actor.getPerkTree();
    foreach (id in master.m.PerksAdded)
    {
        local effect=skills.getSkillByID(id);
        if (effect!=null && !::MSU.isNull(effect) && !effect.isGarbage() && !effect.m.IsSerialized)
            plan.old.push(id);
    }
    foreach (name,kind in ::Const.Items.WeaponType)
    {
        local key=name=="Firearm"?"crossbow":name.tolower();
        local pg=::DynamicPerks.PerkGroups.findById("pg.rf_"+key);
        if (pg==null) continue;
        local own=tree.hasPerkGroup(pg.getID()), rows=pg.getTree();
        plan.groups.push({key=key,kind=kind,own=own,rows=rows});
        if (!own) continue;
        foreach (i,row in rows)
            foreach (id in row)
                if (skills.hasSkill(id)) plan.tiers[i<3?0:i==3?1:2]=true;
    }
    return plan;
};

F.handGrantJson <- function(actor, item, plan, held=false, quote=null)
{
    local skills=actor.getSkills(), added=[], groups=[], fields={};
    if (plan!=null)
    {
        if (held) added=plan.old;
        else
        {
            foreach (g in plan.groups)
                if (item.isWeaponType(g.kind) && groups.find(g.key)==null) groups.push(g.key);
            foreach (g in plan.groups)
            {
                if (!g.own || groups.find(g.key)==null) continue;
                local seen=[false,false,false];
                foreach (i,row in g.rows)
                {
                    local t=i<3?0:i==3?1:2;
                    if (!row.len() || seen[t] || !plan.tiers[t] || (t==2 && groups.len()!=1)) continue;
                    seen[t]=true;
                    local id=row[0];
                    if (added.find(id)==null && (!skills.hasSkill(id) || plan.old.find(id)!=null)) added.push(id);
                }
            }
        }
    }
    if (added.len())
    {
        fields.grants <- [];
        foreach (id in added) fields.grants.push("\""+id+"\"");
    }
    if (item!=null && item!=-1)
    {
        local wt=::Const.Items.WeaponType, cp=actor.getCurrentProperties();
        local own=item.m.FatigueOnSkillUse;
        if (own>0 && cp.IsProficientWithHeavyWeapons) own=0;
        if (own!=0) fields.own <- own;
        // BBFusion's weapon FAT roll applies after the game's rounding, unlike FatigueOnSkillUse.
        local bbf="BBFusion" in ::getroottable() ? ::BBFusion.field(item,"BBF",null) : null;
        if (bbf!=null && bbf.Kind=="weapon")
        {
            local reduction=::BBFusion.value(bbf.Stats,"FAT");
            if (reduction!=0)
            {
                fields.discount <- reduction;
                if (bbf.Version<3) fields.pct <- 1;
                if (quote!=null) quote.reduce=bbf;
            }
        }
        if (quote!=null)
        {
            local spec=null, raw=0;
            if (item.isWeaponType(wt.Bow)) { spec="perk.mastery.bow"; raw=14; }
            else if (item.isWeaponType(wt.Crossbow) || item.isWeaponType(wt.Firearm)) { spec="perk.mastery.crossbow"; raw=5; }
            else if (item.isWeaponType(wt.Hammer) && item.isItemType(::Const.Items.ItemType.TwoHanded))
            {
                spec="perk.mastery.hammer";
                raw=item.ClassName=="two_handed_wooden_hammer"?13:15;
            }
            if (spec!=null)
            {
                local trained=added.find(spec)!=null || (skills.hasSkill(spec) && (plan==null || plan.old.find(spec)==null));
                quote.fat=::Math.ceil(::Math.max(0,raw+own)*cp.FatigueEffectMult*(trained ? ::Const.Combat.WeaponSpecFatigueMult:1.0)).tointeger();
            }
        }
        if ((item.isWeaponType(wt.Crossbow) || item.isWeaponType(wt.Firearm)) && ::MSU.isIn("isLoaded",item,true))
            fields.aim <- 1;
        if (item.isItemType(::Const.Items.ItemType.MeleeWeapon))
        {
            local M=::PaleSovereign.Mounts, sk=M.getSlayTemplate(item);
            // Bagged axes may have already detached their active skills.
            if (sk!=null || item.getID() in M.SlayAxes)
            {
                local ap=6, fat=15, range=item.getRangeMax(), direct=item.m.DirectDamageMult;
                local spec="perk.mastery.axe";
                if (sk!=null)
                {
                    ap=sk.getBaseValue("ActionPointCost");
                    fat=sk.getBaseValue("FatigueCost");
                    range=sk.getBaseValue("MaxRange");
                    direct=sk.getBaseValue("DirectDamageMult");
                    local skill=sk.getID();
                    if (["actives.rf_voulge_cleave","actives.rf_gouge","actives.cleave","actives.rf_great_cleave","actives.rf_heavy_cleave"].find(skill)!=null) spec="perk.mastery.cleaver";
                    else if (item.isWeaponType(wt.Polearm)) spec="perk.mastery.polearm";
                    else if (item.isWeaponType(wt.Sword)) spec="perk.mastery.sword";
                    try { spec=sk.m.ApplyAxeMastery?"perk.mastery.axe":"perk.mastery.polearm"; } catch (ignored) {}
                }
                else
                {
                    local script=item.ClassName;
                    try { if (item.m.BaseItemScript!=null) script=split(item.m.BaseItemScript,"/").top(); } catch (noBase) {}
                    if (script in this.MainAttackByScript)
                    {
                        local cost=this.MainAttackByScript[script];
                        ap=cost[0];fat=cost[1];
                    }
                    // Slay copies the item's already modified attack before its own item adjustment.
                    fat+=own;
                }
                local trained=added.find(spec)!=null || (skills.hasSkill(spec) && (plan==null || plan.old.find(spec)==null));
                local mult=cp.FatigueEffectMult*(trained ? ::Const.Combat.WeaponSpecFatigueMult:1.0);
                if (quote!=null && item.getID() in M.SlayAxes && range==1)
                {
                    quote.ap=ap.tointeger();
                    quote.fat=::Math.ceil(::Math.max(0,fat)*mult).tointeger();
                }
                fields.slay <- [ap.tointeger(),::Math.ceil(::Math.max(0,fat+5+own)*mult).tointeger(),range.tointeger(),::Math.round(direct*100).tointeger()];
            }
        }
    }
    return "{"+this.jsonFields(fields)+"}";
};
