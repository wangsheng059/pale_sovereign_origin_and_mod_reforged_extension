// Pale Sovereign Flight System P4-1 & P4-4 Module 2: Raptor & Vulture Families, Mounts, Wing Bardings,
// WildEagle / FrostEagle / BPAshVulture / BPGargoyle Entities, Snow Immunity, and Southern Arena 1..8 (§5.2).
// Open to ALL campaign origins: never gate catalog/tactical/arena logic behind ::PaleSovereign.isActive().
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local FC = S.FlightContent;
local E = M.Enemies;
local mod = S.Mod;

// ───────────────────────── 1. Raptor & Vulture Families (§3.2 + #128 Addendum 2: Raptor Large 7, Vulture Medium 5) ─────────────────────────
M.registerFamily("raptor", {
    Name = "巨鹰",
    IsFlying = true,
    SizeClass = 7,
    Reach = 1,
    Share = 22,
    Initiative = 40,
    Light = "always",
    LimitWeight = true,
    Jolt = -20,
    MountFatMax = 86,
    MountFatRec = 16,
    Remains = 2,
    Charge = {
        AP = 5,
        Fatigue = 25,
        Ram = [0, 0, 5, 10, 15],
        Max = 3,
        Turn = "any"
    }
});
F.registerFlyingFamily("raptor", {
    Size = 7,
    MountFatMax = 86,
    MountFatRec = 16,
    GroundedRamMult = 0.65,
    DiveRamMult = 1.20
});

M.registerFamily("vulture", {
    Name = "腐鹫",
    IsFlying = true,
    SizeClass = 5,
    Reach = 1,
    Share = 22,
    Initiative = 30,
    Light = "always",
    LimitWeight = true,
    Jolt = -20,
    MountFatMax = 82,
    MountFatRec = 14,
    Remains = 2,
    Charge = {
        AP = 5,
        Fatigue = 25,
        Ram = [0, 0, 4, 9, 13],
        Max = 3,
        Turn = "any"
    }
});
F.registerFlyingFamily("vulture", {
    Size = 5,
    MountFatMax = 82,
    MountFatRec = 14,
    GroundedRamMult = 0.65,
    DiveRamMult = 1.20
});

// ───────────────────────── 2. All 6 Raptor Mounts & 2 Vulture Mounts (§3.2) ─────────────────────────
FC.registerFlyingMount("desert_eagle", {
    Name = "沙漠巨鹰",
    Family = "raptor",
    Tier = 2,
    Undead = false,
    Durability = 61,
    Value = 1200,
    SizeClass = 7,
    Icon = "mounts/pale_mount_desert_eagle_70x70.png",
    Description = "栖息于南方红岩断崖与沙海绿洲的矫健巨鹰，滑翔极稳，是沙漠苍鹰射手最信赖的空中坐骑。",
    TraitText = [
        "滑翔稳射：空中远程攻击伤害 +5%，空中移动后射击颠簸减轻为 −15%（落地恢复 −20%）",
        "巨鹰标记：2 行动点 / 0 疲劳，腾空标记可见敌军使其远程防御 −10（滞空期间持续生效）"
    ]
}, ["沙金褐羽", "赤岩斑羽", "苍白沙羽", "黑翼金翎"]);

FC.registerFlyingMount("tamed_eagle", {
    Name = "驯化巨鹰",
    Family = "raptor",
    Tier = 2,
    Undead = false,
    Durability = 61,
    Value = 1200,
    SizeClass = 7,
    Icon = "mounts/pale_mount_tamed_eagle_70x70.png",
    Description = "由荒野山岭巨鹰经漫长熬鹰调训而成的轻骑巨鹰，双目锐利如刀，极擅配合射手高空点杀。",
    TraitText = [
        "滑翔稳射：空中远程攻击伤害 +5%，空中移动后射击颠簸减轻为 −15%（落地恢复 −20%）",
        "巨鹰标记：2 行动点 / 0 疲劳，腾空标记可见敌军使其远程防御 −10（滞空期间持续生效）"
    ]
}, ["深褐山羽", "灰钢苍羽", "栗金斑羽", "墨黑铁翎"]);

FC.registerFlyingMount("frost_eagle_mount", {
    Name = "驯化寒岭巨鹰",
    Family = "raptor",
    Tier = 2,
    Undead = false,
    Durability = 68,
    Value = 1400,
    SizeClass = 7,
    Icon = "mounts/pale_mount_frost_eagle_mount_70x70.png",
    Description = "来自极北冻土雪峰的大型白羽巨鹰，羽层厚密耐寒，落地行于深雪如履平地，俯冲扑击时裹挟刺骨寒流。",
    TraitText = [
        "踏雪无痕：落地移动无视雪地地形额外行动点与疲劳惩罚",
        "寒霜俯冲：空中俯冲命中目标时施加 1 回合「寒霜失衡」",
        "滑翔稳射：空中远程攻击伤害 +5%，空中移动后射击颠簸减轻为 −15%",
        "巨鹰标记：2 行动点 / 0 疲劳，腾空标记可见敌军使其远程防御 −10"
    ]
}, ["霜白银翎", "冰灰雪斑", "苍蓝冻羽", "玄尖白羽"]);

FC.registerFlyingMount("golden_eagle", {
    Name = "黄金巨鹰",
    Family = "raptor",
    Tier = 3,
    Undead = false,
    Durability = 84,
    Value = 2450,
    SizeClass = 7,
    Icon = "mounts/pale_mount_golden_eagle_70x70.png",
    Description = "翼展惊人的百战王牌金雕，借高空强劲气流托举，令背上射手开弓与投掷的射程更胜寻常。",
    TraitText = [
        "凌霄远射：腾空时弓类与投掷武器最大射程 +1",
        "滑翔稳射：空中远程攻击伤害 +5%，空中移动后射击颠簸减轻为 −15%",
        "巨鹰标记：2 行动点 / 0 疲劳，腾空标记可见敌军使其远程防御 −10"
    ]
}, ["耀金王翎", "古铜金翼", "赤金冠羽", "白首金雕"]);

FC.registerFlyingMount("undead_eagle", {
    Name = "亡灵巨鹰",
    Family = "raptor",
    Tier = 2,
    Undead = true,
    Durability = 52,
    Value = 1550,
    SizeClass = 7,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_undead_eagle_70x70.png",
    Description = "以魂火驱动残羽与枯骨升空的亡灵巨鹰，盘旋无声，眼窝幽火死死锁定猎物破绽。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "滑翔稳射：空中远程攻击伤害 +5%，空中移动后射击颠簸减轻为 −15%",
        "巨鹰标记：2 行动点 / 0 疲劳，腾空标记可见敌军使其远程防御 −10"
    ]
}, ["灰羽白骨", "冻土苍骨", "荒漠枯羽", "幽蓝冥翎"]);

FC.registerFlyingMount("bone_eagle", {
    Name = "骸骨巨鹰",
    Family = "raptor",
    Tier = 3,
    Undead = true,
    Durability = 72,
    Value = 2750,
    SizeClass = 7,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_bone_eagle_70x70.png",
    Description = "在 3 级魂炉中以精金骨线重塑的高阶骸骨巨鹰，无惧羽箭攒射，助死灵射手自九霄之外夺命。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "凌霄远射：腾空时弓类与投掷武器最大射程 +1",
        "滑翔稳射：空中远程攻击伤害 +5%，空中移动后射击颠簸减轻为 −15%",
        "巨鹰标记：2 行动点 / 0 疲劳，腾空标记可见敌军使其远程防御 −10"
    ]
}, ["苍白雕骨", "冥铜骨翎", "黑曜残羽", "寒霜金骨"]);

FC.registerFlyingMount("carrion_vulture", {
    Name = "葬沙腐鹫",
    Family = "vulture",
    Tier = 2,
    Undead = false,
    Durability = 56,
    Value = 1100,
    SizeClass = 5,
    NeverInShop = true,
    Icon = "mounts/pale_mount_carrion_vulture_70x70.png",
    Description = "只在南方荒漠腐尸堆旁由蒙面驯鹫人秘密饲育的食腐腐鹫，落地啄食战场尸骸即可迅速恢复耐久与翼伤。",
    TraitText = [
        "荒漠秘驯：城邦商店绝不售卖，仅由南方沙海奇遇或敌骑缴获取得",
        "掠食：3 行动点 / 10 疲劳（限落地，单场限 2 次），销毁自身或相邻 1 格尸体恢复 15% 最大耐久（可解除翼伤）"
    ]
}, ["赤颈灰羽", "沙褐秃鹫", "炭黑斑鹫", "苍白骨鹫"]);

if ("FireproofMounts" in M && M.FireproofMounts != null)
    M.FireproofMounts.ash_vulture <- true;

FC.registerFlyingMount("ash_vulture", {
    Name = "焦骨腐鹫",
    Family = "vulture",
    Tier = 3,
    Undead = true,
    Durability = 68,
    Value = 2600,
    SizeClass = 5,
    SkeletalPiercingResist = true,
    FireLossMult = 1.0,
    Icon = "mounts/pale_mount_ash_vulture_70x70.png",
    Description = "自焦土与古墓余烬中复生的黑羽骸骨腐鹫，浑身缠绕滚烫灰烬，不仅免疫烈焰灼烧，还能向敌阵抖落灼人余烬。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "浴烬免火：免疫火焰额外耐久损耗（不受亡灵坐骑 150% 火焰易伤影响）",
        "撒余烬：4 行动点 / 坐骑 14 疲劳（1 回合冷却），空中射程 3 格、落地 2 格，造成灼烧伤害",
        "掠食：3 行动点 / 10 疲劳（限落地，单场限 2 次），销毁尸体恢复 15% 最大耐久（可解除翼伤）"
    ]
}, ["余烬焦羽", "赤炭裂骨", "黑曜灰翎", "古墓金烬"]);

// ───────────────────────── 3. Raptor & Vulture Wing Bardings (§3.3) ─────────────────────────
FC.registerWingArmor("feathered_caparison", {
    Name = "羽饰轻翼鞍",
    Families = ["gryphon", "raptor", "vulture"],
    Class = "light",
    Armor = 40,
    MinTier = 2,
    Initiative = 5,
    Value = 520,
    Icon = "mounts/armor/pale_marmor_feathered_caparison.png",
    Description = "缀满顺风导流长羽的轻巧皮布翼衣，不仅毫不累赘，还能令飞禽转身掠袭更为迅捷。",
    TraitText = ["顺羽：鞍甲有效时主动值 +5"]
});

FC.registerWingArmor("raptor_scale_barding", {
    Name = "巨鹰轻鳞甲",
    Families = ["raptor", "vulture"],
    Class = "medium",
    Armor = 52,
    MinTier = 2,
    Value = 950,
    Icon = "mounts/armor/pale_marmor_raptor_scale_barding.png",
    Description = "南方巧匠以薄青铜鳞片与硬革编成的飞禽胸腹护甲，在防护箭矢的同时尽量减轻双翼负担。",
    TraitText = []
});

// ───────────────────────── 4. Frost Eagle Grounded Snow Immunity, Vulture Ember ID Sync & Dive Frost Unbalance ─────────────────────────
// Sync canonical mount ID "ash_vulture" for actives.pale_mount_vulture_ember (§3.2).
if (::IO.enumerateFiles("scripts/skills/actives") != null
    && ::IO.enumerateFiles("scripts/skills/actives").find("scripts/skills/actives/pale_mount_vulture_ember") != null)
{
    mod.hook("scripts/skills/actives/pale_mount_vulture_ember", function(q)
    {
        q.isHidden = @(__original) function()
        {
            local state = this.getState();
            if (state == null || !state.Riding || state.Mount == null)
                return true;
            return state.Mount.ID != "ash_vulture" && state.Mount.ID != "ash_vulture_mount";
        };
    });
}

FC.buildFrostEagleAP <- function( _pathfinder = false )
{
    local ap = clone (_pathfinder ? ::Const.PathfinderMovementAPCost : ::Const.DefaultMovementAPCost);
    local terrain = ::Const.Tactical.TerrainType;
    if ("RoughGround" in terrain)
        ap[terrain.RoughGround] = ap[terrain.FlatGround];
    if ("Snow" in terrain)
        ap[terrain.Snow] = ap[terrain.FlatGround];
    return ap;
};

FC.buildFrostEagleFatigue <- function( _pathfinder = false )
{
    local fat = clone (_pathfinder ? ::Const.PathfinderMovementFatigueCost : ::Const.DefaultMovementFatigueCost);
    local terrain = ::Const.Tactical.TerrainType;
    if ("RoughGround" in terrain)
        fat[terrain.RoughGround] = fat[terrain.FlatGround];
    if ("Snow" in terrain)
        fat[terrain.Snow] = fat[terrain.FlatGround];
    return fat;
};

local origApplyMovementRaptor = M.applyMovement;
M.applyMovement = function( _actor, _state )
{
    origApplyMovementRaptor.call(this, _actor, _state);
    local actor = FC.unwrap(_actor);
    if (actor == null || _state == null || !_state.Riding || _state.Rider == "spectral" || F.isAirborne(actor))
        return;
    if (_state.Mount != null && _state.Mount.ID == "frost_eagle_mount")
    {
        local skills = actor.getSkills();
        local rite = skills.getSkillByID("effects.pale_embalm_rite");
        local hasTendon = rite != null && rite.hasRite("tendon");
        local hasPathfinder = skills.hasSkill("perk.pathfinder");
        local ap = FC.buildFrostEagleAP(hasPathfinder || hasTendon);
        local fat = FC.buildFrostEagleFatigue(hasPathfinder || hasTendon);
        if (hasTendon)
        {
            local adj = M.Content.applyTendonOffset(ap, fat, hasPathfinder);
            ap = adj.AP;
            fat = adj.Fatigue;
        }
        actor.m.ActionPointCosts = ap;
        actor.m.FatigueCosts = fat;
    }
};

M.on("charge.hit", function( _context )
{
    local charge = _context != null && ("Charge" in _context) ? _context.Charge : null;
    if (!M.isDiveCharge(charge) || charge.State == null)
        return;
    if (charge.State.Mount.ID != "frost_eagle_mount")
        return;
    local target = FC.unwrap(charge.Target);
    if (target == null || !target.isAlive() || target.isDying())
        return;
    target.getSkills().add(::new("scripts/skills/effects/pale_frost_unbalance_effect"));
});

// ───────────────────────── 5. P4-1 & P4-4 Tactical Entities (§5.1, §6.3) ─────────────────────────
FC.registerEntity("WildEagle", "荒野巨鹰", "荒野巨鹰", "wild_eagle_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.WildEagle",
        Troop = "WildEagle",
        Figure = "figure_eagle"
    },
    Strength = 36,
    Cost = 35,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/wild_eagle",
    Variant = 1,
    NameList = FC.resolveNameList(["DirewolfNames", "PH_DirewolfNames"], ["金眸裂风", "苍穹铁喙", "断脊利爪", "砂暴猎皇", "穿云凶翎", "赤崖霸主", "疾风碎颅", "追日巨翼"]),
    TitleList = null
}, {
    XP = 290,
    ActionPoints = 10,
    Hitpoints = 210,
    Bravery = 62,
    Stamina = 130,
    MeleeSkill = 68,
    RangedSkill = 0,
    MeleeDefense = 16,
    RangedDefense = 12,
    Initiative = 140,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [45, 35],
    FatigueRecoveryRate = 22
}, true);

FC.registerEntity("FrostEagle", "荒野寒岭巨鹰", "荒野寒岭巨鹰", "frost_eagle_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.FrostEagle",
        Troop = "FrostEagle",
        Figure = "figure_frost_eagle"
    },
    Strength = 44,
    Cost = 42,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/frost_eagle",
    Variant = 1,
    NameList = FC.resolveNameList(["DirewolfNames", "PH_DirewolfNames"], ["霜冠白皇", "冰渊裂爪", "寒岭暴风", "凛冬铁喙", "雪暴苍翎", "冻原猎主", "碎冰银翼", "极寒凶眸"]),
    TitleList = null
}, {
    XP = 340,
    ActionPoints = 10,
    Hitpoints = 240,
    Bravery = 68,
    Stamina = 140,
    MeleeSkill = 72,
    RangedSkill = 0,
    MeleeDefense = 16,
    RangedDefense = 12,
    Initiative = 135,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [80, 65],
    FatigueRecoveryRate = 24
}, true);

FC.registerEntity("BPAshVulture", "荒野腐鹫", "荒野腐鹫", "bp_ash_vulture_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.BPAshVulture",
        Troop = "BPAshVulture",
        Figure = "figure_vulture"
    },
    Strength = 29,
    Cost = 28,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/bp_ash_vulture",
    Variant = 1,
    NameList = FC.resolveNameList(["HyenaNames", "PH_GhoulNames"], ["焦骨食尸王", "灰烬秃皇", "沙冢裂喉", "腐风黑喙", "枯骨阴影", "噬魂死翼", "荒漠丧钟", "血喙老鹫"]),
    TitleList = null
}, {
    XP = 250,
    ActionPoints = 10,
    Hitpoints = 185,
    Bravery = 58,
    Stamina = 125,
    MeleeSkill = 64,
    RangedSkill = 62,
    MeleeDefense = 12,
    RangedDefense = 10,
    Initiative = 125,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [40, 30],
    FatigueRecoveryRate = 20
}, true);

FC.registerEntity("BPGargoyle", "石像鬼", "石像鬼", "bp_gargoyle_orientation", ::Const.FactionType.Undead, {
    Unit = {
        ID = "Unit.Pale.BPGargoyle",
        Troop = "BPGargoyle",
        Figure = "figure_gargoyle"
    },
    Strength = 42,
    Cost = 40,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/bp_gargoyle",
    Variant = 1,
    NameList = FC.resolveNameList(["AncientDeadNames"], ["阿卡德", "萨尔贡", "纳拉姆", "乌尔南", "黑曜守望", "断塔残翼", "玄石卫戍", "古殿铁翼"]),
    TitleList = null
}, {
    XP = 350,
    ActionPoints = 9,
    Hitpoints = 165,
    Bravery = 999,
    Stamina = 140,
    MeleeSkill = 70,
    RangedSkill = 0,
    MeleeDefense = 12,
    RangedDefense = 15,
    Initiative = 95,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [170, 140],
    FatigueRecoveryRate = 20
}, false);

FC.queueDynamicUnit({ ID = "Unit.Pale.WildEagle", Troop = "WildEagle", Figure = "figure_eagle" });
FC.queueDynamicUnit({ ID = "Unit.Pale.FrostEagle", Troop = "FrostEagle", Figure = "figure_frost_eagle" });
FC.queueDynamicUnit({ ID = "Unit.Pale.BPAshVulture", Troop = "BPAshVulture", Figure = "figure_vulture" });
FC.queueDynamicUnit({ ID = "Unit.Pale.BPGargoyle", Troop = "BPGargoyle", Figure = "figure_gargoyle", StartingResourceMin = 200 });

FC.queueDynamicBlock({
    ID = "UnitBlock.Pale.WildEagles",
    DynamicDefs = { Units = [{ BaseID = "Unit.Pale.WildEagle" }] }
});
FC.queueDynamicBlock({
    ID = "UnitBlock.Pale.FrostEagles",
    DynamicDefs = { Units = [{ BaseID = "Unit.Pale.FrostEagle" }] }
});
FC.queueDynamicBlock({
    ID = "UnitBlock.Pale.AshVultures",
    DynamicDefs = { Units = [{ BaseID = "Unit.Pale.BPAshVulture" }] }
});

FC.queueDynamicParty({
    ID = "WildEagles",
    HardMin = 2,
    HardMax = 20,
    DefaultFigure = "figure_eagle",
    DynamicDefs = { UnitBlocks = [{ BaseID = "UnitBlock.Pale.WildEagles" }] }
});
FC.queueDynamicParty({
    ID = "FrostEagles",
    HardMin = 2,
    HardMax = 20,
    DefaultFigure = "figure_frost_eagle",
    DynamicDefs = { UnitBlocks = [{ BaseID = "UnitBlock.Pale.FrostEagles" }] }
});
FC.queueDynamicParty({
    ID = "AshVultures",
    HardMin = 2,
    HardMax = 20,
    DefaultFigure = "figure_vulture",
    DynamicDefs = { UnitBlocks = [{ BaseID = "UnitBlock.Pale.AshVultures" }] }
});

// ───────────────────────── 6. Southern Arena & Arena Tournament 1..8 (§5.2) ─────────────────────────
// Single-owner arena flight lineup roller:
// - 3vN Daily Arena (contract.arena): items ①–⑦ ONLY (NEVER ⑧ Noble Pegasus Scout/Knight!), gated by ArenaFightsWon:
//     ① WildEagle (>=3 wins, weight 6, +50 reward, 2–3 or mixed with serpent/hyena)
//     ② BPAshVulture (>=3 wins, weight 5, +25 reward, 2–3)
//     ③ WildWyvernYoung (>=5 wins, weight 5, +80 reward, 1–2)
//     ④ BPGargoyle (>=6 wins, weight 5, +100 reward, cap 2)
//     ⑤ WildWyvern (>=8 wins, weight 5, +150 reward, strict cap 1)
//     ⑥ WildGryphon (>=8 wins, weight 5, +150 reward, strict cap 1)
//     ⑦ rr_nomad_desert_hawk on desert_eagle / golden_eagle (>=5 wins in nomad/swordmaster lineups, strict cap 1)
// - 5vN 3-Round Tournament (contract.arena_tournament):
//     R1: ① WildEagle / ② BPAshVulture
//     R2: ① WildEagle / ② BPAshVulture / ③ WildWyvernYoung (cap 2) / ④ BPGargoyle (cap 3) / ⑦ Desert Hawk (cap 1) / ⑧ NoblePegasusScout (cap 1)
//     R3: ④ BPGargoyle (cap 3) / ⑤ WildWyvern (cap 2) / ⑥ WildGryphon (cap 2) / ⑦ Desert Hawk (cap 1) / ⑧ NoblePegasusKnight (cap 1)
FC.getArenaFightsWon <- function()
{
    try
    {
        if ("Statistics" in ::World && ::World.Statistics != null && ::World.Statistics.getFlags() != null)
            return ::World.Statistics.getFlags().getAsInt("ArenaFightsWon");
    }
    catch (e) {}
    return 0;
};

FC.makeArenaTroopEntry <- function( _troopKey, _factionID )
{
    if (!(_troopKey in ::Const.World.Spawn.Troops))
        return null;
    local tdef = ::Const.World.Spawn.Troops[_troopKey];
    return {
        ID = tdef.ID,
        Variant = 0,
        Strength = tdef.Strength,
        Cost = tdef.Cost,
        Row = tdef.Row,
        Script = tdef.Script,
        Faction = _factionID,
        Name = "",
        Callback = null
    };
};

FC.ArenaDailyTwistChance <- 38;
FC.ArenaNomadHawkChance <- 40;
FC.ArenaTourneyTwistChance <- 45;

FC.planDailyArenaFlightTwist <- function( _contract )
{
    if (_contract == null || !F.isEnabled())
        return;
    local flags = _contract.getFlags();
    if (flags == null || flags.has("PaleArenaFlightDecided"))
        return;
    flags.set("PaleArenaFlightDecided", true);

    local wins = this.getArenaFightsWon();
    if (wins < 3)
        return;

    // 38% chance to roll a special §5.2 aerial arena bout (items ①–⑥); item ⑦ rolls at 40% when a nomad bout appears at >=5 wins.
    local pool = [];
    pool.push({ ID = "wild_eagle", Weight = 6, Bonus = 50, Desc = "荒野巨鹰" });
    pool.push({ ID = "bp_ash_vulture", Weight = 5, Bonus = 25, Desc = "荒野腐鹫" });
    if (wins >= 5)
        pool.push({ ID = "wild_wyvern_young", Weight = 5, Bonus = 80, Desc = "荒野双足飞龙幼龙" });
    if (wins >= 6)
        pool.push({ ID = "bp_gargoyle", Weight = 5, Bonus = 100, Desc = "古代石像鬼" });
    if (wins >= 8)
    {
        pool.push({ ID = "wild_wyvern", Weight = 5, Bonus = 150, Desc = "荒野双足飞龙" });
        pool.push({ ID = "wild_gryphon", Weight = 5, Bonus = 150, Desc = "荒野狮鹫" });
    }

    if ("FH" in S && S.FH.Enabled) pool=pool.filter(@(_,item) S.FH.arenaAllowed(_contract,item.ID));
    if (pool.len()==0) return;
    if (::Math.rand(1, 100) > this.ArenaDailyTwistChance)
        return;

    local totalW = 0;
    foreach (p in pool) totalW += p.Weight;
    local roll = ::Math.rand(1, totalW), acc = 0, picked = pool[0];
    foreach (p in pool)
    {
        acc += p.Weight;
        if (roll <= acc) { picked = p; break; }
    }

    flags.set("PaleArenaFlying", true);
    flags.set("PaleArenaFlightKind", picked.ID);
    flags.set("PaleArenaTwist", picked.Desc);
    try
    {
        if ("Payment" in _contract.m && _contract.m.Payment != null && ("Pool" in _contract.m.Payment))
            _contract.m.Payment.Pool += picked.Bonus;
    }
    catch (ePay) {}
};

FC.planTournamentRoundFlightTwist <- function( _contract )
{
    if (_contract == null || !F.isEnabled())
        return;
    local flags = _contract.getFlags();
    if (flags == null)
        return;
    local round = 1;
    try
    {
        if (flags.has("Round"))
            round = ::Math.max(1, flags.getAsInt("Round"));
        else if ("Round" in _contract.m && typeof _contract.m.Round == "integer")
            round = ::Math.max(1, _contract.m.Round);
    }
    catch (eR) { round = 1; }

    local roundFlag = "PaleArenaTourneyDecided_R" + round;
    if (flags.has(roundFlag))
        return;
    flags.set(roundFlag, true);
    flags.set("PaleArenaFlying", false);
    flags.set("PaleArenaFlightKind", "");
    flags.set("PaleArenaTwist", "");

    if (::Math.rand(1, 100) > this.ArenaTourneyTwistChance)
        return;

    local pool = [];
    if (round == 1)
    {
        pool = [
            { ID = "wild_eagle", Desc = "荒野巨鹰" },
            { ID = "bp_ash_vulture", Desc = "荒野腐鹫" }
        ];
    }
    else if (round == 2)
    {
        pool = [
            { ID = "wild_eagle", Desc = "荒野巨鹰" },
            { ID = "bp_ash_vulture", Desc = "荒野腐鹫" },
            { ID = "wild_wyvern_young", Desc = "荒野双足飞龙幼龙" },
            { ID = "bp_gargoyle", Desc = "古代石像鬼" },
            { ID = "desert_hawk", Desc = "骑乘巨鹰的沙漠苍鹰" },
            { ID = "noble_pegasus_scout", Desc = "北方客卿飞马斥候" }
        ];
    }
    else
    {
        pool = [
            { ID = "bp_gargoyle", Desc = "古代石像鬼" },
            { ID = "wild_wyvern", Desc = "荒野双足飞龙" },
            { ID = "wild_gryphon", Desc = "荒野狮鹫" },
            { ID = "desert_hawk", Desc = "骑乘黄金巨鹰的沙漠苍鹰" },
            { ID = "noble_pegasus_knight", Desc = "北方客卿飞马骑士" }
        ];
    }

    if ("FH" in S && S.FH.Enabled) pool=pool.filter(@(_,item) S.FH.arenaAllowed(_contract,item.ID));
    if (pool.len()==0) return;
    local picked = pool[::Math.rand(0, pool.len() - 1)];
    flags.set("PaleArenaFlying", true);
    flags.set("PaleArenaFlightKind", picked.ID);
    flags.set("PaleArenaFlightRound", round);
    flags.set("PaleArenaTwist", picked.Desc);
};

FC.applyArenaFlightEntities <- function( _entities )
{
    if (_entities == null || typeof _entities != "array" || _entities.len() == 0 || !F.isEnabled())
        return;
    local contract = null;
    try { contract = ::World.Contracts.getActiveContract(); } catch (e0) { contract = null; }
    if (contract == null)
        return;
    local ctype = contract.getType();
    if (ctype != "contract.arena" && ctype != "contract.arena_tournament")
        return;

    local isTourney = (ctype == "contract.arena_tournament");
    local flags = contract.getFlags();
    local kind = (flags != null && flags.has("PaleArenaFlightKind")) ? flags.get("PaleArenaFlightKind") : "";
    local round = (flags != null && flags.has("PaleArenaFlightRound")) ? flags.getAsInt("PaleArenaFlightRound") : 1;

    // Collect enemy indices & faction ID
    if ("FH" in S && S.FH.Enabled && !S.FH.arenaAllowed(contract,kind)) kind="";
    local enemyIndices = [];
    local enemyFaction = ::Const.Faction.Enemy;
    local hasNomadOrDancer = false;
    foreach (idx, tr in _entities)
    {
        if (tr == null || typeof tr != "table" || !("Script" in tr))
            continue;
        local isPlayer = ("Faction" in tr) && (tr.Faction == ::Const.Faction.Player || tr.Faction == ::Const.Faction.PlayerAnimals);
        if (isPlayer)
            continue;
        enemyIndices.push(idx);
        if ("Faction" in tr)
            enemyFaction = tr.Faction;
        if (typeof tr.Script == "string" && (tr.Script.find("nomad") != null || tr.Script.find("desert_") != null || tr.Script.find("blade_dancer") != null))
            hasNomadOrDancer = true;
    }
    if (enemyIndices.len() == 0)
        return;

    // Daily Arena ⑦ fallback: if no beast twist was pre-rolled, >=5 wins nomad/blade-dancer bouts have 40% chance to include 1 eagle-mounted Desert Hawk!
    if (!isTourney && kind == "" && this.getArenaFightsWon() >= 5 && hasNomadOrDancer && (!("FH" in S) || !S.FH.Enabled || S.FH.arenaAllowed(contract,"desert_hawk")) && ::Math.rand(1, 100) <= this.ArenaNomadHawkChance)
    {
        kind = "desert_hawk";
        if (flags != null)
            flags.set("PaleArenaFlying", true);
    }

    // Hard safety redline (§5.2 ⑧): NEVER allow noble_pegasus_scout or noble_pegasus_knight in 3vN daily arena!
    if (!isTourney && (kind == "noble_pegasus_scout" || kind == "noble_pegasus_knight"))
        kind = "";

    if (kind != "")
    {
        local replacements = [];
        if (kind == "wild_eagle")
        {
            local cnt = isTourney ? ::Math.rand(3, 4) : ::Math.rand(2, 3);
            for (local i = 0; i < cnt; ++i) replacements.push(this.makeArenaTroopEntry("WildEagle", enemyFaction));
        }
        else if (kind == "bp_ash_vulture")
        {
            local cnt = isTourney ? ::Math.rand(3, 4) : ::Math.rand(2, 3);
            for (local i = 0; i < cnt; ++i) replacements.push(this.makeArenaTroopEntry("BPAshVulture", enemyFaction));
        }
        else if (kind == "wild_wyvern_young")
        {
            local cnt = isTourney ? 2 : ::Math.rand(1, 2);
            for (local i = 0; i < cnt; ++i) replacements.push(this.makeArenaTroopEntry("WildWyvernYoung", enemyFaction));
        }
        else if (kind == "bp_gargoyle")
        {
            local cnt = isTourney ? ::Math.min(3, round) : ::Math.rand(1, 2);
            for (local i = 0; i < cnt; ++i) replacements.push(this.makeArenaTroopEntry("BPGargoyle", enemyFaction));
        }
        else if (kind == "wild_wyvern")
        {
            // Strict cap 1 in daily 3vN; cap 2 in Tournament R3!
            local cnt = isTourney ? ::Math.rand(1, 2) : 1;
            for (local i = 0; i < cnt; ++i) replacements.push(this.makeArenaTroopEntry("WildWyvern", enemyFaction));
        }
        else if (kind == "wild_gryphon")
        {
            // Strict cap 1 in daily 3vN; cap 2 in Tournament R3!
            local cnt = isTourney ? ::Math.rand(1, 2) : 1;
            for (local i = 0; i < cnt; ++i) replacements.push(this.makeArenaTroopEntry("WildGryphon", enemyFaction));
        }
        else if (kind == "desert_hawk")
        {
            // Mix at most 1 eagle-mounted rr_nomad_desert_hawk into the human lineup!
            local mountID = (isTourney && round >= 3) ? "golden_eagle" : "desert_eagle";
            local firstIdx = enemyIndices[0];
            _entities[firstIdx].Script = E.mountedScriptOf("rr_nomad_desert_hawk", mountID);
            _entities[firstIdx].PaleMountDecided <- true;
        }
        else if (isTourney && kind == "noble_pegasus_scout")
        {
            // Tournament R2 guest: mix 1 Noble Pegasus Scout alongside human fighters!
            local entry = this.makeArenaTroopEntry("NoblePegasusScout", enemyFaction);
            if (entry != null)
                _entities[enemyIndices[0]] = entry;
        }
        else if (isTourney && kind == "noble_pegasus_knight")
        {
            // Tournament R3 guest: mix 1 Noble Pegasus Knight alongside human fighters!
            local entry = this.makeArenaTroopEntry("NoblePegasusKnight", enemyFaction);
            if (entry != null)
                _entities[enemyIndices[0]] = entry;
        }

        if (replacements.len() > 0)
        {
            // Replace enemy slice cleanly with the pure/mixed beast bout
            for (local k = enemyIndices.len() - 1; k >= 0; --k)
                _entities.remove(enemyIndices[k]);
            foreach (rep in replacements)
                if (rep != null)
                    _entities.push(rep);
        }
    }

    // Enforce §5.2 ⑦ strict cap of 1 flying rr_nomad_desert_hawk & 0 disallowed flying riders in daily arena
    local flyingRidersSeen = 0;
    foreach (tr in _entities)
    {
        if (tr == null || typeof tr != "table" || !("Script" in tr) || typeof tr.Script != "string")
            continue;
        if (!isTourney && (tr.Script.find("noble_pegasus_") != null))
            tr.Script = "scripts/entity/tactical/humans/hedge_knight";
        if (tr.Script in E.MountedToMeta)
        {
            local meta = E.MountedToMeta[tr.Script];
            if (meta.Mount in M.Mounts && ("IsFlying" in M.Mounts[meta.Mount]) && M.Mounts[meta.Mount].IsFlying)
            {
                if (flyingRidersSeen >= 1)
                    tr.Script = meta.BaseScript;
                else
                    ++flyingRidersSeen;
            }
        }
    }
};

mod.hook("scripts/contracts/contracts/arena_contract", function(q)
{
    q.start = @(__original) function()
    {
        __original();
        try { FC.planDailyArenaFlightTwist(this); }
        catch (e) { ::logWarning("[PaleSovereign.Flight] planDailyArenaFlightTwist error: " + e); }
    };
});

mod.hook("scripts/contracts/contracts/arena_tournament_contract", function(q)
{
    q.start = @(__original) function()
    {
        __original();
        try { FC.planTournamentRoundFlightTwist(this); }
        catch (e) { ::logWarning("[PaleSovereign.Flight] planTournamentRoundFlightTwist start error: " + e); }
    };

    q.setScreen = @(__original) function( _screen, _restartIfAlreadyActive = true )
    {
        try { FC.planTournamentRoundFlightTwist(this); } catch (e) {}
        return __original(_screen, _restartIfAlreadyActive);
    };
});

// Wrap E.rollArenaEntities so §5.2 arena flyers are applied right after standard arena mount rolling,
// while preserving IsArenaMode zero-loot / zero-taming and R1 dive/pounce lock.
local origRollArenaEntities = E.rollArenaEntities;
E.rollArenaEntities = function( _entities, _options = null )
{
    local ret = origRollArenaEntities.call(this, _entities, _options);
    try { FC.applyArenaFlightEntities(_entities); }
    catch (e) { ::logWarning("[PaleSovereign.Flight] applyArenaFlightEntities error: " + e); }
    return ret;
};

// Hard-block taming in Arena Mode (§5.2: zero material drops & zero taming in Arena).
mod.hook("scripts/companions/player/companions_tame", function(q)
{
    q.isUsable = @(__original) function()
    {
        if (M.isArenaMode())
            return false;
        return __original();
    };
});
