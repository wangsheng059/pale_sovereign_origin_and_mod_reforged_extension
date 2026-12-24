// Plan B JSON for cavalry: mounts, the marks they leave on others, and racial resistances.
// Keys are read by `MountState::from_json` (tools/headless_bb_rs/src/state/mount.rs).
local A = ::BGP.Autopilot;
local F = A.Frontline;

// 顺序即引擎 `Hide::from_code` 的编号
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
    // 对精神攻击的额外决心；祈祷光环的 +12 由引擎按站位自己算
    local kind = ::Const.MoraleCheckType.MentalAttack, resolve = _actor.getBravery(), aura = _skills.getSkillByID("effects.pale_crusader_aura_receiver");
    local add = _properties.MoraleCheckBravery[kind] - (aura != null && aura.m.ActiveTier == 3 ? 12 : 0);
    local mental = _skills.hasSkill("effects.pale_crusader_cleansed_zeal") ? 999 : (resolve + add) * _properties.MoraleCheckBraveryMult[kind] - resolve;
    if (mental != 0)
        out += ",\"brvM\":" + ::Math.minf(999, mental);
    return out;
};

// _graveKnight：场上某名沙冢骑士的「沙冢戟锋」技能，没有则为 null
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
            out.unh <- true;   // 本轮坠马：行动点到下一轮才恢复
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

F.captureMount <- function( _m, _actor, _state, _out )
{
    local mount = _state.Mount, family = _state.Family, record = _state.Record, armor = _m.getArmorDef(_state);
    _out.id <- mount.ID;
    _out.fam <- family.ID;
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
    _out.fatR <- _state.MountFatRec;
    _out.sh <- _m.shareOf(family.ID, _state.Rider);
    _out.rL <- mount.RangedLossMult;
    _out.fL <- mount.FireLossMult;
    _out.rch <- family.Reach;
    _out.jolt <- family.Jolt;
    _out.rtf <- family.RangedTaxFree;
    _out.bog <- mount.BogTolerance > 0;
    _out.wR <- family.WheelRange;
    _out.noD <- mount.NoDaze;
    _out.kAp <- mount.KeepAP;
    _out.tmp <- _state.Temporary;
    _out.ini <- family.Initiative + (armor == null ? 0 : armor.Initiative);
    if (armor == null)
        return;
    local pull = _m.pullRule(_state);
    _out.sad <- record.ArmorVal;
    _out.sadW <- _m.ArmorClasses[armor.Class].MountFatPenalty;
    _out.blk <- armor.BlocksSpears;
    _out.imA <- armor.ID == "ironmane_boar_armor";
    _out.bls <- armor.ID == "blessed_barding" && record.ArmorVal > 0;
    _out.pT <- pull.Threshold;
    _out.pL <- pull.Loss;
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
    // 本回合刚唤起的坐骑不能冲锋（灵体贯阵不受限）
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
    }
    local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (weapon != null && weapon.getID() in _m.LightCrossbows)
        _out.lxb <- true;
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
    _out.cMf <- _m.chargeCost(_state, _actor).MountFatigue;
    _out.cCd <- _m.chargeCooldownOf(_state, _actor);
    if (_m.getActiveArmor(_state) == null)
        return;
    // 鞍甲打光之后的射程与疲劳
    local bare = clone _state;
    bare.Record = clone _state.Record;
    bare.Record.ArmorVal = 0;
    _out.cRb <- _m.chargeRange(bare);
    _out.cMfb <- _m.chargeCost(bare).MountFatigue;
};

// 下马（或灵马重凝）之后的移动表，与 actor.getActionPointCosts / getFatigueCosts 同口径
F.captureOtherFooting <- function( _m, _actor, _state, _properties, _out )
{
    local saved = _state.Riding ? _state.SavedMovement : null;
    local ap = saved != null ? saved.AP : _actor.m.ActionPointCosts, fatigue = saved != null ? saved.Fatigue : _actor.m.FatigueCosts;
    local shift = _state.Riding ? _m.MountFatStepRelief : -_m.MountFatStepRelief;
    local types = [], count = ::Math.min(12, ::Math.min(ap.len(), fatigue.len()));
    for (local i = 0; i < count; ++i)
    {
        types.push(::Math.max(1, (ap[i] + _properties.MovementAPCostAdditional) * _properties.MovementAPCostMult).tointeger());
        types.push(::Math.max(0, ::Math.round((fatigue[i] + _properties.MovementFatigueCostAdditional + shift) * _properties.MovementFatigueCostMult).tointeger()));
    }
    if (count < 7)
        return;
    _out.ftTy <- types;
    _out.ftMv <- [types[4], types[5], types[8], types[9], types[12], types[13]];
    _out.ftLv <- _actor.getLevelFatigueCost();
};

// 本轮已迎刺、已被背冲、已受铁蹄震慑的角色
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
    return marks.len() == 0 ? "" : ",\"cavR\":{" + this.jsonFields(marks) + "}";
};
