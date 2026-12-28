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
    PendingDSUnits = [],
    PendingDSBlocks = [],
    PendingDSParties = [],
    AfterHooksCallbacks = [],
    WorldAfterHooksInstalled = false,
    WildRoamerTriggerChance = 55,
    PerBattleMountCaps = {},
    PerBattleUnitFlyingCaps = {}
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
FC.resolveNameList <- function( _keys, _fallback )
{
    if ("Strings" in ::Const && ::Const.Strings != null && _keys != null)
    {
        foreach (k in _keys)
        {
            if ((k in ::Const.Strings) && ::Const.Strings[k] != null && typeof ::Const.Strings[k] == "array" && ::Const.Strings[k].len() > 0)
                return ::Const.Strings[k];
        }
    }
    return _fallback;
};

FC.registerEntity <- function( _key, _name, _namePlural, _orientationIcon, _defaultFaction, _troopDef, _actorDef, _isBeast = false )
{
    if (!("EntityType" in ::Const))
        return null;
    if (_troopDef != null && "Variant" in _troopDef && _troopDef.Variant > 0 && !S.ChampionNames.fixed(_troopDef.Script)
        && (_isBeast || !("NameList" in _troopDef) || typeof _troopDef.NameList != "array" || _troopDef.NameList.len()==0))
    {
        _troopDef.NameList <- S.ChampionNames.catalog(_troopDef.Script);
        _troopDef.TitleList <- null;
    }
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
        // Internal findById throws for missing IDs. Public lookups return null on first registration.
        foreach (u in FC.PendingDSUnits)
        {
            try
            {
                if (!(u.Troop in ::Const.World.Spawn.Troops))
                    continue;
                if (::DynamicSpawns.Public.getUnit(u.ID) != null)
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
                if (::DynamicSpawns.Public.getUnitBlock(b.ID) == null)
                    ::DynamicSpawns.Public.registerUnitBlock(b);
            }
            catch (eB) { ::logWarning("[PaleSovereign.Flight] registerUnitBlock failed (" + b.ID + "): " + eB); }
        }
        foreach (p in FC.PendingDSParties)
        {
            try
            {
                if (::DynamicSpawns.Public.getParty(p.ID) == null)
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

// Flying armor restrictions and anti-spear barding.
if (!("FlightShareWrapped" in M))
{
    M.FlightShareWrapped <- true;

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
    GroundedRamMult = 0.65,
    DiveRamMult = 1.20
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
        "超巨型坐骑：体型值 11（超巨型），全姿态免疫投网、吐网与一网打尽；俯冲冲撞段倍率 ×1.20、落地 ×0.65",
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
    if (!M.isDiveCharge(charge) || charge.State == null)
        return;
    local target = FC.unwrap(charge.Target);
    if (target == null || !target.isAlive() || target.isDying())
        return;
    local mid = charge.State.Mount.ID;
    if (mid == "bone_dragon" && !MC.isUndeadEntity(target))
    {
        try { target.checkMorale(-1, -15); } catch (eBDM) {}
    }
    if ((mid == "wyvern_tamed" || mid == "undead_wyvern" || mid == "nether_bone_wyvern")
        && !target.getCurrentProperties().IsImmuneToPoison
        && !MC.isUndeadEntity(target))
    {
        target.getSkills().add(::new("scripts/skills/effects/pale_wyvern_poison_effect"));
    }
});

// Register Named Wyvern Bone Javelin in vanilla/Reforged NamedWeapons pool (universal across all origins).
if ("Items" in ::Const && "NamedWeapons" in ::Const.Items && ::Const.Items.NamedWeapons != null)
{
    if (::Const.Items.NamedWeapons.find("weapons/named/named_wyvern_bone_javelin") == null)
        ::Const.Items.NamedWeapons.push("weapons/named/named_wyvern_bone_javelin");
}

// ───────────────────────── 5. P3 Tactical Entity Registration (§5.1, §6.1, §6.3) ─────────────────────────
FC.registerEntity("OrcShaman", "兽人萨满", "兽人萨满", "orc_01_orientation", ::Const.FactionType.Orcs, {
    Unit = {
        ID = "Unit.Pale.OrcShaman",
        Troop = "OrcShaman",
        Figure = "figure_orc_05"
    },
    Strength = 55,
    Cost = 55,
    Row = 2,
    Script = "scripts/entity/tactical/enemies/orc_shaman",
    Variant = 1,
    NameList = FC.resolveNameList(["OrcWarlordNames", "OrcNames"], ["古尔丹姆", "莫格什", "扎格纳克", "乌尔戈什", "碎颅图腾", "黑骨巫喉", "血眼萨满", "铁颚咒师"]),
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
    Strength = 54,
    Cost = 54,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/orc_sky_raider",
    Variant = 1,
    NameList = FC.resolveNameList(["OrcWarlordNames", "OrcNames"], ["格罗姆什", "斯卡格", "德拉戈", "克鲁格", "裂风黑爪", "碎盾飞屠", "断翼狂牙", "雷吼掠手"]),
    TitleList = null
}, {
    XP = 380,
    ActionPoints = 9,
    Hitpoints = 170,
    Bravery = 78,
    Stamina = 130,
    MeleeSkill = 72,
    RangedSkill = 70,
    MeleeDefense = 8,
    RangedDefense = 5,
    Initiative = 95,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 26
}, false);

FC.registerEntity("OrcWyvernRider", "兽人飞龙骑手", "兽人飞龙骑手", "orc_03_orientation", ::Const.FactionType.Orcs, {
    Unit = {
        ID = "Unit.Pale.OrcWyvernRider",
        Troop = "OrcWyvernRider",
        Figure = "figure_wyvern"
    },
    Strength = 84,
    Cost = 84,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/orc_wyvern_rider",
    Variant = 1,
    NameList = FC.resolveNameList(["OrcWarlordNames", "OrcNames"], ["博格尔", "卡格什", "乌格鲁克", "戈尔巴什", "龙脊霸主", "铁翼暴君", "黑鳞屠夫", "裂穹督军"]),
    TitleList = null
}, {
    XP = 580,
    ActionPoints = 9,
    Hitpoints = 230,
    Bravery = 95,
    Stamina = 150,
    MeleeSkill = 80,
    RangedSkill = 72,
    MeleeDefense = 12,
    RangedDefense = 5,
    Initiative = 90,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 30
}, false);

FC.registerEntity("WildWyvernYoung", "荒野双足飞龙幼龙", "荒野双足飞龙幼龙", "wild_wyvern_young_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.WildWyvernYoung",
        Troop = "WildWyvernYoung",
        Figure = "figure_wyvern"
    },
    Strength = 48,
    Cost = 46,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/wild_wyvern_young",
    Variant = 0,
    NameList = null,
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

FC.registerEntity("WildWyvern", "荒野双足飞龙", "荒野双足飞龙", "wild_wyvern_orientation", ::Const.FactionType.Beasts, {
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
    NameList = FC.resolveNameList(["LindwurmNames", "PH_LindwurmNames"], ["裂崖毒翼", "黑鳞灾厄", "腐沼霸主", "噬铁龙母", "冥风棘尾", "断峰苍翼", "腥雾巨颚", "焦岩凶龙"]),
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

FC.registerEntity("BPFlamewingWyvernBoss", "炎翼双足飞龙", "炎翼双足飞龙", "bp_flamewing_wyvern_boss_orientation", ::Const.FactionType.Beasts, {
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
FC.queueDynamicUnit({ ID = "Unit.Pale.OrcShaman", Troop = "OrcShaman", Figure = "figure_orc_05", StartingResourceMin = 250 });
FC.queueDynamicUnit({ ID = "Unit.Pale.OrcSkyRaider", Troop = "OrcSkyRaider", Figure = "figure_wyvern", StartingResourceMin = 210 });
FC.queueDynamicUnit({ ID = "Unit.Pale.OrcWyvernRider", Troop = "OrcWyvernRider", Figure = "figure_wyvern", StartingResourceMin = 300 });
FC.queueDynamicUnit({ ID = "Unit.Pale.WildWyvernYoung", Troop = "WildWyvernYoung", Figure = "figure_wyvern" });
FC.queueDynamicUnit({ ID = "Unit.Pale.WildWyvern", Troop = "WildWyvern", Figure = "figure_wyvern", StartingResourceMin = 150 });
FC.queueDynamicUnit({ ID = "Unit.Pale.BPFlamewingWyvernBoss", Troop = "BPFlamewingWyvernBoss", Figure = "figure_flamewing_wyvern", StartingResourceMin = 380 });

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
    HardMax = 20,
    DefaultFigure = "figure_wyvern",
    DynamicDefs = {
        UnitBlocks = [
            { BaseID = "UnitBlock.Pale.WildWyverns" }
        ]
    }
});

// Budget-equivalent regular foot-unit replacement eligibility check:
// strictly excludes leaders, warlords, shamans, knights, necromancers/vampire lords, liches/savants,
// champions (Variant > 0), mounted riders, and newly injected flight/shaman units.
FC.ForbiddenReplacementTokens <- [
    "warlord", "leader", "shaman", "knight", "necromancer", "vampire", "lich", "savant",
    "priest", "boss", "champion", "marshal", "herald", "sergeant", "standard_bearer",
    "legatus", "centurion", "bodyguard", "praetorian", "honor_guard", "hero", "huskarl",
    "chosen", "beastmaster", "drummer", "madman", "king", "overseer", "wolfrider",
    "_rider", "pegasus", "gryphon", "wyvern", "gargoyle", "vulture", "eagle",
    "frost_raven", "barrow_crows", "vampiric_bat", "chief", "executioner"
];

FC.ReplaceableFootScripts <- {
    // Orcs
    orc_young = true,
    orc_berserker = true,
    orc_warrior = true,
    // Goblins
    goblin_fighter = true,
    goblin_skirmisher = true,
    goblin_ambusher = true,
    goblin_ambusher_low = true,
    // Barbarians
    barbarian_thrall = true,
    barbarian_marauder = true,
    rr_barbarian_axe_hurler = true,
    rr_barbarian_ironbreaker = true,
    // Nobles
    noble_footman = true,
    noble_billman = true,
    noble_arbalester = true,
    footman = true,
    billman = true,
    arbalester = true,
    rf_footman = true,
    rf_billman = true,
    rf_man_at_arms = true,
    rf_squire = true,
    // Undead (Ancient / Zombie / Draugr)
    zombie = true,
    zombie_yeoman = true,
    zombie_nomad = true,
    zombie_betrayer = true,
    zombie_treasure_hunter = true,
    rf_zombie_orc = true,
    rf_zombie_orc_young = true,
    rf_zombie_orc_berserker = true,
    rf_zombie_orc_warrior = true,
    skeleton_light = true,
    skeleton_medium = true,
    skeleton_medium_polearm = true,
    skeleton_heavy = true,
    skeleton_heavy_polearm = true,
    rf_skeleton_decanus = true,
    rf_skeleton_medium_elite = true,
    rf_skeleton_medium_elite_polearm = true,
    rf_skeleton_heavy_elite = true,
    rr_skeleton_warrior = true,
    rr_skeleton_archer = true,
    rr_skeleton_ash = true,
    rr_skeleton_berserker = true,
    rr_skeleton_skullwarrior = true,
    rr_skeleton_ancient = true,
    rf_draugr_thrall = true,
    rf_draugr_warrior = true
};

FC.isReplaceableFootTroop <- function( _tr )
{
    if (_tr == null || typeof _tr != "table" || !("Script" in _tr) || typeof _tr.Script != "string")
        return false;
    if (("PaleFlightInjectedTroop" in _tr) && _tr.PaleFlightInjectedTroop)
        return false;
    if (("Variant" in _tr) && _tr.Variant > 0)
        return false;
    local sc = _tr.Script;
    if ((sc in E.MountedToMeta) || sc.find("/mounted/") != null)
        return false;
    local slash = -1;
    for (local i = sc.len() - 1; i >= 0; --i)
        if (sc.slice(i, i + 1) == "/") { slash = i; break; }
    local baseName = slash >= 0 ? sc.slice(slash + 1) : sc;
    foreach (tok in this.ForbiddenReplacementTokens)
        if (baseName.find(tok) != null)
            return false;
    if (baseName in this.ReplaceableFootScripts)
        return true;
    if (baseName.find("rf_goblin_") == 0 || baseName.find("rr_goblin_") == 0 || baseName.find("rf_barbarian_") == 0)
        return true;
    return false;
};

// Roll the optional support before displacing any troops. Strong orc units
// share one pool, including support already present in the spawn list.
FC.bloodGuard <- function( tr )
{
    if (tr==null || !("Script" in tr) || typeof tr.Script!="string") return false;
    local s=tr.Script, defs=::Const.World.Spawn.Troops;
    if (s.find("/mounted/")!=null || s.find("/bgp_undead/")!=null) return false;
    local vampire=s=="scripts/entity/tactical/enemies/black_pyramid_mummy" || s=="scripts/entity/tactical/enemies/vampire" ||
        s=="scripts/entity/tactical/enemies/rf_vampire" || "Vampire" in defs && s==defs.Vampire.Script;
    return vampire && (!("Variant" in tr) || tr.Variant==0) && (!("BPChampion" in tr) || !tr.BPChampion) &&
        (!("PaleFlightInjectedTroop" in tr) || !tr.PaleFlightInjectedTroop);
};
FC.shamanLimit <- @(size,authorized) !authorized || size<15 ? 0 : size<30 ? 1 : 2;
FC.orcExpedition <- function(list,flags)
{
    if (flags!=null && (flags.get("IsPatrol")==true || flags.has("FH_FieldHome"))) return false;
    if (flags!=null && flags.get("IsCrisisArmy")==true) return true;
    return ["OrcRaiders","OrcArmy","OrcInvasion","GreenskinHorde","GreenskinArmy","GreenskinInvasion",
        "expedition","joint","counter","reconquest"].find(list)!=null;
};
FC.orcSupportSlots <- function( strength, size=0, authorized=false )
{
    return { All=::Math.max(2,(strength/150).tointeger()), Elite=::Math.max(1,(strength/250).tointeger()),
        Shamans=FC.shamanLimit(size,authorized) };
};
FC.airProposals <- function( rng, days, strength, counts )
{
    local result=[], roll=@(chance) rng.nextInt(1,100)<=chance;
    local add=function(key,champ=false,alt="",orc=false,elite=false)
    {
        result.push({ Key=key, Champ=champ, Fallback=alt, Orc=orc, Elite=elite });
    };
    local s=strength;
    if (counts.Orc>=3 && counts.Zombie==0)
    {
        local cap=FC.orcSupportSlots(s,"Size" in counts?counts.Size:counts.Orc,"ShamanDuty" in counts && counts.ShamanDuty), shamans=0, beasts=0, riders=0;
        if (days>=45 && s>=250)
            for (local i=0;i<cap.Shamans;++i) if (roll(days<60?40:60)) ++shamans;
        if (days>=30 && s>=160 && roll(days>=45 && s>=300?75:60))
            beasts=::Math.max(2,(s/180).tointeger());
        if (days>=50 && s>=210 && roll(days>=100?75:45))
            riders=::Math.max(s>=300?2:1,(s/160).tointeger());
        // One roll per family per pass. The first family changes with the party seed.
        local order=[0,1,2];
        for (local i=2;i>0;--i)
        {
            local j=rng.nextInt(0,i), v=order[j];
            order[j]=order[i];order[i]=v;
        }
        for (local i=0;i<shamans || i<beasts || i<riders;++i)
        foreach (family in order)
        {
            if (family==0 && i<shamans) add("OrcShaman",days>=90,"",true,true);
            if (family==1 && i<beasts)
            {
                local adult=days>=65 && roll(days>=100?45:25);
                add(adult?"WildWyvern":"WildWyvernYoung",false,adult?"WildWyvernYoung":"",true,adult);
            }
            if (family==2 && i<riders)
            {
                local heavy=days>=85 && s>=300 && roll(days>=150?40:35);
                add(heavy?"OrcWyvernRider":"OrcSkyRaider",heavy || days>=90,heavy?"OrcSkyRaider":"",true,heavy);
            }
        }
    }
    if (counts.Goblin>=4 && days>=45 && s>=150)
    {
        // Each flight has the original rank distribution. Both use the same
        // replacement budget and never take more than half the eligible infantry.
        local tries=::Math.max(1,(s/100).tointeger());
        for (local flight=0;flight<2;++flight)
        {
            local first=true;
            for (local i=0;i<tries;++i)
            {
                if (!roll(days>=60?65:45)) continue;
                local elite=days>=60 && s>=220 && roll(first?35:25);
                add(elite?"GoblinSkyHunter":"GoblinBatRider",elite,elite?"GoblinBatRider":"");
                first=false;
            }
        }
    }
    if (counts.Noble>=5)
    {
        local tries=::Math.max(1,(s/220).tointeger());
        // Interleave ranks so a single scarce soldier slot can also go to a scout.
        for (local i=0;i<tries;++i)
        {
            if (days>=50 && s>=200 && roll(65)) add("NoblePegasusScout");
            if (days>=65 && s>=260 && i<(s/260).tointeger() && roll(days>=100?50:45)) add("NoblePegasusKnight",true);
            if (days>=100 && s>=420 && i<(s/420).tointeger() && roll(days>=150?35:25)) add("NobleGryphonKnight",true);
        }
    }
    if (counts.Blood>=1 && days>=50 && s>=160 && roll(55))
    {
        local count=::Math.min(3,::Math.max(1,(s/110).tointeger()));
        for (local i=0;i<count;++i) add("VampiricBat");
    }
    if (counts.Ancient>=5 && days>=70 && s>=200 && roll(55))
    {
        local maxCount=s<360?2: ::Math.min(6,1+(s/180).tointeger());
        local count=rng.nextInt(s<360?1:2,maxCount);
        for (local i=0;i<count;++i) add("BPGargoyle");
    }
    return result;
};

// Post-spawn ecological & faction party injection with Budget-Equivalent Strength Replacement:
// removes regular low/mid-tier foot units matching added Strength while keeping >= max(4, ceil(origFootCount * 0.50)) original foot units.
FC.injectFactionAirSupport <- function( _party, _spawnListID = "", garrison = false )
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
    local troops = null;
    try { troops = _party.getTroops(); } catch (e2) { troops = null; }
    if (troops == null || troops.len() == 0)
        return;
    if (flags != null)
        flags.set("PaleFlightSpawnInjected", true);

    local days = FC.getWorldDays();
    local activeContract = null;
    try { activeContract = ::World.Contracts.getActiveContract(); } catch (eC) { activeContract = null; }
    local isContractSpawn = activeContract != null;

    // Scan existing composition, total strength budget, and initial replaceable regular foot-unit headcount
    local totalStr = 0;
    local origFootCount = 0, bloodCount = 0;
    local orcSupport=0, orcElite=0, existingShamans=0;
    local hasOrc = 0, hasGoblin = 0, hasNoble = 0, hasBarbarian = 0, hasDraugr = 0, hasVampire = 0, hasAncient = 0, hasZombie = 0;
    foreach (tr in troops)
    {
        if (tr == null || !("Script" in tr) || typeof tr.Script != "string")
            continue;
        local sc = tr.Script;
        if ("Strength" in tr)
            totalStr += tr.Strength;
        if (FC.isReplaceableFootTroop(tr))
            ++origFootCount;
        if (sc.find("/orc_") != null)
        {
            ++hasOrc;
            if (sc.find("orc_shaman")!=null) { ++orcSupport; ++orcElite; ++existingShamans; }
            else if (sc.find("orc_wyvern_rider")!=null) { ++orcSupport; ++orcElite; }
            else if (sc.find("orc_sky_raider")!=null) ++orcSupport;
        }
        if (sc.find("/wild_wyvern")!=null) { ++orcSupport; if (sc.find("_young")==null) ++orcElite; }
        if (sc.find("/goblin_") != null) ++hasGoblin;
        if (sc.find("/noble_") != null || sc.find("/footman") != null || sc.find("/billman") != null || sc.find("/arbalester") != null || sc.find("/knight") != null) ++hasNoble;
        if (sc.find("/barbarian_") != null) ++hasBarbarian;
        if (sc.find("/rf_draugr_") != null) ++hasDraugr;
        if (FC.bloodGuard(tr)) { ++bloodCount; ++hasVampire; }
        else if (sc.find("/vampire")!=null || sc.find("/rf_vampire")!=null || sc.find("/black_pyramid_mummy")!=null) ++hasVampire;
        if (sc.find("/skeleton_") != null || sc.find("/rf_skeleton_") != null || sc.find("/rr_skeleton_") != null || (sc.find("/black_pyramid_") != null && sc.find("/black_pyramid_mummy")==null)) ++hasAncient;
        if (sc.find("/zombie") != null || sc.find("/rf_zombie") != null) ++hasZombie;
    }

    local minFootFloor = ::Math.max(4, ::Math.ceil(origFootCount * 0.50).tointeger());
    local repState = {
        RemovedStr = 0,
        AddedStr = 0,
        ReplacedCount = 0
    };

    local shamanDuty=garrison || FC.orcExpedition(_spawnListID,flags);
    local rng = E.makeRng(E.getOrCreateSeed(_party) + 7919);
    local replaceFootWithTroop = function( _troopKey, _allowChamp = false )
    {
        if (!(_troopKey in ::Const.World.Spawn.Troops))
            return false;
        if (!E.isEnemyMountsEnabled() && ["OrcSkyRaider","OrcWyvernRider","GoblinSkyHunter","GoblinBatRider",
            "NoblePegasusScout","NoblePegasusKnight","NobleGryphonKnight"].find(_troopKey)!=null) return false;
        local fh = "FH" in S && S.FH.Enabled ? S.FH : null;
        if (fh!=null && !fh.airQuote(_party,_troopKey)) return false;
        local curTroops = _party.getTroops();
        if (curTroops == null)
            return false;
        local tdef = ::Const.World.Spawn.Troops[_troopKey];
        local uStr = ("Strength" in tdef && tdef.Strength > 0) ? tdef.Strength : tdef.Cost;

        local candidates = [];
        foreach (idx, tr in curTroops)
        {
            if (FC.isReplaceableFootTroop(tr))
            {
                local trStr = ("Strength" in tr && tr.Strength > 0) ? tr.Strength : 15;
                candidates.push({ Idx = idx, Strength = trStr });
            }
        }
        candidates.sort(function( _a, _b ) {
            if (_a.Strength != _b.Strength)
                return _a.Strength < _b.Strength ? -1 : 1;
            return _a.Idx < _b.Idx ? -1 : (_a.Idx > _b.Idx ? 1 : 0);
        });

        // Spend from the strongest eligible line soldiers first for these
        // reinforcements. A pile of cheap thralls would exhaust the infantry
        // floor even when enough value remains in the same formation.
        if (_troopKey=="FrostEagle" || _troopKey=="RFDraugrFrostRaven" ||
            _troopKey=="OrcSkyRaider" || _troopKey=="OrcWyvernRider") candidates.reverse();
        local maxRemovable = ::Math.max(0,candidates.len() - minFootFloor);
        // A bat detail can replace non-champion blood guards when no
        // expendable infantry remain. Other support cannot spend these slots.
        if (_troopKey=="VampiricBat" && maxRemovable==0 && bloodCount>=2)
        {
            candidates.clear();
            foreach (index,guard in curTroops)
                if (FC.bloodGuard(guard)) candidates.push({Idx=index, Strength="Strength" in guard?guard.Strength:18});
            candidates.sort(@(a,b) a.Strength!=b.Strength?a.Strength<=>b.Strength:a.Idx<=>b.Idx);
            maxRemovable=::Math.max(0,candidates.len()-(bloodCount+1)/2);
        }
        local pickedIdx = [];
        local batchStr = 0;
        if (maxRemovable > 0)
        {
            for (local k = 0; k < maxRemovable; ++k)
            {
                if (repState.RemovedStr + batchStr >= repState.AddedStr + uStr)
                    break;
                local cStr = candidates[k].Strength;
                if (pickedIdx.len() > 0 && (repState.RemovedStr + batchStr) >= (repState.AddedStr + uStr - (cStr / 2)))
                    break;
                pickedIdx.push(candidates[k].Idx);
                batchStr += cStr;
            }
        }

        // Recheck the final headcount, including later replacements of multiple
        // infantry by a single rider. Do not let a 15/30-man force slip below its gate.
        local shamansAfter=existingShamans+(_troopKey=="OrcShaman"?1:0);
        if (shamansAfter>0 && shamansAfter>FC.shamanLimit(curTroops.len()-pickedIdx.len()+1,shamanDuty)) return false;
        local minRequiredBudget = ::Math.floor(uStr * 0.75).tointeger();
        if ((repState.RemovedStr + batchStr) < (repState.AddedStr + minRequiredBudget))
            return false;

        local before=clone curTroops;
        pickedIdx.sort(@(a, b) b <=> a);
        foreach (rmIdx in pickedIdx)
            curTroops.remove(rmIdx);

        local added=null, failed=null;
        try { added=::Const.World.Common.addTroop(_party, { Type=tdef }, false, _allowChamp?5:0); }
        catch (e) { failed=e; }
        if (failed!=null || added==null || curTroops.find(added)==null || fh!=null && !fh.airQuote(_party,_troopKey,true))
        {
            curTroops.clear();
            curTroops.extend(before);
            try { _party.updateStrength(); } catch(ignore) {}
            if (failed!=null) throw failed;
            return false;
        }
        added.PaleFlightInjectedTroop <- true;
        repState.RemovedStr += batchStr;
        repState.AddedStr += ("Strength" in added && added.Strength > 0) ? added.Strength : uStr;
        repState.ReplacedCount += 1;
        return true;
    };

    local counts={ Orc=hasOrc, Goblin=hasGoblin, Noble=hasNoble, Zombie=hasZombie, Blood=hasVampire, Ancient=hasAncient };
    counts.Size <- troops.len();
    counts.ShamanDuty <- shamanDuty;
    local cap=FC.orcSupportSlots(totalStr,counts.Size,shamanDuty);
    local plan=FC.airProposals(rng,days,totalStr,counts);
    local scale=garrison?3:2, originalSize=troops.len();
    // Use the pre-recruitment roster as the denominator. Fractional slots are
    // randomized, never rounded up on every small party. Strength is still paid.
    local target=function(rate)
    {
        local points=originalSize*rate*scale;
        return points/1000+(rng.nextInt(1,1000)<=points%1000?1:0);
    };
    if (hasOrc>=3 && hasZombie==0 && days>=50 && totalStr>=210 && E.isEnemyMountsEnabled())
    {
        local n=target(59), current=0;
        foreach (tr in troops) if (tr!=null && "Script" in tr && typeof tr.Script=="string" &&
            (tr.Script.find("/orc_wyvern_rider")!=null || tr.Script.find("/orc_sky_raider")!=null)) ++current;
        local riders=plan.filter(@(_,v) v.Key=="OrcSkyRaider" || v.Key=="OrcWyvernRider");
        local others=plan.filter(@(_,v) v.Key!="OrcSkyRaider" && v.Key!="OrcWyvernRider");
        local active=riders.len()>0;
        for (local j=1;j<scale && !active;++j) active=rng.nextInt(1,100)<=(days>=100?75:45);
        local count=active?::Math.max(0,n-current):0;
        local extra=::Math.max(0,count-(n+scale-1)/scale);
        cap.All+=extra;
        cap.Elite+=(extra+1)/2;
        plan=[];
        for (local i=0;i<count;++i)
        {
            if (i<riders.len()) plan.push(riders[i]);
            else
            {
                local adult=days>=85 && totalStr>=300 && rng.nextInt(1,100)<=(days>=150?40:35);
                plan.push({Key=adult?"OrcWyvernRider":"OrcSkyRaider",Champ=adult || days>=90,
                    Fallback=adult?"OrcSkyRaider":"",Orc=true,Elite=adult});
            }
        }
        // Give a support specialist a chance before the last rider spends
        // the remainder. Smaller formations still keep their original infantry.
        if (count>=2 && others.len()>0 && totalStr>=400) plan.insert(1,others.remove(0));
        plan.extend(others);
    }
    if (hasNoble>=5)
    {
        local extra=[];
        foreach (v in plan) if (v.Key=="NoblePegasusScout")
        {
            if (garrison) { v.Key="NoblePegasusKnight"; v.Champ=true; }
            for (local j=1;j<scale;++j) extra.push(clone v);
        }
        plan.extend(extra);
    }
    foreach (proposal in plan)
    {
        local key=proposal.Key, champ=proposal.Champ, elite=proposal.Elite;
        if (proposal.Orc && (orcSupport>=cap.All || key=="OrcShaman" && existingShamans>=cap.Shamans)) continue;
        if (proposal.Orc && elite && orcElite>=cap.Elite)
        {
            if (proposal.Fallback=="") continue;
            key=proposal.Fallback; champ=key=="OrcSkyRaider" && days>=90; elite=false;
        }
        local success=replaceFootWithTroop(key,champ);
        if (!success && proposal.Fallback!="" && proposal.Fallback!=key)
        {
            key=proposal.Fallback; elite=false;
            success=replaceFootWithTroop(key,key=="OrcSkyRaider" && days>=90);
        }
        if (success && proposal.Orc)
        {
            ++orcSupport;
            if (elite) ++orcElite;
            if (key=="OrcShaman") ++existingShamans;
        }
    }

    // Separate beasts never turn their handlers into riders. Multiple chances
    // preserve some variety while the common replacement floor protects infantry.
    local flock=function(key,rate,chance)
    {
        local rounding=rng.nextInt(0,999), allowed=false, present=0;
        for (local i=0;i<scale;++i) if (rng.nextInt(1,100)<=chance) allowed=true;
        if (!allowed || !(key in ::Const.World.Spawn.Troops)) return;
        local script=::Const.World.Spawn.Troops[key].Script;
        foreach (tr in troops) if (tr!=null && "Script" in tr && tr.Script==script) ++present;
        // A low-cost raven can replace a fraction of a warrior. Follow the
        // final headcount while respecting unspent strength, never add free units.
        while (present<(troops.len()*rate*scale+rounding)/1000 && troops.len()<64 &&
               replaceFootWithTroop(key,false)) ++present;
    };
    if (hasBarbarian>=5 && days>=50 && totalStr>=200) flock("FrostEagle",36,60);
    if (hasDraugr>=4 && days>=50 && totalStr>=160) flock("RFDraugrFrostRaven",191,65);
    if (hasZombie >= 5 && hasOrc == 0 && days >= 35 && totalStr >= 140)
    {
        if (rng.nextInt(1, 100) <= 55)
        {
            local bcCnt = ::Math.max(1, ::Math.floor(totalStr / 140.0).tointeger());
            for (local ci = 0; ci < bcCnt; ++ci)
                replaceFootWithTroop("PaleBarrowCrows", false);
        }
    }
    if (hasAncient >= 5)
    {
        local isSouthernTile = false;
        try
        {
            local pt = _party.getTile();
            if (pt != null)
                isSouthernTile = (pt.Type == ::Const.World.TerrainType.Desert || pt.Type == ::Const.World.TerrainType.Oasis || pt.Type == ::Const.World.TerrainType.Steppe || (("Badlands" in ::Const.World.TerrainType) && pt.Type == ::Const.World.TerrainType.Badlands));
        }
        catch (eT) {}

        if (isSouthernTile && days >= 100 && (!isContractSpawn || days >= 90) && totalStr >= 420 && rng.nextInt(1, 100) <= 35)
        {
            local fwCnt = ::Math.max(1, ::Math.floor(totalStr / 420.0).tointeger());
            for (local fwi = 0; fwi < fwCnt; ++fwi)
                replaceFootWithTroop("BPFlamewingWyvernBoss", false);
        }
    }

    if (repState.ReplacedCount > 0)
    {
        try { _party.updateStrength(); } catch (eUS) {}
    }
    return repState;
};

// Hook finalizeWorldEntity so air-support injection runs once per party/location before cavalry rolling & strength update.
if (!("FlightFinalizeWrapped" in E))
{
    E.FlightFinalizeWrapped <- true;
    local origFinalizeWorldEntity = E.finalizeWorldEntity;
    E.finalizeWorldEntity = function( _entity, _options = null )
    {
        if ("FH" in S && S.FH.Ready && S.FH.deferRoll(_entity,_options)) return null;
        local opts = _options != null ? _options : {};
        local incremental = "Incremental" in opts && opts.Incremental == true;
        if (!incremental && !("SiegeOrigin" in opts) && _entity != null && !::MSU.isNull(_entity))
        {
            local flags = null;
            try { flags = _entity.getFlags(); } catch (e0) { flags = null; }
            if (!this.hasFlagTruthy(flags, this.FlagDone))
            {
                this.BatchDepth += 1;
                try
                {
                    local list="SpawnListID" in opts?opts.SpawnListID:"", guard="Garrison" in opts && opts.Garrison;
                    if (!("FH" in S && "arrangeLocal" in S.FH && S.FH.arrangeLocal(_entity,list,guard)))
                        FC.injectFactionAirSupport(_entity,list,guard);
                }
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
    if (d < 100)
        return 0;
    return -1;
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
            Cap = -1,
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
        Cap = -1,
        Chance = 15,
        Name = "炎翼双足飞龙",
        Figure = "figure_flamewing_wyvern",
        Troops = troops100
    };
};

// Use the native undated roam order, so a surviving discovered party keeps moving.
// Native beast cleanup and the action-level population cap remain authoritative.
FC.orderInHabitat <- function( party, species )
{
    local tt=::Const.World.TerrainType;
    local habitats={
        wild_wyvern=[tt.Swamp,tt.Forest,tt.LeaveForest,tt.AutumnForest,tt.Hills],
        wild_gryphon=[tt.Mountains,tt.Hills,tt.Tundra,tt.Snow,tt.SnowyForest],
        frost_eagle=[tt.Mountains,tt.Tundra,tt.Snow,tt.SnowyForest,tt.Hills],
        marsh_brood=[tt.Swamp,tt.LeaveForest,tt.Forest,tt.AutumnForest],
        desert=[tt.Desert,tt.Oasis,tt.Steppe],
        wild_eagle=[tt.Plains,tt.Desert,tt.Oasis,tt.Mountains,tt.Hills,tt.Steppe]
    };
    local roam=::new("scripts/ai/world/orders/roam_order");
    roam.setNoTerrainAvailable();
    local terrain=species in habitats ? habitats[species] : habitats.desert;
    foreach (t in terrain) roam.setTerrain(t,true);
    if ("Badlands" in tt && terrain.find(tt.Desert)!=null) roam.setTerrain(tt.Badlands,true);
    roam.setTerrain(party.getTile().Type,true);
    party.setUsingGlobalVision(false);
    party.setLooting(false);
    party.getFlags().set("PaleHabitat",species);
    party.getController().addOrder(roam);
};
FC.trySpawnFlamewingRoamer <- function( _faction, _tile, _days = null, _forceRoll = false )
{
    if (_faction == null || _tile == null || !("BPFlamewingWyvernBoss" in ::Const.World.Spawn.Troops))
        return null;
    local spec = this.buildFlamewingRoamerSpec(_days);
    if (spec == null)
        return null;
    if (spec.Cap >= 0 && this.countActiveFlamewingRoamers() >= spec.Cap)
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
    this.orderInHabitat(party,"flamewing_roamer");
    return party;
};

// Collect ALL day-eligible wild flying roamer candidates matching _terrainType into a weighted pool (zero terrain shadowing!).
FC.buildFlyingRoamerCandidates <- function( _terrainType, _days = null )
{
    local d = _days != null ? _days : this.getWorldDays();
    local t = _terrainType;
    local TT = ::Const.World.TerrainType;
    local hasBadlands = ("Badlands" in TT);
    local pool = [];

    if (d >= 25 && (t == TT.Swamp || t == TT.Forest || t == TT.LeaveForest || t == TT.AutumnForest || t == TT.Mountains))
        pool.push({ ID = "wild_wyvern", Weight = 35 });

    if (d >= 65 && (t == TT.Mountains || t == TT.Hills || t == TT.Tundra))
        pool.push({ ID = "wild_gryphon", Weight = 30 });

    if (d >= 50 && (t == TT.Snow || t == TT.SnowyForest || t == TT.Tundra))
        pool.push({ ID = "frost_eagle", Weight = 35 });

    if (d >= 50 && (t == TT.Desert || t == TT.Oasis || (hasBadlands && t == TT.Badlands)))
        pool.push({ ID = "bp_ash_vulture", Weight = 35 });

    if (d >= 40 && (t == TT.Hills || t == TT.Mountains || t == TT.Plains || t == TT.Steppe || t == TT.Desert || t == TT.Oasis || (hasBadlands && t == TT.Badlands)))
        pool.push({ ID = "wild_eagle", Weight = 35 });

    if (d >= 100 && (t == TT.Desert || t == TT.Oasis || (hasBadlands && t == TT.Badlands) || t == TT.Steppe || t == TT.Plains || t == TT.Mountains))
        pool.push({ ID = "flamewing_roamer", Weight = this.getFlamewingRoamerChance(d) });

    return pool;
};

FC.pickWeightedRoamerCandidate <- function( _pool, _roll = null )
{
    if (_pool == null || _pool.len() == 0)
        return null;
    local totalW = 0;
    foreach (c in _pool)
        totalW += c.Weight;
    if (totalW <= 0)
        return _pool[0];
    local r = _roll != null ? _roll : ::Math.rand(1, totalW);
    local acc = 0;
    foreach (c in _pool)
    {
        acc += c.Weight;
        if (r <= acc)
            return c;
    }
    return _pool[_pool.len() - 1];
};

// Wild flying beast world roamers (55% trigger rate, zero extra-party cap, zero Flamewing active cap, weighted multi-candidate terrain pool).
// A rare independent marsh encounter. Never add a giant spider to the forest pool.
// Keep army rolls and event encounters separate from the ecology of world roamers.
FC.habitatPool <- function( tile, day, size=null )
{
    if (tile==null || tile.HasRoad || tile.IsOccupied) return [];
    if (size==null) size=::World.getMapSize();
    local tt=::Const.World.TerrainType, t=tile.Type, x=tile.SquareCoords.X, y=tile.SquareCoords.Y;
    local north=y*100>=size.Y*60, fringe=x*100>=size.X*62 || x*100<size.X*17 || y*100>=size.Y*84;
    local woods=t==tt.Forest || t==tt.AutumnForest || t==tt.LeaveForest;
    local desert=t==tt.Desert || t==tt.Oasis || "Badlands" in tt && t==tt.Badlands;
    local isolated=true;
    for (local i=0;i<6;++i) if (tile.hasNextTile(i) && tile.getNextTile(i).HasRoad) { isolated=false;break; }
    local pool=[];
    foreach (candidate in this.buildFlyingRoamerCandidates(t,day))
    {
        switch(candidate.ID)
        {
            case "wild_wyvern": if (!isolated || t!=tt.Swamp && !(fringe && woods)) continue; break;
            case "wild_gryphon": if (!north || !isolated) continue; break;
            case "flamewing_roamer": if (!desert || !isolated || y*100>=size.Y*40) continue; break;
            case "wild_eagle": if (t==tt.Plains && !fringe) continue; break;
        }
        pool.push(candidate);
    }
    return pool;
};
FC.rareMarshPack <- function( tile,day,draw )
{
    return tile!=null && day>=60 && draw<=8 && tile.Type==::Const.World.TerrainType.Swamp;
};
FC.spawnMarshBrood <- function( faction,tile,day )
{
    if (!("FH" in S) || !S.FH.on("GoblinEcology") || S.FH.IsPreSim || S.FH.Creating ||
        tile==null || tile.Type!=::Const.World.TerrainType.Swamp || day<60) return null;
    foreach (p in faction.getUnits())
        if (p!=null && !::MSU.isNull(p) && p.isAlive() && p.getFlags().has("FH_WildBrood")) return null;
    local pack=faction.spawnEntity(tile,"毒沼巨蛛群",false,null,0);
    if (pack==null) return null;
    pack.getFlags().set("FH_WildBrood",true);
    pack.getFlags().set("PaleFlightSpawnInjected",true);
    pack.getFlags().set("IsRandomlySpawned",true);
    pack.setDescription("深水与芦苇间，有一头暗洞巨蛛正带着蛛魔猎食。");
    if (::doesBrushExist("figure_spider_01")) pack.getSprite("body").setBrush("figure_spider_01");
    local troops=::Const.World.Spawn.Troops;
    ::Const.World.Common.addTroop(pack,{Type=troops.WildGiantSpider},false,day>=100?5:0);
    local n=::Math.rand(2,4);
    for (local i=0;i<n;++i) ::Const.World.Common.addTroop(pack,{Type=troops.Spider},false,0);
    pack.updateStrength();
    this.orderInHabitat(pack,"marsh_brood");
    return pack;
};

mod.hook("scripts/factions/actions/send_beast_roamers_action", function(q)
{
    q.onExecute = @(__original) function( _faction )
    {
        __original(_faction);
        if (_faction == null || !F.isEnabled() && (!("FH" in S) || !S.FH.on("GoblinEcology")))
            return;
        try
        {
            local days = FC.getWorldDays();
            if (days < 25 || ::Math.rand(1, 100) > FC.WildRoamerTriggerChance)
                return;

            local TT = ::Const.World.TerrainType;
            if (_faction.getUnits().len()>=15+(::Const.DLC.Desert?3:0)) return;
            if ("FH" in S && (S.FH.Creating || S.FH.IsPreSim)) return;
            local tile = this.getTileToSpawnLocation(16, [TT.Ocean, TT.Shore], 8, 32, 1000, 4, 4);
            if (tile!=null && (tile.IsOccupied || tile.HasRoad || this.getDistanceToNextAlly(tile)<6)) return;
            if (tile == null)
                return;

            if (!tile.HasRoad && !tile.IsOccupied && tile.Type==TT.Swamp && FC.rareMarshPack(tile,days,::Math.rand(1,100)) && FC.spawnMarshBrood(_faction,tile,days)!=null) return;
            if (!F.isEnabled()) return;
            local pool = "FH" in S && S.FH.Enabled ? FC.habitatPool(tile,days) : FC.buildFlyingRoamerCandidates(tile.Type,days);
            local picked = FC.pickWeightedRoamerCandidate(pool);
            if (picked == null)
                return;

            if (picked.ID == "flamewing_roamer")
            {
                FC.trySpawnFlamewingRoamer(_faction, tile, days, true);
                return;
            }

            local pickTroops = [];
            local fig = "figure_wyvern";
            local pName = "荒野飞兽";

            if (picked.ID == "wild_wyvern")
            {
                fig = "figure_wyvern";
                if (days >= 65 && ::Math.rand(1, 100) <= (days >= 100 ? 45 : 25))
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
            else if (picked.ID == "wild_gryphon")
            {
                fig = "figure_gryphon";
                pName = "荒野狮鹫";
                local cnt = ::Math.rand(1, 2);
                for (local i = 0; i < cnt; ++i) pickTroops.push("WildGryphon");
            }
            else if (picked.ID == "frost_eagle")
            {
                fig = "figure_frost_eagle";
                pName = "荒野寒岭巨鹰";
                local cnt = ::Math.rand(2, 3);
                for (local i = 0; i < cnt; ++i) pickTroops.push("FrostEagle");
            }
            else if (picked.ID == "bp_ash_vulture")
            {
                fig = "figure_vulture";
                pName = "荒野腐鹫群";
                local cnt = ::Math.rand(2, 4);
                for (local i = 0; i < cnt; ++i) pickTroops.push("BPAshVulture");
            }
            else if (picked.ID == "wild_eagle")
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
            FC.orderInHabitat(party,picked.ID);
        }
        catch (eRoam)
        {
            ::logWarning("[PaleSovereign.Flight] send_beast_roamers_action error: " + eRoam);
        }
    };
});
