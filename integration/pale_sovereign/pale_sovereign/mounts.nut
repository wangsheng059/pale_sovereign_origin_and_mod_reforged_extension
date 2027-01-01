// 亡灵主宰骑兵系统 P1：底层契约。
// 数据表、坐骑/鞍甲记录与序列化、纯数值计算、骑乘身份查询、事件总线。
// 骑乘对全部战役开放：本文件及其后续模块都不得包在 ::PaleSovereign.isActive() 里。
// 口径：设计方案第 35 稿正文与 §13.1。
local S = ::PaleSovereign;

local M = {
    ApiVersion = 1,
    SchemaVersion = 2,

    RacialID = "racial.pale_mounted",
    ChargeID = "actives.pale_mounted_charge",
    SlayID = "actives.pale_slay_mount",
    WheelID = "actives.pale_wheel_about",
    BoggedID = "effects.pale_mounted_bogged",
    LockID = "effects.pale_mounted_charge_lock",
    DismountedID = "effects.pale_mounted_dismounted",
    MountItemID = "misc.pale_mount",
    ArmorItemID = "misc.pale_mount_armor",
    PerkGroupID = "pg.special.pale_horsemanship",
    Perk = {
        Combat = "perk.pale_mounted_combat",
        Archery = "perk.pale_mounted_archery",
        Trample = "perk.pale_trample",
        Wheel = "perk.pale_wheel_about",
        Hooves = "perk.pale_iron_hooves"
    },

    RecordFlag = "PaleMount.Rec",       // 兄弟 flags：已绑定坐骑的记录串
    PendingFlag = "PaleMount.Pending",  // World.Flags：满仓时的待领取记录
    UIDFlag = "PaleMount.NextUID",      // World.Flags：唯一标识计数器

    WeightLimit = 30,        // 轻骑线，也是小体型坐骑的载重上限
    ArmorShareCap = 35,      // 鞍甲分担身甲磨损的比例上限（%）
    BraceMult = 1.35,        // 普通拒马迎刺（+35%）
    SpearwallMult = 1.70,    // 矛墙拦击骑兵拒马增伤翻倍（+70%）
    SlayMult = 2.0,          // 斩马
    SlayDirectMin = 0.5,     // 斩马对鞍甲的穿甲下限
    HoovesDurability = 15,   // 铁蹄冲阵耐久 +15%
    ChampDurMult = 1.20,     // ★ 冠军血统：坐骑最大耐久 +20%
    ChampFatMaxBonus = 20,   // ★ 冠军血统：坐骑疲劳值上限 +20
    ChampFatRecBonus = 2,    // ★ 冠军血统：地面每回合坐骑疲劳恢复 +2
    ChampRiderMeleeSkill = 5,// ★ 冠军血统：骑手近战技能 +5
    ChampRiderDefense = 3,   // ★ 冠军血统：骑手近战与远程防御 +3
    ChampRiderBravery = 5,   // ★ 冠军血统：骑手决心 +5
    ChampBloodlinePlain = "★ 冠军血统：坐骑耐久 +20%、坐骑疲劳值上限 +20（地面恢复 +2）、骑手近战技能 +5 / 近战与远程防御 +3 / 决心 +5",
    ChampBloodlineLine = "[color=#613603]★ 冠军血统：坐骑耐久 +20%、坐骑疲劳值上限 +20（地面恢复 +2）、骑手近战技能 +5 / 近战与远程防御 +3 / 决心 +5[/color]",
    ChargeCooldown = 3,      // 当前回合 − 使用回合 ≥ 3
    ShotFatigue = 25,        // 骑乘时主手远程攻击的疲劳消耗 +25%
    StillJolt = -10,         // 骑乘时本回合未移动的远程命中修正（移动后改用种类的 Jolt）
    ArcheryHit = 5,          // 「骑射」：骑乘时远程命中 +5
    RunningShotDamage = 20,  // 驰射：离开起点 ≥2 格后首次弓、弩、投掷攻击伤害 +20%
    PullThreshold = 50,      // 抵抗位移所需的耐久比例（%）
    PullLoss = 10,

    // 坐骑没有来源前，骑术特技组不进入自然刷出（P2 开坐骑来源时置 true）。
    NaturalPerkRolls = false,

    Families = {},
    Mounts = {},
    Armors = {},
    Tiers = [0, 5, 10, 18, 28, 38],                                   // 冲撞阶值，下标为阶（1–5 阶）
    RamMassPct = [23, 33],
    RamInitPct = 15,                                                  // 同上，净主动值（有效主动 − 坐骑疲劳，最低 0）计入冲撞的比例（%）
    MountFatTierGrowth = [0, 0, 14, 27, 41, 55],                      // 坐骑疲劳上限阶位成长（1–5 阶，拉大高低阶重骑续航差）
    MountFatRecTierGrowth = [0, 0, 1, 2, 3, 4],                       // 坐骑疲劳每回合恢复阶位成长（1–5 阶）
    MountFatUndeadMaxBonus = 10,                                      // 亡灵坐骑（含缚灵）疲劳上限加成
    MountFatUndeadRecBonus = 1,                                       // 亡灵坐骑（含缚灵）每回合恢复加成
    MountFatStepRelief = 1,                                           // 骑乘走路每格比步行少花的疲劳（每格至少 1）
    MountFatWeightCoeffLiving = 0.50,                                 // 活坐骑受骑手总负重折算系数
    MountFatWeightCoeffUndead = 0.50,                                 // 亡灵坐骑受骑手总负重折算系数
    MountFatMinMax = 25,                                              // 坐骑最大疲劳保底下限
    MountFatSpectralCharge = 25,                                      // 灵体贯阵消耗的坐骑/灵体疲劳
    ChargeAPMax = 7,                                                  // 冲锋行动点上限；下限是各种类的 Charge.AP
    ChargeRiderFatigueBase = 10,                                      // 冲锋/灵体贯阵骑手疲劳 = 10 + 主手 1 技能实时疲劳
    MountFatWheelLight = 18,                                          // 轻骑回马消耗的坐骑疲劳
    MountFatWheelHeavy = 22,                                          // 重骑回马消耗的坐骑疲劳
    MountFatBite = 10,                                                // 座狼撕咬消耗的坐骑疲劳
    MountFatSerpentBite = 12,                                         // 巨蛇毒牙突咬消耗的坐骑疲劳
    MountFatWeb = 15,                                                 // 蛛魔吐网消耗的坐骑疲劳
    LanceChargeDmgPerTile = 15,                                       // 骑枪冲锋每跑 1 格武器段伤害加成（%）
    LanceChargeDirectPerTile = 5,                                     // 骑枪冲锋每跑 1 格额外穿甲（百分点）
    LanceChargeArmorPerTile = 10,                                     // 骑枪冲锋每跑 1 格破甲倍率加成（%）
    LanceChargeWear = 12,                                             // 骑枪冲锋命中或撞盾时的额外武器耐久损耗
    LanceChargeWearMastery = 6,                                       // 矛精通下骑枪冲锋额外耐久损耗减半
    LanceCloseHitPenalty = -10,                                       // 骑枪非冲锋贴身 1 格平刺命中修正
    LanceCloseDmgMult = 0.85,                                         // 骑枪非冲锋贴身 1 格平刺伤害倍率
    LanceFootAPAdd = 1,                                               // 骑枪步战 1 技能额外行动点
    LanceFootHitPenalty = -15,                                        // 骑枪步战 1 技能命中修正
    LanceFootDmgMult = 0.65,                                          // 骑枪步战 1 技能伤害倍率
    LancePokeFootDmgMult = 0.85,                                      // 骑枪步战 2 技能短握刺击伤害倍率
    IsPreviewingCharge = false,                                       // 冲锋命中预览期间关闭贴身平刺惩罚
    TrampleDamage = [null, [15, 22], [18, 28], [22, 34], [28, 40], [34, 48]], // 践踏（1–5 阶）
    WolfBleed = [0, 8, 10, 13, 16, 20],                               // 狼冲锋流血（1–5 阶）
    Listeners = {},
    Pathfinding = null,
    Battle = null
};
S.Mounts <- M;

// Arena tactical mode check & Round 1 charge lock (applies to both player and enemy riders).
M.isArenaMode <- function()
{
    try
    {
        if ("Tactical" in ::getroottable() && ::Tactical != null && "State" in ::Tactical && ::Tactical.State != null)
        {
            local props = ::Tactical.State.getStrategicProperties();
            if (props != null && ("IsArenaMode" in props) && props.IsArenaMode == true)
                return true;
        }
    }
    catch (e) {}
    return false;
};

M.isArenaChargeLocked <- function()
{
    try
    {
        return ::Time.getRound() <= 1 && this.isArenaMode();
    }
    catch (e) {}
    return false;
};

// ───────────────────────── 事件总线 ─────────────────────────
// 供 P2/P4/UI 模块挂接，监听者出错只记日志，不打断战斗流程。
// zdata_cn localizes the tile effect type itself. Preserve the displayed
// name, but normalize the key used by layer, hazard and immunity checks.
S.groundEffectKind <- function( _effect )
{
    if (_effect == null || !("Type" in _effect)) return "";
    switch (_effect.Type)
    {
        case "火焰": return "fire";
        case "烟雾": return "smoke";
        case "瘴气": return "miasma";
    }
    return _effect.Type;
};

M.on <- function( _event, _function )
{
    if (!(_event in this.Listeners))
        this.Listeners[_event] <- [];
    this.Listeners[_event].push(_function);
};

M.emit <- function( _event, _context )
{
    if (!(_event in this.Listeners))
        return _context;
    foreach (listener in this.Listeners[_event])
    {
        try { listener(_context); }
        catch (e) { ::logError("[亡灵主宰·骑兵] 事件 " + _event + " 的监听者出错：" + e); }
    }
    return _context;
};

// ───────────────────────── 注册表 ─────────────────────────
// 触及/承伤见 §4.1，冲锋表见 §3.4，载重见 §3.6。
M.registerFamily <- function( _id, _definition )
{
    local def = {
        ID = _id, Name = _id, Reach = 0, Share = 0, Initiative = 0,
        Light = "armor",          // "armor" 看甲重与鞍甲；"always" 恒轻骑；"never" 恒重骑
        LimitWeight = false,      // true：甲重超过 30 就不能骑
        Jolt = -20, RangedTaxFree = false,   // 移动后远程命中修正（未移动时统一按 StillJolt）
        HuntFatigue = 0, WheelRange = 2, ImpactCap = null,
        MountFatMax = 78, MountFatRec = 11,
        MovementAP = null, MovementFatigue = null, MaxLevels = 1,   // 只有自带移动表的种类和灵体骑手会改写
        StartlesHorses = false, IsHorse = false,
        Remains = 1,              // 毁损且无其他回收途径时折算的防腐尸骸
        Charge = null
    };
    foreach (key, value in _definition)
        def[key] <- value;
    if (def.Charge != null)
    {
        local charge = {
            AP = 5, Fatigue = 25, Ram = [0, 0, 0], Max = 2,
            Turn = "any",             // "any" 任一步可转一次 60°；"last" 仅末步；"none" 严格直线
            TurnDowngrades = false,   // 马系末步转向：距离值降一档
            Forest = false, Swamp = false,
            IgnoreZoneOfControl = false, IgnoreSpearwall = false, IgnorePushback = false,
            PassZones = 0,            // 路径中可穿过的敌方控制区格数，铁蹄冲阵另 +1
            TrampleMin = 3,           // 践踏要求的实际格数
            // 武器命中附加
            Stagger = false, Bleed = false, Chill = false, Push = 0, StunOnBlock = false, ArmorDamageMult = 1.0
        };
        foreach (key, value in def.Charge)
            charge[key] <- value;
        def.Charge = charge;
    }
    this.Families[_id] <- def;
    return def;
};

M.registerMount <- function( _id, _definition )
{
    local def = {
        ID = _id, Name = _id, Family = "horse", Tier = 1, Undead = false, Durability = 0,
        Value = 0, Icon = "mounts/pale_mount_warhorse_70x70.png", Description = "", TraitText = [],
        Consecrated = false, FactoryArmor = null,
        // 专属功能，P2 新坐骑只加键，不改已有键的含义
        NoDaze = false, KeepAP = false, RangedLossMult = 1.0, SkeletalPiercingResist = false, FireLossMult = 1.0, BogTolerance = 0,
        ExtraChargeRange = 0, ExtraRam = null, PassZones = 0
    };
    foreach (key, value in _definition)
        def[key] <- value;
    if (!(def.Family in this.Families))
        throw "unknown mount family " + def.Family;
    this.Mounts[_id] <- def;
    return def;
};

M.registerArmor <- function( _id, _definition )
{
    local def = {
        ID = _id, Name = _id, Families = [], Class = "light", Armor = 0, MinTier = 1,
        UndeadOnly = false, Consecrated = false, BoneRepair = false,
        Value = 0, Icon = "mounts/armor/pale_marmor_mail_barding.png", Description = "", TraitText = [],
        BlocksSpears = false,                      // 挡矛
        PullThreshold = null, PullLoss = null,     // 防抓
        ChargeFatigue = null, ChargeRange = null, Initiative = null
    };
    foreach (key, value in _definition)
        def[key] <- value;
    local costs = this.ArmorClasses[def.Class];
    foreach (key in ["ChargeFatigue", "ChargeRange", "Initiative"])
        if (def[key] == null)
            def[key] = costs[key];
    this.Armors[_id] <- def;
    return def;
};

M.ArmorClasses <- {
    light = { Name = "轻", ChargeFatigue = 2, ChargeRange = 0, Initiative = 0, MountFatPenalty = 0 },
    medium = { Name = "中", ChargeFatigue = 3, ChargeRange = 0, Initiative = -5, MountFatPenalty = 6 },
    heavy = { Name = "重", ChargeFatigue = 6, ChargeRange = -1, Initiative = -10, MountFatPenalty = 12 }
};

M.registerFamily("horse", {
    Name = "马", Reach = 2, Share = 35, Initiative = 30, IsHorse = true, Remains = 2,
    MountFatMax = 78, MountFatRec = 13,
    Charge = { AP = 5, Fatigue = 29, Ram = [0, 0, 6, 12, 18], Max = 4, Turn = "last", TurnDowngrades = true, Stagger = true, Push = 1 }
});
M.registerFamily("wolf", {
    Name = "狼", Reach = 1, Share = 25, Initiative = 40, Light = "always", LimitWeight = true, ImpactCap = null,
    MountFatMax = 59, MountFatRec = 14,
    Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 4, 8, 12], Max = 4, Turn = "any", Forest = true, Stagger = true, Bleed = true }
});
M.registerFamily("hyena", {
    Name = "鬣狗", Reach = 1, Share = 25, Initiative = 30, Light = "always", LimitWeight = true, ImpactCap = null,
    MountFatMax = 59, MountFatRec = 14,
    Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 4, 8, 12], Max = 4, Turn = "any", ArmorDamageMult = 1.3 }
});
M.registerFamily("boar", {
    Name = "战猪", Reach = 1, Share = 45, Initiative = 20, Light = "never", Remains = 2,
    MountFatMax = 93, MountFatRec = 12,
    Charge = { AP = 5, Fatigue = 33, Ram = [0, 0, 12, 22], Max = 3, Turn = "none", Swamp = true, IgnorePushback = true, TrampleMin = 2, Push = 2, StunOnBlock = true }
});
M.registerFamily("camel", {
    Name = "骆驼", Reach = 2, Share = 35, Initiative = 20, ImpactCap = null, StartlesHorses = true, Remains = 2,
    MountFatMax = 88, MountFatRec = 14,
    Charge = { AP = 5, Fatigue = 29, Ram = [0, 0, 9, 16], Max = 3, Turn = "any", Stagger = true }
});
M.registerFamily("spider", {
    Name = "蛛魔", Reach = 0, Share = 20, Initiative = 30, Light = "always", LimitWeight = true,
    MountFatMax = 56, MountFatRec = 13,
    Jolt = -15, RangedTaxFree = true, WheelRange = 1
});
M.registerFamily("hellhound", {
    Name = "地狱犬", Reach = 1, Share = 20, Initiative = 40, Light = "always", LimitWeight = true, ImpactCap = null,
    MountFatMax = 64, MountFatRec = 14,
    Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 4, 8, 12], Max = 4, Turn = "any", IgnoreZoneOfControl = true, IgnoreSpearwall = true, Chill = true }
});
M.registerFamily("serpent", {
    Name = "巨蛇", Reach = 2, Share = 40, Initiative = 25, Light = "armor", LimitWeight = false, ImpactCap = null, Remains = 2,
    MountFatMax = 83, MountFatRec = 13,
    Charge = { AP = 5, Fatigue = 29, Ram = [0, 0, 10, 18], Max = 3, Turn = "any", TurnDowngrades = false, Swamp = true, ArmorDamageMult = 1.15 }
});

// P1 样板坐骑。其余 30 种的保留标识见 cavalry_p1_contracts.md，由 P2 模块调用 registerMount 补齐。
M.registerMount("warhorse", {
    Name = "军马", Family = "horse", Tier = 2, Durability = 59, Value = 800, NoDaze = true,
    Description = "受过战阵训练的坐骑，听得懂号角，也不怕刀剑相击的声响。",
    TraitText = ["训练有素：坠马时不陷入「茫然」"]
});
M.registerMount("bone_warhorse", {
    Name = "骸骨战马", Family = "horse", Tier = 2, Undead = true, Durability = 50, Value = 1100, SkeletalPiercingResist = true,
    Description = "以旧日战马的骸骨重新缀合而成，奔跑时听不见喘息，只有骨节相叩。",
    TraitText = ["枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%"]
});
M.registerMount("knight_warhorse", {
    Name = "骑士战马", Family = "horse", Tier = 3, Durability = 95, Value = 1600, NoDaze = true, KeepAP = true,
    Description = "领主马厩里精心挑选的高大战马，足以驮着全身板甲的骑士冲锋。",
    TraitText = ["驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点"]
});
M.registerMount("dire_mount_wolf", {
    Name = "座狼", Family = "wolf", Tier = 1, Durability = 35, Value = 300, Icon = "mounts/pale_mount_dire_mount_wolf_70x70.png",
    Description = "地精驯养的骑乘用狼，体型不大，但在林间穿行时比任何马都快。"
});

M.registerArmor("linen_caparison", {
    Name = "棉麻马衣", Families = ["horse"], Class = "light", Armor = 40, Value = 480,
    Description = "多层粗麻与棉絮缝成的马衣，能挡下一些划砍。"
});
M.registerArmor("mail_barding", {
    Name = "链甲马铠", Families = ["horse"], Class = "medium", Armor = 75, MinTier = 2, Value = 1200,
    Description = "覆盖马颈与胸腹的链甲，需要受过训练的战马才能披着奔跑。"
});
M.registerArmor("knight_barding", {
    Name = "骑士板铠", Families = ["horse"], Class = "heavy", Armor = 160, MinTier = 3, Value = 2600, BlocksSpears = true,
    Description = "整片锻打的胸铠与面甲，专为迎着枪林冲锋的骑士打造。",
    TraitText = ["挡矛：冲锋时被矛墙或迎刺命中的伤害 −25%"]
});
M.registerArmor("bone_barding", {
    Name = "骸骨马甲", Families = ["horse"], Class = "medium", Armor = 65, MinTier = 2, UndeadOnly = true, BoneRepair = true, Value = 570,
    Description = "由肋骨与肩胛叠缀成的马甲，只有不会疼痛的坐骑才肯披上。",
    TraitText = ["骨修：由每日防腐顺带修复，不耗工具"]
});

// ───────────────────────── 纯数值计算（可离线对账）─────────────────────────
// 骑兵系统默认向下取整；0.001 抵消 32 位浮点误差（如 0.35 × 40 算成 13.99999）。
M.floor <- function( _value )
{
    return ::Math.floor(_value + 0.001);
};

// 坐骑承伤比例（%）。普通幽魂减半，缚灵骑士封顶 30。
M.getEffectiveMountProps <- function( _mountID )
{
    local def = this.Mounts[_mountID], fam = this.Families[def.Family];
    if (!("LimitWeightOverride" in def) && !("LightOverride" in def)) return fam;
    local effective = clone fam;
    if ("LimitWeightOverride" in def) effective.LimitWeight = def.LimitWeightOverride;
    if ("LightOverride" in def) effective.Light = def.LightOverride;
    return effective;
};

M.shareOf <- function( _family, _rider = "normal", _mountID = null, rec=null )
{
    local def = _mountID != null && _mountID in this.Mounts ? this.Mounts[_mountID] : null;
    local share = (def != null && "Share" in def && def.Share != null ? def.Share : this.Families[_family].Share) * 1.0 + this.Traits.sumStat(rec,"Share");
    if (_rider == "ghost")
        return share * 0.5;
    if (_rider == "spectral" && share > 30)
        return 30.0;
    return share;
};

// §3.2 身体命中分流。
// _in: HP 命中后原生命损失、Wear 实际身甲磨损、Share 承伤比例(%)、Durability、Saddle 鞍甲值、
//      Direct 本击穿甲(0–1)、Kind "normal" / "brace" / "slay"、LossMult 坐骑承伤修正（枯骨等）、
//      RawHP / RawWear 剔除骑手特技减伤后的生命损失与磨损（省略则同 HP / Wear），用来算鞍甲和耐久的损失
M.split <- function( _in )
{
    local lossMult = "LossMult" in _in ? _in.LossMult : 1.0;
    local saddleMult = "SaddleLossMult" in _in ? _in.SaddleLossMult : 1.0;
    local rawHP = "RawHP" in _in ? _in.RawHP : _in.HP, rawWear = "RawWear" in _in ? _in.RawWear : _in.Wear;
    local out = { RiderHP = _in.HP, RiderWear = _in.Wear, Share = 0, SaddleShare = 0, SaddleBlock = 0, MountDamage = 0, Pierce = 0, DurabilityLoss = 0 };
    // Only airborne physical ranged hits supply a projectile floor. It applies to
    // the mount, even on full rider armor absorption, never to rider mitigation.
    local projectile = "AirborneProjectile" in _in ? _in.AirborneProjectile : null;
    if (rawHP <= 0 && rawWear <= 0 && projectile == null)
        return out;

    out.Share = ::Math.min(_in.Durability, this.floor(_in.HP * _in.Share * 0.01));
    out.RiderHP = _in.HP - out.Share;
    if (_in.Kind == "slay")
        out.RiderHP = ::Elemental.keepPositive(out.RiderHP, this.floor(out.RiderHP * 0.5));

    if (_in.Saddle > 0 && rawWear > 0)
    {
        local armorShare = _in.Share < this.ArmorShareCap ? _in.Share : this.ArmorShareCap;
        out.RiderWear = _in.Wear - ::Math.min(_in.Saddle, this.floor(_in.Wear * armorShare * 0.01));
        out.SaddleShare = ::Math.min(_in.Saddle, this.floor(rawWear * armorShare * 0.01 * saddleMult));
    }

    local mult = 1.0;
    switch (_in.Kind)
    {
        case "slay": mult = this.SlayMult; break;
        case "spearwall": mult = this.SpearwallMult; break;
        case "brace": mult = this.BraceMult; break;
        case "dive_spearwall": mult = S.Flight.DiveSpearwallMult; break;
        case "dive_brace": mult = S.Flight.DiveBraceMult; break;
    }
    local pool = projectile == null ? this.floor(rawHP * _in.Share * 0.01)
        : ::Math.max(this.floor(rawHP * _in.Share * 0.01 * 1.25), this.floor(projectile * _in.Share * 0.01 * 0.75));
    // Apply damage multipliers before capping final DurabilityLoss at remaining Durability,
    // so mounts with lossMult < 1.0 (e.g. skeletal piercing resist or tough traits) cannot stall immortal at low HP.
    local damage = pool * mult * lossMult;
    out.MountDamage = ::Elemental.keepPositive(damage, this.floor(damage));

    local direct = ::Math.minf(1.0, ::Math.maxf(0.0, _in.Direct));
    if (_in.Kind == "slay")
        direct = ::Math.maxf(this.SlayDirectMin, direct);
    if (out.MountDamage > 0 && direct > 0.0)
        out.Pierce = ::Math.min(out.MountDamage, ::Math.max(1, this.floor(out.MountDamage * direct)));
    out.SaddleBlock = ::Math.min(_in.Saddle - out.SaddleShare, out.MountDamage - out.Pierce);
    out.DurabilityLoss = ::Math.min(_in.Durability, out.MountDamage - out.SaddleBlock);
    return out;
};

// Public mod extensions. Keys are exact ClassName/background IDs and full trait IDs.
M.EntityMassOverrides <- {};
M.TraitMassBonus <- {
    ["trait.huge"] = 5, ["trait.fat"] = 4, ["trait.strong"] = 2, ["trait.tough"] = 1,
    ["trait.tiny"] = -2, ["trait.fragile"] = -2, ["trait.ailing"] = -1, ["trait.old"] = -1,
    ["trait.pale_zombie_bulwark_mass"] = 4, ["trait.pale_zombie_crooked_neck"] = 3,
    ["trait.pale_skel_tight_rein"] = 3, ["trait.pale_sb_knight_old_steed"] = 4,
    ["trait.pale_tall_frame"] = 4, ["trait.pale_skel_heavy_frame"] = 4, ["trait.pale_zombie_dead_weight"] = 3,
    ["trait.pale_sb_rusted_caparison"] = 3, ["trait.pale_dense_bone"] = 2, ["trait.pale_zombie_charred_crust"] = 2,
    ["trait.pale_frail_bone"] = -2, ["trait.pale_skel_duelist_wrist"] = -2, ["trait.pale_maggot_ridden"] = -3
};
local function massNumber(value)
{
    if ((typeof value == "integer" || typeof value == "float") && value >= 0) return value.tointeger();
    return null;
}
local function massFlag(a,key)
{
    try
    {
        local flags = a.getFlags();
        if (flags.has(key)) return massNumber(flags.get(key));
    }
    catch (e) {}
    return null;
}
local function massHas(sk,key)
{
    try { return sk != null && sk.hasSkill(key); } catch (e) { return false; }
}
local function massKind(a,key)
{
    try { return ::isKindOf(a,key); } catch (e) { return false; }
}
M.getTraitMassBonus <- function(a)
{
    local sk = null, n = 0;
    try { sk = a.getSkills(); } catch (e) { return 0; }
    foreach (id, amount in this.TraitMassBonus)
        if ((typeof amount == "integer" || typeof amount == "float") && massHas(sk,id)) n += amount.tointeger();
    return n;
};
M.sizeMass <- @(size) size <= 3 ? 15 : (size <= 5 ? 30 : (size <= 7 ? 60 : (size <= 9 ? 185 : 270)));
M.unknownBodyMass <- function(a, humanoid = false)
{
    local bp = null, reach = 0, hp = 0, immune = false;
    try { bp = a.getBaseProperties(); } catch (e) {}
    try { reach = bp.Reach.tointeger(); } catch (e) {}
    try { hp = bp.Hitpoints.tointeger(); } catch (e) {}
    try { immune = bp.IsImmuneToKnockBackAndGrab == true; } catch (e) {}
    if (!immune) try { immune = a.getCurrentProperties().IsImmuneToKnockBackAndGrab == true; } catch (e) {}
    if (!humanoid)
    {
        local items = null;
        try { items = a.getItems(); } catch (e) {}
        if (items != null)
            foreach (slot in [::Const.ItemSlot.Mainhand,::Const.ItemSlot.Offhand,::Const.ItemSlot.Body,::Const.ItemSlot.Head])
                try
                {
                    local item = items.getItemAtSlot(slot);
                    if (item != null && item != -1) { humanoid = true; break; }
                }
                catch (e) {}
    }
    if (humanoid)
    {
        if (reach <= 0 || reach == 2) return 20;
        if (reach == 1) return 12;
        if (reach <= 4) return 35;
        return this.sizeMass(::Math.max(7, reach));
    }
    local stone = 0;
    try { stone = ::Math.max(0,S.Flight.getSelfWeight(a).tointeger()); } catch (e) {}
    if (reach > 0) return this.sizeMass(reach) + stone * 3;
    local body = immune && hp >= 700 ? this.sizeMass(11) : (immune && hp >= 350 ? this.sizeMass(9) :
        (hp >= 200 || (immune && hp >= 150) ? this.sizeMass(7) : (hp >= 80 ? 30 : 15)));
    return body + stone * 3;
};
M.bodyMass <- function(a)
{
    local forced = massFlag(a,"PaleBodyMass");
    if (forced != null) return forced;
    local F = S.Flight, flags = null, sk = null, cls = "", id = "", bg = null, branch = "", unit = "";
    try { cls = a.ClassName.tostring(); } catch (e) {}
    try { bg = a.getBackground(); } catch (e) {}
    if (bg != null) try { id = bg.getID(); } catch (e) {}
    foreach (key in [cls,id])
        if (typeof key == "string" && key != "" && key in this.EntityMassOverrides)
        {
            local registered = massNumber(this.EntityMassOverrides[key]);
            if (registered != null) return registered;
        }
    try { flags = a.getFlags(); } catch (e) {}
    try { sk = a.getSkills(); } catch (e) {}
    if (bg != null) try { branch = bg.m.PaleBranch; } catch (e) {}
    if (flags != null)
    {
        try { if (flags.has("PaleUnit")) unit = flags.get("PaleUnit"); } catch (e) {}
        try { if (flags.has("PaleBranch")) branch = flags.get("PaleBranch"); } catch (e) {}
    }
    local tagged = function(key) {
        try { return flags != null && flags.has(key); } catch (e) { return false; }
    };
    if (cls.find("hollenhund") != null || cls.find("hellhound") != null || unit == "rf_hollenhund") return 30;
    if (id == "background.bgp_necromancer" || id == "background.pale_necromancer"
        || massHas(sk,"background.bgp_necromancer") || massHas(sk,"background.pale_necromancer")) return 20;
    if (unit == "lich_king" || unit == "lich" || tagged("PaleLich") || tagged("PaleIsLich") || tagged("PaleLichArt")
        || massHas(sk,"effects.pale_barrow_dread")) return 35;
    try { if (S.isChampionAI(a) && S.isLich(S.mainPet())) return 35; } catch (e) {}
    local heavy = ["bloated_corpse","bloated_zombie","dread_corpse_lord"];
    if (heavy.find(unit) != null || heavy.find(branch) != null || id == "background.pale_bloated_corpse" || id == "background.pale_dread_corpse_lord") return 50;
    if (tagged("spectral") || tagged("ghost") || massHas(sk,"racial.spectral") || massHas(sk,"racial.ghost") || massKind(a,"ghost")) return 0;
    try
    {
        if (F.isSoloFlyer(a) && F.getSizeValue(a) > 0) return this.sizeMass(F.getSizeValue(a)) + F.getSelfWeight(a) * 3;
    }
    catch (e) {}
    local w = -1;
    if (sk != null || flags != null)
        try { w = F.getRiderSelfWeight(a,true); } catch (e) {}
    if (w == 0) return 0;
    if (w == 6 || massKind(a,"flesh_golem")) return this.sizeMass(7);
    if (w == 5 || massKind(a,"orc") || massKind(a,"rf_draugr")) return 35;
    if (w == 3 || massKind(a,"goblin") || massKind(a,"skeleton")) return 12;
    if (w == 4 || massHas(sk,"racial.human") || massHas(sk,"racial.zombie_minion")
        || massKind(a,"human") || massKind(a,"player") || massKind(a,"zombie") || massKind(a,"vampire")) return 20;
    return this.unknownBodyMass(a,bg != null || this.isMounted(a));
};
M.effectiveBodyMass <- function(a)
{
    local body = this.bodyMass(a);
    if (body == 0 && massFlag(a,"PaleBodyMass") == null) return 0;
    return ::Math.max(6, body + this.getTraitMassBonus(a));
};
M.previewBodyMass <- function(info)
{
    if (typeof info != "table") return 20;
    if ("bodyMass" in info) return info.bodyMass;
    if ("isLich" in info && info.isLich) return 35;
    local w = S.Flight.getRiderSelfWeight(info);
    return w == 0 ? 0 : (w == 3 ? 12 : (w == 5 ? 35 : (w == 6 ? this.sizeMass(7) : 20)));
};
M.getEntityMass <- function(a, load = null, onFoot = false, previewMountMass = null)
{
    if (a == null) return 0;
    try { if (::MSU.isNull(a)) return 0; if (a instanceof ::WeakTableRef) a = a.get(); } catch (e) {}
    local forced = massFlag(a,"PaleEntityMass");
    if (forced != null) return forced;
    local body = this.effectiveBodyMass(a);
    if (onFoot && body == 0) return 0;
    if (load == null) load = this.getLoadWeight(a);
    if ("FH" in S && "tuskPauldrons" in S.FH && S.FH.tuskPauldrons(a)) load+=25;
    // Only worn head and body armor gains mass. Physical load and fatigue stay unchanged.
    try
    {
        local skills = a.getSkills();
        if (massHas(skills,"trait.pale_soul_36")) load += 40;
        if (massHas(skills,"perk.battle_forged")) load += this.getWeight(a) * 35 / 100;
    }
    catch (e) {}
    if (previewMountMass != null) return (body + load + previewMountMass).tointeger();
    if (!onFoot)
    {
        try
        {
            local st = this.getState(a);
            if (st != null && st.Riding)
            {
                local mass = body + this.sizeMass(S.Flight.getMountSizeValue(st.Mount.ID)) + this.Traits.massBonus(st.Record) + load;
                try
                {
                    local armor = this.getArmorDef(st);
                    if (armor != null) mass += this.saddlePenalty(armor);
                }
                catch (e) {}
                return mass.tointeger();
            }
        }
        catch (e) {}
    }
    return body == 0 ? 0 : (body + load).tointeger();
};
M.previewMountedMass <- function(a, info, mountID, load, saddle, rec=null)
{
    local mountMass = this.sizeMass(S.Flight.getMountSizeValue(mountID)) + saddle + this.Traits.massBonus(rec);
    if (a != null) return this.getEntityMass(a, load, false, mountMass);
    return this.previewBodyMass(info) + load + mountMass;
};
M.calcMassCollisionMod <- function(atk, def, stance = false, tier = 0)
{
    if (def <= 0) return 0;
    local effective = stance ? def.tointeger() * 135 / 100 : def.tointeger();
    local pct = 100 * atk.tointeger() / (atk.tointeger() + effective) - 100;
    if (pct > 0) return 0;
    if (pct < 0 && tier > 0) return tier == 2 ? 0 : -((-pct) / 2);
    return pct;
};
M.collisionTarget <- function(input, target)
{
    if (target != null)
    {
        local sk = null;
        try { sk = target.getSkills(); } catch (e) {}
        input.TargetMass <- this.getEntityMass(target);
        if (massHas(sk,"trait.pale_zombie_bulwark_mass") || (massHas(sk,"trait.pale_sb_knight_old_steed") && !this.isMounted(target)))
            input.ResistImpact <- true;
        input.TargetBracedStance <- massHas(sk,"effects.shieldwall") || massHas(sk,"effects.rf_hold_steady");
    }
    return input;
};
M.calcActorCollisionMod <- function(a,t,tier = 0)
{
    if (t == null) return 0;
    local input = this.collisionTarget({},t);
    return this.calcMassCollisionMod(this.getEntityMass(a),input.TargetMass,input.TargetBracedStance,tier);
};
M.collisionText <- @(pct) pct < 0 ? "冲锋抗性−" + (-pct) + "%" : "";
M.finishImpact <- function(out, input, mass, stance)
{
    local p = input.Braced || !("PincerTier" in input) || input.PincerTier == null ? 0 : ::Math.max(0,::Math.min(2,input.PincerTier));
    out.PincerTier = p;
    out.MassImpact <- out.Weight;
    out.BaseImpact <- (out.Distance + out.Tier + out.Weight + out.Speed).tointeger() * stance / 100;
    out.MassModPct <- this.calcMassCollisionMod(mass, "TargetMass" in input ? input.TargetMass : 0,
        "TargetBracedStance" in input && input.TargetBracedStance, p);
    out.AfterMass <- out.BaseImpact > 0 ? ::Math.max(1,out.BaseImpact * (100 + out.MassModPct) / 100) : 0;
    if ("RideImpact" in input && input.RideImpact!=0)
        out.AfterMass = out.AfterMass*(100+input.RideImpact)/100;
    if ("ResistImpact" in input && input.ResistImpact)
        out.AfterMass = out.AfterMass*90/100;
    out.BaseTotal <- out.AfterMass;
    out.Total <- out.AfterMass * (4 + p) / 4;
    out.PincerBonus <- out.Total - out.AfterMass;
    return out;
};

// All divisions truncate non-negative integers at the same points as Plan B.
M.ram <- function( _in )
{
    local family = this.Families[_in.Family];
    local charge = family.Charge;
    local out = { MassImpact = 0, MassModPct = 0, BaseImpact = 0, AfterMass = 0, Distance = 0, Tier = 0, Weight = 0, Speed = 0, BaseTotal = 0, PincerTier = 0, PincerBonus = 0, Total = 0 };
    if (charge == null)
        return out;
    local flight = S.Flight, flyer = flight.isFlyingFamily(_in.Family);
    local mode = "ChargeMode" in _in ? _in.ChargeMode : "ground";
    local dist = !flyer ? charge.Ram : (mode == "ground" ? flight.GroundedFlyerChargeDistDamage : flight.AirChargeDistDamage);
    local last = dist.len() - 1;
    if (!flyer && "ExtraRam" in _in && _in.ExtraRam != null)
        last += 1;
    // 先由实际路径和回马定档，再算转向、惊马、迎刺
    local step = _in.Distance + (_in.WheelBonus ? 1 : 0);
    if (step > last)
        step = last;
    if (_in.Turned && charge.TurnDowngrades)
        step -= 1;
    if (step >= 2)
        out.Distance = step < dist.len() ? dist[step] : _in.ExtraRam;
    if (_in.Startled && family.IsHorse)
        out.Distance = out.Distance / 2;
    out.Tier = this.Tiers[_in.Tier];
    local range = ::Math.max(1, "Range" in _in ? _in.Range : charge.Max), run = ::Math.min(_in.Distance, range);
    local mass = "AttackerMass" in _in ? _in.AttackerMass.tointeger()
        : (("SaddleWeight" in _in ? _in.SaddleWeight : 0) + ("Weight" in _in ? _in.Weight : 0)).tointeger();
    local traitRec="TraitRecord" in _in ? _in.TraitRecord : null;
    if (mode=="dive") mass+=this.Traits.sumStat(traitRec,"DiveMass");
    out.Weight = mass * this.RamMassPct["Hooves" in _in && _in.Hooves ? 1 : 0] * run / (100 * range);
    local init = ("Initiative" in _in && _in.Initiative != null) ? _in.Initiative.tointeger() : 0;
    local mountFat = ("MountFatigue" in _in && _in.MountFatigue != null) ? _in.MountFatigue.tointeger() : 0;
    out.Speed = ::Math.max(0, init - mountFat) * this.RamInitPct * run / (100 * range);
    if (_in.Braced)
    {
        out.Distance = 0;
        out.Tier = 0;
        out.Speed = 0;
        out.Weight = out.Weight / 2;
    }
    local key = "MountID" in _in ? _in.MountID : _in.Family;
    local stance = flyer ? flight.ramStancePct(key, mode) : 100;
    if (mode=="ground" && this.Traits.hasTrait(traitRec,"pegasus_cloud_step")) stance=72;
    local result = this.finishImpact(out, _in, mass, stance);
    if (traitRec!=null)
    {
        local pct=this.Traits.ramPct(traitRec,mode,_in.Turned,"TargetHpPct" in _in?_in.TargetHpPct:0.0);
        if (pct!=100) result.Total=::Math.max(0,result.Total*pct/100);
    }
    if (_in.Family=="mammoth" && traitRec!=null && "Armor" in traitRec && traitRec.Armor=="mammoth_iron_spiked_barding" && traitRec.ArmorVal>0)
        result.Total=::Math.floor(result.Total*1.15).tointeger();
    if ("SoulImpact" in _in && _in.SoulImpact > 1.0) result.Total = ::Math.floor(result.Total * _in.SoulImpact).tointeger();
    return result;
};

// §3.1 陷阵。返回剩余骑乘触及与近防修正。
M.bog <- function( _reach, _enemies, _tolerance = 0, _mountedCombat = false, rec=null )
{
    local count = _enemies;
    if (_tolerance > 0 && count == 2)
        count = 1;
    // 2 人 −5，此后每多 1 人再 −5，6 人 −25。「骑战」：没被围时 +3，被围时惩罚减半，零头算进惩罚（−2.5 → −3）
    local penalty = count <= 1 ? 0 : 5 * (count - 1);
    local defense = penalty == 0 ? (_mountedCombat ? 3 : 0) : -(_mountedCombat ? (penalty + 1) / 2 : penalty);
    if (count==2 && this.Traits.hasTrait(rec,"serpent_coiled")) defense=::Math.min(0,defense+2);
    if (count <= 1)
        return { Enemies = _enemies, Level = 0, Reach = _reach, Defense = defense };
    if (count == 2)
        return { Enemies = _enemies, Level = 1, Reach = _reach / 2, Defense = defense };
    return { Enemies = _enemies, Level = count >= 4 ? 3 : 2, Reach = 0, Defense = defense };
};

// 骑乘时的远程命中修正：本回合移动过按种类颠簸，站着射也比步行差
M.oldSaddle <- function(rider)
{
    return rider!=null && !::MSU.isNull(rider) && rider.getSkills().hasSkill("trait.pale_old_saddle") ? 2 : 0;
};
M.getShotJolt <- function( _state, rider=null )
{
    return this.Traits.jolt(this.Traits.recordOf(_state),_state.Family,_state.Turn.Moved)+this.oldSaddle(rider);
};

// §3.7 武器反骑倍率。矛与长柄：穿刺 1.5，其他 1.25；不带这两种标签的射程 2 双手武器：一律 1.25。
M.antiCavalryMult <- function( _isSpearOrPolearm, _isMelee, _isPiercing, _isLong = false )
{
    if (!_isMelee)
        return 1.0;
    if (_isSpearOrPolearm)
        return _isPiercing ? 1.5 : 1.25;
    return _isLong ? 1.25 : 1.0;
};

// Throwing javelins and throwing spears deal +25% damage vs cavalry (+25% shield damage for throw_spear).
M.ThrowingAntiCavMult <- 1.25;
M.ThrowingAntiCavSkills <- {
    ["actives.throw_javelin"] = true,
    ["actives.throw_spear"] = true
};

M.isAntiCavalryThrowing <- function( _skill )
{
    return _skill != null && (_skill.getID() in this.ThrowingAntiCavSkills);
};

M.getAntiCavalryMultForSkill <- function( _skill, _attack )
{
    if (_attack.Melee)
        return this.antiCavalryMult(_attack.Spear || _attack.Polearm, true, _attack.Piercing, _attack.Long);
    if (_attack.Ranged && this.isAntiCavalryThrowing(_skill))
        return this.ThrowingAntiCavMult;
    return 1.0;
};

// 轻骑返还：本格实扣 AP 高于 1 的部分，最多 1。
M.lightRefund <- function( _paid )
{
    return ::Math.min(1, ::Math.max(0, _paid - 1));
};

M.isChampRecord <- function( _record )
{
    return _record != null && typeof _record == "table" && ("Champ" in _record) && _record.Champ == true;
};

M.champBloodlineText <- function( _mountID = null, _colorized = false )
{
    local isFly = false;
    if (typeof _mountID == "string" && _mountID != "")
    {
        if (_mountID in this.Mounts && ("IsFlying" in this.Mounts[_mountID]) && this.Mounts[_mountID].IsFlying)
            isFly = true;
        else if ("Flight" in S && S.Flight != null && ("isFlyingMount" in S.Flight) && S.Flight.isFlyingMount(_mountID))
            isFly = true;
    }
    local recPart = isFly ? "地面恢复 +2" : "每回合恢复 +2";
    local txt = "★ 冠军血统：坐骑耐久 +20%、坐骑疲劳值上限 +20（" + recPart + "）、骑手近战技能 +5 / 近战与远程防御 +3 / 决心 +5";
    return _colorized ? ("[color=#613603]" + txt + "[/color]") : txt;
};

M.maxDurabilityOf <- function( _mountID, _hooves, _isChamp = false, rec = null )
{
    local durability = this.Mounts[_mountID].Durability;
    if (_isChamp)
        durability = ::Math.max(1, ::Math.floor(durability * this.ChampDurMult).tointeger());
    if (rec!=null) durability=::Math.max(1,durability*this.Traits.durabilityMult(rec)/100);
    return _hooves ? durability * (100 + this.HoovesDurability) / 100 : durability;
};

M.getMaxDurability <- function( _record, _hooves = false )
{
    if (!this.isKnown(_record))
        return 0;
    return this.maxDurabilityOf(_record.Mount, _hooves, this.isChampRecord(_record), _record);
};
M.getMountMaxDur <- M.getMaxDurability;

// 上限变化按原比例换算，活着的坐骑至少留 1 点，不因换骑手回血。
// 唯一就近取整的地方：来回换骑手会反复换算，向下取整每轮都要白掉 1 点。
M.rescale <- function( _current, _oldMax, _newMax )
{
    if (_current <= 0 || _oldMax <= 0)
        return 0;
    if (_oldMax == _newMax)
        return ::Math.min(_current, _newMax);
    return ::Math.max(1, ::Math.min(_newMax, ::Math.floor(_current * 1.0 * _newMax / _oldMax + 0.5001)));
};

// ───────────────────────── 外观变体名录与辅助函数 ─────────────────────────
// 37 种常规坐骑 × 4 种外观 + 幽灵战马 × 3 种外观 = 151 种外观；变体 0 保持原版 v4 经典外观以兼容旧档。
M.MountVariantNames <- {
    nag                  = ["灰沙杂毛", "枯栗黑鬃", "苍灰斑驳", "烟褐黑毛"],
    warhorse             = ["深骝色",   "黑鬃栗色", "灰白斑驳", "纯黑色"],
    knight_warhorse      = ["黑铁重骝", "栗红战骝", "银灰铁斑", "深骝重骑"],
    sanctum_warhorse     = ["圣洁珠白", "晨光象牙", "霜银斑白", "月白青灰"],
    unicorn              = ["珠白金角", "霜银金角", "暖乳金角", "月辉金角"],
    bone_nag             = ["旧羊皮骨", "墓泥焦骨", "风化灰白", "青苔朽骨"],
    bone_warhorse        = ["苍骨幽蓝", "焦黑裂骨", "古铜朽骨", "寒霜白骨"],
    rotten_warhorse      = ["尸绿缝合", "黑紫淤腐", "盐腌枯尸", "血痂烂尸"],
    hellfire_destrier    = ["赤炎焦骨", "熔红裂骨", "灰烬白骨", "焦铁金焰"],
    nightmare            = ["幽冥紫焰", "深渊青焰", "暗血紫火", "寒月苍焰"],
    spectral_warhorse    = ["青蓝灵驹", "冰白灵驹", "幽紫灵驹"],
    camel                = ["浅沙色",   "赤褐色",   "深褐色",   "灰白色"],
    war_camel            = ["赤褐战驼", "金沙战驼", "墨褐战驼", "银白战驼"],
    bone_camel           = ["沙黄枯骨", "风化白骨", "焦褐墓骨", "青灰古骨"],
    bone_war_camel       = ["古铜幽蓝", "焦骨金焰", "白骨翠火", "青铜冰焰"],
    dire_mount_wolf      = ["灰狼",     "黑狼",     "银灰狼",   "棕灰狼"],
    tamed_direwolf       = ["深灰铁鞍", "玄黑铁鞍", "霜银铁鞍", "棕灰铁鞍"],
    frenzied_direwolf    = ["棕红狂狼", "黑毛狂狼", "银灰狂狼", "荒灰狂狼"],
    rotten_wolf          = ["尸绿腐狼", "黑紫烂狼", "盐枯干狼", "血腐残狼"],
    undead_direwolf      = ["寒霜青骨", "墓白枯骨", "幽暗冻骨", "磷绿阴骨"],
    frenzied_hellwolf    = ["焦炭橘焰", "熔岩赤焰", "灰烬金焰", "锻金灼焰"],
    hellwolf_king        = ["苍蓝狼王", "冰白狼王", "幽紫狼王", "冥碧狼王"],
    tamed_hyena          = ["浅黄斑点", "深褐斑点", "灰褐条纹", "浅灰斑驳"],
    frenzied_hyena       = ["暗黄狂鬣", "深褐狂鬣", "条纹狂鬣", "苍灰狂鬣"],
    rotten_hyena         = ["尸绿腐鬣", "暗紫溃鬣", "枯盐干鬣", "污血烂鬣"],
    frenzied_rotten_hyena = ["毒碧腐鬣", "幽蓝腐鬣", "病黄腐鬣", "苍灰腐鬣"],
    war_boar             = ["棕鬃战猪", "黑鬃长牙", "灰鬃钝牙", "红褐尖牙"],
    ironmane_boar        = ["钢灰铁鬃", "玄黑铁鬃", "霜灰铁鬃", "赤铜铁鬃"],
    rotten_boar          = ["尸绿腐猪", "淤黑烂猪", "盐干枯猪", "血渍残猪"],
    ironmane_rotten_boar = ["幽蓝铁腐", "毒绿铁腐", "赤烬铁腐", "霜白铁腐"],
    spider               = ["黑褐甲壳", "灰黑菱纹", "暗红血纹", "金黑斑纹"],
    venomfang_spider     = ["暗褐毒牙", "灰黑毒牙", "暗红毒牙", "斑纹毒牙"],
    rotten_spider        = ["枯褐裂甲", "霉灰烂甲", "黑紫朽甲", "黄斑枯甲"],
    undead_spider        = ["白骨幽蓝", "灰骨冰白", "古黄毒绿", "青灰幽紫"],
    hellhound            = ["幽蓝冥火", "暗炭余烬", "熔岩赤裂", "灰烬苍火"],
    serpent_mount        = ["沙黄鳞纹", "赤褐菱斑", "黑金环纹", "灰绿眼斑"],
    necroserpent         = ["古骨幽蓝", "焦铜裂骨", "风化白骨", "墓土青骨"],
    gilded_necroserpent  = ["鎏金幽蓝", "赤金碧火", "古银冰焰", "暗金幽紫"]
};

M.variantCount <- function( _mountID )
{
    if (typeof _mountID == "string" && _mountID in this.MountVariantNames)
        return this.MountVariantNames[_mountID].len();
    return 1;
};

M.clampVariant <- function( _mountID, _variant )
{
    local cnt = this.variantCount(_mountID);
    if (cnt <= 1 || (typeof _variant != "integer" && typeof _variant != "float"))
        return 0;
    local v = _variant.tointeger();
    if (v < 0) return 0;
    if (v >= cnt) return cnt - 1;
    return v;
};

M.rollVariant <- function( _mountID )
{
    local cnt = this.variantCount(_mountID);
    return cnt > 1 ? ::Math.rand(0, cnt - 1) : 0;
};

M.spectralVariantOf <- function( _record )
{
    if (_record == null || !("SpectralVariant" in _record))
        return 0;
    return this.clampVariant("spectral_warhorse", _record.SpectralVariant);
};

M.variantLabel <- function( _mountID, _variant, _isSpectralHorse = false )
{
    local key = _isSpectralHorse ? "spectral_warhorse" : _mountID;
    if (!(key in this.MountVariantNames))
        return "";
    local names = this.MountVariantNames[key];
    local idx = this.clampVariant(key, _variant);
    return names[idx];
};

M.mountIconOf <- function( _record )
{
    if (!this.isKnown(_record))
        return "mounts/pale_mount_warhorse_70x70.png";
    local def = this.Mounts[_record.Mount];
    local v = this.clampVariant(_record.Mount, _record.Variant);
    if (v > 0)
        return "mounts/pale_mount_" + _record.Mount + "_v" + v + "_70x70.png";
    return def.Icon;
};

// ───────────────────────── 记录与序列化 ─────────────────────────
// 记录是只含标量的平表。串格式：键=类型字母+值，以 | 分隔；i 整数、f 小数、b 布尔、s 字符串。
// 未知键原样保留，所以新版本加字段不需要迁移旧档；改变已有键含义时才升 SchemaVersion 并写 migrate。
M.newRecord <- function( _mountID, _options = null )
{
    local def = this.Mounts[_mountID];
    local hasExplicitVar = _options != null && ("Variant" in _options);
    local hasExplicitSpecVar = _options != null && ("SpectralVariant" in _options);
    local hasExplicitDur = _options != null && ("Dur" in _options);
    local hasExplicitDurMax = _options != null && ("DurMax" in _options);
    local record = {
        V = this.SchemaVersion,
        UID = "",
        OwnershipState = "saddled",
        Mount = _mountID,
        Dur = def.Durability,
        DurMax = def.Durability,
        Variant = hasExplicitVar ? 0 : this.rollVariant(_mountID),
        SpectralVariant = hasExplicitSpecVar ? 0 : (def.Undead && def.Family == "horse" ? this.rollVariant("spectral_warhorse") : 0),
        Rides = true,          // false：保留绑定、改为步战
        Armor = "",
        ArmorUID = "",
        ArmorVal = 0,
        ArmorVariant = 0,
        Wreck = false,         // 残骸：修复前不能绑定、骑乘或防腐
        FactoryGiven = false,  // 出厂甲已发放，之后任何途径都不补发
        Source = "",           // 来源：craft / loot / pet / gift …
        CareDay = -1,          // 坐骑当日防腐标记
        ArmorCareDay = -1,     // 鞍甲当日骨修标记
        Traits = "", Victories = 0, Trained = false, LastTraitDay = -999,
        Champ = false          // ★ 冠军血统（冠军野兽/亡灵飞兽宠物转化坐骑）
    };
    if (_options != null)
        foreach (key, value in _options)
            if (key!="SkipTraits" && key!="TraitChampion" && key!="ForgeTier") record[key] <- value;
    record.Traits=this.Traits.roll(def,record,_options);
    if (record.Source=="enemy" && this.Traits.quality(def,record,_options)=="champion") record.ChampionQuality <- true;
    if (!hasExplicitDurMax) record.DurMax=this.getMaxDurability(record);
    if (!hasExplicitDur) record.Dur=record.DurMax;
    record.Variant = this.clampVariant(_mountID, record.Variant);
    record.SpectralVariant = this.clampVariant("spectral_warhorse", record.SpectralVariant);
    if (record.UID == "")
        record.UID = this.newUID("m");
    return record;
};

M.deriveMount <- function( _from, _to, _source, forgeTier=0 )
{
    local result=this.newRecord(_to, {
        UID = _from.UID, Variant = this.clampVariant(_to, _from.Variant),
        Traits = this.Traits.derive(_from,_to,forgeTier), Victories = _from.Victories,
        Trained = _from.Trained, LastTraitDay = _from.LastTraitDay,
        Champ = this.isChampRecord(_from), FactoryGiven = true, Source = _source,
        OwnershipState = _source == "carrion" ? "wreck_dropped" : "saddled"
    });
    this.copyCareer(_from,result);
    return result;
};
M.copyCareer <- function(src,dest)
{
    foreach(k in ["GivenName","FirstDay","FirstSource","FirstRider","LastRider","Charges","DiveKills","Breaks","Repairs","VeteranDay"])
        if (k in src) dest[k] <- src[k];
};
M.rememberRider <- function(rec,bro=null)
{
    if (!("FirstDay" in rec))
    {
        rec.FirstDay <- ::World.getTime().Days;
        rec.FirstSource <- rec.Source;
    }
    if (bro==null) return;
    local name=bro.getName();
    if (!("FirstRider" in rec)) rec.FirstRider <- name;
    rec.LastRider <- name;
};
M.newUID <- function( _prefix )
{
    local number = 0;
    if ("World" in ::getroottable() && ::World != null && "Flags" in ::World && ::World.Flags != null)
    {
        local stored = ::World.Flags.get(this.UIDFlag);
        number = (typeof stored == "bool" || stored == null ? 0 : stored) + 1;
        ::World.Flags.set(this.UIDFlag, number);
    }
    return format("%s%d-%04x%04x", _prefix, number, ::Math.rand(0, 65535), ::Math.rand(0, 65535));
};

// Serialized fields use three historical alphabets. Build their lookup tables
// once, copy unescaped spans at full length and never decode a token twice.
M.makeFieldCodec <- function( _codes )
{
    local byByte = {}, byCode = {};
    foreach (ch, code in _codes)
    {
        byByte[ch[0]] <- "%" + code;
        byCode[code] <- ch;
    }

    local encode = function( text )
    {
        if (text == "") return text;
        local first = null;
        foreach (ch, _ in _codes)
        {
            local at = text.find(ch);
            if (at != null && (first == null || at < first)) first = at;
        }
        if (first == null) return text;

        local start = 0, out = "";
        for (local i = first; i < text.len(); ++i)
        {
            local b = text[i];
            if (!(b in byByte)) continue;
            out += text.slice(start, i) + byByte[b];
            start = i + 1;
        }
        return out + text.slice(start);
    };

    local decode = function( text )
    {
        local end = text.len(), at = text.find("%");
        if (at == null || at + 3 > end) return text;
        local result = "", start = 0;
        while (at != null && at + 3 <= end)
        {
            local code = text.slice(at + 1, at + 3);
            if (code in byCode)
            {
                result += text.slice(start, at) + byCode[code];
                start = at + 3;
            }
            // Even unknown codes occupy three bytes in the original readers.
            at = at + 3 < end ? text.find("%", at + 3) : null;
        }
        return result + text.slice(start);
    };
    return { Encode = encode, Decode = decode };
};

local recordCodec = M.makeFieldCodec({ ["%"] = "25", ["|"] = "7C", ["="] = "3D", ["\n"] = "0A" });
local escape = recordCodec.Encode, unescape = recordCodec.Decode;

M.pack <- function( _record )
{
    local keys = [];
    foreach (key, value in _record)
        keys.push(key);
    keys.sort();
    local out = "";
    foreach (key in keys)
    {
        local value = _record[key], text = null;
        switch (typeof value)
        {
            case "integer": text = "i" + value; break;
            case "float": text = "f" + value; break;
            case "bool": text = value ? "b1" : "b0"; break;
            case "string": text = "s" + escape(value); break;
        }
        if (text != null)
            out += (out == "" ? "" : "|") + escape(key) + "=" + text;
    }
    return out;
};

M.unpack <- function( _text )
{
    if (typeof _text != "string" || _text == "")
        return null;
    local record = {}, start = 0;
    while (start <= _text.len())
    {
        local stop = _text.find("|", start);
        if (stop == null)
            stop = _text.len();
        local part = _text.slice(start, stop), eq = part.find("=");
        if (eq != null && eq + 1 < part.len())
        {
            local key = unescape(part.slice(0, eq)), kind = part.slice(eq + 1, eq + 2), raw = part.slice(eq + 2);
            local value = null;
            try
            {
                if (kind == "i") value = raw.tointeger();
                else if (kind == "f") value = raw.tofloat();
                else if (kind == "b") value = raw == "1";
                else if (kind == "s") value = unescape(raw);
            }
            catch (e) { value = null; }
            if (value != null)
                record[key] <- value;
        }
        start = stop + 1;
    }
    return "Mount" in record && "UID" in record ? this.normalize(record) : null;
};

// 固定属性守卫：读档时一律按定义重算上限，只裁剪当前值，绝不借机修满。
M.normalize <- function( _record )
{
    local defaults = {
        Traits = "", Victories = 0, Trained = false, LastTraitDay = -999,
        V = 2, UID = "", Mount = "", Dur = 0, DurMax = 0, Variant = 0, SpectralVariant = 0, Rides = true, Armor = "", ArmorUID = "",
        ArmorVal = 0, ArmorVariant = 0, Wreck = false, FactoryGiven = false, Source = "", CareDay = -1, ArmorCareDay = -1, Champ = false
    };
    foreach (key, value in defaults)
        if (!(key in _record) || typeof _record[key] != typeof value)
            _record[key] <- value;
    // 定义缺失（模块未装）时整条记录原样保留，只是不能骑
    if (_record.Mount in this.Mounts)
    {
        _record.Victories=::Math.max(0,_record.Victories);
        if (_record.Traits!="") _record.Traits=this.Traits.join(this.Traits.index(_record).Keys);
        local full = this.getMaxDurability(_record);
        local boosted = this.getMaxDurability(_record,true);
        if (_record.DurMax != full && _record.DurMax != boosted)
        {
            // An absent cap has no usable ratio. Keep the absolute surviving
            // durability and let the clamp below enforce the current ceiling.
            if (_record.DurMax > 0)
                _record.Dur = this.rescale(_record.Dur, _record.DurMax, full);
            else if (_record.Wreck)
                _record.Dur = 0;
            _record.DurMax = full;
        }
        _record.Dur = ::Math.max(0, ::Math.min(_record.Dur, _record.DurMax));
        _record.Variant = this.clampVariant(_record.Mount, _record.Variant);
    }
    _record.SpectralVariant = this.clampVariant("spectral_warhorse", _record.SpectralVariant);
    if (_record.Armor in this.Armors)
        _record.ArmorVal = ::Math.max(0, ::Math.min(_record.ArmorVal, this.Armors[_record.Armor].Armor));
    else if (_record.Armor == "")
        _record.ArmorVal = 0;
    _record.V = this.SchemaVersion;
    return _record;
};

M.cloneRecord <- function( _record )
{
    local out = {};
    foreach (key, value in _record)
        out[key] <- value;
    return out;
};

M.isKnown <- function( _record )
{
    return _record != null && _record.Mount in this.Mounts;
};

M.nameOf <- function( _record )
{
    if (!this.isKnown(_record))
        return "未知坐骑";
    local prefix = this.isChampRecord(_record) ? "★ 冠军·" : "";
    if ("GivenName" in _record && _record.GivenName!="") prefix+="「"+_record.GivenName+"」";
    return prefix + this.Mounts[_record.Mount].Name + (_record.Wreck ? "残骸" : "");
};

// 鞍甲独立入库时的记录
M.newArmorRecord <- function( _armorID, _options = null )
{
    local def = this.Armors[_armorID];
    local record = { V = this.SchemaVersion, UID = "", Armor = _armorID, Val = def.Armor, Variant = 0, CareDay = -1, Source = "" };
    if (_options != null)
        foreach (key, value in _options)
            record[key] <- value;
    if (record.UID == "")
        record.UID = this.newUID("a");
    return record;
};

M.normalizeArmor <- function( _record )
{
    local defaults = { V = 1, UID = "", Armor = "", Val = 0, Variant = 0, CareDay = -1, Source = "" };
    foreach (key, value in defaults)
        if (!(key in _record) || typeof _record[key] != typeof value)
            _record[key] <- value;
    if (_record.Armor in this.Armors)
        _record.Val = ::Math.max(0, ::Math.min(_record.Val, this.Armors[_record.Armor].Armor));
    _record.V = this.SchemaVersion;
    return _record;
};

M.unpackArmor <- function( _text )
{
    if (typeof _text != "string" || _text == "")
        return null;
    // 与坐骑记录同一套串格式，借用解析器后换成鞍甲校验
    local probe = this.unpack(_text + "|Mount=s");
    if (probe == null)
        return null;
    local record = {};
    foreach (key in ["V", "UID", "Armor", "Val", "Variant", "CareDay", "Source"])
        if (key in probe)
            record[key] <- probe[key];
    return this.normalizeArmor(record);
};

// 剩余甲值决定三态：>50% 完好、≤50% 破损、0 已失效
M.armorCondition <- function( _armorID, _value )
{
    if (_value <= 0)
        return "已失效";
    return _value * 2 > this.Armors[_armorID].Armor ? "完好" : "破损";
};

// ───────────────────────── 资格 ─────────────────────────
M.getWeight <- function( _actor )
{
    local weight = 0;
    foreach (slot in [::Const.ItemSlot.Body, ::Const.ItemSlot.Head])
    {
        local item = _actor.getItems().getItemAtSlot(slot);
        if (item == null || item == -1)
            continue;
        local modifier = item.getStaminaModifier();
        if (modifier < 0)
            weight -= modifier;
    }
    return weight.tointeger();
};

// 全身装备与背包物品总负重（与重铸角色面板「物品重量」同口径，含头/身/主/副/弹药/饰品及饰品位宠物 −10 与背包全部物品 100%；正值按 0 计）。
// 用于坐骑最大疲劳上限折算与冲撞的负重冲击；轻/重骑判定与小体型载重上限仍走仅计头+身甲的 M.getWeight。
M.getLoadWeight <- function( _actor )
{
    local weight = 0;
    if (_actor == null || ::MSU.isNull(_actor))
        return 0;
    local items = null;
    try { items = _actor.getItems(); } catch (e) { return 0; }
    if (items == null)
        return 0;
    foreach (slot in [
        ::Const.ItemSlot.Body,
        ::Const.ItemSlot.Head,
        ::Const.ItemSlot.Mainhand,
        ::Const.ItemSlot.Offhand,
        ::Const.ItemSlot.Ammo,
        ::Const.ItemSlot.Accessory,
        ::Const.ItemSlot.Bag
    ])
    {
        local list = null;
        try { list = items.getAllItemsAtSlot(slot); } catch (e) { continue; }
        if (typeof list != "array" && typeof list != "table")
            continue;
        foreach (item in list)
        {
            if (item == null || item == -1)
                continue;
            local modifier = 0;
            try { modifier = item.getStaminaModifier(); }
            catch (e) { try { modifier = item.m.StaminaModifier; } catch (e2) { modifier = 0; } }
            if ((typeof modifier == "integer" || typeof modifier == "float") && modifier < 0)
                weight -= modifier;
        }
    }
    return weight.tointeger();
};

M.isMentor <- function( _actor )
{
    return _actor.getSkills().hasSkill(S.Chief);
};

// 骑手类别："mentor" 亡灵与活物都能骑，"undead" 只骑亡灵坐骑，"living" 只骑活物。
M.getRiderKind <- function( _actor )
{
    if (this.isMentor(_actor))
        return "mentor";
    if (_actor.getFlags().has("PalePermanentUndead") || _actor.getFlags().has("undead"))
        return "undead";
    if ("isSoulbound" in S && S.isSoulbound(_actor))
        return "undead";
    return "living";
};

M.isGhostRider <- function( _actor )
{
    if (_actor.getSkills().hasSkill("racial.pale_ghost") || _actor.getSkills().hasSkill("racial.ghost"))
        return true;
    return "isGhostFamily" in S && S.isGhostFamily(_actor);
};

// 统一资格检查。返回 { OK, Reason, Weight }；所有绑定入口、出战检查都走这里。
M.checkRide <- function( _actor, _mountID )
{
    local result = { OK = false, Reason = "", Weight = this.getWeight(_actor) };
    if (!(_mountID in this.Mounts))
    {
        result.Reason = "这种坐骑的数据未载入";
        return result;
    }
    local def = this.Mounts[_mountID], kind = this.getRiderKind(_actor);
    if (kind == "living" && def.Undead)
        result.Reason = "活人无法驾驭亡灵坐骑";
    else if (kind == "undead" && !def.Undead)
        result.Reason = def.Consecrated ? "祝圣的坐骑不会让亡灵近身" : "活物坐骑不会让亡灵近身";
    else if (this.getEffectiveMountProps(_mountID).LimitWeight && result.Weight > this.WeightLimit)
        result.Reason = "甲重 " + result.Weight + " / " + this.WeightLimit + "，" + this.Families[def.Family].Name + "驮不动";
    else
        result.OK = true;
    local context = { Actor = _actor, Mount = def, Result = result };
    this.emit("ride.check", context);
    return result;
};

// 鞍甲适配：种类、阶、亡灵、祝圣
M.checkArmor <- function( _mountID, _armorID )
{
    if (!(_mountID in this.Mounts) || !(_armorID in this.Armors))
        return "数据未载入";
    local mount = this.Mounts[_mountID], armor = this.Armors[_armorID];
    if (armor.Families.find(mount.Family) == null)
        return "不适配" + this.Families[mount.Family].Name;
    if (mount.Tier < armor.MinTier)
        return "需要 " + armor.MinTier + " 阶以上的坐骑";
    if (armor.UndeadOnly && !mount.Undead)
        return "只有亡灵坐骑能披挂";
    if (armor.Consecrated && mount.Undead)
        return "祝圣鞍甲不能披在亡灵坐骑上";
    return null;
};

// ───────────────────────── 战斗状态与身份查询 ─────────────────────────
// 每个骑手的 actor.m.PaleMountState（钩子在 mounts_hooks.nut 声明为 null）：
//   Record 记录（活表）、Mount/Family/Armor 定义、Riding、Dismounted、Foot 步战原因、Temporary 临时坐骑、
//   ChargeRound 上次冲锋回合、Turn 本回合计数、Rider "normal"/"ghost"/"spectral"
M.newTurnState <- function()
{
    return {
        StartTile = null,       // 本回合起点，驰射按净位移判断
        OwnTile = null,         // 最近一次由普通移动或回马到达的格子
        Counted = 0,            // 已处理的普通移动格数
        Moved = false,          // 颠簸、重弩装填
        Steps = [],             // 普通移动逐格实扣 AP
        Refunded = 0,           // 前两格已返还的格数
        Disengaged = false,     // 主动脱离过，本回合不能冲锋
        Wheeled = false,        // 用过回马
        Charged = false,
        HuntUsed = false,       // 追猎首击
        ShotUsed = false        // 驰射首击
    };
};

M.newState <- function( _record, _options = null )
{
    local mount = this.Mounts[_record.Mount];
    local family=this.Families[mount.Family];
    if (mount.Family=="mammoth") { family=clone family;family.Initiative=mount.Initiative;family.Share=mount.Share; }
    local state = {
        Record = _record,
        Mount = mount,
        Family = family,
        Riding = true,
        Dismounted = false,
        DismountReason = "",
        Destroyed = false,
        Foot = "",
        Temporary = false,
        Rider = "normal",
        ChargeRound = null,
        WheelUntil = null,      // 回马档位的有效截止回合数
        WheelReady = false,
        Hunt = null,
        PendingDismount = null,
        SavedMovement = null,
        Enemies = 0,            // 上次结算属性时的相邻敌人数
        Locked = false,         // Deprecated legacy field (charge movement lock removed)
        Exposed = false,        // 冲锋过，截杀 +10 有效，下次行动回合开始时清除
        LastHit = null,
        StepTile = null,
        OwnTeleport = false,    // 正在执行冲锋或回马的位移
        MountFat = 0,           // 坐骑当前已累积疲劳（纯战内独立池，不入档）
        MountFatMax = 78,       // 坐骑最大疲劳（按种类/阶位/亡灵/鞍甲/总负重动态计算）
        MountFatRec = 11,       // 坐骑每回合自然恢复
        HasCombat = false,      // 缓存「骑战」特技标记（冲锋冷却 −1 回合）
        Turn = this.newTurnState()
    };
    if (_options != null)
        foreach (key, value in _options)
            state[key] <- value;
    return state;
};

// 技能容器给出的是弱引用，对它用 in 判断恒为 false，这里统一取回本体
local unwrap = function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return null;
    return _actor instanceof ::WeakTableRef ? _actor.get() : _actor;
};

M.getState <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !("m" in _actor))
        return null;
    try { return _actor.m.PaleMountState; }
    catch (e) { return null; }
};

// 本系统的骑乘状态（有独立坐骑耐久）
M.isMounted <- function( _actor )
{
    local state = this.getState(_actor);
    return state != null && state.Riding;
};

// 原版地精狼骑：算骑兵，但没有独立耐久、冲锋、战利品和骑术
M.isVanillaWolfrider <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return false;
    return _actor.getType() == ::Const.EntityType.GoblinWolfrider || _actor.getSkills().hasSkill("racial.rf_goblin_wolfrider");
};

M.isCavalry <- function( _actor )
{
    return this.isMounted(_actor) || this.isVanillaWolfrider(_actor);
};

M.isWalker <- function( _actor )
{
    return unwrap(_actor) != null && !this.isCavalry(_actor);
};

// 斩马目标：必须有剩余的独立坐骑耐久
M.hasPhysicalMount <- function( _actor )
{
    local state = this.getState(_actor);
    return state != null && state.Riding && state.Record.Dur > 0 && state.Rider != "spectral";
};

M.getMountDurability <- @(_actor) this.isMounted(_actor) ? this.getState(_actor).Record.Dur : 0;
M.getMountDurabilityMax <- @(_actor) this.isMounted(_actor) ? this.getState(_actor).Record.DurMax : 0;

// ───────────────────────── 坐骑独立疲劳池 ─────────────────────────
M.calcMountFatigueMax <- function( _mountID, _armorID = "", _riderWeight = 0, _isSpectral = false, _isChamp = false, rec=null )
{
    if (!(_mountID in this.Mounts))
        return this.MountFatMinMax;
    local def = this.Mounts[_mountID], fam = this.Families[def.Family];
    local tierIdx = ::Math.max(1, ::Math.min(5, def.Tier));
    local isUndead = def.Undead || _isSpectral;
    local baseMax = ("BaseMountFatigue" in def ? def.BaseMountFatigue
        : fam.MountFatMax + this.MountFatTierGrowth[tierIdx] + (isUndead ? this.MountFatUndeadMaxBonus : 0)) + (_isChamp ? this.ChampFatMaxBonus : 0);
    local armorPen = (_armorID != null && _armorID in this.Armors) ? this.saddlePenalty(this.Armors[_armorID]) : 0;
    local coeff = def.Family=="mammoth"?::Math.maxf(0.0,0.25+this.Traits.sumStat(rec,"Load")*0.01):this.Traits.weightCoeff(rec,isUndead);
    armorPen-=this.Traits.armorRelief(rec,_armorID,armorPen);
    baseMax+=this.Traits.sumStat(rec,"Max");
    local weightPen = this.floor(::Math.max(0, _riderWeight) * coeff).tointeger();
    return ::Math.max(this.MountFatMinMax, baseMax - armorPen - weightPen);
};

M.calcMountFatigueRec <- function( _mountID, _isSpectral = false, _isChamp = false, rec=null, actor=null )
{
    if (!(_mountID in this.Mounts))
        return 10;
    local def = this.Mounts[_mountID], fam = this.Families[def.Family];
    local tierIdx = ::Math.max(1, ::Math.min(5, def.Tier));
    local isUndead = def.Undead || _isSpectral;
    return ("BaseMountRecovery" in def ? def.BaseMountRecovery
        : fam.MountFatRec + this.MountFatRecTierGrowth[tierIdx] + (isUndead ? this.MountFatUndeadRecBonus : 0)) + (_isChamp ? this.ChampFatRecBonus : 0) + this.Traits.recovery(rec,actor);
};

M.refreshMountFatigue <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || state.Record == null || !this.isKnown(state.Record))
        return;
    local isSpectral = state.Rider == "spectral";
    local isChamp = this.isChampRecord(state.Record);
    state.HasCombat = this.hasPerk(_actor, "Combat");
    state.MountFatMax = this.calcMountFatigueMax(state.Record.Mount, state.Record.Armor, this.getLoadWeight(_actor), isSpectral, isChamp,state.Record);
    state.MountFatRec = this.calcMountFatigueRec(state.Record.Mount, isSpectral, isChamp,state.Record,_actor);
    if (state.MountFat < 0)
        state.MountFat = 0;
    else if (state.MountFat > state.MountFatMax)
        state.MountFat = state.MountFatMax;
};

M.getMountFatigue <- function( _actor )
{
    local state = this.getState(_actor);
    return state != null && state.Riding ? state.MountFat : 0;
};

M.getMountFatigueMax <- function( _actor )
{
    local state = this.getState(_actor);
    return state != null && state.Riding ? state.MountFatMax : 0;
};

M.getMountFatigueRec <- function( _actor )
{
    local state = this.getState(_actor);
    return state != null && state.Riding ? state.MountFatRec : 0;
};

M.getMountFatigueAvailable <- function( _actor )
{
    local state = this.getState(_actor);
    return state != null && state.Riding ? ::Math.max(0, state.MountFatMax - state.MountFat) : 0;
};

M.mountTiredText <- function( _actor, _need )
{
    return "坐骑太累（要 " + _need + " 点疲劳，只剩 " + this.getMountFatigueAvailable(_actor) + "）";
};

// 按这一步的花费预估坐骑疲劳：走路看路径，技能看它自己的坐骑报价，深呼吸减半
M.previewMountFatigue <- function( _actor, _costs )
{
    local state = this.getState(_actor), cost = 0;
    if ("SkillID" in _costs)
    {
        if (_costs.SkillID == "actives.recover")
            return state.MountFat / 2;
        local skill = _actor.getSkills().getSkillByID(_costs.SkillID);
        try { cost = skill.getMountFatigueCost(); } catch (e) { cost = 0; }     // 普通技能没有这一项
    }
    else if ("Fatigue" in _costs)
        cost = _costs.Fatigue;
    return ::Math.min(state.MountFatMax, state.MountFat + cost);
};

// 左下角状态条用
M.mountBarData <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding)
        return null;
    local charge = _actor.getSkills().getSkillByID(this.ChargeID);
    return {
        icon = "ui/items/" + this.mountIconOf(state.Record), effect = this.RacialID, dur = state.Record.Dur, durMax = state.Record.DurMax,
        fatigue = state.MountFat, fatigueMax = state.MountFatMax,
        charge = charge == null ? -1 : this.chargeCooldownLeft(state, _actor), chargeCost = charge == null ? 0 : charge.getMountFatigueCost()
    };
};

// 悬停骑兵时的一行：耐久、疲劳、能不能冲
M.riderLine <- function( _actor )
{
    local bar = this.mountBarData(_actor);
    if (bar == null)
        return null;
    local text = this.Traits.tags(this.getState(_actor).Record)+"坐骑耐久 " + bar.dur + " / " + bar.durMax + "，疲劳 " + bar.fatigue + " / " + bar.fatigueMax;
    if (bar.charge > 0)
        text += "，" + bar.charge + " 回合后可冲锋";
    else if (bar.charge == 0)
        text += bar.fatigueMax - bar.fatigue < bar.chargeCost ? "，太累，冲不动" : "，" + ::MSU.Text.colorNegative("冲锋就绪") + "（最远 " + this.chargeRange(this.getState(_actor)) + " 格）";
    return text;
};

// 走位或技能预估之后，坐骑还剩多少疲劳可用
M.getPreviewMountFatigueAvailable <- function( _actor )
{
    local preview = ::Tactical.TurnSequenceBar.m.ActiveEntityCostsPreview, state = this.getState(_actor);
    if (preview == null || !("paleMountFatigue" in preview) || !("id" in preview) || preview.id != _actor.getID())
        return this.getMountFatigueAvailable(_actor);
    return state.MountFatMax - preview.paleMountFatigue;
};

M.addMountFatigue <- function( _actor, _amount )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding || _amount == 0)
        return 0;
    local before = state.MountFat;
    state.MountFat = ::Math.max(0, ::Math.min(state.MountFatMax, before + _amount.tointeger()));
    return state.MountFat - before;
};

M.recoverMountFatigue <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding)
        return;
    this.refreshMountFatigue(_actor);
    state.MountFat = ::Math.max(0, state.MountFat - state.MountFatRec);
};

M.halveMountFatigue <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding)
        return;
    state.MountFat = (state.MountFat / 2).tointeger();
};

// 平走一格的坐骑疲劳。骑乘的 −1 由骑乘特性写进 MovementFatigueCostAdditional；和「运动健将」等叠加时每格至少 1，寻路表不能出现 0 或负数
M.duneStep <- function(actor, terrain)
{
    local tt=::Const.Tactical.TerrainType;
    return (terrain==tt.Sand || terrain==tt.RoughGround) && actor.getSkills().hasSkill("trait.pale_skel_dune_marrow");
};
M.footStep <- function(actor,tile,diff,callback)
{
    if (!this.duneStep(actor,tile.Type)) return this.moveWithTerrain(actor,tile,diff,callback);
    local props=actor.m.CurrentProperties, saved=props.MovementFatigueCostMult, result=null;
    props.MovementFatigueCostMult*=0.8;
    try { result=callback.call(actor,tile,diff); }
    catch (e) { props.MovementFatigueCostMult=saved; throw e; }
    props.MovementFatigueCostMult=saved;
    return result;
};
M.calcTerrainMountFatigue <- function( _actor, _terrainFat, terrain=null )
{
    if (_terrainFat <= 0)
        return _terrainFat;
    local props = _actor.m.CurrentProperties;
    if (props == null)
        return _terrainFat;
    local mult=props.MovementFatigueCostMult*(this.duneStep(_actor,terrain)?0.80:1.0);
    return ::Math.max(1, ::Math.round((_terrainFat + props.MovementFatigueCostAdditional) * mult).tointeger());
};

// Matches TacticalNavigator's fatigue cost per step (uses mount terrain table & Pathfinder, independent of rider FatigueEffectMult).
M.calcStepMountFatigue <- function( _actor, _tile, _levelDifference )
{
    local cost = this.calcTerrainMountFatigue(_actor, _actor.m.FatigueCosts[_tile.Type], _tile.Type);
    if (_levelDifference != 0)
    {
        cost += _actor.m.LevelFatigueCost;
        if (_levelDifference > 0)
            cost += ::Const.Movement.LevelClimbingFatigueCost;
    }
    return ::Math.max(0, cost.tointeger());
};

M.getArmorDef <- function( _state )
{
    return _state != null && _state.Record.Armor in this.Armors ? this.Armors[_state.Record.Armor] : null;
};

// 仍有甲值时才有专属效果；重量代价与轻重判定用 getArmorDef
M.getActiveArmor <- function( _state )
{
    return _state != null && _state.Record.ArmorVal > 0 ? this.getArmorDef(_state) : null;
};

M.hasPerk <- function( _actor, _perk )
{
    return _actor.getSkills().hasSkill(this.Perk[_perk]);
};

M.isLight <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null)
        return false;
    local light = this.getEffectiveMountProps(state.Record.Mount).Light;
    if (light != "armor") return light == "always";
    local armor = this.getArmorDef(state);
    return (armor == null || armor.Class == "light") && this.getWeight(_actor) <= this.WeightLimit;
};

M.getMainhandMelee <- function( _actor )
{
    if (_actor.isDisarmed())
        return null;
    local item = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    return item != null && item != -1 && item.isItemType(::Const.Items.ItemType.MeleeWeapon) ? item : null;
};

M.isSpear <- @(_weapon) _weapon != null && _weapon.isWeaponType(::Const.Items.WeaponType.Spear);
M.isPolearm <- @(_weapon) _weapon != null && _weapon.isWeaponType(::Const.Items.WeaponType.Polearm);
// 骑枪：单手持盾矛类，吃骑兵对冲与矛精通，但排除步兵拒马、迎刺与斩马
M.isLance <- function( _weapon )
{
    if (_weapon == null || _weapon == -1 || ::MSU.isNull(_weapon))
        return false;
    local raw = _weapon instanceof ::WeakTableRef ? _weapon.get() : _weapon;
    if (raw == null)
        return false;
    try { return raw.m.IsPaleLance == true; }
    catch (e) { return false; }
};
M.isLanceBroken <- function( _weapon )
{
    if (!this.isLance(_weapon))
        return false;
    local raw = _weapon instanceof ::WeakTableRef ? _weapon.get() : _weapon;
    try { return raw.getCondition() <= 0; }
    catch (e) { return false; }
};
M.getLanceShieldDamageRange <- function( _weapon )
{
    local raw = (_weapon != null && _weapon instanceof ::WeakTableRef) ? _weapon.get() : _weapon;
    local sMin = 50, sMax = 70;
    if (raw != null)
    {
        try { sMin = raw.m.PaleLanceShieldDmgMin; } catch (e) {}
        try { sMax = raw.m.PaleLanceShieldDmgMax; } catch (e2) {}
    }
    return [sMin, sMax];
};
M.getLanceChargeWear <- function( _actor )
{
    local spec = false;
    if (_actor != null && !::MSU.isNull(_actor))
    {
        try { spec = _actor.getCurrentProperties().IsSpecializedInSpears == true; }
        catch (e) { spec = false; }
    }
    return spec ? this.LanceChargeWearMastery : this.LanceChargeWear;
};
M.applyLanceChargeWear <- function( _actor, _weapon )
{
    if (!this.isLance(_weapon))
        return 0;
    local charge = this.Battle != null ? this.Battle.Charge : null;
    if (charge != null && ("LanceWearApplied" in charge) && charge.LanceWearApplied)
        return 0;
    local raw = _weapon instanceof ::WeakTableRef ? _weapon.get() : _weapon;
    if (raw == null || raw.getCondition() <= 0)
        return 0;
    local wear = this.getLanceChargeWear(_actor);
    local before = raw.getCondition();
    local after = ::Math.max(0.0, before - wear);
    raw.setCondition(after);
    if (charge != null)
        charge.LanceWearApplied <- true;
    local lost = ::Math.round(before - after).tointeger();
    if (after <= 0 && _actor != null && !::MSU.isNull(_actor))
    {
        this.log(_actor, "的" + raw.getName() + "在猛烈冲撞中折断了！（战后可修复，请切换备用武器）");
        try
        {
            if (_actor.isPlacedOnMap() && (!_actor.isHiddenToPlayer() || _actor.getTile().IsVisibleForPlayer))
                ::Sound.play("sounds/combat/weapon_break_01.wav", ::Const.Sound.Volume.Skill, _actor.getPos());
        }
        catch (eS) {}
    }
    return lost;
};
// 射程 2 的双手近战武器：长斧、长棒、长链枷等，不看武器类别标签
M.isLong <- @(_weapon) _weapon != null && _weapon.isItemType(::Const.Items.ItemType.MeleeWeapon) && _weapon.isItemType(::Const.Items.ItemType.TwoHanded) && _weapon.getRangeMax() == 2;
// 双手砍刀（含射程 1 双手弯刀、地穴砍刀、锈蚀战刀、重铸巨型镰弯刀/战刀/双手弯刃剑等）
M.isTwoHandedCleaver <- @(_weapon) _weapon != null && _weapon.isItemType(::Const.Items.ItemType.MeleeWeapon) && _weapon.isItemType(::Const.Items.ItemType.TwoHanded) && _weapon.isWeaponType(::Const.Items.WeaponType.Cleaver);

// 拒马：步行且主手持矛或长柄（排除骑枪）
M.isBracing <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || this.isCavalry(_actor))
        return false;
    local weapon = this.getMainhandMelee(_actor);
    return (this.isSpear(weapon) || this.isPolearm(weapon)) && !this.isLance(weapon);
};

// 实际出手武器与招式。副手武器、借用技能按 skill.getItem() 认；没有挂物品的武器技能算主手。
// Slot: "main" / "off" / null（非武器攻击）
M.describeAttack <- function( _skill, _actor )
{
    local out = { Weapon = null, Slot = null, Ranged = false, Melee = false, Spear = false, Polearm = false, Long = false, Piercing = false };
    if (_skill == null || !_skill.isAttack())
        return out;
    out.Ranged = _skill.isRanged();
    local item = _skill.getItem();
    if (item != null && !::MSU.isNull(item))
    {
        if (item.isItemType(::Const.Items.ItemType.Weapon))
        {
            out.Weapon = item;
            out.Slot = item.getCurrentSlotType() == ::Const.ItemSlot.Offhand ? "off" : "main";
        }
    }
    else if (_skill.m.IsWeaponSkill)
    {
        local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (weapon != null && weapon != -1 && weapon.isItemType(::Const.Items.ItemType.Weapon))
        {
            out.Weapon = weapon;
            out.Slot = "main";
        }
    }
    if (out.Weapon == null || !_skill.m.IsWeaponSkill)
    {
        out.Weapon = null;
        out.Slot = null;
        return out;
    }
    out.Melee = !out.Ranged;
    out.Spear = this.isSpear(out.Weapon);
    out.Polearm = this.isPolearm(out.Weapon);
    out.Long = this.isLong(out.Weapon);
    out.Piercing = _skill.getDamageType().contains(::Const.Damage.DamageType.Piercing);
    return out;
};

// 要收骑乘税的技能：主手与副手武器技能、投网、拖网。导师法杖的全部技能豁免。
M.getTaxedSkills <- function( _actor, _state )
{
    local out = [], items = _actor.getItems();
    local combat = this.hasPerk(_actor, "Combat"), archery = this.hasPerk(_actor, "Archery") || _state.Family.RangedTaxFree;
    local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (main != null && main != -1 && main.isItemType(::Const.Items.ItemType.Weapon) && main.getID().find("weapon.pale_staff") != 0)
    {
        local isMelee = main.isItemType(::Const.Items.ItemType.MeleeWeapon);
        foreach (skill in main.getSkills())
        {
            // 火矛喷射这类远程招式挂在近战武器上，两种免税都不适用
            local rangedAttack = skill.isAttack() && skill.isRanged();
            if (isMelee ? (rangedAttack ? _state.Family.RangedTaxFree : combat) : archery)
                continue;
            out.push(skill);
        }
    }
    local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    if (off != null && off != -1 && off != main)
    {
        local isWeapon = off.isItemType(::Const.Items.ItemType.Weapon);
        foreach (skill in off.getSkills())
            if (isWeapon && !(_state.Family.RangedTaxFree && skill.isRanged()) || skill.getID() == "actives.throw_net")
                out.push(skill);
    }
    local pull = _actor.getSkills().getSkillByID("actives.rf_net_pull");
    if (pull != null)
        out.push(pull);
    return out;
};

// 马背上开弓、放弩、投掷更费力：主手远程武器的攻击技能疲劳加成。每次属性更新前技能字段会重置，不会累加
M.applyShotFatigue <- function( _actor )
{
    local main = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (main == null || main == -1 || !main.isItemType(::Const.Items.ItemType.RangedWeapon))
        return;
    foreach (skill in main.getSkills())
        if (skill.isAttack() && skill.isRanged())
            skill.m.FatigueCost += this.floor(skill.m.FatigueCost * this.ShotFatigue * 0.01).tointeger();
};

M.countAdjacentEnemies <- function( _actor )
{
    if (!_actor.isPlacedOnMap())
        return 0;
    local tile = _actor.getTile(), count = 0;
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        local other = next.getEntity();
        if (other.isAlive() && !other.isDying() && !other.isAlliedWith(_actor))
            ++count;
    }
    return count;
};

// 惊马：2 格内有敌方骆驼骑兵时，马系不能发起冲锋，骑乘触及 −1
M.isStartled <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || !state.Family.IsHorse || !this.Battle.HasStartler || !_actor.isPlacedOnMap())
        return false;
    return this.isStartledAt(_actor, _actor.getTile());
};

M.isStartledAt <- function( _actor, _tile )
{
    if (!this.Battle.HasStartler)
        return false;
    local selfState=this.getState(_actor);
    if (selfState!=null && selfState.Turn.Charged && this.Traits.hasTrait(selfState.Record,"horse_steady_ranks")) return false;
    foreach (faction in ::Tactical.Entities.getAllInstances())
        foreach (other in faction)
        {
            if (!this.isMounted(other) || !other.isPlacedOnMap() || other.isAlliedWith(_actor))
                continue;
            if (this.getState(other).Family.StartlesHorses && other.getTile().getDistanceTo(_tile) <= 2)
                return true;
        }
    return false;
};

// 当前骑乘状态对触及和近防的贡献。_brace：对手是步行拒马；_spearDuel：持矛骑兵攻击骑兵
M.getMountedBonus <- function( _actor, _ignoreReach = false )
{
    local state = this.getState(_actor);
    local combat = this.hasPerk(_actor, "Combat");
    local bog = this.bog(state.Family.Reach, this.countAdjacentEnemies(_actor), state.Mount.BogTolerance, combat,state.Record);
    if (_ignoreReach)
        bog.Reach = 0;
    else if (bog.Reach > 0 && this.isStartled(_actor))
        bog.Reach -= 1;
    return bog;
};

// 位移免疫/耐久门槛（§3.1）：命中前比例低于门槛即坠马
M.pullRule <- function( _state )
{
    local armor = this.getActiveArmor(_state);
    return {
        Threshold = ::Math.max(0,(armor != null && armor.PullThreshold != null ? armor.PullThreshold : this.PullThreshold)+this.Traits.sumStat(_state.Record,"Pull")),
        Loss = ::Math.max(0,(armor != null && armor.PullLoss != null ? armor.PullLoss : this.PullLoss)+this.Traits.sumStat(_state.Record,"PullLoss"))
    };
};

// 冲锋双端计费：坐骑疲劳（Fatigue / MountFatigue）为固定种类基数 + 鞍甲修正，骑手疲劳（RiderFatigue）= 10 + 主手武器 1 技能实时疲劳。
// 行动点 = 主手武器 1 技能 + 1，限制在 5–7：等于没学「骑战」时骑马挥一次的费用。下限防止便宜武器换来便宜冲撞
M.calcChargeRiderFatigue <- function( _skillFatigue, _actor = null )
{
    local mult = 1.0;
    if (_actor != null && !::MSU.isNull(_actor))
        try { mult = _actor.getCurrentProperties().FatigueEffectMult; } catch (e) { mult = 1.0; }
    local baseFat = ::Math.max(0, ::Math.round(this.ChargeRiderFatigueBase * mult).tointeger());
    if ("soulStride" in S && _actor != null)
    {
        local soul = S.soulStride(_actor);
        if (soul != null && soul.stride() > 0) baseFat = ::Math.round(baseFat * 0.8).tointeger();
    }
    return ::Math.max(0, baseFat + _skillFatigue.tointeger() + this.Traits.costDelta(_actor,"RiderCharge"));
};

// 武器技能不含骑乘 +1 的行动点。矛精通等让下一击免费时，冲锋仍按武器原价
M.getSwingAP <- function( _skill, _actor )
{
    local ap = _skill.m.ActionPointCost, state = this.getState(_actor);
    if (ap <= 0)
        return _skill.getBaseValue("ActionPointCost");
    if (state != null && state.Riding)
        foreach (taxed in this.getTaxedSkills(_actor, state))
            if (::MSU.isEqual(taxed, _skill))
                return ap - 1;
    return ap;
};

// 没有 _actor 时（营地预览）由 _swingAP 给出主手 1 技能的行动点
M.chargeCost <- function( _state, _actor = null, _swingAP = 4 )
{
    local charge = _state.Family.Charge;
    if (charge == null)
        return null;
    local armor = this.getArmorDef(_state), active = this.getActiveArmor(_state), mountFat = charge.Fatigue;
    if (armor != null && (armor.ChargeFatigue > 0 || active != null))
        mountFat += armor.ChargeFatigue;
    mountFat = ::Math.max(0, mountFat+this.Traits.sumStat(_state.Record,"Charge"));
    if (_state.Family.ID=="mammoth" && active!=null && active.ID=="mammoth_hide_war_harness"
        && _actor!=null && !::MSU.isNull(_actor) && _actor.isPlacedOnMap() && this.mammothSnow(_actor.getTile()))
        mountFat=::Math.floor(mountFat*0.8).tointeger();
    local riderFat = 0;
    if (_actor != null && !::MSU.isNull(_actor) && "getChargeAttack" in this)
    {
        local atk = this.getChargeAttack(_actor);
        if (atk != null)
            riderFat = this.calcChargeRiderFatigue(atk.getFatigueCost(), _actor), _swingAP = this.getSwingAP(atk, _actor);
    }
    return { AP = ::Math.max(charge.AP, ::Math.min(this.ChargeAPMax, _swingAP + 1)), Fatigue = mountFat, MountFatigue = mountFat, RiderFatigue = riderFat };
};

M.getChargeMountFatigue <- function( _actor, _isSpectral = false )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding)
        return 0;
    if (_isSpectral)
        return this.MountFatSpectralCharge;
    local cost = this.chargeCost(state, _actor);
    return cost != null ? cost.MountFatigue : 0;
};

M.chargeRange <- function( _state )
{
    local charge = _state.Family.Charge;
    if (charge == null)
        return 0;
    local armor = this.getArmorDef(_state);
    local range = charge.Max + _state.Mount.ExtraChargeRange;
    // 免距离惩罚写成 ChargeRange = 0，且只在仍有甲值时有效
    if (armor != null)
        range += armor.ChargeRange != 0 || _state.Record.ArmorVal > 0 ? armor.ChargeRange : this.ArmorClasses[armor.Class].ChargeRange;
    return ::Math.max(0, range);
};

M.chargeCooldownOf <- function( _state, _actor = null )
{
    local hasCombat = false;
    if (_actor != null && !::MSU.isNull(_actor))
        hasCombat = this.hasPerk(_actor, "Combat");
    else if (_state != null && "HasCombat" in _state)
        hasCombat = _state.HasCombat;
    return hasCombat ? ::Math.max(1, this.ChargeCooldown - 1) : this.ChargeCooldown;
};

// 竞技场第 1 回合不能冲锋，按“还需 1 回合”算，状态条、敌我 AI 和 Plan B 引擎都据此得知
M.chargeCooldownLeft <- function( _state, _actor = null )
{
    local least = this.isArenaChargeLocked() ? 1 : 0;
    if (_state == null || _state.ChargeRound == null)
        return least;
    return ::Math.max(least, this.chargeCooldownOf(_state, _actor) - (::Time.getRound() - _state.ChargeRound));
};

M.newBattle <- function()
{
    return {
        HasRiders = false,       // 场上出现过本系统骑手，热路径据此提前返回
        HasStartler = false,
        Riders = [],             // 场上骑手的弱引用
        FreeMove = null,         // 正由本系统移动的角色 ID，导航拦截放行
        Formation = null,
        FormationStarts = {},
        Reaction = null,         // { Type = "spearwall" / "brace", Defender, Target }
        Charge = null,           // 进行中的冲锋上下文
        BraceRounds = {},        // 防守者 ID → 已迎刺的回合
        IdleWalls = {},          // 架矛者 ID → 连续几回合架了矛墙却没挡到骑兵
        WallPosts = {},          // 矛手 ID → 哪一回合走到长柄手身边站定
        ShotThreat = {},         // 射手 ID → 对我方平均每回合射得出的伤害，AI 每三回合重估
        PincerRounds = {},       // 目标 ID → 已触发夹击的回合
        MoraleRounds = {},       // 目标 ID → 已做铁蹄检定的回合
        Ledger = {},             // UID → 参战坐骑的账目
        Settled = {},            // UID → 结算结果，保证唯一
        IsSettled = false
    };
};
M.Battle = M.newBattle();

// ───────────────────────── 绑定、挂接 ─────────────────────────
M.getBoundRecord <- function( _bro )
{
    local text = _bro.getFlags().get(this.RecordFlag);
    return typeof text == "string" ? this.unpack(text) : null;
};

M.saveRecord <- function( _bro, _record )
{
    if (_record == null)
        _bro.getFlags().remove(this.RecordFlag);
    else
        _bro.getFlags().set(this.RecordFlag, this.pack(_record));
};

// 给任意角色挂上骑乘状态（敌方骑兵、临时坐骑、宠物都走这里）。最终装备发完后再调用。
M.attach <- function( _actor, _record, _options = null )
{
    if (!this.isKnown(_record))
        return null;
    this.detach(_actor);
    local state = this.newState(_record, _options);
    if (state.Rider == "normal" && this.isGhostRider(_actor))
        state.Rider = "ghost";
    _actor.m.PaleMountState = state;
    _actor.getSkills().removeByID("effects.spearwall");   // 骑乘时不能架矛墙，上马前架好的也作废
    _actor.getSkills().add(::new("scripts/skills/racial/pale_mounted_racial"));
    _actor.getSkills().add(::new("scripts/skills/effects/pale_mounted_bogged_effect"));
    this.refreshDurabilityMax(_actor);
    this.refreshMountFatigue(_actor);
    // 世界地图上挂接的骑手在 onCombatStarted 登记，战斗中途挂接的立即登记
    if (_actor.isPlacedOnMap())
        this.registerRider(_actor);
    this.emit("rider.attached", { Actor = _actor, State = state });
    return state;
};

M.detach <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null)
        return null;
    state.Riding = false;
    this.Traits.refreshAura(_actor,state);
    this.restoreMovement(_actor, state);
    _actor.getSkills().removeByID(this.BoggedID);
    _actor.getSkills().removeByID(this.RacialID);
    _actor.m.PaleMountState = null;
    this.emit("rider.detached", { Actor = _actor, State = state });
    return state.Record;
};

// _hooves 只在特技移除途中传入，那时技能表里还查得到它
M.refreshDurabilityMax <- function( _actor, _hooves = null )
{
    local state = this.getState(_actor);
    if (state == null)
        return;
    local maximum = this.maxDurabilityOf(state.Record.Mount, _hooves == null ? this.hasPerk(_actor, "Hooves") : _hooves, this.isChampRecord(state.Record),state.Record);
    if (state.Record.DurMax == maximum)
        return;
    state.Record.Dur = this.rescale(state.Record.Dur, state.Record.DurMax, maximum);
    state.Record.DurMax = maximum;
};

// 骑手按坐骑种类重算移动表；灵体骑手骑实体坐骑时失去穿行
M.applyMovement <- function( _actor, _state )
{
    if (_state.Family.MovementAP == null && _state.Rider != "ghost")
        return;
    if (_state.SavedMovement == null)
        _state.SavedMovement = { AP = _actor.m.ActionPointCosts, Fatigue = _actor.m.FatigueCosts, Levels = _actor.m.MaxTraversibleLevels };
    local pathfinder = _actor.getSkills().hasSkill("perk.pathfinder");
    _actor.m.ActionPointCosts = _state.Family.MovementAP != null ? _state.Family.MovementAP : (pathfinder ? ::Const.PathfinderMovementAPCost : ::Const.DefaultMovementAPCost);
    _actor.m.FatigueCosts = _state.Family.MovementFatigue != null ? _state.Family.MovementFatigue : (pathfinder ? ::Const.PathfinderMovementFatigueCost : ::Const.DefaultMovementFatigueCost);
    _actor.m.MaxTraversibleLevels = _state.Family.MaxLevels;
};

M.restoreMovement <- function( _actor, _state )
{
    if (_state.SavedMovement == null)
        return;
    _actor.m.ActionPointCosts = _state.SavedMovement.AP;
    _actor.m.FatigueCosts = _state.SavedMovement.Fatigue;
    _actor.m.MaxTraversibleLevels = _state.SavedMovement.Levels;
    _state.SavedMovement = null;
};

// 名册兄弟：由 flags 里的记录重建骑乘状态。读档、绑定、解绑、换装后调用，幂等。
M.syncRider <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || (::Tactical != null && ::Tactical.isActive()))
        return;
    local record = this.getBoundRecord(_bro);
    if (record == null || !record.Rides || record.Wreck || record.Dur <= 0 || !this.checkRide(_bro, record.Mount).OK)
    {
        this.detach(_bro);
        return;
    }
    this.attach(_bro, record);
    this.saveRecord(_bro, record);
};

// World-side edits must update both the persistent flags and the live rider.
// Battle settlement deliberately uses saveRecord alone until tactical teardown.
M.updateBoundRecord <- function( _bro, _record )
{
    this.saveRecord(_bro, _record);
    this.syncRider(_bro);
};

M.bind <- function( _bro, _record )
{
    if (this.getBoundRecord(_bro) != null || _record.Wreck || _record.Dur <= 0 || !this.checkRide(_bro, _record.Mount).OK)
        return false;
    this.rememberRider(_record,_bro);
    this.updateBoundRecord(_bro, _record);
    this.emit("mount.bound", { Actor = _bro, Record = _record });
    return true;
};

M.syncRoster <- function()
{
    foreach (bro in ::World.getPlayerRoster().getAll())
        this.syncRider(bro);
};

M.unbind <- function( _bro )
{
    local record = this.getBoundRecord(_bro);
    if (record == null)
        return null;
    this.detach(_bro);
    this.saveRecord(_bro, null);
    this.emit("mount.unbound", { Actor = _bro, Record = record });
    return record;
};

// 仅切换骑乘 / 步战，不移动物品
M.setRiding <- function( _bro, _rides )
{
    if (_rides && _bro!=null && _bro.getFlags().has("FH_FootDuel")) return false;
    local record = this.getBoundRecord(_bro);
    if (record == null)
        return false;
    record.Rides = _rides;
    this.updateBoundRecord(_bro, record);
    return true;
};

M.makeMountItem <- function( _record )
{
    local item = ::new("scripts/items/misc/pale_mount_item");
    item.setRecord(_record);
    return item;
};

M.makeArmorItem <- function( _record )
{
    local item = ::new("scripts/items/misc/pale_mount_armor_item");
    item.setRecord(_record);
    return item;
};

// 入库；满仓时写入待领取列表，不丢失也不重复发放
M.storeRecord <- function( _record, _isArmor = false )
{
    if (!_isArmor) this.rememberRider(_record);
    local stash = ::World.Assets.getStash();
    if (stash.hasEmptySlot())
    {
        local item = _isArmor ? this.makeArmorItem(_record) : this.makeMountItem(_record);
        stash.add(item);
        if (stash.getItems().find(item) != null) return true;
    }
    local pending = this.getPending(), text = (_isArmor ? "A" : "M") + this.pack(_record);
    foreach (entry in pending)
        if (entry.Record.UID == _record.UID)
            return false;
    local stored = ::World.Flags.get(this.PendingFlag);
    ::World.Flags.set(this.PendingFlag, typeof stored == "string" && stored != "" ? stored + "\n" + text : text);
    return false;
};

M.getPending <- function()
{
    local stored = ::World.Flags.get(this.PendingFlag), out = [];
    if (typeof stored != "string" || stored == "")
        return out;
    foreach (line in ::split(stored, "\n"))
    {
        local isArmor = line.slice(0, 1) == "A", body = line.slice(1);
        local record = isArmor ? this.unpackArmor(body) : this.unpack(body);
        if (record != null)
            out.push({ IsArmor = isArmor, Record = record });
    }
    return out;
};

// 有空位时逐件领取，返回本次领到的件数
M.claimPending <- function()
{
    local pending = this.getPending(), stash = ::World.Assets.getStash(), left = "", claimed = 0;
    if (pending.len() == 0)
        return 0;
    foreach (entry in pending)
    {
        if (stash.hasEmptySlot())
        {
            local item = entry.IsArmor ? this.makeArmorItem(entry.Record) : this.makeMountItem(entry.Record);
            stash.add(item);
            if (stash.getItems().find(item) == null)
            {
                left += (left == "" ? "" : "\n") + (entry.IsArmor ? "A" : "M") + this.pack(entry.Record);
                continue;
            }
            if (!entry.IsArmor && "FH" in S && "recordMountClaim" in S.FH) S.FH.recordMountClaim(entry.Record.UID);
            ++claimed;
        }
        else
            left += (left == "" ? "" : "\n") + (entry.IsArmor ? "A" : "M") + this.pack(entry.Record);
    }
    ::World.Flags.set(this.PendingFlag, left);
    return claimed;
};

// 从坐骑记录上取下鞍甲，返回鞍甲记录
M.takeArmor <- function( _record )
{
    if (_record.Armor == "")
        return null;
    local armor = { V = this.SchemaVersion, UID = _record.ArmorUID, Armor = _record.Armor, Val = _record.ArmorVal, Variant = _record.ArmorVariant, CareDay = _record.ArmorCareDay, Source = "" };
    _record.Armor = "";
    _record.ArmorUID = "";
    _record.ArmorVal = 0;
    _record.ArmorVariant = 0;
    _record.ArmorCareDay = -1;
    return armor;
};

M.putArmor <- function( _record, _armor )
{
    local reason = this.checkArmor(_record.Mount, _armor.Armor);
    if (reason != null || _record.Armor != "")
        return false;
    _record.Armor = _armor.Armor;
    _record.ArmorUID = _armor.UID;
    _record.ArmorVal = _armor.Val;
    _record.ArmorVariant = _armor.Variant;
    _record.ArmorCareDay = _armor.CareDay;
    return true;
};

// ───────────────────────── 说明文字 ─────────────────────────
M.armorTooltip <- function( _armorID, _value )
{
    local def = this.Armors[_armorID], names = [];
    foreach (family in def.Families)
        names.push(this.Families[family].Name);
    local fits = "";
    foreach (name in names)
        fits += (fits == "" ? "" : "、") + name;
    local ret = [
        { id = 4, type = "progressbar", icon = "ui/icons/armor_body.png", value = _value, valueMax = def.Armor, text = "" + _value + " / " + def.Armor, style = "armor-body-slim" },
        { id = 5, type = "text", icon = "ui/icons/special.png", text = "适配：" + (def.UndeadOnly ? "亡灵" : "") + fits + (def.MinTier > 1 ? "，" + def.MinTier + " 阶以上" : "") + "　档位：" + this.ArmorClasses[def.Class].Name + "　状态：" + this.armorCondition(_armorID, _value) }
    ];
    local cost = "";
    local fatPen = this.saddlePenalty(def);
    if (fatPen > 0)
        cost += "坐骑疲劳值上限 −" + fatPen + "，冲撞重量 +" + fatPen;
    if (def.ChargeFatigue != 0)
        cost += (cost == "" ? "" : "，") + "坐骑冲锋疲劳 " + (def.ChargeFatigue > 0 ? "+" : "") + def.ChargeFatigue;
    if (def.Initiative != 0)
        cost += (cost == "" ? "" : "，") + "主动值 " + def.Initiative;
    if (def.ChargeRange != 0)
        cost += (cost == "" ? "" : "，") + "最远冲锋距离 " + def.ChargeRange;
    if (cost != "")
        ret.push({ id = 6, type = "text", icon = "ui/icons/fatigue.png", text = cost });
    foreach (text in def.TraitText)
        ret.push({ id = 7, type = "text", icon = "ui/icons/special.png", text = text + (_value <= 0 && !def.BoneRepair ? "（已失效）" : "") });
    ret.push({ id = 8, type = "text", icon = "ui/icons/special.png", text = "分担骑手身甲磨损，并优先承受坐骑伤害" });
    return ret;
};

M.recordTooltip <- function( _record )
{
    local def = this.Mounts[_record.Mount], family = this.Families[def.Family];
    local isChamp = this.isChampRecord(_record);
    local varLabel = this.variantLabel(_record.Mount, _record.Variant, false);
    local ret = [
        { id = 4, type = "progressbar", icon = "ui/icons/health.png", value = _record.Dur, valueMax = _record.DurMax, text = "" + _record.Dur + " / " + _record.DurMax, style = "hitpoints-slim" },
        { id = 5, type = "text", icon = "ui/icons/special.png", text = (def.Undead ? "亡灵" : "活物") + "坐骑　" + family.Name + "　" + def.Tier + " 阶" + (varLabel != "" ? ("　外观：" + varLabel) : "") },
        { id = 5, type = "text", icon = "ui/icons/rf_reach.png", text = "骑乘触及距离 +" + family.Reach + "，坐骑分担身体伤害 " + this.shareOf(def.Family, "normal", _record.Mount,_record) + "%" }
    ];
    if (isChamp)
        ret.push({ id = 5, type = "text", icon = "ui/icons/special.png", text = this.champBloodlineText(_record.Mount, true) });
    if (family.Charge != null)
        ret.push({ id = 5, type = "text", icon = "ui/icons/action_points.png", text = "冲锋：主手 1 技能行动点 +1（" + family.Charge.AP + "–" + this.ChargeAPMax + "），坐骑疲劳 " + (family.Charge.Fatigue+this.Traits.sumStat(_record,"Charge")) + "，最远 " + family.Charge.Max + " 格" });
    ret.push({ id = 5, type = "text", icon = "ui/icons/fatigue.png", text = "坐骑疲劳值上限 " + this.calcMountFatigueMax(_record.Mount, _record.Armor, 0, false, isChamp,_record) + "，每回合恢复 " + this.calcMountFatigueRec(_record.Mount, false, isChamp,_record) + "（骑手负重和鞍甲降低上限）" });
    if (this.getEffectiveMountProps(_record.Mount).LimitWeight)
        ret.push({ id = 5, type = "text", icon = "ui/icons/bag.png", text = "骑手头盔与身甲的疲劳消耗合计不得超过 " + this.WeightLimit });
    this.Traits.appendTooltip(_record,ret);
    foreach (text in def.TraitText)
        ret.push({ id = 6, type = "text", icon = "ui/icons/special.png", text = text });
    if (_record.Armor in this.Armors)
        ret.push({ id = 7, type = "text", icon = "ui/icons/armor_body.png", text = "鞍甲：" + this.Armors[_record.Armor].Name + " " + _record.ArmorVal + " / " + this.Armors[_record.Armor].Armor + "（" + this.armorCondition(_record.Armor, _record.ArmorVal) + "）" });
    else if (_record.Armor != "")
        ret.push({ id = 7, type = "text", icon = "ui/icons/armor_body.png", text = "鞍甲：数据未载入" });
    if (_record.Wreck || _record.Dur <= 0)
        ret.push({ id = 8, type = "text", icon = "ui/tooltips/warning.png", text = "残骸，修复前不能骑乘" });
    return ret;
};

// BBFusion 与其他随机属性系统的排除标识，按物品标识而非名字判断
M.isMountGear <- function( _item )
{
    if (_item == null)
        return false;
    local id = _item.getID();
    return id == this.MountItemID || id == this.ArmorItemID;
};

// ───────────────────────── 骑术刷出概率（§7.2）─────────────────────────
M.PerkChances <- {
    Default = 3,
    Backgrounds = {}
};
foreach (entry in [
    [50, ["hedge_knight", "squire", "adventurous_noble", "paladin", "old_paladin", "bgp_old_oathtaker", "crusader"]],
    [35, ["disowned_noble", "bastard", "regent_in_absentia", "kings_guard", "nomad", "nomad_ranged"]],
    [25, ["messenger", "retired_soldier", "sellsword", "barbarian"]],
    [15, ["raider", "deserter", "manhunter", "swordmaster", "rf_old_swordmaster", "rf_renowned_swordmaster", "gladiator", "caravan_hand", "beast_slayer"]],
    [8, ["farmhand", "shepherd", "houndmaster", "peddler", "hunter", "militia", "butcher"]],
    [0, ["cripple"]]
])
    foreach (id in entry[1])
        M.PerkChances.Backgrounds["background." + id] <- entry[0];
M.PerkChances.Backgrounds[S.Chief] <- 100;

M.getPerkChance <- function( _actor )
{
    local bgID = null;
    try
    {
        local background = _actor.getBackground();
        if (background != null && !::MSU.isNull(background))
            bgID = background.getID();
    }
    catch (e) { bgID = null; }
    local context = { Actor = _actor, Chance = this.PerkChances.Default };
    if (_actor.getFlags().has("PalePermanentUndead"))
        context.Chance = 15;   // 分支细表与半率补掷由 P2 监听 perk.chance 改写
    else if (bgID != null && bgID in this.PerkChances.Backgrounds)
        context.Chance = this.PerkChances.Backgrounds[bgID];
    this.emit("perk.chance", context);
    return context.Chance;
};

// ───────────────────────── 斩马资格（§3.7）─────────────────────────
// 范围：长柄、带矛标签的武器、射程 2 的双手武器、双手砍刀，以及下面这张射程 1 的双手斧清单。新武器往表里加 ID 即可。
// 在范围之内，武器自身还必须带有近战挥砍（Cutting）招式：长棒、长枪没有，所以不能斩马
M.SlayAxes <- {};
foreach (id in ["weapon.greataxe", "weapon.named_greataxe", "weapon.bardiche", "weapon.named_bardiche", "weapon.rf_battle_axe", "weapon.named_rf_battle_axe", "weapon.rf_poleaxe",
    "weapon.heavy_rusty_axe", "weapon.named_heavy_rusty_axe", "weapon.orc_axe_2h", "weapon.longaxe", "weapon.named_longaxe", "weapon.woodcutters_axe",
    "weapon.fathers_axe", "weapon.pale_fh_mirefang_axe",
    "weapon.rf_draugr_battle_axe", "weapon.rf_draugr_greataxe", "weapon.named_rf_draugr_bardiche"])
    M.SlayAxes[id] <- true;

// 返回斩马沿用的主攻击；null 表示这把武器不能斩马。
// 沿用武器自带的近战挥砍招式：取行动点最少的，相同时取射程更远的
M.getSlayTemplate <- function( _weapon )
{
    if (_weapon == null || !_weapon.isItemType(::Const.Items.ItemType.MeleeWeapon) || _weapon.getID().find("weapon.pale_staff") == 0 || this.isLance(_weapon))
        return null;
    if (!this.isSpear(_weapon) && !this.isPolearm(_weapon) && !this.isLong(_weapon) && !this.isTwoHandedCleaver(_weapon) && !(_weapon.getID() in this.SlayAxes))
        return null;
    local cutting = null;
    foreach (skill in _weapon.getSkills())
    {
        if (skill == null || ::MSU.isNull(skill) || skill.getID() == this.SlayID || !skill.isAttack() || skill.isRanged() || !skill.m.IsWeaponSkill || !skill.isTargeted())
            continue;
        if (!skill.getDamageType().contains(::Const.Damage.DamageType.Cutting))
            continue;
        local saved = cutting == null ? 1 : cutting.getBaseValue("ActionPointCost") - skill.getBaseValue("ActionPointCost");
        if (saved > 0 || saved == 0 && skill.getBaseValue("MaxRange") > cutting.getBaseValue("MaxRange"))
            cutting = skill;
    }
    return cutting;
};

// ───────────────────────── 骑术特技 ─────────────────────────
// 特技定义要赶在动态特技（VeryLate）整理之前登记，分组要等它整理完（AfterHooks）
M.registerPerks <- function()
{
    local defs = [
        ["Combat", "perk_pale_mounted_combat", "骑战", "ui/perks/pale_mounted_combat", "骑乘时主手近战技能免除 +1 行动点加价，骑兵冲锋冷却 −1 回合（每 2 回合可用一次）；没被包围时近战防御 +3，被 2 名及以上敌人贴身时，骑乘带来的近战防御惩罚减半。"],
        ["Archery", "perk_pale_mounted_archery", "骑射", "ui/perks/pale_mounted_archery", "骑乘时主手远程技能免除 +1 行动点加价，远程命中 +5；本回合离开起点 ≥ 2 格后，第一次弓、弩或投掷攻击伤害 +20%。"],
        ["Trample", "perk_pale_trample", "践踏", "ui/perks/pale_trample", "冲锋跨过至少 3 格（战猪 2 格）且武器命中时，追加 15–40 点冲击伤害（随坐骑阶位提升，穿甲伤害比例 30%），身后受阻则茫然 1 回合。冲锋击杀回复 2 行动点。"],
        ["Wheel", "perk_pale_wheel_about", "回马", "ui/perks/pale_wheel_about", "解锁「回马」：轻骑 3 行动点、坐骑疲劳 18，重骑 4 行动点、坐骑疲劳 22；无视借机攻击脱离 1–2 格至控制区外，下回合结束前下次冲锋按 +1 格计。"],
        ["Hooves", "perk_pale_iron_hooves", "铁蹄冲阵", "ui/perks/pale_iron_hooves", "冲撞计入的实体总质量由 23% 提高至 33%；冲锋可穿 1 格敌方控制区；武器命中令落点邻敌做 −10 士气检定（背冲主目标加深至 −18 / −22）；坐骑耐久上限 +15%，坠马免茫然。"]
    ];
    local perks = [];
    foreach (def in defs)
        perks.push({ ID = this.Perk[def[0]], Script = "scripts/skills/perks/" + def[1], Name = def[2], Tooltip = def[4], Icon = def[3] + ".png", IconDisabled = def[3] + "_sw.png" });
    ::DynamicPerks.Perks.addPerks(perks);
};

M.registerPerkGroup <- function()
{
    ::DynamicPerks.PerkGroups.add(::new("scripts/mods/mod_pale_sovereign/perk_groups/pg_special_pale_horsemanship"));
};

// ★ Champion Bloodline (`rec.Champ == true`) rider stat bonus & tactical status tooltip hook.
S.Mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.getName = @(__original) function()
    {
        local state = this.getRide();
        if (state != null && state.Record != null && M.isChampRecord(state.Record))
            return "骑乘：★ 冠军·" + state.Mount.Name + (M.isLight(this.getRider()) ? "（轻骑兵）" : "（重骑兵）");
        return __original();
    };

    q.onUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        local state = this.getRide();
        if (state != null && state.Record != null && M.isChampRecord(state.Record))
        {
            _properties.MeleeSkill += M.ChampRiderMeleeSkill;
            _properties.MeleeDefense += M.ChampRiderDefense;
            _properties.RangedDefense += M.ChampRiderDefense;
            _properties.Bravery += M.ChampRiderBravery;
        }
    };

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local state = this.getRide();
        if (state != null && state.Record != null && M.isChampRecord(state.Record) && typeof ret == "array")
        {
            local insertIdx = ret.len();
            for (local i = 0; i < ret.len(); ++i)
            {
                if (typeof ret[i] == "table" && ("id" in ret[i]) && ret[i].id >= 11)
                {
                    insertIdx = i;
                    break;
                }
            }
            ret.insert(insertIdx, { id = 11, type = "text", icon = "ui/icons/special.png", text = M.champBloodlineText(state.Record.Mount, true) });
        }
        return ret;
    };
});
