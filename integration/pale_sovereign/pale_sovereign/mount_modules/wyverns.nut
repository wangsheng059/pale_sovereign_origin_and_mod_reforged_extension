// Pale Sovereign Flight System P3 + P4-4 Module 1: Wyvern Family, Mounts, Wing Bardings,
// Shared Flight Content Bootstrap, P3 Orc/Wyvern Entities, World Spawns & Black Pyramid Flamewing Boss.
// Loaded first among mount_modules so subsequent living/undead maintenance modules auto-pick up all 26 flying mounts.
// Open to ALL campaign origins: never gate catalog/tactical/world logic behind ::PaleSovereign.isActive().
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local MC = M.Content;
local E = M.Enemies;
local mod = S.Mod;

local FC = ("FlightContent" in S && S.FlightContent != null) ? S.FlightContent : {
    ActiveSplitMountID = null,
    PendingDSUnits = [],
    PendingDSBlocks = [],
    PendingDSParties = [],
    AfterHooksCallbacks = [],
    WorldAfterHooksInstalled = false,
    PerBattleMountCaps = {
        sanctum_pegasus = 2,
        royal_gryphon = 1,
        dread_gryphon = 1
    },
    PerBattleUnitFlyingCaps = {
        desert_stalker = 2,
        nomad_archer = 2,
        rr_skeleton_archer = 2
    }
};
S.FlightContent <- FC;

FC.unwrap <- function( _obj )
{
    if (_obj == null)
        return null;
    try { if (::MSU.isNull(_obj)) return null; } catch (e0) {}
    try { if (_obj instanceof ::WeakTableRef) return _obj.get(); } catch (e1) {}
    return _obj;
};

FC.getWorldDays <- function()
{
    try
    {
        if ("World" in ::getroottable() && ::World != null && ::World.getTime() != null)
            return ::World.getTime().Days;
    }
    catch (e) {}
    return 0;
};

FC.registerFlyingMount <- function( _id, _def, _variants )
{
    _def.IsFlying <- true;
    if (typeof _variants == "array" && _variants.len() > 0)
        M.MountVariantNames[_id] <- _variants;
    local ret = M.registerMount(_id, _def);
    E.MountFallbackTiers[_id] <- ret.Tier;
    E.MountFallbackFamilies[_id] <- ret.Family;
    E.MountFallbackNames[_id] <- ret.Name;
    return ret;
};

FC.registerWingArmor <- function( _id, _def )
{
    _def.IsWingArmor <- true;
    if (!("TraitText" in _def) || _def.TraitText == null)
        _def.TraitText <- [];
    local wingLine = "翼鞍：只有会飞的坐骑能披挂";
    if (_def.TraitText.find(wingLine) == null)
        _def.TraitText.insert(0, wingLine);
    return M.registerArmor(_id, _def);
};

// Idempotent Reforged.Entities.addEntity wrapper populating Const.EntityType, Const.World.Spawn.Troops,
// Const.Tactical.Actor, RF_ScriptToTroopMap, and AC_PH_Compat beast champion cap registries.
FC.registerEntity <- function( _key, _name, _namePlural, _orientationIcon, _defaultFaction, _troopDef, _actorDef, _isBeast = false )
{
    if (!("EntityType" in ::Const))
        return null;
    if (!(_key in ::Const.EntityType))
    {
        if ("Reforged" in ::getroottable() && ::Reforged != null && "Entities" in ::Reforged)
        {
            ::Reforged.Entities.addEntity(_key, _name, _namePlural, _orientationIcon, _defaultFaction, _troopDef, _actorDef);
        }
        else
        {
            local maxID = 0;
            foreach (k, v in ::Const.EntityType)
                if (typeof v == "integer" && v > maxID)
                    maxID = v;
            local id = maxID + 1;
            ::Const.EntityType[_key] <- id;
            _troopDef.ID <- id;
            ::Const.World.Spawn.Troops[_key] <- _troopDef;
            ::Const.Tactical.Actor[_key] <- _actorDef;
        }
    }
    try
    {
        if ("RF_ScriptToTroopMap" in ::Const.World.Spawn && ::Const.World.Spawn.RF_ScriptToTroopMap != null
            && ("Script" in _troopDef) && !(_troopDef.Script in ::Const.World.Spawn.RF_ScriptToTroopMap))
        {
            ::Const.World.Spawn.RF_ScriptToTroopMap[_troopDef.Script] <- ::Const.World.Spawn.Troops[_key];
        }
    }
    catch (eMap) {}

    if (_isBeast && "AC_PH_Compat" in ::getroottable() && ::AC_PH_Compat != null)
    {
        try
        {
            if ("BeastTroopKeys" in ::AC_PH_Compat)
                ::AC_PH_Compat.BeastTroopKeys[_key] <- true;
            if ("BeastScriptNames" in ::AC_PH_Compat && ("Script" in _troopDef))
            {
                local sc = _troopDef.Script;
                local slash = -1;
                for (local i = sc.len() - 1; i >= 0; --i)
                    if (sc.slice(i, i + 1) == "/") { slash = i; break; }
                local baseName = slash >= 0 ? sc.slice(slash + 1) : sc;
                ::AC_PH_Compat.BeastScriptNames[baseName] <- true;
            }
        }
        catch (eB) {}
    }
    return ::Const.World.Spawn.Troops[_key];
};

FC.queueDynamicUnit <- function( _u )
{
    this.PendingDSUnits.push(_u);
};

FC.queueDynamicBlock <- function( _b )
{
    this.PendingDSBlocks.push(_b);
};

FC.queueDynamicParty <- function( _p )
{
    this.PendingDSParties.push(_p);
};

FC.onWorldAfterHooks <- function( _fn )
{
    this.AfterHooksCallbacks.push(_fn);
};

F.installWorldAfterHooks <- function()
{
    if (FC.WorldAfterHooksInstalled)
        return;
    FC.WorldAfterHooksInstalled = true;

    if ("DynamicSpawns" in ::getroottable() && ::DynamicSpawns != null && "Public" in ::DynamicSpawns)
    {
        foreach (u in FC.PendingDSUnits)
        {
            try
            {
                if (!(u.Troop in ::Const.World.Spawn.Troops))
                    continue;
                if (::DynamicSpawns.Units.findById(u.ID) != null)
                    continue;
                if (!("Cost" in u))
                    u.Cost <- ::Const.World.Spawn.Troops[u.Troop].Cost;
                ::DynamicSpawns.Public.registerUnit(u);
            }
            catch (eU) { ::logWarning("[PaleSovereign.Flight] registerUnit failed (" + u.ID + "): " + eU); }
        }
        foreach (b in FC.PendingDSBlocks)
        {
            try
            {
                if (::DynamicSpawns.UnitBlocks.findById(b.ID) == null)
                    ::DynamicSpawns.Public.registerUnitBlock(b);
            }
            catch (eB) { ::logWarning("[PaleSovereign.Flight] registerUnitBlock failed (" + b.ID + "): " + eB); }
        }
        foreach (p in FC.PendingDSParties)
        {
            try
            {
                if (::DynamicSpawns.Parties.findById(p.ID) == null)
                    ::DynamicSpawns.Public.registerParty(p);
            }
            catch (eP) { ::logWarning("[PaleSovereign.Flight] registerParty failed (" + p.ID + "): " + eP); }
        }
    }

    foreach (cb in FC.AfterHooksCallbacks)
    {
        try { cb(); }
        catch (eCb) { ::logError("[PaleSovereign.Flight] AfterHooks callback error: " + eCb); }
    }

    if ("AC_PH_Compat" in ::getroottable() && ::AC_PH_Compat != null && "snapshotAndResetBeastVariants" in ::AC_PH_Compat)
    {
        try { ::AC_PH_Compat.snapshotAndResetBeastVariants(); } catch (eSnap) {}
    }
};

// Also attach to Reforged.QueueBucket.AfterHooks as idempotent belt-and-braces fallback.
try
{
    if ("Reforged" in ::getroottable() && ::Reforged != null && "QueueBucket" in ::Reforged && "AfterHooks" in ::Reforged.QueueBucket)
    {
        ::Reforged.QueueBucket.AfterHooks.push(function()
        {
            if ("Flight" in ::PaleSovereign && "installWorldAfterHooks" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.installWorldAfterHooks();
        });
    }
}
catch (eRFQueue) {}

// ───────────────────────── Shared Per-Mount Share & Anti-Spear Barding Wrappers ─────────────────────────
if (!("FlightShareWrapped" in M))
{
    M.FlightShareWrapped <- true;

    local origShareOf = M.shareOf;
    M.shareOf = function( _family, _rider = "normal", _mountID = null )
    {
        local mid = _mountID != null ? _mountID : FC.ActiveSplitMountID;
        if (mid != null && (mid in this.Mounts) && ("Share" in this.Mounts[mid]) && this.Mounts[mid].Share != null)
        {
            local share = this.Mounts[mid].Share * 1.0;
            if (_rider == "ghost")
                return share * 0.5;
            if (_rider == "spectral" && share > 30)
                return 30.0;
            return share;
        }
        return origShareOf.call(this, _family, _rider);
    };

    local origApplySplit = M.applySplit;
    M.applySplit = function( _actor, _skill, _hitInfo )
    {
        local st = this.getState(_actor);
        local prevMid = FC.ActiveSplitMountID;
        FC.ActiveSplitMountID = (st != null && st.Mount != null) ? st.Mount.ID : null;
        local caught = null, ret = null;
        try { ret = origApplySplit.call(this, _actor, _skill, _hitInfo); }
        catch (e) { caught = e; }
        FC.ActiveSplitMountID = prevMid;
        if (caught != null)
            throw caught;
        return ret;
    };

    local origCheckArmor = M.checkArmor;
    M.checkArmor = function( _mountID, _armorID )
    {
        local err = origCheckArmor.call(this, _mountID, _armorID);
        if (err != null)
            return err;
        local mount = this.Mounts[_mountID], armor = this.Armors[_armorID];
        if (("IsFlying" in mount) && mount.IsFlying && armor.Class == "heavy" && mount.Tier < 4)
            return "需要 4 阶以上的飞行坐骑才能披挂重型翼鞍";
        return null;
    };

    local origApplyAttackModifiers = M.applyAttackModifiers;
    M.applyAttackModifiers = function( _attacker, _skill, _target, _properties )
    {
        origApplyAttackModifiers.call(this, _attacker, _skill, _target, _properties);
        if (_target == null)
            return;
        local reaction = this.Battle != null ? this.Battle.Reaction : null;
        if (reaction != null && ::MSU.isEqual(reaction.Defender, _attacker) && ::MSU.isEqual(reaction.Target, _target))
        {
            local targetState = this.getState(_target);
            local armor = targetState != null ? this.getActiveArmor(targetState) : null;
            if (armor != null && !armor.BlocksSpears && ("SpearDamageMult" in armor) && armor.SpearDamageMult != null)
            {
                local diveOnly = ("DiveOnlySpearResist" in armor) && armor.DiveOnlySpearResist;
                local isDive = this.Battle.Charge != null && ::MSU.isEqual(this.Battle.Charge.Rider, _target)
                    && ("PaleFlightMode" in this.Battle.Charge) && this.Battle.Charge.PaleFlightMode == "dive";
                if (!diveOnly || isDive)
                    _properties.DamageTotalMult *= armor.SpearDamageMult;
            }
        }
    };

    local origMountSpec = MC.mountSpec;
    MC.mountSpec = function( _mountID )
    {
        local text = origMountSpec.call(this, _mountID);
        if (_mountID in M.Mounts)
        {
            local def = M.Mounts[_mountID], fam = M.Families[def.Family];
            if (("Share" in def) && def.Share != null && def.Share != fam.Share)
            {
                local needle = "替骑手挡 " + fam.Share + "% 伤";
                local pos = text.find(needle);
                if (pos != null)
                    text = text.slice(0, pos) + "替骑手挡 " + def.Share + "% 伤" + text.slice(pos + needle.len());
            }
        }
        return text;
    };
}

// ───────────────────────── 1. Wyvern Family (§3.2) ─────────────────────────
M.registerFamily("wyvern", {
    Name = "双足飞龙",
    IsFlying = true,
    SizeClass = 9,
    Reach = 1,
    Share = 32,
    Initiative = 25,
    Light = "armor",
    LimitWeight = false,
    MountFatMax = 96,
    MountFatRec = 13,
    Remains = 3,
    Charge = {
        AP = 5,
        Fatigue = 29,
        Ram = [0, 0, 10, 18, 24],
        Max = 3,
        Turn = "any"
    }
});
F.registerFlyingFamily("wyvern", {
    Size = 9,
    MountFatMax = 96,
    MountFatRec = 13,
    GroundedRamMult = 0.75,
    DiveRamMult = 1.28
});

// ───────────────────────── 2. All 5 Wyvern Mounts (§3.2) ─────────────────────────
FC.registerFlyingMount("wyvern_young", {
    Name = "驯化双足飞龙幼龙",
    Family = "wyvern",
    Tier = 2,
    Undead = false,
    Durability = 75,
    Value = 1450,
    Share = 28,
    SizeClass = 7,
    Icon = "mounts/pale_mount_wyvern_young_70x70.png",
    Description = "自沼泽岩巢驯养的年幼双足飞龙，骨翼初成却已能驮人腾空，喉底毒囊可向地面喷吐腥绿毒液。",
    TraitText = [
        "喷吐毒液：4 行动点 / 坐骑 14 疲劳（1 回合冷却），空中射程 3 格、落地 2 格，造成 26–36 点伤害并施加飞龙毒液"
    ]
}, ["暗绿幼鳞", "沼褐幼鳞", "灰岩幼鳞", "赭斑幼鳞"]);

FC.registerFlyingMount("wyvern_tamed", {
    Name = "驯化双足飞龙",
    Family = "wyvern",
    Tier = 3,
    Undead = false,
    Durability = 108,
    Value = 3000,
    Share = 32,
    SizeClass = 9,
    Icon = "mounts/pale_mount_wyvern_tamed_70x70.png",
    Description = "体格庞大的成年双足飞龙，厚鳞巨翼足以冲破高地防线，俯冲扑击时尾刺与毒牙会一并注入剧毒。",
    TraitText = [
        "巨型坐骑：体型过大，免疫投网、吐网与一网打尽",
        "喷吐毒液：4 行动点 / 坐骑 14 疲劳（1 回合冷却），空中射程 3 格、落地 2 格，造成 32–44 点伤害并施加飞龙毒液",
        "毒尾俯冲：空中俯冲命中目标时额外施加「飞龙剧毒」"
    ]
}, ["翠鳞巨翼", "苍岩巨翼", "毒沼巨翼", "赤棘巨翼"]);

FC.registerFlyingMount("undead_wyvern_young", {
    Name = "亡灵双足飞龙幼龙",
    Family = "wyvern",
    Tier = 2,
    Undead = true,
    Durability = 64,
    Value = 1800,
    Share = 28,
    SizeClass = 7,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_undead_wyvern_young_70x70.png",
    Description = "以魂炉死气与铁线缀合的幼龙骨躯，破损翼膜在冷风中猎猎作响，仍可喷吐腐化尸毒。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "喷吐毒液：4 行动点 / 坐骑 14 疲劳（1 回合冷却），空中射程 3 格、落地 2 格，造成 26–36 点伤害并施加飞龙毒液"
    ]
}, ["青骨裂膜", "沼泥枯骨", "苍白幼骨", "焦灰骨翼"]);

FC.registerFlyingMount("undead_wyvern", {
    Name = "亡灵双足飞龙",
    Family = "wyvern",
    Tier = 3,
    Undead = true,
    Durability = 92,
    Value = 3300,
    Share = 32,
    SizeClass = 9,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_undead_wyvern_70x70.png",
    Description = "在死灵秘术下重展巨翼的成年骸骨飞龙，肋骨间涌动着阴冷尸瘴，箭矢穿肋而过亦难伤其骨梁。",
    TraitText = [
        "巨型坐骑：体型过大，免疫投网、吐网与一网打尽",
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "喷吐毒液：4 行动点 / 坐骑 14 疲劳（1 回合冷却），空中射程 3 格、落地 2 格，造成 32–44 点伤害并施加飞龙毒液",
        "毒尾俯冲：空中俯冲命中目标时额外施加「飞龙剧毒」"
    ]
}, ["苍骨腐翼", "冥火枯龙", "毒瘴黑骨", "霜白龙骸"]);

FC.registerFlyingMount("nether_bone_wyvern", {
    Name = "冥铁骸骨飞龙",
    Family = "wyvern",
    Tier = 4,
    Undead = true,
    Durability = 128,
    Value = 7500,
    Share = 35,
    SizeClass = 9,
    MountFatBonus = 12,
    SkeletalPiercingResist = true,
    NoDaze = true,
    KeepAP = true,
    Icon = "mounts/pale_mount_nether_bone_wyvern_70x70.png",
    Description = "以黑金字塔炎翼双足飞龙的传奇龙骸在 4 级魂炉中重铸而成的死界巨兽，翼骨镶满森寒冥铁，威压冠绝苍穹。",
    TraitText = [
        "传奇龙骸：坐骑疲劳基数提升至 108（额外 +12），可披挂 4 阶重型冥铁龙铠",
        "巨型坐骑：体型过大，免疫投网、吐网与一网打尽",
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "喷吐毒液：4 行动点 / 坐骑 14 疲劳（1 回合冷却），空中射程 3 格、落地 2 格，造成 38–52 点伤害并施加飞龙毒液",
        "破甲毒俯冲：空中俯冲武器段护甲伤害 +15%，命中额外施加「双足飞龙剧毒」"
    ]
}, ["冥铁幽蓝", "炎骸焦铁", "苍冥寒骨", "黑曜魂焰"]);

FC.registerFlyingMount("bone_dragon", {
    Name = "冥渊骨龙",
    Family = "wyvern",
    Tier = 5,
    Undead = true,
    Durability = 165,
    Value = 12500,
    Share = 40,
    SizeClass = 11,
    MountFatBonus = 14,
    SkeletalPiercingResist = true,
    NoDaze = true,
    KeepAP = true,
    Icon = "mounts/pale_mount_bone_dragon_70x70.png",
    Description = "唯有登阶尸妖王之主方能在 4 级魂炉中合炼两具冥铁骸骨飞龙而成的五阶传奇真龙骨躯，四肢具备、龙角冲霄，每一次振翼与吐息皆令生者肝胆俱裂。",
    TraitText = [
        "五阶冥渊真龙：替骑手分担 40% 伤害，空载坐骑疲劳值上限高达 235（额外 +14），可披挂 4 阶重型冥铁龙铠",
        "超巨型坐骑：体型值 11（超巨型），全姿态免疫投网、吐网与一网打尽；俯冲冲撞段倍率 ×1.40、落地 ×0.80",
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "冥焰龙息：4 行动点 / 坐骑 20 疲劳（2 回合冷却），空中射程 3 格、落地 2 格三格锥形吐息（免伤己方亡灵，无视毒免与火免，命中非亡灵敌人触发 −10 士气检定并施加 2 回合「衰弱」）",
        "振翼起飞：4 行动点 / 坐骑 26 疲劳（3 回合冷却），击退并踉跄邻格地面敌军，无视 3 人围堵且零借机攻击直接升空",
        "冥渊俯冲（龙威震慑）：空中俯冲武器段护甲伤害 +20%，命中非亡灵敌人额外触发 −15 士气检定"
    ]
}, ["冥渊玄骨", "寒狱苍骸", "焦冥黑龙", "暗渊幽焰"]);

// ───────────────────────── 3. Wyvern Wing Bardings (§3.3) ─────────────────────────
FC.registerWingArmor("wyvern_hide_saddle", {
    Name = "兽皮飞翼鞍",
    Families = ["wyvern", "raptor", "vulture", "giant_bat"],
    Class = "light",
    Armor = 35,
    MinTier = 1,
    Value = 380,
    Icon = "mounts/armor/pale_marmor_wyvern_hide_saddle.png",
    Description = "以韧性兽皮与飞龙软鳞裁成的通用轻便翼鞍，留出充足肩翼活动空当，丝毫不增加滞空负担。",
    TraitText = []
});

FC.registerWingArmor("crude_wyvern_barding", {
    Name = "粗铁鳞翼甲",
    Families = ["wyvern"],
    Class = "medium",
    Armor = 60,
    MinTier = 2,
    Value = 980,
    SpearDamageMult = 0.85,
    DiveOnlySpearResist = true,
    Icon = "mounts/armor/pale_marmor_crude_wyvern_barding.png",
    Description = "兽人铁匠以粗铁板与厚龙鳞铆接的飞龙胸翼护甲，俯冲撞向枪阵时能卸去部分矛尖攒刺。",
    TraitText = ["俯冲挡矛：空中俯冲被矛墙或迎刺命中的直接伤害 −15%"]
});

FC.registerWingArmor("bone_wyvern_barding", {
    Name = "骨鳞翼铠",
    Families = ["wyvern", "gryphon", "raptor", "vulture"],
    Class = "medium",
    Armor = 65,
    MinTier = 2,
    UndeadOnly = true,
    BoneRepair = true,
    Value = 880,
    SpearDamageMult = 0.80,
    Icon = "mounts/armor/pale_marmor_bone_wyvern_barding.png",
    Description = "由飞龙骨片与厚鳞层叠缀合的亡灵飞兽中铠，兼顾防矛与每日防腐骨修。",
    TraitText = [
        "挡矛：冲锋或俯冲时被矛墙或迎刺命中的直接伤害 −20%",
        "骨修：装在亡灵坐骑上时由每日防腐顺带修复，不耗工具"
    ]
});

FC.registerWingArmor("nether_wyvern_barding", {
    Name = "冥铁龙铠",
    Families = ["wyvern"],
    Class = "heavy",
    Armor = 115,
    MinTier = 4,
    UndeadOnly = true,
    BoneRepair = true,
    BlocksSpears = true,
    ChargeRange = -1,
    Value = 2400,
    Icon = "mounts/armor/pale_marmor_nether_wyvern_barding.png",
    Description = "专为 4 阶冥铁骸骨飞龙量身铸造的翼切重铠，冥铁胸甲与骨刺护翼足以正面撞碎枪林。",
    TraitText = [
        "挡矛：冲锋或俯冲时被矛墙或迎刺命中的直接伤害 −25%",
        "骨修：装在亡灵坐骑上时由每日防腐顺带修复，不耗工具"
    ]
});

// ───────────────────────── 4. Wyvern Dive Combat Specials & Spit Visibility ─────────────────────────
// Ensure all 5 wyvern mounts show actives.pale_mount_wyvern_spit while T5 bone_dragon replaces it with actives.pale_mount_bone_dragon_breath.
if (::IO.enumerateFiles("scripts/skills/actives") != null
    && ::IO.enumerateFiles("scripts/skills/actives").find("scripts/skills/actives/pale_mount_wyvern_spit") != null)
{
    mod.hook("scripts/skills/actives/pale_mount_wyvern_spit", function(q)
    {
        q.isHidden = @(__original) function()
        {
            local state = this.getState();
            return state == null || !state.Riding || state.Family == null || state.Family.ID != "wyvern"
                || (state.Mount != null && state.Mount.ID == "bone_dragon");
        };
    });
}

M.on("charge.hit", function( _context )
{
    local charge = _context != null && ("Charge" in _context) ? _context.Charge : null;
    if (charge == null || charge.State == null || !("PaleFlightMode" in charge) || charge.PaleFlightMode != "dive")
        return;
    local target = FC.unwrap(charge.Target);
    if (target == null || !target.isAlive() || target.isDying())
        return;
    local mid = charge.State.Mount.ID;
    if (mid == "bone_dragon" && !target.getFlags().has("undead"))
    {
        try { target.checkMorale(-1, -15); } catch (eBDM) {}
    }
    if ((mid == "wyvern_tamed" || mid == "undead_wyvern" || mid == "nether_bone_wyvern")
        && !target.getCurrentProperties().IsImmuneToPoison
        && !target.getFlags().has("undead"))
    {
        try
        {
            target.getSkills().add(::new("scripts/skills/effects/pale_wyvern_poison_effect"));
        }
        catch (eP) {}
    }
});

mod.hook("scripts/skills/skill_container", function(q)
{
    q.buildPropertiesForUse = @(__original) function( _caller, _targetEntity )
    {
        local props = __original(_caller, _targetEntity);
        local charge = M.Battle != null ? M.Battle.Charge : null;
        if (charge != null && charge.State != null && charge.Phase == "weapon"
            && ("PaleFlightMode" in charge) && charge.PaleFlightMode == "dive"
            && ::MSU.isEqual(charge.Rider, this.getActor()))
        {
            local mid = charge.State.Mount.ID;
            local famID = charge.State.Family.ID;
            if (mid == "bone_dragon")
                props.DamageArmorMult += 0.20;
            else if (mid == "nether_bone_wyvern" || famID == "gryphon")
                props.DamageArmorMult *= 1.15;
            if (mid == "sanctum_pegasus" && _targetEntity != null && MC.isUndeadEntity(_targetEntity))
                props.DamageTotalMult *= 1.10;
        }
        return props;
    };
});

// ───────────────────────── 5. P3 Tactical Entity Registration (§5.1, §6.1, §6.3) ─────────────────────────
FC.registerEntity("OrcShaman", "兽人萨满", "兽人萨满", "orc_shaman_orientation", ::Const.FactionType.Orcs, {
    Unit = {
        ID = "Unit.Pale.OrcShaman",
        Troop = "OrcShaman",
        Figure = "figure_orc_05"
    },
    Strength = 30,
    Cost = 28,
    Row = 2,
    Script = "scripts/entity/tactical/enemies/orc_shaman",
    Variant = 1,
    NameList = ("OrcWarlordNames" in ::Const.Strings) ? ::Const.Strings.OrcWarlordNames : null,
    TitleList = null
}, {
    XP = 320,
    ActionPoints = 9,
    Hitpoints = 105,
    Bravery = 65,
    Stamina = 115,
    MeleeSkill = 55,
    RangedSkill = 70,
    MeleeDefense = 5,
    RangedDefense = 10,
    Initiative = 85,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("OrcSkyRaider", "兽人翼袭手", "兽人翼袭手", "orc_01_orientation", ::Const.FactionType.Orcs, {
    Unit = {
        ID = "Unit.Pale.OrcSkyRaider",
        Troop = "OrcSkyRaider",
        Figure = "figure_wyvern"
    },
    Strength = 38,
    Cost = 36,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/orc_sky_raider",
    Variant = 1,
    NameList = ("OrcWarlordNames" in ::Const.Strings) ? ::Const.Strings.OrcWarlordNames : null,
    TitleList = null
}, {
    XP = 340,
    ActionPoints = 9,
    Hitpoints = 135,
    Bravery = 60,
    Stamina = 125,
    MeleeSkill = 64,
    RangedSkill = 60,
    MeleeDefense = 6,
    RangedDefense = 4,
    Initiative = 95,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("OrcWyvernRider", "兽人飞龙骑手", "兽人飞龙骑手", "orc_03_orientation", ::Const.FactionType.Orcs, {
    Unit = {
        ID = "Unit.Pale.OrcWyvernRider",
        Troop = "OrcWyvernRider",
        Figure = "figure_wyvern"
    },
    Strength = 54,
    Cost = 52,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/orc_wyvern_rider",
    Variant = 1,
    NameList = ("OrcWarlordNames" in ::Const.Strings) ? ::Const.Strings.OrcWarlordNames : null,
    TitleList = null
}, {
    XP = 460,
    ActionPoints = 9,
    Hitpoints = 170,
    Bravery = 72,
    Stamina = 140,
    MeleeSkill = 72,
    RangedSkill = 64,
    MeleeDefense = 10,
    RangedDefense = 5,
    Initiative = 90,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("WildWyvernYoung", "荒野双足飞龙幼龙", "荒野双足飞龙幼龙", "lindwurm_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.WildWyvernYoung",
        Troop = "WildWyvernYoung",
        Figure = "figure_wyvern"
    },
    Strength = 48,
    Cost = 46,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/wild_wyvern_young",
    Variant = 1,
    NameList = ("LindwurmNames" in ::Const.Strings) ? ::Const.Strings.LindwurmNames : null,
    TitleList = null
}, {
    XP = 380,
    ActionPoints = 9,
    Hitpoints = 340,
    Bravery = 68,
    Stamina = 145,
    MeleeSkill = 66,
    RangedSkill = 60,
    MeleeDefense = 10,
    RangedDefense = 8,
    Initiative = 125,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [110, 80],
    FatigueRecoveryRate = 24
}, true);

FC.registerEntity("WildWyvern", "荒野双足飞龙", "荒野双足飞龙", "lindwurm_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.WildWyvern",
        Troop = "WildWyvern",
        Figure = "figure_wyvern"
    },
    Strength = 78,
    Cost = 76,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/wild_wyvern",
    Variant = 1,
    NameList = ("LindwurmNames" in ::Const.Strings) ? ::Const.Strings.LindwurmNames : null,
    TitleList = null
}, {
    XP = 580,
    ActionPoints = 9,
    Hitpoints = 580,
    Bravery = 82,
    Stamina = 175,
    MeleeSkill = 76,
    RangedSkill = 66,
    MeleeDefense = 14,
    RangedDefense = 8,
    Initiative = 115,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [180, 140],
    FatigueRecoveryRate = 28
}, true);

FC.registerEntity("BPFlamewingWyvernBoss", "炎翼双足飞龙", "炎翼双足飞龙", "lindwurm_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.BPFlamewingWyvernBoss",
        Troop = "BPFlamewingWyvernBoss",
        Figure = "figure_flamewing_wyvern"
    },
    Strength = 115,
    Cost = 110,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/bp_flamewing_wyvern_boss",
    Variant = 0,
    NameList = ("LindwurmNames" in ::Const.Strings) ? ::Const.Strings.LindwurmNames : null,
    TitleList = null
}, {
    XP = 1000,
    ActionPoints = 9,
    Hitpoints = 1150,
    Bravery = 110,
    Stamina = 220,
    MeleeSkill = 85,
    RangedSkill = 75,
    MeleeDefense = 18,
    RangedDefense = 10,
    Initiative = 120,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [260, 220],
    FatigueRecoveryRate = 35
}, true);

// ───────────────────────── 6. P3 DynamicSpawns & World Party Post-Processing (§4 & §5.1) ─────────────────────────
FC.queueDynamicUnit({ ID = "Unit.Pale.OrcShaman", Troop = "OrcShaman", Figure = "figure_orc_05", StartingResourceMin = 220, HardMax = 2 });
FC.queueDynamicUnit({ ID = "Unit.Pale.OrcSkyRaider", Troop = "OrcSkyRaider", Figure = "figure_wyvern", StartingResourceMin = 210 });
FC.queueDynamicUnit({ ID = "Unit.Pale.OrcWyvernRider", Troop = "OrcWyvernRider", Figure = "figure_wyvern", StartingResourceMin = 300 });
FC.queueDynamicUnit({ ID = "Unit.Pale.WildWyvernYoung", Troop = "WildWyvernYoung", Figure = "figure_wyvern" });
FC.queueDynamicUnit({ ID = "Unit.Pale.WildWyvern", Troop = "WildWyvern", Figure = "figure_wyvern", StartingResourceMin = 150 });
FC.queueDynamicUnit({ ID = "Unit.Pale.BPFlamewingWyvernBoss", Troop = "BPFlamewingWyvernBoss", Figure = "figure_flamewing_wyvern", StartingResourceMin = 380, HardMax = 1 });

FC.queueDynamicBlock({
    ID = "UnitBlock.Pale.WildWyverns",
    DynamicDefs = {
        Units = [
            { BaseID = "Unit.Pale.WildWyvernYoung" },
            { BaseID = "Unit.Pale.WildWyvern" }
        ]
    }
});

FC.queueDynamicParty({
    ID = "WildWyverns",
    HardMin = 1,
    HardMax = 5,
    DefaultFigure = "figure_wyvern",
    DynamicDefs = {
        UnitBlocks = [
            { BaseID = "UnitBlock.Pale.WildWyverns" }
        ]
    }
});

// Post-spawn ecological & faction party injection (runs cleanly inside E.BatchDepth before E.finalizeWorldEntity,
// gated by F.isEnabled(), respecting exact Day thresholds, HardMax caps, <=25% Orc rider cap, and BP 2-Boss / <90d contract ban).
FC.injectFactionAirSupport <- function( _party, _spawnListID = "" )
{
    if (_party == null || ::MSU.isNull(_party) || !F.isEnabled())
        return;
    local isPlayer = false;
    try { isPlayer = _party.isPlayerControlled(); } catch (e0) { isPlayer = false; }
    if (isPlayer)
        return;
    local flags = null;
    try { flags = _party.getFlags(); } catch (e1) { flags = null; }
    if (flags != null && flags.has("PaleFlightSpawnInjected"))
        return;
    if (flags != null)
        flags.set("PaleFlightSpawnInjected", true);

    local troops = null;
    try { troops = _party.getTroops(); } catch (e2) { troops = null; }
    if (troops == null || troops.len() == 0)
        return;

    local days = FC.getWorldDays();
    local activeContract = null;
    try { activeContract = ::World.Contracts.getActiveContract(); } catch (eC) { activeContract = null; }
    local isContractSpawn = activeContract != null;

    // Scan existing composition & total strength budget
    local totalStr = 0;
    local hasOrc = 0, hasGoblin = 0, hasNoble = 0, hasBarbarian = 0, hasDraugr = 0, hasVampire = 0, hasAncient = 0, hasZombie = 0;
    local bpBossCount = 0;
    foreach (tr in troops)
    {
        if (tr == null || !("Script" in tr) || typeof tr.Script != "string")
            continue;
        local sc = tr.Script;
        if ("Strength" in tr)
            totalStr += tr.Strength;
        if (sc.find("/orc_") != null) ++hasOrc;
        if (sc.find("/goblin_") != null) ++hasGoblin;
        if (sc.find("/noble_") != null || sc.find("/footman") != null || sc.find("/billman") != null || sc.find("/knight") != null) ++hasNoble;
        if (sc.find("/barbarian_") != null) ++hasBarbarian;
        if (sc.find("/rf_draugr_") != null) ++hasDraugr;
        if (sc.find("/vampire") != null || sc.find("/rf_vampire") != null) ++hasVampire;
        if (sc.find("/skeleton_") != null || sc.find("/rf_skeleton_") != null || sc.find("/rr_skeleton_") != null || sc.find("/black_pyramid_") != null) ++hasAncient;
        if (sc.find("/zombie") != null || sc.find("/rf_zombie") != null) ++hasZombie;
        if (sc.find("black_pyramid_") != null || (("Variant" in tr) && tr.Variant > 0 && ::AC_PH_Compat.isBeastScript(sc)))
            ++bpBossCount;
    }

    local rng = E.makeRng(E.getOrCreateSeed(_party) + 7919);
    local addByTroopKey = function( _troopKey, _allowChamp = false )
    {
        if (!(_troopKey in ::Const.World.Spawn.Troops))
            return false;
        local tdef = ::Const.World.Spawn.Troops[_troopKey];
        local added = ::Const.World.Common.addTroop(_party, { Type = tdef }, false, _allowChamp ? 5 : 0);
        return added != null;
    };

    // 1. Orc parties (§4 & §5.1):
    // - WildWyvernYoung Day 30+ (HardMax 2)
    // - OrcShaman Day 35+ & res >= 220 (HardMax 2)
    // - WildWyvern Day 45+ (HardMax 2)
    // - OrcSkyRaider Day 50+ (half rate <100, full 100+) & OrcWyvernRider Day 75+ (half rate <110, full 110+), total flying riders <= 25% of party!
    if (hasOrc >= 3 && hasZombie == 0)
    {
        if (days >= 35 && totalStr >= 220)
        {
            local shamanCap = totalStr >= 380 ? 2 : 1;
            for (local si = 0; si < shamanCap; ++si)
                if (rng.nextInt(1, 100) <= 35)
                    addByTroopKey("OrcShaman", days >= 90);
        }
        if (days >= 30 && totalStr >= 160 && rng.nextInt(1, 100) <= 28)
        {
            local wyvCnt = (days >= 45 && totalStr >= 300 && rng.nextInt(1, 100) <= 45) ? 2 : 1;
            for (local wi = 0; wi < wyvCnt; ++wi)
            {
                if (days >= 45 && totalStr >= 280 && rng.nextInt(1, 100) <= 45)
                    addByTroopKey("WildWyvern", false);
                else
                    addByTroopKey("WildWyvernYoung", false);
            }
        }
        if (days >= 50 && totalStr >= 210)
        {
            local maxRiders = ::Math.max(1, (troops.len() / 4).tointeger());
            local addedRiders = 0;
            local raiderChance = days >= 100 ? 32 : 16;
            local wyvRiderChance = days >= 110 ? 28 : (days >= 75 ? 14 : 0);
            if (wyvRiderChance > 0 && totalStr >= 300 && addedRiders < maxRiders && rng.nextInt(1, 100) <= wyvRiderChance)
            {
                if (addByTroopKey("OrcWyvernRider", true))
                    ++addedRiders;
            }
            while (addedRiders < maxRiders && addedRiders < 2 && rng.nextInt(1, 100) <= raiderChance)
            {
                if (addByTroopKey("OrcSkyRaider", days >= 90))
                    ++addedRiders;
                else
                    break;
            }
        }
    }

    // 2. Goblin parties (§5.1): GoblinBatRider Day 45+, GoblinSkyHunter Day 60+, HardMax = 3
    if (hasGoblin >= 4)
    {
        if (days >= 45 && totalStr >= 150)
        {
            local gobAdded = 0;
            if (days >= 60 && totalStr >= 220 && rng.nextInt(1, 100) <= 35)
            {
                if (addByTroopKey("GoblinSkyHunter", true))
                    ++gobAdded;
            }
            local batAttempts = totalStr >= 280 ? 2 : 1;
            for (local bi = 0; bi < batAttempts && gobAdded < 3; ++bi)
            {
                if (rng.nextInt(1, 100) <= (days >= 60 ? 35 : 22))
                {
                    if (days >= 60 && totalStr >= 240 && rng.nextInt(1, 100) <= 40)
                    {
                        if (addByTroopKey("GoblinSkyHunter", true)) ++gobAdded;
                    }
                    else if (addByTroopKey("GoblinBatRider", false))
                    {
                        ++gobAdded;
                    }
                }
            }
        }
    }

    // 3. Noble armies (§5.1): NoblePegasusScout Day 50+, NoblePegasusKnight Day 65+, NobleGryphonKnight Day 85+ (HardMax = 1)
    if (hasNoble >= 5)
    {
        if (days >= 85 && totalStr >= 380 && rng.nextInt(1, 100) <= 22)
            addByTroopKey("NobleGryphonKnight", true);
        if (days >= 65 && totalStr >= 280 && rng.nextInt(1, 100) <= 28)
            addByTroopKey("NoblePegasusKnight", true);
        if (days >= 50 && totalStr >= 200 && rng.nextInt(1, 100) <= 32)
            addByTroopKey("NoblePegasusScout", false);
    }

    // 4. Barbarian parties (§5.1): Wild Frost Eagle Day 50+, HardMax = 2 (Barbarians themselves stay on foot!)
    if (hasBarbarian >= 5 && days >= 50 && totalStr >= 200)
    {
        local feCap = (totalStr >= 340 && rng.nextInt(1, 100) <= 35) ? 2 : 1;
        for (local fi = 0; fi < feCap; ++fi)
            if (rng.nextInt(1, 100) <= 25)
                addByTroopKey("FrostEagle", false);
    }

    // 5. Draugr / Vampire / Graveyard / Ancient Ruins companions (§5.1):
    // - RF_Draugr: Frost Raven Day 50+ (HardMax 3)
    // - Vampire / Night Undead: Vampiric Bat Day 50+ (HardMax 3)
    // - Zombie Graveyard: Pale Barrow Crows Day 35+ (HardMax 2)
    // - Ancient / Black Pyramid Ruins: Gargoyle Day 70+ (HardMax 2), Flamewing Wyvern Boss Day 100+ (0 in contracts <90d, 2-Boss cap!)
    if (hasDraugr >= 4 && days >= 50 && totalStr >= 180)
    {
        local frCnt = rng.nextInt(1, 2);
        if (rng.nextInt(1, 100) <= 40)
            for (local ri = 0; ri < frCnt; ++ri)
                addByTroopKey("RFDraugrFrostRaven", false);
    }
    if (hasVampire >= 1 && days >= 50 && totalStr >= 160)
    {
        local vbCnt = rng.nextInt(1, 2);
        if (rng.nextInt(1, 100) <= 45)
            for (local vi = 0; vi < vbCnt; ++vi)
                addByTroopKey("VampiricBat", false);
    }
    if (hasZombie >= 5 && hasOrc == 0 && days >= 35 && totalStr >= 140 && rng.nextInt(1, 100) <= 25)
    {
        addByTroopKey("PaleBarrowCrows", false);
    }
    if (hasAncient >= 5)
    {
        local isSouthernTile = false;
        try
        {
            local pt = _party.getTile();
            if (pt != null)
                isSouthernTile = (pt.Type == ::Const.World.TerrainType.Desert || pt.Type == ::Const.World.TerrainType.Oasis || pt.Type == ::Const.World.TerrainType.Steppe);
        }
        catch (eT) {}

        if (days >= 70 && totalStr >= 240 && rng.nextInt(1, 100) <= 30)
        {
            local gCnt = (totalStr >= 380 && rng.nextInt(1, 100) <= 40) ? 2 : 1;
            for (local gi = 0; gi < gCnt; ++gi)
                addByTroopKey("BPGargoyle", false);
        }
        // Flamewing Wyvern Boss: strictly Day 100+, strictly banned in contracts < Day 90, and strictly respects 2-Boss cap!
        if (isSouthernTile && days >= 100 && (!isContractSpawn || days >= 90) && totalStr >= 420 && bpBossCount < 2 && rng.nextInt(1, 100) <= 18)
        {
            addByTroopKey("BPFlamewingWyvernBoss", false);
        }
    }
};

// Hook finalizeWorldEntity so air-support injection runs once per party/location before cavalry rolling & strength update.
if (!("FlightFinalizeWrapped" in E))
{
    E.FlightFinalizeWrapped <- true;
    local origFinalizeWorldEntity = E.finalizeWorldEntity;
    E.finalizeWorldEntity = function( _entity, _options = null )
    {
        local opts = _options != null ? _options : {};
        local incremental = "Incremental" in opts && opts.Incremental == true;
        if (!incremental && _entity != null && !::MSU.isNull(_entity))
        {
            local flags = null;
            try { flags = _entity.getFlags(); } catch (e0) { flags = null; }
            if (!this.hasFlagTruthy(flags, this.FlagDone))
            {
                this.BatchDepth += 1;
                try { FC.injectFactionAirSupport(_entity, "SpawnListID" in opts ? opts.SpawnListID : ""); }
                catch (eInj) { ::logWarning("[PaleSovereign.Flight] injectFactionAirSupport error: " + eInj); }
                this.BatchDepth = ::Math.max(0, this.BatchDepth - 1);
            }
        }
        return origFinalizeWorldEntity.call(this, _entity, _options);
    };
}

// Count active roaming Flamewing Wyvern Boss parties on the world map exclusively via PaleFlamewingRoamer flag (#152 Part IV & #156).
FC.countActiveFlamewingRoamers <- function()
{
    local cnt = 0;
    try
    {
        if (!("World" in ::getroottable()) || ::World == null || !("FactionManager" in ::World) || ::World.FactionManager == null)
            return 0;
        local facs = ::World.FactionManager.getFactions();
        if (facs == null)
            return 0;
        foreach (fac in facs)
        {
            if (fac == null || ::MSU.isNull(fac))
                continue;
            local units = fac.getUnits();
            if (units == null)
                continue;
            foreach (p in units)
            {
                if (p != null && !::MSU.isNull(p) && p.isAlive() && p.getFlags().has("PaleFlamewingRoamer"))
                    ++cnt;
            }
        }
    }
    catch (eCnt) {}
    return cnt;
};

FC.getFlamewingRoamerCap <- function( _days = null )
{
    local d = _days != null ? _days : this.getWorldDays();
    if (d >= 150)
        return 2;
    if (d >= 100)
        return 1;
    return 0;
};

FC.getFlamewingRoamerChance <- function( _days = null )
{
    local d = _days != null ? _days : this.getWorldDays();
    if (d >= 150)
        return 30;
    if (d >= 100)
        return 15;
    return 0;
};

FC.buildFlamewingRoamerSpec <- function( _days = null )
{
    local d = _days != null ? _days : this.getWorldDays();
    if (d < 100)
        return null;
    if (d >= 150)
    {
        local troops = ["BPFlamewingWyvernBoss", "BPFlamewingWyvernBoss", "WildWyvern", "WildWyvern"];
        local youngCnt = ::Math.rand(2, 4);
        for (local yi = 0; yi < youngCnt; ++yi)
            troops.push("WildWyvernYoung");
        return {
            Cap = 2,
            Chance = 30,
            Name = "炎翼双足飞龙群",
            Figure = "figure_flamewing_wyvern",
            Troops = troops
        };
    }
    local troops100 = ["BPFlamewingWyvernBoss"];
    if (::Math.rand(1, 100) <= 35)
    {
        troops100.push("WildWyvern");
    }
    else
    {
        local esc = ::Math.rand(1, 2);
        for (local ei = 0; ei < esc; ++ei)
            troops100.push("WildWyvernYoung");
    }
    return {
        Cap = 1,
        Chance = 15,
        Name = "炎翼双足飞龙",
        Figure = "figure_flamewing_wyvern",
        Troops = troops100
    };
};

FC.trySpawnFlamewingRoamer <- function( _faction, _tile, _days = null, _forceRoll = false )
{
    if (_faction == null || _tile == null || !("BPFlamewingWyvernBoss" in ::Const.World.Spawn.Troops))
        return null;
    local spec = this.buildFlamewingRoamerSpec(_days);
    if (spec == null)
        return null;
    if (this.countActiveFlamewingRoamers() >= spec.Cap)
        return null;
    if (!_forceRoll && ::Math.rand(1, 100) > spec.Chance)
        return null;

    local party = _faction.spawnEntity(_tile, spec.Name, false, null, 0);
    if (party == null)
        return null;
    try { party.getSprite("body").setBrush(spec.Figure); } catch (eSpr) {}
    party.setDescription("自黑金字塔焦土远行觅食的传奇炎翼双足飞龙，炽红巨翼掠过之处焦烟弥漫。");
    party.setFootprintType(::Const.World.FootprintsType.None);
    party.getFlags().set("IsRandomlySpawned", true);
    party.getFlags().set("PaleFlightSpawnInjected", true);
    party.getFlags().set("PaleFlamewingRoamer", true);
    foreach (tk in spec.Troops)
    {
        if (tk in ::Const.World.Spawn.Troops)
            ::Const.World.Common.addTroop(party, { Type = ::Const.World.Spawn.Troops[tk] }, false, 0);
    }
    party.updateStrength();
    local roam = ::new("scripts/ai/world/orders/roam_order");
    roam.setAllTerrainAvailable();
    roam.setTime(::World.getTime().SecondsPerDay * 2.0);
    party.getController().addOrder(roam);
    return party;
};

// Wild flying beast world roamers (§4, §5.1, #152 Part IV & #156: Wyverns Day 25+/45+, Wild Eagles Day 40+, Frost Eagles Day 50+, Ash Vultures Day 50+, Wild Gryphons Day 65+, Roaming Flamewing Wyvern Boss Day 100-149 cap 1 / Day 150+ doubled cap 2).
mod.hook("scripts/factions/actions/send_beast_roamers_action", function(q)
{
    q.onExecute = @(__original) function( _faction )
    {
        __original(_faction);
        if (!F.isEnabled() || _faction == null)
            return;
        try
        {
            local days = FC.getWorldDays();
            if (days < 25 || ::Math.rand(1, 100) > 28)
                return;
            local units = _faction.getUnits();
            if (units != null && units.len() >= 18)
                return;

            local TT = ::Const.World.TerrainType;
            local tile = _faction.getTileToSpawnLocation(80, [TT.Ocean, TT.Shore], 8, 20, 10, 4, 4);
            if (tile == null)
                return;

            local t = tile.Type;
            local canFlamewingTerrain = (t == TT.Desert || t == TT.Oasis || (("Badlands" in TT) && t == TT.Badlands)
                || t == TT.Steppe || t == TT.Plains || t == TT.Mountains);
            if (days >= 100 && canFlamewingTerrain)
            {
                local fwParty = FC.trySpawnFlamewingRoamer(_faction, tile, days, false);
                if (fwParty != null)
                    return;
            }

            local pickTroops = [];
            local fig = "figure_wyvern";
            local pName = "荒野飞兽";

            if ((t == TT.Swamp || t == TT.Forest || t == TT.LeaveForest || t == TT.AutumnForest || t == TT.Mountains) && days >= 25)
            {
                fig = "figure_wyvern";
                if (days >= 45 && ::Math.rand(1, 100) <= 55)
                {
                    pName = "荒野双足飞龙群";
                    local adults = ::Math.rand(1, 2);
                    for (local i = 0; i < adults; ++i) pickTroops.push("WildWyvern");
                    local young = ::Math.rand(0, 2);
                    for (local j = 0; j < young; ++j) pickTroops.push("WildWyvernYoung");
                }
                else
                {
                    pName = "双足飞龙幼龙群";
                    local cnt = ::Math.rand(2, 3);
                    for (local j = 0; j < cnt; ++j) pickTroops.push("WildWyvernYoung");
                }
            }
            else if ((t == TT.Mountains || t == TT.Hills || t == TT.Tundra) && days >= 65 && ::Math.rand(1, 100) <= 45)
            {
                fig = "figure_gryphon";
                pName = "荒野狮鹫";
                local cnt = ::Math.rand(1, 2);
                for (local i = 0; i < cnt; ++i) pickTroops.push("WildGryphon");
            }
            else if ((t == TT.Snow || t == TT.SnowyForest || t == TT.Tundra) && days >= 50)
            {
                fig = "figure_frost_eagle";
                pName = "荒野寒岭巨鹰";
                local cnt = ::Math.rand(2, 3);
                for (local i = 0; i < cnt; ++i) pickTroops.push("FrostEagle");
            }
            else if ((t == TT.Desert || t == TT.Oasis || t == TT.Badlands) && days >= 50 && ::Math.rand(1, 100) <= 55)
            {
                fig = "figure_vulture";
                pName = "荒野腐鹫群";
                local cnt = ::Math.rand(2, 4);
                for (local i = 0; i < cnt; ++i) pickTroops.push("BPAshVulture");
            }
            else if ((t == TT.Hills || t == TT.Mountains || t == TT.Plains || t == TT.Steppe || t == TT.Desert || t == TT.Oasis) && days >= 40)
            {
                fig = "figure_eagle";
                pName = "荒野巨鹰群";
                local cnt = ::Math.rand(2, 4);
                for (local i = 0; i < cnt; ++i) pickTroops.push("WildEagle");
            }

            if (pickTroops.len() == 0)
                return;

            local party = _faction.spawnEntity(tile, pName, false, null, 0);
            if (party == null)
                return;
            try { party.getSprite("body").setBrush(fig); } catch (eSpr) {}
            party.setDescription("盘旋在天际觅食的凶猛飞兽。");
            party.setFootprintType(::Const.World.FootprintsType.None);
            party.getFlags().set("IsRandomlySpawned", true);
            party.getFlags().set("PaleFlightSpawnInjected", true);
            foreach (tk in pickTroops)
            {
                if (tk in ::Const.World.Spawn.Troops)
                    ::Const.World.Common.addTroop(party, { Type = ::Const.World.Spawn.Troops[tk] }, false, 0);
            }
            party.updateStrength();
            local roam = ::new("scripts/ai/world/orders/roam_order");
            roam.setAllTerrainAvailable();
            roam.setTime(::World.getTime().SecondsPerDay * 2.0);
            party.getController().addOrder(roam);
        }
        catch (eRoam)
        {
            ::logWarning("[PaleSovereign.Flight] send_beast_roamers_action error: " + eRoam);
        }
    };
});
