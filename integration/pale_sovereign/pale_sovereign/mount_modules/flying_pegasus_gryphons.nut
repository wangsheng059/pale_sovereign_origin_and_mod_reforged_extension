// Pale Sovereign Flight System P4-2 Module 3: Pegasus & Gryphon Families, 10 Mounts,
// 4 Gryphon Wing Bardings + 3 Pegasus Horse-Barding Fits, Noble Air Cavalry & WildGryphon Entities,
// Mounted Lunge AI Block, and Sanctum Grandmaster Valerian Sanctum Gryphon + Preserved HQ Unicorn (§3.2–§3.5, §5.1–§5.3).
// Open to ALL campaign origins: never gate catalog/tactical/world logic behind ::PaleSovereign.isActive().
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local FC = S.FlightContent;
local MC = M.Content;
local E = M.Enemies;
local mod = S.Mod;

// ───────────────────────── 1. Pegasus & Gryphon Families (§3.2) ─────────────────────────
M.registerFamily("pegasus", {
    Name = "飞马",
    IsFlying = true,
    IsHorse = true,
    SizeClass = 7,
    Reach = 2,
    Share = 30,
    Initiative = 40,
    Light = "armor",
    LimitWeight = false,
    MountFatMax = 96,
    MountFatRec = 15,
    Remains = 2,
    Charge = {
        AP = 5,
        Fatigue = 27,
        Ram = [0, 0, 6, 12, 18],
        Max = 3,
        Turn = "any",
        Stagger = true,
        Push = 1
    }
});
F.registerFlyingFamily("pegasus", {
    Size = 7,
    MountFatMax = 96,
    MountFatRec = 15,
    GroundedRamMult = 0.68,
    DiveRamMult = 1.20
});

M.registerFamily("gryphon", {
    Name = "狮鹫",
    IsFlying = true,
    SizeClass = 9,
    Reach = 1,
    Share = 35,
    Initiative = 30,
    Light = "armor",
    LimitWeight = false,
    MountFatMax = 108,
    MountFatRec = 12,
    Remains = 3,
    Charge = {
        AP = 5,
        Fatigue = 29,
        Ram = [0, 0, 10, 18, 25],
        Max = 3,
        Turn = "any"
    }
});
F.registerFlyingFamily("gryphon", {
    Size = 9,
    MountFatMax = 108,
    MountFatRec = 12,
    GroundedRamMult = 0.75,
    DiveRamMult = 1.30
});

// ───────────────────────── 2. All 5 Pegasus Mounts (§3.2) ─────────────────────────
FC.registerFlyingMount("pegasus", {
    Name = "飞马",
    Family = "pegasus",
    Tier = 2,
    Undead = false,
    Durability = 61,
    Value = 1300,
    Share = 25,
    SizeClass = 7,
    NoDaze = true,
    Icon = "mounts/pale_mount_pegasus_70x70.png",
    Description = "北方高地血统驯育的白翼骏马，轻盈迅捷、通晓号令，适合斥候与枪骑掠过泥沼直插侧翼。",
    TraitText = [
        "训练有素：坠马时不陷入「茫然」",
        "飞马枪冲：空中俯冲最远 4 格（落地限 3 格），命中附带踉跄与击退 1 格"
    ]
}, ["雪白银翼", "骝鬃灰翼", "晨金暖白", "青灰霜翼"]);

FC.registerFlyingMount("royal_pegasus", {
    Name = "皇家飞马",
    Family = "pegasus",
    Tier = 3,
    Undead = false,
    Durability = 94,
    Value = 2850,
    Share = 30,
    SizeClass = 7,
    NoDaze = true,
    KeepAP = true,
    ExtraRam = 24,
    Icon = "mounts/pale_mount_royal_pegasus_70x70.png",
    Description = "王室御厩百里挑一的纯血神骏，双翼宽阔有力，可自五格之外携长枪贯阵俯冲。",
    TraitText = [
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "长距俯冲：空中俯冲最远提升至 5 格（落地仍限 3 格），命中附带踉跄与击退 1 格"
    ]
}, ["珠白金鬃", "皇家银骝", "赤金雪翼", "铁灰霜翎"]);

FC.registerFlyingMount("sanctum_pegasus", {
    Name = "圣廷飞马",
    Family = "pegasus",
    Tier = 3,
    Undead = false,
    Consecrated = true,
    Durability = 96,
    Value = 3100,
    Share = 30,
    SizeClass = 7,
    NoDaze = true,
    KeepAP = true,
    ExtraRam = 24,
    Icon = "mounts/pale_mount_sanctum_pegasus_70x70.png",
    Description = "经净世圣廷祝圣洗礼的纯白无角飞马，双翼掠过之处圣焰微明，专为自高空猎杀邪祟亡灵而生。",
    TraitText = [
        "圣教祝圣：亡灵与亡灵法师不可骑乘，须缚骨转化为「骸骨飞马」",
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "长距净邪：空中俯冲最远 5 格，对亡灵目标俯冲武器伤害额外 +10%"
    ]
}, ["圣洁纯白", "金红圣绶", "晨曦象牙", "月辉银白"]);

FC.registerFlyingMount("undead_pegasus", {
    Name = "亡灵飞马",
    Family = "pegasus",
    Tier = 2,
    Undead = true,
    Durability = 52,
    Value = 1750,
    Share = 25,
    SizeClass = 7,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_undead_pegasus_70x70.png",
    Description = "褪尽血肉却仍留残羽骨翼的亡灵飞马，踏空疾驰时唯有翎骨摩挲的凄厉冷风。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "飞马枪冲：空中俯冲最远 4 格（落地限 3 格），命中附带踉跄与击退 1 格"
    ]
}, ["苍骨残羽", "墓灰白骨", "幽蓝冥翼", "焦铁枯翎"]);

FC.registerFlyingMount("bone_pegasus", {
    Name = "骸骨飞马",
    Family = "pegasus",
    Tier = 3,
    Undead = true,
    Durability = 80,
    Value = 3100,
    Share = 30,
    SizeClass = 7,
    SkeletalPiercingResist = true,
    ExtraRam = 24,
    Icon = "mounts/pale_mount_bone_pegasus_70x70.png",
    Description = "以魂炉冥铁加固翼梁的高阶骸骨飞马，五格长距俯冲如阴雷贯阵，令生者防线瞬间崩解。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "长距俯冲：空中俯冲最远提升至 5 格（落地仍限 3 格），命中附带踉跄与击退 1 格"
    ]
}, ["冥铜白骨", "冰蓝灵骨", "古金骨翼", "黑曜苍骨"]);

// ───────────────────────── 3. All 5 Gryphon Mounts (§3.2) ─────────────────────────
FC.registerFlyingMount("tamed_gryphon", {
    Name = "驯化狮鹫",
    Family = "gryphon",
    Tier = 3,
    Undead = false,
    Durability = 112,
    Value = 3100,
    Share = 32,
    SizeClass = 9,
    Icon = "mounts/pale_mount_tamed_gryphon_70x70.png",
    Description = "自险峻雪山鹰狮巢穴自幼驯育的凶猛巨兽，鹰首狮躯，高空扑击时利爪足以撕开重甲。",
    TraitText = [
        "巨型坐骑：体型过大，免疫投网、吐网与一网打尽",
        "裂甲猛扑：空中俯冲武器段护甲伤害 +15%"
    ]
}, ["金羽黄狮", "褐羽山狮", "灰白雪狮", "黑翼铜狮"]);

FC.registerFlyingMount("royal_gryphon", {
    Name = "皇家狮鹫",
    Family = "gryphon",
    Tier = 4,
    Undead = false,
    Durability = 144,
    Value = 6300,
    Share = 35,
    SizeClass = 9,
    NoDaze = true,
    KeepAP = true,
    Icon = "mounts/pale_mount_royal_gryphon_70x70.png",
    Description = "北方大公倾尽重金豢养的王室霸主级巨型狮鹫，可披挂全套纹章板甲重铠，驮着重装骑士君临天际。",
    TraitText = [
        "巨型重骑：体型过大免疫投网/吐网，可披挂 4 阶重型狮鹫铠",
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "裂甲猛扑：空中俯冲武器段护甲伤害 +15%"
    ]
}, ["皇金白首", "银羽黑狮", "赤金王狮", "霜银苍狮"]);

FC.registerFlyingMount("sanctum_gryphon", {
    Name = "圣廷狮鹫",
    Family = "gryphon",
    Tier = 4,
    Undead = false,
    Consecrated = true,
    Durability = 148,
    Value = 6900,
    Share = 35,
    SizeClass = 9,
    MountFatBonus = 10,
    FactoryArmor = "blessed_gryphon_barding",
    NoDaze = true,
    KeepAP = true,
    Icon = "mounts/pale_mount_sanctum_gryphon_70x70.png",
    Description = "净世圣廷大团长瓦勒里安专属的传奇祝圣圣兽，雪白双翼沐浴长明圣火，耐力与威压远超凡俗狮鹫。",
    TraitText = [
        "圣廷调训：坐骑疲劳值上限 +10",
        "出厂配甲：首次生成时附带「祝圣狮鹫铠」",
        "圣教祝圣：亡灵与亡灵法师不可骑乘，须魂炉缚骨转化为「冥骸狮鹫」",
        "巨型重骑：体型过大免疫投网/吐网，可披挂 4 阶重型狮鹫铠",
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "圣羽涤秽：回合开始时清除骑手自身 1 项负面状态",
        "圣裁天降：空中俯冲武器段护甲伤害 +15%，落点 1 格内敌方亡灵近战与远程技能 −10（1 回合）"
    ]
}, ["净世雪白", "圣金象牙", "晨辉银翎", "绯绶白金"]);

FC.registerFlyingMount("undead_gryphon", {
    Name = "亡灵狮鹫",
    Family = "gryphon",
    Tier = 3,
    Undead = true,
    Durability = 95,
    Value = 3450,
    Share = 32,
    SizeClass = 9,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_undead_gryphon_70x70.png",
    Description = "以粗铁骨钉与死灵咒火重塑的狮鹫骨躯，鹰喙与狮爪寒光凛冽，无视寻常羽箭攒射。",
    TraitText = [
        "巨型坐骑：体型过大，免疫投网、吐网与一网打尽",
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "裂甲猛扑：空中俯冲武器段护甲伤害 +15%"
    ]
}, ["苍骨灰羽", "冥蓝裂骨", "冻土白骸", "暗金残骨"]);

FC.registerFlyingMount("dread_gryphon", {
    Name = "冥骸狮鹫",
    Family = "gryphon",
    Tier = 4,
    Undead = true,
    Durability = 122,
    Value = 6600,
    Share = 35,
    SizeClass = 9,
    SkeletalPiercingResist = true,
    NoDaze = true,
    KeepAP = true,
    Icon = "mounts/pale_mount_dread_gryphon_70x70.png",
    Description = "在 4 级魂炉深处浇铸冥铁而成的恐怖死界狮鹫霸主，眼窝幽焰吞吐，足以披挂重铠撕碎一切高空强敌。",
    TraitText = [
        "巨型重骑：体型过大免疫投网/吐网，可披挂 4 阶重型冥铁狮鹫铠",
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "驯熟：坠马时不陷入「茫然」，且骑手保留剩余行动点",
        "裂甲猛扑：空中俯冲武器段护甲伤害 +15%"
    ]
}, ["冥铁苍焰", "黑曜紫火", "寒霜死骨", "古铜幽火"]);

// ───────────────────────── 4. Extend 3 Horse Light/Medium Bardings to Pegasus & Register 4 Gryphon Wing Bardings (§3.3) ─────────────────────────
foreach (hbID in ["linen_caparison", "mail_barding", "bone_barding"])
{
    if (hbID in M.Armors && M.Armors[hbID].Families.find("pegasus") == null)
        M.Armors[hbID].Families.push("pegasus");
}

FC.registerWingArmor("gryphon_mail_barding", {
    Name = "狮鹫链鳞中铠",
    Families = ["gryphon"],
    Class = "medium",
    Armor = 75,
    MinTier = 3,
    Value = 1350,
    SpearDamageMult = 0.85,
    Icon = "mounts/armor/pale_marmor_gryphon_mail_barding.png",
    Description = "以细密精钢锁链与钢鳞编缀的 3 阶狮鹫胸颈护甲，兼顾机动滞空与防矛护翼。",
    TraitText = ["挡矛：冲锋或俯冲时被矛墙或迎刺命中的直接伤害 −15%"]
});

FC.registerWingArmor("gryphon_plate_barding", {
    Name = "纹章板甲狮鹫铠",
    Families = ["gryphon"],
    Class = "heavy",
    Armor = 115,
    MinTier = 4,
    BlocksSpears = true,
    ChargeRange = -1,
    Value = 2800,
    Icon = "mounts/armor/pale_marmor_gryphon_plate_barding.png",
    Description = "北方名门专为 4 阶皇家狮鹫锻造的翼切重板铠，厚实胸甲绘有家族纹章，可迎着密集矛林强行俯冲。",
    TraitText = ["挡矛：冲锋或俯冲时被矛墙或迎刺命中的直接伤害 −25%"]
});

FC.registerWingArmor("blessed_gryphon_barding", {
    Name = "祝圣狮鹫铠",
    Families = ["gryphon"],
    Class = "heavy",
    Armor = 120,
    MinTier = 4,
    Consecrated = true,
    BlocksSpears = true,
    ChargeRange = -1,
    Value = 3100,
    Icon = "mounts/armor/pale_marmor_blessed_gryphon_barding.png",
    Description = "净世圣廷主祭坛祝圣的白金绯绶重型狮鹫铠，圣徽熠熠生辉，亡灵坐骑不可近身，可在古堡 4 级魂炉堕圣重铸。",
    TraitText = [
        "圣徽护佑：鞍甲有效时骑手决心 +10",
        "挡矛：冲锋或俯冲时被矛墙或迎刺命中的直接伤害 −25%",
        "圣教祝圣：亡灵坐骑不可披挂（古堡 4 级魂炉可堕圣重铸为「冥铁狮鹫铠」）"
    ]
});

FC.registerWingArmor("nether_gryphon_barding", {
    Name = "冥铁狮鹫铠",
    Families = ["gryphon"],
    Class = "heavy",
    Armor = 115,
    MinTier = 4,
    UndeadOnly = true,
    BoneRepair = true,
    BlocksSpears = true,
    ChargeRange = -1,
    Value = 1950,
    Icon = "mounts/armor/pale_marmor_nether_gryphon_barding.png",
    Description = "由祝圣狮鹫铠在 4 级魂炉寒焰中堕圣重铸、或以冥铁骨板直接锻打而成的 4 阶冥骸狮鹫重铠。",
    TraitText = [
        "挡矛：冲锋或俯冲时被矛墙或迎刺命中的直接伤害 −25%",
        "骨修：装在亡灵坐骑上时由每日防腐顺带修复，不耗工具"
    ]
});

// ───────────────────────── 5. Sanctum Gryphon & Blessed Gryphon Barding Combat Specials ─────────────────────────
mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.onUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        local state = this.getRide();
        if (state == null)
            return;
        local activeArmor = M.getActiveArmor(state);
        if (activeArmor != null && activeArmor.ID == "blessed_gryphon_barding")
            _properties.Bravery += 10;
    };

    q.onTurnStart = @(__original) function()
    {
        __original();
        local state = this.getRide();
        if (state == null || !state.Riding || state.Mount == null || state.Mount.ID != "sanctum_gryphon")
            return;
        local rider = FC.unwrap(this.getRider());
        if (rider == null || !rider.isAlive() || rider.isDying() || !rider.isPlacedOnMap())
            return;
        local pick = MC.findHighestCleanseDebuff(rider);
        if (pick != null)
        {
            local removed = MC.cleanseOneDebuff(rider, pick);
            if (removed != null && !rider.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(rider) + " 的圣廷狮鹫涤净了自身的【" + removed + "】");
        }
    };
});

M.on("charge.end", function( _context )
{
    local charge = _context != null && ("Charge" in _context) ? _context.Charge : null;
    if (charge == null || charge.State == null || charge.Repelled || charge.Ram == null)
        return;
    if (!("PaleFlightMode" in charge) || charge.PaleFlightMode != "dive")
        return;
    if (charge.State.Mount.ID != "sanctum_gryphon")
        return;
    local rider = FC.unwrap(charge.Rider);
    if (rider == null || !rider.isAlive() || rider.isDying() || !rider.isPlacedOnMap())
        return;
    local landing = rider.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!landing.hasNextTile(i))
            continue;
        local next = landing.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        local enemy = next.getEntity();
        if (enemy != null && enemy.isAlive() && !enemy.isDying() && !enemy.isAlliedWith(rider) && MC.isUndeadEntity(enemy))
        {
            MC.applyMountStatus(enemy, "mount_holy_charge");
            try
            {
                local eff = enemy.getSkills().getSkillByID("effects.pale_mounted_status");
                if (eff != null && ("RangedSkill" in eff.m))
                    eff.m.RangedSkill = -10;
            }
            catch (eEff) {}
        }
    }
});

// Block Reforged's ai_rf_attack_lunge on ALL mounted actors (§5.3: prevents lunge conflict & EngageMelee *= 0.1 decay).
if (::Hooks.hasMod("mod_reforged"))
{
    local aiFiles = ::IO.enumerateFiles("scripts/ai/tactical/behaviors");
    if (aiFiles != null && aiFiles.find("scripts/ai/tactical/behaviors/ai_rf_attack_lunge") != null)
    {
        mod.hook("scripts/ai/tactical/behaviors/ai_rf_attack_lunge", function(q)
        {
            q.onEvaluate = @(__original) function( _entity )
            {
                if (M.isMounted(_entity))
                    return ::Const.AI.Behavior.Score.Zero;
                return __original(_entity);
            };
        });
    }
}

// ───────────────────────── 6. P4-2 Noble Air Cavalry & WildGryphon Entities (§5.1, §6.1, §6.3) ─────────────────────────
FC.registerEntity("NoblePegasusScout", "贵族飞马斥候", "贵族飞马斥候", "rf_squire_orientation", ::Const.FactionType.NobleHouse, {
    Unit = {
        ID = "Unit.Pale.NoblePegasusScout",
        Troop = "NoblePegasusScout",
        Figure = "figure_noble_01"
    },
    Strength = 48,
    Cost = 48,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/noble_pegasus_scout",
    Variant = 1,
    NameList = FC.resolveNameList(["CharacterNames"], ["罗兰", "康拉德", "齐格弗里德", "贝尔特兰", "洛萨", "亨利希", "阿尔伯特", "雷诺"]),
    TitleList = null
}, {
    XP = 320,
    ActionPoints = 9,
    Hitpoints = 80,
    Bravery = 65,
    Stamina = 115,
    MeleeSkill = 76,
    RangedSkill = 68,
    MeleeDefense = 12,
    RangedDefense = 8,
    Initiative = 115,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("NoblePegasusKnight", "贵族飞马骑士", "贵族飞马骑士", "knight_orientation", ::Const.FactionType.NobleHouse, {
    Unit = {
        ID = "Unit.Pale.NoblePegasusKnight",
        Troop = "NoblePegasusKnight",
        Figure = "figure_noble_02"
    },
    Strength = 76,
    Cost = 76,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/noble_pegasus_knight",
    Variant = 1,
    NameList = FC.resolveNameList(["KnightNames"], ["兰斯洛", "高文", "加拉哈德", "特里斯坦", "鲍斯", "珀西瓦尔", "戈弗雷", "坦格雷德"]),
    TitleList = ("KnightTitles" in ::Const.Strings) ? ::Const.Strings.KnightTitles : null
}, {
    XP = 440,
    ActionPoints = 9,
    Hitpoints = 100,
    Bravery = 80,
    Stamina = 130,
    MeleeSkill = 82,
    RangedSkill = 50,
    MeleeDefense = 18,
    RangedDefense = 8,
    Initiative = 110,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("NobleGryphonKnight", "皇家狮鹫骑士", "皇家狮鹫骑士", "knight_orientation", ::Const.FactionType.NobleHouse, {
    Unit = {
        ID = "Unit.Pale.NobleGryphonKnight",
        Troop = "NobleGryphonKnight",
        Figure = "figure_gryphon"
    },
    Strength = 96,
    Cost = 96,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/noble_gryphon_knight",
    Variant = 1,
    NameList = FC.resolveNameList(["KnightNames", "RF_KnightAnointedNames"], ["瓦尔德玛", "莱因哈特", "西吉斯蒙德", "奥托", "弗里德里希", "卡尔", "博希蒙德", "雷蒙德"]),
    TitleList = ("KnightTitles" in ::Const.Strings) ? ::Const.Strings.KnightTitles : null
}, {
    XP = 600,
    ActionPoints = 9,
    Hitpoints = 135,
    Bravery = 92,
    Stamina = 145,
    MeleeSkill = 90,
    RangedSkill = 55,
    MeleeDefense = 24,
    RangedDefense = 10,
    Initiative = 105,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 18
}, false);

FC.registerEntity("WildGryphon", "荒野狮鹫", "荒野狮鹫", "wild_gryphon_orientation", ::Const.FactionType.Beasts, {
    Unit = {
        ID = "Unit.Pale.WildGryphon",
        Troop = "WildGryphon",
        Figure = "figure_gryphon"
    },
    Strength = 80,
    Cost = 78,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/wild_gryphon",
    Variant = 1,
    NameList = FC.resolveNameList(["UnholdNames", "PH_GiantNames"], ["金鬃风暴王", "裂岳铁爪", "雪峰霸主", "雷翼狮皇", "碎甲银喙", "天穹撕裂者", "苍山古兽", "怒风王狮"]),
    TitleList = null
}, {
    XP = 600,
    ActionPoints = 9,
    Hitpoints = 600,
    Bravery = 85,
    Stamina = 170,
    MeleeSkill = 78,
    RangedSkill = 0,
    MeleeDefense = 16,
    RangedDefense = 8,
    Initiative = 120,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [160, 120],
    FatigueRecoveryRate = 26
}, true);

FC.queueDynamicUnit({ ID = "Unit.Pale.NoblePegasusScout", Troop = "NoblePegasusScout", Figure = "figure_noble_01", StartingResourceMin = 200 });
FC.queueDynamicUnit({ ID = "Unit.Pale.NoblePegasusKnight", Troop = "NoblePegasusKnight", Figure = "figure_noble_02", StartingResourceMin = 260 });
FC.queueDynamicUnit({ ID = "Unit.Pale.NobleGryphonKnight", Troop = "NobleGryphonKnight", Figure = "figure_gryphon", StartingResourceMin = 350 });
FC.queueDynamicUnit({ ID = "Unit.Pale.WildGryphon", Troop = "WildGryphon", Figure = "figure_gryphon" });

FC.queueDynamicBlock({
    ID = "UnitBlock.Pale.WildGryphons",
    DynamicDefs = { Units = [{ BaseID = "Unit.Pale.WildGryphon" }] }
});
FC.queueDynamicParty({
    ID = "WildGryphons",
    HardMin = 1,
    HardMax = 20,
    DefaultFigure = "figure_gryphon",
    DynamicDefs = { UnitBlocks = [{ BaseID = "UnitBlock.Pale.WildGryphons" }] }
});

// ───────────────────────── 7. Sanctum Grandmaster Valerian Reassignment & HQ Dual First-Clear Guarantee (§3.4 & §5.1) ─────────────────────────
// Valerian rides sanctum_gryphon + blessed_gryphon_barding when PaleFlight_Enabled == true (falls back to unicorn + blessed_barding when false).
// HQUnicornFlag (1 Unicorn per campaign on first Crusader HQ conquest) is 100% preserved alongside HQSancGryphonFlag!
E.HQSancGryphonFlag <- "PaleMount.HQSanctumGryphonAwarded";
E.GrandmasterMount <- "sanctum_gryphon";

E.registerUnit({
    Key = "pale_crusader_boss_grandmaster",
    BaseScript = E.GrandmasterScript,
    Faction = "crusader",
    Normal = 100,
    Champ = 100,
    BaseMounts = ["sanctum_gryphon"],
    UpgradeChance = 0,
    MaxTier = 4,
    PerkCountNormal = 4,
    PerkCountChamp = 4,
    Armor = "blessed_gryphon_barding",
    Fixed = true
});

E.isHQSancGryphonAwarded <- function()
{
    if (!("World" in ::getroottable()) || ::World == null || !("Flags" in ::World) || ::World.Flags == null)
        return false;
    return this.readFlagInt(::World.Flags, this.HQSancGryphonFlag, 0) != 0;
};

E.awardHQSancGryphon <- function( _lootTable = null )
{
    if (!F.isEnabled() || this.isHQSancGryphonAwarded())
        return null;
    if (!("sanctum_gryphon" in M.Mounts))
        return null;
    local rec = M.newRecord("sanctum_gryphon", { Source = "hq_reward", FactoryGiven = true });
    if ("blessed_gryphon_barding" in M.Armors && M.checkArmor("sanctum_gryphon", "blessed_gryphon_barding") == null)
    {
        local armorRec = M.newArmorRecord("blessed_gryphon_barding", { Source = "hq_reward" });
        if (M.putArmor(rec, armorRec))
            rec.FactoryArmorUID <- armorRec.UID;
    }

    if ("World" in ::getroottable() && ::World != null && "Flags" in ::World && ::World.Flags != null)
        ::World.Flags.set(this.HQSancGryphonFlag, 1);

    local hasStashSpace = false;
    try
    {
        if ("Assets" in ::World && ::World.Assets != null && ::World.Assets.getStash() != null)
            hasStashSpace = ::World.Assets.getStash().hasEmptySlot();
    }
    catch (e) { hasStashSpace = false; }

    if (_lootTable != null && hasStashSpace)
    {
        _lootTable.push(M.makeMountItem(rec));
        return { Record = rec, Delivery = "loot" };
    }
    local storedDirect = M.storeRecord(rec, false);
    return { Record = rec, Delivery = storedDirect ? "stash" : "pending" };
};

mod.hook("scripts/entity/tactical/humans/boss/pale_crusader_boss_grandmaster", function(q)
{
    q.create = @(__original) function()
    {
        __original();
        local gmMount = F.isEnabled() ? "sanctum_gryphon" : "unicorn";
        E.registerCandidate(this, "pale_crusader_boss_grandmaster", gmMount);
    };
});

mod.hook("scripts/entity/world/locations/legendary/pale_crusader_hq_location", function(q)
{
    q.onDropLootForPlayer = @(__original) function( _lootTable )
    {
        __original(_lootTable);
        E.awardHQSancGryphon(_lootTable);
    };
});

M.on("settle.before", function( _context )
{
    if (_context == null || !("Entry" in _context) || _context.Entry == null)
        return;
    local entry = _context.Entry;
    if (entry.Side != "enemy" || entry.Record == null || entry.Record.Mount != "sanctum_gryphon")
        return;

    // Suppress generic capture / separate barding drop so Sanctum Gryphon never double-drops.
    _context.Outcome.Result = "none";
    _context.Outcome.DropArmor = false;

    if (_context.Victory && E.isLootAllowedInCurrentBattle())
    {
        if (!E.isHQSancGryphonAwarded())
            E.awardHQSancGryphon(null);
        if (!E.isHQUnicornAwarded())
            E.awardHQUnicorn(null);
    }
});

M.on("rider.dismounted", function( _context )
{
    if (_context == null || _context.State == null || _context.State.Mount == null)
        return;
    if (_context.State.Mount.ID == "sanctum_gryphon" && _context.Reason == "destroyed")
    {
        _context.State.NoCorpseDecal <- true;
        M.log(_context.Actor, "的圣廷狮鹫振翼化作圣火退回高坛，未留尸骸");
    }
});
