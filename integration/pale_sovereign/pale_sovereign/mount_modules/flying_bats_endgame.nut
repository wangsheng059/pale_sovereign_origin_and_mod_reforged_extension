// Pale Sovereign Flight System P4-3 & Consolidated Economy / Mixed-Pool / Saddling Module 4:
// Giant Bat Family & 3 Mounts, 2 Bat Wing Bardings, Goblin Bat Riders & Frost Raven / Vampiric Bat / Barrow Crows Entities,
// Town Shop Wing Bardings, Workshop & Soul Furnace L2-L4 Flight Recipes + Wreck Repair + Blessed Gryphon Barding Desecration,
// Soul Furnace L2 Barrow Crows Crafting, §3.4 4-Way Flight Bone-Binding, Coffin FamilyRules, Pet 95+ 1:1 Saddling Rules & Fees,
// and 5 (§5.1) + 16 (§5.3) Existing Mod Enemy Mixed-Pool (35% Flying / 65% Ground) Configurations + Runtime Toggle Guard.
// Open to ALL campaign origins where applicable: never gate universal catalog/enemy/pet logic behind ::PaleSovereign.isActive().
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local FC = S.FlightContent;
local MC = M.Content;
local E = M.Enemies;
local P = M.Pets;
local mod = S.Mod;

// ───────────────────────── 1. Giant Bat Family, 3 Mounts & 2 Bat Wing Bardings (§3.2–§3.3) ─────────────────────────
M.registerFamily("giant_bat", {
    Name = "巨蝠",
    IsFlying = true,
    SizeClass = 5,
    Reach = 0,
    Share = 18,
    Initiative = 45,
    Light = "always",
    LimitWeight = true,
    Jolt = -20,
    MountFatMax = 76,
    MountFatRec = 14,
    Remains = 1,
    Charge = {
        AP = 5,
        Fatigue = 22,
        Ram = [0, 0, 3, 6, 9],
        Max = 3,
        Turn = "any"
    }
});
F.registerFlyingFamily("giant_bat", {
    Size = 5,
    MountFatMax = 76,
    MountFatRec = 14,
    GroundedRamMult = 0.65,
    DiveRamMult = 1.00,
    NightHoverDiscount = 3
});

FC.registerFlyingMount("cave_bat", {
    Name = "暗洞巨蝠",
    Family = "giant_bat",
    Tier = 1,
    Undead = false,
    Durability = 28,
    Value = 550,
    SizeClass = 5,
    Icon = "mounts/pale_mount_cave_bat_70x70.png",
    Description = "地精自幽深钟乳石窟捕获驯养的轻巧夜蝠，虽骨脆皮薄，却在黑夜中耳目通明、滞空不倦。",
    TraitText = [
        "夜视：骑手免疫夜战视野与远程命中惩罚",
        "夜行轻翼：夜战每回合滞空疲劳消耗 −3（最低 0）"
    ]
}, ["灰褐岩蝠", "炭黑洞蝠", "苍灰苔蝠", "棕斑耳蝠"]);

FC.registerFlyingMount("sky_hunter_bat", {
    Name = "猎空巨蝠",
    Family = "giant_bat",
    Tier = 2,
    Undead = false,
    Durability = 40,
    Value = 1050,
    SizeClass = 5,
    Icon = "mounts/pale_mount_sky_hunter_bat_70x70.png",
    Description = "翼钩锋利、听觉敏锐的精锐猎蝠，极擅在夜幕高空紧咬并截杀盘旋的敌方飞兽。",
    TraitText = [
        "夜视：骑手免疫夜战视野与远程命中惩罚",
        "夜行轻翼：夜战每回合滞空疲劳消耗 −3（最低 0）",
        "猎空扑翼：空对空近战攻击命中 +5"
    ]
}, ["深紫夜蝠", "玄黑猎蝠", "赤耳灰蝠", "霜纹暗蝠"]);

FC.registerFlyingMount("vampiric_bat_mount", {
    Name = "血翼巨蝠",
    Family = "giant_bat",
    Tier = 2,
    Undead = true,
    Durability = 34,
    Value = 1450,
    SizeClass = 5,
    SkeletalPiercingResist = true,
    Icon = "mounts/pale_mount_vampiric_bat_mount_70x70.png",
    Description = "浸染古墓死灵学者嗜血咒力的亡灵巨蝠，枯骨翼膜间暗红血雾缭绕，俯冲撕咬猎物时可将鲜血精气反哺骑手。",
    TraitText = [
        "枯骨：坐骑承担的近战穿刺伤害 −50%、远程穿刺伤害 −66%",
        "夜视：骑手免疫夜战视野与远程命中惩罚",
        "夜行轻翼：夜战每回合滞空疲劳消耗 −3（最低 0）",
        "嗜血反哺：空中俯冲武器命中目标时为骑手恢复 10 点生命值"
    ]
}, ["暗红血膜", "苍骨紫翼", "焦黑赤脉", "墓白霜膜"]);

FC.registerWingArmor("bat_leather_harness", {
    Name = "蝠翼皮套鞍",
    Families = ["giant_bat"],
    Class = "light",
    Armor = 30,
    MinTier = 1,
    Value = 260,
    Icon = "mounts/armor/pale_marmor_bat_leather_harness.png",
    Description = "贴合巨蝠纤薄胸背的软革绑带轻鞍，毫不妨碍夜间声呐与高空急转。",
    TraitText = []
});

FC.registerWingArmor("bone_bat_harness", {
    Name = "骨片蝠鞍",
    Families = ["giant_bat"],
    Class = "light",
    Armor = 35,
    MinTier = 2,
    UndeadOnly = true,
    BoneRepair = true,
    Value = 450,
    Icon = "mounts/armor/pale_marmor_bone_bat_harness.png",
    Description = "以细薄肋骨片与黑筋编缀的血翼巨蝠专用轻甲，不增滞空负担且享每日防腐骨修。",
    TraitText = ["骨修：装在亡灵坐骑上时由每日防腐顺带修复，不耗工具"]
});

// Giant Bat combat specials: Night-vision immunity, sky_hunter_bat +5 air-to-air melee hit, vampiric_bat_mount +10 HP dive heal.
mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.onUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        local state = this.getRide();
        if (state != null && state.Riding && state.Family != null && state.Family.ID == "giant_bat")
            _properties.IsAffectedByNight = false;
    };
});

mod.hook("scripts/skills/skill_container", function(q)
{
    q.buildPropertiesForUse = @(__original) function( _caller, _targetEntity )
    {
        local props = __original(_caller, _targetEntity);
        if (_caller != null && _targetEntity != null && _caller.isAttack() && !_caller.isRanged())
        {
            local actor = FC.unwrap(this.getActor());
            local st = M.getState(actor);
            if (st != null && st.Riding && st.Mount != null && st.Mount.ID == "sky_hunter_bat"
                && F.isAirborne(actor) && F.isAirborne(_targetEntity))
            {
                M.addHitChance(props, 5, false);
            }
        }
        return props;
    };
});

M.on("charge.hit", function( _context )
{
    local charge = _context != null && ("Charge" in _context) ? _context.Charge : null;
    if (!M.isDiveCharge(charge) || charge.State == null)
        return;
    if (charge.State.Mount.ID != "vampiric_bat_mount")
        return;
    local rider = FC.unwrap(charge.Rider);
    if (rider != null && rider.isAlive() && !rider.isDying() && rider.getHitpoints() < rider.getHitpointsMax())
    {
        local before = rider.getHitpoints();
        rider.setHitpoints(::Math.min(rider.getHitpointsMax(), before + 10));
        local healed = rider.getHitpoints() - before;
        if (healed > 0)
            M.log(rider, "的血翼巨蝠汲取鲜血反哺，恢复 [b]" + healed + "[/b] 点生命");
    }
});

// ───────────────────────── 2. P4-3 Tactical Entities (§5.1, §6.1, §6.3) ─────────────────────────
FC.registerEntity("GoblinBatRider", "地精暗洞蝠骑手", "地精暗洞蝠骑手", "goblin_05_orientation", ::Const.FactionType.Goblins, {
    Unit = {
        ID = "Unit.Pale.GoblinBatRider",
        Troop = "GoblinBatRider",
        Figure = "figure_goblin_05"
    },
    Strength = 36,
    Cost = 36,
    Row = 2,
    Script = "scripts/entity/tactical/enemies/goblin_bat_rider",
    Variant = 1,
    NameList = FC.resolveNameList(["GoblinNames"], ["斯克里奇", "兹尼克", "格里兹", "斯纳格", "尼克斯", "克里克", "扎克斯", "瑞兹"]),
    TitleList = null
}, {
    XP = 230,
    ActionPoints = 9,
    Hitpoints = 40,
    Bravery = 45,
    Stamina = 105,
    MeleeSkill = 60,
    RangedSkill = 70,
    MeleeDefense = 12,
    RangedDefense = 12,
    Initiative = 125,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("GoblinSkyHunter", "地精猎空蝠骑", "地精猎空蝠骑", "goblin_05_orientation", ::Const.FactionType.Goblins, {
    Unit = {
        ID = "Unit.Pale.GoblinSkyHunter",
        Troop = "GoblinSkyHunter",
        Figure = "figure_goblin_05"
    },
    Strength = 48,
    Cost = 48,
    Row = 1,
    Script = "scripts/entity/tactical/enemies/goblin_sky_hunter",
    Variant = 1,
    NameList = FC.resolveNameList(["GoblinNames"], ["斯卡尔", "维兹克", "格纳什", "斯利克", "克鲁克斯", "兹拉特", "尼兹", "拉克斯"]),
    TitleList = null
}, {
    XP = 310,
    ActionPoints = 9,
    Hitpoints = 45,
    Bravery = 55,
    Stamina = 115,
    MeleeSkill = 72,
    RangedSkill = 74,
    MeleeDefense = 16,
    RangedDefense = 16,
    Initiative = 132,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 15
}, false);

FC.registerEntity("VampiricBat", "吸血巨蝠", "吸血巨蝠", "vampiric_bat_orientation", ::Const.FactionType.Undead, {
    Unit = {
        ID = "Unit.Pale.VampiricBat",
        Troop = "VampiricBat",
        Figure = "figure_vampiric_bat"
    },
    Strength = 18,
    Cost = 22,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/vampiric_bat",
    Variant = 1,
    NameList = FC.resolveNameList(["VampireNames", "RF_VampireLordNames"], ["弗拉德", "沃尔克", "马库斯", "德拉甘", "卡斯帕", "莫洛克", "夜翼伯爵", "猩红之渴"]),
    TitleList = null
}, {
    XP = 180,
    ActionPoints = 10,
    Hitpoints = 95,
    Bravery = 999,
    Stamina = 130,
    MeleeSkill = 66,
    RangedSkill = 0,
    MeleeDefense = 18,
    RangedDefense = 15,
    Initiative = 145,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 22
}, true);

FC.registerEntity("RFDraugrFrostRaven", "霜翼渡鸦", "霜翼渡鸦", "rf_draugr_frost_raven_orientation", ::Const.FactionType.Undead, {
    Unit = {
        ID = "Unit.Pale.RFDraugrFrostRaven",
        Troop = "RFDraugrFrostRaven",
        Figure = "figure_frost_raven"
    },
    Strength = 17,
    Cost = 22,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/rf_draugr_frost_raven",
    Variant = 0,
    NameList = null,
    TitleList = null
}, {
    XP = 175,
    ActionPoints = 10,
    Hitpoints = 120,
    Bravery = 999,
    Stamina = 120,
    MeleeSkill = 64,
    RangedSkill = 0,
    MeleeDefense = 16,
    RangedDefense = 16,
    Initiative = 140,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [25, 20],
    FatigueRecoveryRate = 20
}, true);

FC.registerEntity("PaleBarrowCrows", "荒坟鸦群", "荒坟鸦群", "pale_barrow_crows_orientation", ::Const.FactionType.Undead, {
    Unit = {
        ID = "Unit.Pale.PaleBarrowCrows",
        Troop = "PaleBarrowCrows",
        Figure = "figure_barrow_crows"
    },
    Strength = 15,
    Cost = 20,
    Row = 0,
    Script = "scripts/entity/tactical/enemies/pale_barrow_crows",
    Variant = 0,
    NameList = null,
    TitleList = null
}, {
    XP = 150,
    ActionPoints = 10,
    Hitpoints = 115,
    Bravery = 999,
    Stamina = 120,
    MeleeSkill = 60,
    RangedSkill = 0,
    MeleeDefense = 18,
    RangedDefense = 18,
    Initiative = 138,
    FatigueEffectMult = 1.0,
    MoraleEffectMult = 1.0,
    Armor = [0, 0],
    FatigueRecoveryRate = 20
}, true);

FC.queueDynamicUnit({ ID = "Unit.Pale.GoblinBatRider", Troop = "GoblinBatRider", Figure = "figure_goblin_05", StartingResourceMin = 150 });
FC.queueDynamicUnit({ ID = "Unit.Pale.GoblinSkyHunter", Troop = "GoblinSkyHunter", Figure = "figure_goblin_05", StartingResourceMin = 220 });
FC.queueDynamicUnit({ ID = "Unit.Pale.VampiricBat", Troop = "VampiricBat", Figure = "figure_vampiric_bat" });
FC.queueDynamicUnit({ ID = "Unit.Pale.RFDraugrFrostRaven", Troop = "RFDraugrFrostRaven", Figure = "figure_frost_raven" });
FC.queueDynamicUnit({ ID = "Unit.Pale.PaleBarrowCrows", Troop = "PaleBarrowCrows", Figure = "figure_barrow_crows" });

// ───────────────────────── 3. Materials, Town Shops, Workshop & Soul Furnace L2-L4 Economy (§3.3–§3.4) ─────────────────────────
local flightMaterialDefs = [
    ["wyvern_scales",           "misc/wyvern_scales_item",           "misc.wyvern_scales",           "飞龙鳞片"],
    ["wyvern_venom_gland",      "misc/wyvern_venom_gland_item",      "misc.wyvern_venom_gland",      "飞龙毒腺"],
    ["gryphon_feathers",        "misc/gryphon_feathers_item",        "misc.gryphon_feathers",        "狮鹫羽翼"],
    ["gryphon_talons",          "misc/gryphon_talons_item",          "misc.gryphon_talons",          "狮鹫利爪"],
    ["frost_eagle_plumes",      "misc/frost_eagle_plumes_item",      "misc.frost_eagle_plumes",      "寒岭霜羽"],
    ["eagle_feathers",          "misc/eagle_feathers_item",          "misc.eagle_feathers",          "巨鹰羽毛"],
    ["gargoyle_obsidian",       "misc/gargoyle_obsidian_item",       "misc.gargoyle_obsidian",       "石像鬼黑曜石"],
    ["ash_vulture_feathers",    "misc/ash_vulture_feathers_item",    "misc.ash_vulture_feathers",    "灰烬黑羽"],
    ["vampiric_bat_membrane",   "misc/vampiric_bat_membrane_item",   "misc.vampiric_bat_membrane",   "血蝠翼膜"],
    ["frost_raven_feathers",    "misc/frost_raven_feathers_item",    "misc.frost_raven_feathers",    "寒鸦霜羽"],
    ["flamewing_wyvern_remains","misc/flamewing_wyvern_remains_item","misc.flamewing_wyvern_remains","炎翼龙骸"]
];

foreach (md in flightMaterialDefs)
{
    MC.ItemScripts[md[0]] <- "scripts/items/" + md[1];
    MC.ItemRelPaths[md[0]] <- md[1];
    MC.ItemNames[md[0]] <- md[3];
}

local origItemMatchesKey = MC.itemMatchesKey;
MC.itemMatchesKey = function( _item, _key )
{
    if (origItemMatchesKey.call(this, _item, _key))
        return true;
    if (_item == null)
        return false;
    local id = "";
    try { id = _item.getID(); } catch (e) { id = ""; }
    foreach (md in flightMaterialDefs)
        if (_key == md[0])
            return id == md[2];
    return false;
};

// All 15 living flying mounts in MC.BoneBindMap (§3.4).
local flightBoneBindPairs = {
    cave_bat          = "vampiric_bat_mount",
    sky_hunter_bat    = "vampiric_bat_mount",
    desert_eagle      = "undead_eagle",
    tamed_eagle       = "undead_eagle",
    frost_eagle_mount = "undead_eagle",
    golden_eagle      = "bone_eagle",
    carrion_vulture   = "ash_vulture",
    pegasus           = "undead_pegasus",
    royal_pegasus     = "bone_pegasus",
    sanctum_pegasus   = "bone_pegasus",
    wyvern_young      = "undead_wyvern_young",
    wyvern_tamed      = "undead_wyvern",
    tamed_gryphon     = "undead_gryphon",
    royal_gryphon     = "dread_gryphon",
    sanctum_gryphon   = "dread_gryphon"
};
foreach (liveID, undeadID in flightBoneBindPairs)
    MC.BoneBindMap[liveID] <- undeadID;

// Town Armorsmith wing barding spawns (§3.3: carrion_vulture, nether_bone_wyvern, nether_wyvern_barding,
// nether_gryphon_barding, blessed_gryphon_barding NEVER appear in shops!).
local origPopulateShop = MC.populateShopBuilding;
MC.populateShopBuilding = function( _building, _stash )
{
    local added = origPopulateShop.call(this, _building, _stash);
    if (!F.isEnabled() || _building == null || _stash == null)
        return added;
    local bid = "";
    try { bid = _building.getID(); } catch (e0) { bid = ""; }
    if (bid != "building.armorsmith" && bid != "building.armorsmith_oriental")
        return added;

    local settlement = null;
    try { settlement = _building.getSettlement(); } catch (e1) { settlement = null; }
    local size = 1, isMilitary = false, isSouthern = (bid == "building.armorsmith_oriental");
    if (settlement != null)
    {
        try { size = settlement.getSize(); } catch (e2) {}
        try { isMilitary = settlement.isMilitary(); } catch (e3) {}
        if (!isSouthern)
            try { isSouthern = settlement.isSouthern(); } catch (e4) {}
    }

    local more = 0;
    if (isSouthern)
    {
        if (this.tryAddShopArmor(_stash, "feathered_caparison", 40)) ++more;
        if (size >= 2 && this.tryAddShopArmor(_stash, "raptor_scale_barding", 35)) ++more;
    }
    else
    {
        if (size >= 2 && this.tryAddShopArmor(_stash, "feathered_caparison", 35)) ++more;
        if ((size >= 3 || isMilitary) && this.tryAddShopArmor(_stash, "gryphon_mail_barding", 28)) ++more;
        if (size >= 3 && isMilitary && this.tryAddShopArmor(_stash, "gryphon_plate_barding", 12)) ++more;
    }
    if (more > 0)
        try { _stash.sort(); } catch (e5) {}
    return added + more;
};

// Camp Workshop immediate wing-barding recipes (§3.3).
foreach (waRec in [
    { ID = "bat_leather_harness",  Reserve = 2, Money = 260, Items = [], RequireOath = false },
    { ID = "wyvern_hide_saddle",   Reserve = 2, Money = 350, Items = [["wyvern_scales", 1]], RequireOath = false },
    { ID = "crude_wyvern_barding", Reserve = 4, Money = 700, Items = [["wyvern_scales", 2]], RequireOath = false }
])
{
    MC.WorkshopArmorRecipes.push(waRec);
}

// Castle Soul Furnace L2-L4 flight mount & wing-barding recipes (§3.3 & §3.4 exact prices; 50% ceil wreck repair auto-derived!).
foreach (frRec in [
    // Soul Furnace Level 2
    { Key = "vampiric_bat_mount",   Kind = "mount", Output = "vampiric_bat_mount",   MinCastle = 2, ReqMount = null, Reserve = 10, Money = 2300, Items = [["vampiric_bat_membrane", 2]] },
    { Key = "undead_eagle",         Kind = "mount", Output = "undead_eagle",         MinCastle = 2, ReqMount = null, Reserve = 10, Money = 2400, Items = [["eagle_feathers", 2]] },
    { Key = "undead_pegasus",       Kind = "mount", Output = "undead_pegasus",       MinCastle = 2, ReqMount = null, Reserve = 12, Money = 2850, Items = [["pale_jade", 1]] },
    { Key = "undead_wyvern_young",  Kind = "mount", Output = "undead_wyvern_young",  MinCastle = 2, ReqMount = null, Reserve = 12, Money = 2750, Items = [["wyvern_scales", 2], ["pale_jade", 1]] },
    { Key = "bone_bat_harness",     Kind = "armor", Output = "bone_bat_harness",     MinCastle = 2, ReqMount = null, Reserve = 4,  Money = 450,  Items = [] },
    { Key = "bone_wyvern_barding",  Kind = "armor", Output = "bone_wyvern_barding",  MinCastle = 2, ReqMount = null, Reserve = 8,  Money = 1100, Items = [["wyvern_scales", 2]] },

    // Soul Furnace Level 3
    { Key = "ash_vulture",          Kind = "mount", Output = "ash_vulture",          MinCastle = 3, ReqMount = null, Reserve = 12, Money = 3500, Items = [["ash_vulture_feathers", 2], ["pale_jade", 1]] },
    { Key = "bone_eagle",           Kind = "mount", Output = "bone_eagle",           MinCastle = 3, ReqMount = null, Reserve = 14, Money = 3750, Items = [["eagle_feathers", 2], ["pale_jade", 1]] },
    { Key = "bone_eagle_upgrade",   Kind = "mount", Output = "bone_eagle",           MinCastle = 3, ReqMount = "undead_eagle", IsUpgrade = true, Reserve = 8, Money = 2450, Items = [["pale_jade", 1]] },
    { Key = "bone_pegasus",         Kind = "mount", Output = "bone_pegasus",         MinCastle = 3, ReqMount = null, Reserve = 14, Money = 4150, Items = [["pale_jade", 2]] },
    { Key = "bone_pegasus_upgrade", Kind = "mount", Output = "bone_pegasus",         MinCastle = 3, ReqMount = "undead_pegasus", IsUpgrade = true, Reserve = 8, Money = 2600, Items = [["pale_jade", 1]] },
    { Key = "undead_wyvern",        Kind = "mount", Output = "undead_wyvern",        MinCastle = 3, ReqMount = null, Reserve = 16, Money = 4400, Items = [["wyvern_scales", 3], ["pale_jade", 2]] },
    { Key = "undead_wyvern_upgrade",Kind = "mount", Output = "undead_wyvern",        MinCastle = 3, ReqMount = "undead_wyvern_young", IsUpgrade = true, Reserve = 10, Money = 2850, Items = [["pale_jade", 1]] },
    { Key = "undead_gryphon",       Kind = "mount", Output = "undead_gryphon",       MinCastle = 3, ReqMount = null, Reserve = 16, Money = 4550, Items = [["gryphon_feathers", 3], ["pale_jade", 2]] },

    // Soul Furnace Level 4 (T3->T4->T5 full chain + direct craft; wreck repair is exempt from prereq mounts & flamewing remains!)
    { Key = "dread_gryphon",             Kind = "mount", Output = "dread_gryphon",          MinCastle = 4, ReqMount = "undead_gryphon", Reserve = 24, Money = 7200, Items = [["pale_jade", 3]] },
    { Key = "nether_bone_wyvern",        Kind = "mount", Output = "nether_bone_wyvern",     MinCastle = 4, ReqMount = null, Reserve = 28, Money = 8250, Items = [["pale_jade", 4], ["flamewing_wyvern_remains", 1]] },
    { Key = "nether_bone_wyvern_upgrade",Kind = "mount", Output = "nether_bone_wyvern",     MinCastle = 4, ReqMount = "undead_wyvern", IsUpgrade = true, Reserve = 24, Money = 7200, Items = [["pale_jade", 3]] },
    { Key = "bone_dragon_upgrade",       Kind = "mount", Output = "bone_dragon",            MinCastle = 4, ReqAscended = true, ReqMount = "nether_bone_wyvern", ReqMountCount = 2, IsUpgrade = true, Reserve = 24, Money = 6000, Items = [["pale_jade", 4]] },
    { Key = "nether_gryphon_barding",    Kind = "armor", Output = "nether_gryphon_barding", MinCastle = 4, ReqMount = null, Reserve = 12, Money = 1950, Items = [["pale_jade", 1]] },
    { Key = "nether_wyvern_barding",     Kind = "armor", Output = "nether_wyvern_barding",  MinCastle = 4, ReqMount = null, Reserve = 12, Money = 1600, Items = [["pale_jade", 1]] }
])
{
    MC.ForgeRecipes.push(frRec);
}

// Wreck repair overrides for nether_bone_wyvern (14 Reserve + 4125 Crowns + 2 Jade) & T5 bone_dragon (18 Reserve + 5000 Crowns + 3 Jade; no prereq mounts or flamewing remains!).
local origGetWreckRepairCost = MC.getWreckRepairCost;
MC.getWreckRepairCost = function( _mountID )
{
    if (_mountID == "bone_dragon")
        return { Reserve = 18, Money = 5000, Items = [["pale_jade", 3]] };
    if (_mountID == "nether_bone_wyvern")
        return { Reserve = 14, Money = 4125, Items = [["pale_jade", 2]] };
    return origGetWreckRepairCost.call(this, _mountID);
};

// §3.4 Four-Way Flight Bone-Binding Cost Override (leaves V4.2 ground mount bone-binding costs 100% untouched!).
local origGetBoneBindCost = MC.getBoneBindCost;
MC.getBoneBindCost = function( _mountID, _mode )
{
    if (!(_mountID in M.Mounts) || !(_mountID in this.BoneBindMap))
        return origGetBoneBindCost.call(this, _mountID, _mode);
    local def = M.Mounts[_mountID];
    if (!("IsFlying" in def) || !def.IsFlying)
        return origGetBoneBindCost.call(this, _mountID, _mode);

    local spec = { Reserve = 0, Money = 0, Jade = 0, Salt = 0, WeakKind = "", WeakDays = 0, Allowed = true, Reason = "" };
    if (_mountID == "sanctum_gryphon")
    {
        if (_mode == "saltseal")
            return { Allowed = false, Reason = "矿盐压不住祝圣圣兽" };
        if (_mode == "soulburn")
        {
            spec.Reserve = 30; spec.Money = 8700; spec.Jade = 4; spec.WeakKind = "heavy"; spec.WeakDays = 5;
        }
        else
        {
            spec.Reserve = 16; spec.Money = 5100; spec.Jade = 3;
        }
    }
    else if (_mountID == "royal_gryphon")
    {
        if (_mode == "saltseal")
            return { Allowed = false, Reason = "4 阶巨兽盐封压不住，请用魂炉或燃魂缚骨" };
        if (_mode == "soulburn")
        {
            spec.Reserve = 28; spec.Money = 7800; spec.Jade = 3; spec.WeakKind = "heavy"; spec.WeakDays = 4;
        }
        else
        {
            spec.Reserve = 16; spec.Money = 4800; spec.Jade = 2;
        }
    }
    else if (_mountID == "sanctum_pegasus")
    {
        if (_mode == "saltseal")
            return { Allowed = false, Reason = "矿盐压不住祝圣坐骑" };
        if (_mode == "soulburn")
        {
            spec.Reserve = 22; spec.Money = 4700; spec.Jade = 2; spec.WeakKind = "heavy"; spec.WeakDays = 4;
        }
        else
        {
            spec.Reserve = 12; spec.Money = 3100; spec.Jade = 1;
        }
    }
    else if (def.Tier <= 2)
    {
        if (_mode == "soulburn")
        {
            spec.Reserve = 10; spec.Money = 2200; spec.WeakKind = "mild"; spec.WeakDays = 1;
        }
        else if (_mode == "saltseal")
        {
            spec.Reserve = 10; spec.Money = 2200; spec.Salt = 2;
        }
        else
        {
            spec.Reserve = 6; spec.Money = 1300;
        }
    }
    else
    {
        if (_mode == "soulburn")
        {
            spec.Reserve = 20; spec.Money = 4400; spec.Jade = 1; spec.WeakKind = "mild"; spec.WeakDays = 1;
        }
        else if (_mode == "saltseal")
        {
            spec.Reserve = 20; spec.Money = 4400; spec.Salt = 4;
        }
        else
        {
            spec.Reserve = 10; spec.Money = 2850; spec.Jade = 1;
        }
    }

    if (_mode == "furnace" && def.Consecrated && ("ambitionDone" in S) && S.ambitionDone("avenge_sanctum"))
    {
        spec.Reserve = ::Math.floor(spec.Reserve * 0.5).tointeger();
        spec.Money = ::Math.floor(spec.Money * 0.5).tointeger();
        spec.Jade = ::Math.floor(spec.Jade * 0.5).tointeger();
    }
    return spec;
};

// Extend Soul Furnace "mount_desecrate" (Castle Lv4) to also desecrate blessed_gryphon_barding -> nether_gryphon_barding,
// AND add Soul Furnace Level 2 crafting of pale_barrow_crows (6 Reserve + 950 Crowns, max 2 per company, §3.4 & §6.3)!
MC.getGryphonBardingDesecrateCost <- function()
{
    local res = 8, money = 1200;
    if (("ambitionDone" in S) && S.ambitionDone("avenge_sanctum"))
    {
        res = ::Math.floor(res * 0.5).tointeger();
        money = ::Math.floor(money * 0.5).tointeger();
    }
    return { Reserve = res, Money = money };
};

MC.countCompanyBarrowCrows <- function()
{
    if (!P.hasAC() || !("PaleBarrowCrows" in ::Const.Companions.TypeList))
        return 0;
    return P.countCompanyPetsOfType(::Const.Companions.TypeList.PaleBarrowCrows);
};

if ("CastleJobs" in S)
{
    MC.ForgeJobKeys.pale_barrow_crows <- true;
    S.CastleJobs.push({
        Key = "pale_barrow_crows",
        Name = "魂炉铸鸦（荒坟鸦群）",
        Cost = "6 尸骸 + 950 克朗（需古堡 2 级，战团上限 2 群，耗时 5 天）",
        Items = [],
        Reserve = 0,
        Hours = S.ForgeHours,
        Pet = false,
        Unit = false,
        Route = 0,
        Desc = "在 2 级古堡魂炉中以墓土阴火聚拢死鸦残骸，炼成可放入饰品栏的侦察飞宠「荒坟鸦群」（不可作为坐骑上鞍，战团最多持有 2 群）。"
    });

    local origPayMountForge = MC.payMountForgeUpfront;
    MC.payMountForgeUpfront = function( _town, _slot, _job, _extra )
    {
        local key = S.CastleJobs[_job].Key;
        local flags = _town.getFlags();
        local tier = this.castleTierOf(_town);

        if (key == "mount_desecrate")
        {
            local item = this.findStashArmorByUID(_extra);
            if (item != null)
            {
                local rec = item.getRecord();
                if (rec != null && rec.Armor == "blessed_gryphon_barding")
                {
                    if (tier < 4)
                        return false;
                    local cost = this.getGryphonBardingDesecrateCost();
                    if (!this.payCost(cost.Reserve, cost.Money, []))
                        return false;
                    flags.set(S.forgeSlotFlag(_slot, "PaidArmorRec"), M.pack(rec));
                    ::World.Assets.getStash().remove(item);
                    flags.set(S.forgeSlotFlag(_slot, "PaidReserve"), cost.Reserve);
                    flags.set(S.forgeSlotFlag(_slot, "PaidMoney"), cost.Money);
                    flags.set(S.forgeSlotFlag(_slot, "Paid"), 1);
                    return true;
                }
            }
        }
        else if (key == "pale_barrow_crows")
        {
            if (tier < 2 || !P.hasAC() || !("PaleBarrowCrows" in ::Const.Companions.TypeList))
                return false;
            local queuedCrows = 0;
            foreach (sl in S.activeCastleForgeSlots(_town))
                if (sl.Recipe.Key == "pale_barrow_crows")
                    ++queuedCrows;
            if (this.countCompanyBarrowCrows() + queuedCrows >= 2)
                return false;
            if (!this.payCost(6, 950, []))
                return false;
            flags.set(S.forgeSlotFlag(_slot, "PaidReserve"), 6);
            flags.set(S.forgeSlotFlag(_slot, "PaidMoney"), 950);
            flags.set(S.forgeSlotFlag(_slot, "Paid"), 1);
            return true;
        }
        return origPayMountForge.call(this, _town, _slot, _job, _extra);
    };

    local origCompleteMountForge = MC.completeMountForgeSlot;
    MC.completeMountForgeSlot = function( _town, _slot, _job )
    {
        local flags = _town.getFlags();
        local key = S.CastleJobs[_job].Key;
        local paid = flags.getAsInt(S.forgeSlotFlag(_slot, "Paid")) == 1;
        if (key == "mount_desecrate" && paid && S.castleHas(_town, "pale_soul_furnace"))
        {
            local packedArmor = flags.get(S.forgeSlotFlag(_slot, "PaidArmorRec"));
            local origArmor = (typeof packedArmor == "string" && packedArmor != "") ? M.unpackArmor(packedArmor) : null;
            if (origArmor != null && origArmor.Armor == "blessed_gryphon_barding")
            {
                local outArmor = M.newArmorRecord("nether_gryphon_barding", { Source = "desecrate" });
                M.storeRecord(outArmor, true);
                S.followerAwardXP("embalmer", 2);
                return "圣徽在 4 级魂炉深渊寒焰中崩解，【祝圣狮鹫铠】已堕圣重铸为【冥铁狮鹫铠】！";
            }
        }
        else if (key == "pale_barrow_crows")
        {
            if (!S.castleHas(_town, "pale_soul_furnace") || !paid || !P.hasAC() || !("PaleBarrowCrows" in ::Const.Companions.TypeList))
            {
                if (paid)
                    this.refundMountForgeSlot(_town, _slot);
                return "炉火熄灭，荒坟鸦群未能成形（预扣材料已退回）。";
            }
            local crowItem = ::new("scripts/items/accessory/wardog_item");
            crowItem.setType(::Const.Companions.TypeList.PaleBarrowCrows);
            local stash = ::World.Assets.getStash();
            if (stash != null && stash.hasEmptySlot())
                stash.add(crowItem);
            S.followerAwardXP("embalmer", 2);
            return "阴火散尽，成群黑鸦自炉顶盘旋落下，【荒坟鸦群】已归入战团仓库！";
        }
        return origCompleteMountForge.call(this, _town, _slot, _job);
    };

    local origIsAffordable = MC.isMountForgeJobAffordable;
    MC.isMountForgeJobAffordable = function( _key, _town = null )
    {
        if (origIsAffordable.call(this, _key, _town))
            return true;
        local town = _town != null ? _town : S.castleHere();
        local tier = town != null ? this.castleTierOf(town) : 4;
        if (_key == "mount_desecrate" && tier >= 4 && this.stashArmorItems("blessed_gryphon_barding").len() > 0)
        {
            local gCost = this.getGryphonBardingDesecrateCost();
            return this.canAffordCost(gCost.Reserve, gCost.Money, []);
        }
        if (_key == "pale_barrow_crows")
        {
            return tier >= 2 && P.hasAC() && ("PaleBarrowCrows" in ::Const.Companions.TypeList)
                && this.countCompanyBarrowCrows() < 2 && this.canAffordCost(6, 950, []);
        }
        return false;
    };

    local origResolveLabel = S.resolveForgeTargetLabel;
    S.resolveForgeTargetLabel = function( _job, _target, _isPet, _extra = "" )
    {
        if (MC.isMountForgeJob(_job))
        {
            local key = this.CastleJobs[_job].Key;
            if (key == "pale_barrow_crows")
                return "荒坟鸦群";
            if (key == "mount_desecrate")
            {
                local it = MC.findStashArmorByUID(_extra);
                if (it != null && it.getRecord() != null && it.getRecord().Armor == "blessed_gryphon_barding")
                    return "祝圣狮鹫铠 → 冥铁狮鹫铠";
            }
        }
        return origResolveLabel.call(this, _job, _target, _isPet, _extra);
    };

    local origForgeJobPanelBats = S.forgeJobPanel;
    S.forgeJobPanel = function( _event, _screen )
    {
        local town = this.castleHere();
        if (town != null && this.castleHas(town, "pale_soul_furnace") && MC.isMountForgeJob(this.ForgeJob))
        {
            local job = this.ForgeJob;
            local recipe = this.CastleJobs[job];
            local tier = MC.castleTierOf(town);
            if (recipe.Key == "pale_barrow_crows")
            {
                _screen.Text = "【" + recipe.Name + "】" + recipe.Desc + "\n\n当前古堡等级：Lv." + tier
                    + "　现有荒坟鸦群：" + MC.countCompanyBarrowCrows() + " / 2\n"
                    + this.resourceLine() + "　资金 " + ::World.Assets.getMoney() + " 克朗";
                local block = tier < 2 ? "需要古堡 2 级" : (MC.countCompanyBarrowCrows() >= 2 ? "已达战团持有上限（2 群）" : "");
                if (block == "" && MC.canAffordCost(6, 950, []))
                    this.option(_screen, "铸造【荒坟鸦群】· 6 尸骸 + 950 克朗（5 天）", @() S.queueCastleForge(town, job, null, false, "crows"));
                else
                    _screen.Text += "\n\n无法铸造：" + (block != "" ? block : MC.missingText(6, 950, []));
                return "fort_forge";
            }
            if (recipe.Key == "mount_desecrate")
            {
                local ret = origForgeJobPanelBats.call(this, _event, _screen);
                local gBardings = MC.stashArmorItems("blessed_gryphon_barding");
                if (gBardings.len() > 0)
                {
                    local gCost = MC.getGryphonBardingDesecrateCost();
                    local gCostText = gCost.Reserve + " 尸骸 + " + gCost.Money + " 克朗（0 魂玉 0 金锭，5 天）";
                    if (tier < 4)
                        _screen.Text += "\n\n· 【祝圣狮鹫铠】需要古堡 4 级才能堕圣重铸为冥铁狮鹫铠。";
                    else
                    {
                        local gMax = M.Armors["blessed_gryphon_barding"].Armor;
                        foreach (gb in gBardings)
                        {
                            local uid = gb.Record.UID;
                            local val = gb.Record.Val;
                            if (MC.canAffordCost(gCost.Reserve, gCost.Money, []))
                                this.option(_screen, "堕圣重铸【祝圣狮鹫铠】（" + val + " / " + gMax + "）→ 冥铁狮鹫铠 · " + gCostText, @() S.queueCastleForge(town, job, null, false, uid));
                            else
                                _screen.Text += "\n· 【祝圣狮鹫铠】（" + val + " / " + gMax + "）资源不足，需：" + gCostText;
                        }
                    }
                }
                return ret;
            }
        }
        return origForgeJobPanelBats.call(this, _event, _screen);
    };
}

// ───────────────────────── 4. Coffin FamilyRules & PrototypeRules (§3.4 — orc_boar strictly OFF wyvern!) ─────────────────────────
if ("Coffins" in M && M.Coffins != null)
{
    local FR = M.Coffins.FamilyRules;
    if ("regular" in FR)     { FR.regular.raptor <- [2, 3]; FR.regular.vulture <- [3, 3]; FR.regular.pegasus <- [2, 2]; FR.regular.wyvern <- [2, 2]; FR.regular.giant_bat <- [2, 2]; }
    if ("heavy_elite" in FR) { FR.heavy_elite.pegasus <- [2, 3]; FR.heavy_elite.wyvern <- [2, 3]; FR.heavy_elite.gryphon <- [3, 4]; }
    if ("priest" in FR)      { FR.priest.raptor <- [2, 3]; FR.priest.vulture <- [3, 3]; FR.priest.pegasus <- [2, 2]; }
    if ("mummy" in FR)       { FR.mummy.vulture <- [3, 3]; FR.mummy.pegasus <- [2, 3]; }
    if ("vampire" in FR)     { FR.vampire.giant_bat <- [2, 2]; FR.vampire.pegasus <- [2, 3]; }
    if ("goblin" in FR)      { FR.goblin.giant_bat <- [2, 2]; FR.goblin.raptor <- [2, 2]; }
    if ("lich" in FR)        { FR.lich.pegasus <- [2, 3]; FR.lich.wyvern <- [2, 4]; FR.lich.gryphon <- [3, 4]; }
    // orc_boar intentionally stays strictly { boar = [2, 3] } — never wyvern!
    // Dedicated Orc Wyvern Rider coffins (indices 111..112) use their own orc_wyvern_light / orc_wyvern groups.
    FR.orc_wyvern_light <- { wyvern = [2, 2] };
    FR.orc_wyvern <- { wyvern = [2, 4], boar = [2, 3] };

    local PR = M.Coffins.PrototypeRules;
    PR.orc_shaman        <- { Role = "none",  Group = "",                 Category = "orc",    Reason = "兽人萨满死灵保留步战施法，不开放配骑" };
    PR.orc_sky_raider    <- { Role = "rider", Group = "orc_wyvern_light", Category = "orc" };
    PR.orc_wyvern_rider  <- { Role = "rider", Group = "orc_wyvern",       Category = "orc" };
    PR.goblin_bat_rider  <- { Role = "rider", Group = "goblin",           Category = "goblin" };
    PR.goblin_sky_hunter <- { Role = "rider", Group = "goblin",           Category = "goblin" };
    PR.wild_wyvern_young <- { Role = "mount", Group = "", Category = "beast", Reason = "亡灵双足飞龙幼龙本身可上鞍作为亡灵飞行坐骑，不可再配骑" };
    PR.wild_wyvern       <- { Role = "mount", Group = "", Category = "beast", Reason = "亡灵双足飞龙本身可上鞍作为亡灵飞行坐骑，不可再配骑" };
    PR.wild_gryphon      <- { Role = "mount", Group = "", Category = "beast", Reason = "亡灵狮鹫本身可上鞍作为亡灵飞行坐骑，不可再配骑" };
    PR.wild_eagle        <- { Role = "mount", Group = "", Category = "beast", Reason = "亡灵巨鹰本身可上鞍作为亡灵飞行坐骑，不可再配骑" };
    PR.frost_eagle       <- { Role = "mount", Group = "", Category = "beast", Reason = "亡灵寒岭巨鹰本身可上鞍作为亡灵飞行坐骑，不可再配骑" };
    PR.bp_ash_vulture    <- { Role = "mount", Group = "", Category = "beast", Reason = "亡灵腐鹫本身可上鞍作为亡灵飞行坐骑，不可再配骑" };
}

// ───────────────────────── 5. Pet 95+ 1:1 Saddling Rules, §3.4 Flight Saddling Fees & Variant 0..3 Roundtrip ─────────────────────────
// Living & undead flying pet saddling mappings (pale_barrow_crows & rf_draugr_frost_raven are HARD-BANNED and NEVER added!).
local flightSaddleRules = {
    WildWyvernYoung       = { Base = "wyvern_young",        Upgraded = "wyvern_tamed",       Undead = false, Label = "荒野双足飞龙幼龙" },
    WildWyvern            = { Base = "wyvern_tamed",        Upgraded = "wyvern_tamed",       Undead = false, Label = "荒野双足飞龙" },
    WildGryphon           = { Base = "tamed_gryphon",       Upgraded = "royal_gryphon",      Undead = false, Label = "荒野狮鹫" },
    WildEagle             = { Base = "tamed_eagle",         Upgraded = "golden_eagle",       Undead = false, Label = "荒野巨鹰" },
    FrostEagle            = { Base = "frost_eagle_mount",   Upgraded = "golden_eagle",       Undead = false, Label = "荒野寒岭巨鹰" },
    BPAshVulture          = { Base = "carrion_vulture",     Upgraded = "carrion_vulture",    Undead = false, Label = "荒野腐鹫" },
    BGP_wild_wyvern_young = { Base = "undead_wyvern_young", Upgraded = "undead_wyvern",      Undead = true,  Label = "亡灵双足飞龙幼龙" },
    BGP_wild_wyvern       = { Base = "undead_wyvern",       Upgraded = "nether_bone_wyvern", Undead = true,  Label = "亡灵双足飞龙" },
    BGP_wild_gryphon      = { Base = "undead_gryphon",      Upgraded = "dread_gryphon",      Undead = true,  Label = "亡灵狮鹫" },
    BGP_wild_eagle        = { Base = "undead_eagle",        Upgraded = "bone_eagle",         Undead = true,  Label = "亡灵巨鹰" },
    BGP_frost_eagle       = { Base = "undead_eagle",        Upgraded = "bone_eagle",         Undead = true,  Label = "亡灵寒岭巨鹰" },
    BGP_bp_ash_vulture    = { Base = "ash_vulture",         Upgraded = "ash_vulture",        Undead = true,  Label = "亡灵腐鹫" },
    BGP_vampiric_bat      = { Base = "vampiric_bat_mount",  Upgraded = "vampiric_bat_mount", Undead = true,  Label = "受缚吸血巨蝠" },
    VampiricBat           = { Base = "vampiric_bat_mount",  Upgraded = "vampiric_bat_mount", Undead = true,  Label = "吸血巨蝠" }
};
foreach (sk, sdef in flightSaddleRules)
    P.SaddleRules[sk] <- sdef;

P.FlightSaddleFees <- {
    Living = {
        [1] = { Money = 250,  Reserve = 0, Jade = 0 },
        [2] = { Money = 450,  Reserve = 0, Jade = 0 },
        [3] = { Money = 1300, Reserve = 0, Jade = 0 },
        [4] = { Money = 2600, Reserve = 0, Jade = 0 }
    },
    Undead = {
        [1] = { Money = 700,  Reserve = 3,  Jade = 0 },
        [2] = { Money = 1200, Reserve = 5,  Jade = 0 },
        [3] = { Money = 2350, Reserve = 9,  Jade = 1 },
        [4] = { Money = 4500, Reserve = 16, Jade = 2 }
    }
};

local origGetSaddleMapping = P.getSaddleMapping;
P.getSaddleMapping = function( _item )
{
    local out = origGetSaddleMapping.call(this, _item);
    if (!out.Eligible && (out.Key == "PaleBarrowCrows" || out.Key == "RFDraugrFrostRaven"
        || out.Key == "BGP_pale_barrow_crows" || out.Key == "BGP_rf_draugr_frost_raven"))
    {
        out.Reason = "荒坟鸦群与霜翼渡鸦体型过小，严禁上鞍当坐骑";
    }
    else if (!out.Eligible && (out.Key == "BPGargoyle" || out.Key == "BGP_bp_gargoyle"))
    {
        out.Reason = "石像鬼为黑曜石活化构造体，不可上鞍当坐骑";
    }
    return out;
};

local origGetSaddleCost = P.getSaddleCost;
P.getSaddleCost = function( _item )
{
    local map = this.getSaddleMapping(_item);
    if (!map.Eligible || !(map.MountID in M.Mounts) || !("IsFlying" in M.Mounts[map.MountID]) || !M.Mounts[map.MountID].IsFlying)
        return origGetSaddleCost.call(this, _item);

    local paidTier = this.getPaidTier(_item);
    local tier = map.Tier;
    local tableRef = map.IsUndead ? this.FlightSaddleFees.Undead : this.FlightSaddleFees.Living;
    if (!(tier in tableRef))
        return origGetSaddleCost.call(this, _item);

    local money = 0, reserve = 0, jade = 0;
    if (tier > paidTier)
    {
        local targetFee = tableRef[tier];
        local prevFee = (paidTier > 0 && paidTier in tableRef) ? tableRef[paidTier] : { Money = 0, Reserve = 0, Jade = 0 };
        money = ::Math.max(0, targetFee.Money - prevFee.Money);
        reserve = ::Math.max(0, targetFee.Reserve - prevFee.Reserve);
        jade = ::Math.max(0, targetFee.Jade - prevFee.Jade);
    }
    return {
        OK = true,
        Reason = "",
        MountID = map.MountID,
        Tier = tier,
        PaidTier = paidTier,
        IsUndead = map.IsUndead,
        Money = money,
        Reserve = reserve,
        Jade = jade
    };
};

// Preserve flyer Variant 0..3 seamlessly across Tame -> Pet Item -> Saddle -> Mount Record -> Unsaddle -> Pet Item!
local origPackPetItem = P.packPetItem;
P.packPetItem = function( _petItem, _mountID, _paidTier )
{
    local item = FC.unwrap(_petItem);
    if (item != null && _mountID in M.Mounts && ("IsFlying" in M.Mounts[_mountID]) && M.Mounts[_mountID].IsFlying)
    {
        local curMv = this.getPetMetaField(item, "mv", "");
        if (curMv == "")
        {
            local fv = this.getPetMetaField(item, "fv", "");
            if (fv != "")
            {
                this.setPetMetaField(item, "mv", fv);
            }
            else
            {
                local iv = 1;
                try { iv = item.m.Variant.tointeger(); } catch (e0) { iv = 1; }
                local zeroBased = M.clampVariant(_mountID, iv >= 1 ? (iv - 1) : 0);
                this.setPetMetaField(item, "mv", "" + zeroBased);
            }
        }
    }
    return origPackPetItem.call(this, _petItem, _mountID, _paidTier);
};

local origUnpackPetItem = P.unpackPetItem;
P.unpackPetItem = function( _record )
{
    local item = origUnpackPetItem.call(this, _record);
    if (item != null && _record != null && (_record.Mount in M.Mounts)
        && ("IsFlying" in M.Mounts[_record.Mount]) && M.Mounts[_record.Mount].IsFlying)
    {
        local v0 = M.clampVariant(_record.Mount, _record.Variant);
        this.setPetMetaField(item, "mv", "" + v0);
        this.setPetMetaField(item, "fv", "" + v0);
        try { item.m.Variant = v0 + 1; } catch (e1) {}
        try { item.updateCompanion(); } catch (e2) {}
    }
    return item;
};

// ───────────────────────── 6. Enemy Mixed-Pool (35% Flying / 65% Ground) & §3.5 Lances (§5.1 & §5.3) ─────────────────────────
// Extend E.MountUpgrades with flying mount champion upgrades
local flightMountUpgrades = {
    wyvern_young        = "wyvern_tamed",
    undead_wyvern_young = "undead_wyvern",
    pegasus             = "royal_pegasus",
    undead_pegasus      = "bone_pegasus",
    tamed_gryphon       = "royal_gryphon",
    undead_gryphon      = "dread_gryphon",
    desert_eagle        = "golden_eagle",
    tamed_eagle         = "golden_eagle",
    frost_eagle_mount   = "golden_eagle",
    undead_eagle        = "bone_eagle",
    cave_bat            = "sky_hunter_bat"
};
foreach (fromID, toID in flightMountUpgrades)
    E.MountUpgrades[fromID] <- toID;

// All 5 (§5.1, excl. Grandmaster configured in Module 3) + 16 (§5.3) existing Mod units with 35% flying / 65% ground pools:
local mixedEnemyUnits = [
    // Only explicit city-state air seats may use this script. No independent roll.
    { Key="southern_eagle_archer", BaseScript="scripts/entity/tactical/enemies/southern_eagle_archer", Faction="southern",
      Normal=0, Champ=0, BaseMounts=["desert_eagle","golden_eagle"], UpgradeChance=0, MaxTier=3,
      PerkCountNormal=2, PerkCountChamp=3, Armor="nomad_raptor_mixed" },
    // §5.1 Crusaders, Nomad Desert Hawk & Ash Skeleton
    { Key = "pale_crusader_paladin", BaseScript = "scripts/entity/tactical/humans/pale_crusader_paladin", Faction = "crusader",
      Normal = 25, Champ = 35, BaseMounts = ["sanctum_warhorse", "sanctum_pegasus"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "crusader_mixed" },
    { Key = "pale_crusader_paladin_exemplar", BaseScript = "scripts/entity/tactical/humans/pale_crusader_paladin_exemplar", Faction = "crusader",
      Normal = 30, Champ = 45, BaseMounts = ["sanctum_warhorse", "sanctum_pegasus"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "crusader_mixed" },
    { Key = "pale_crusader_oathbringer", BaseScript = "scripts/entity/tactical/humans/pale_crusader_oathbringer", Faction = "crusader",
      Normal = 20, Champ = 30, BaseMounts = ["warhorse", "sanctum_pegasus"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "mail_barding" },
    { Key = "rr_nomad_desert_hawk", BaseScript = "scripts/entity/tactical/enemies/rr_nomad_desert_hawk", Faction = "nomad",
      Normal = 20, Champ = 30, BaseMounts = ["nag", "camel", "desert_eagle"], BaseMountWeights = [33, 32, 35],
      UpgradeChance = 50, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "nomad_raptor_mixed" },
    { Key = "rr_skeleton_ash", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_ash", Faction = "undead",
      Normal = 20, Champ = 30, BaseMounts = ["bone_nag", "bone_camel", "ash_vulture"], BaseMountWeights = [35, 30, 35],
      NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 2, PerkCountChamp = 3, Armor = "ash_skeleton_mixed" },

    // §5.3 Nobles
    { Key = "knight", BaseScript = "scripts/entity/tactical/humans/knight", Faction = "noble",
      Normal = 25, Champ = 35, BaseMounts = ["knight_warhorse", "tamed_gryphon"], BaseMountWeights = [65, 35],
      UpgradeChance = 25, MaxTier = 4, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "noble_knight_mixed" },
    { Key = "rf_knight_anointed", BaseScript = "scripts/entity/tactical/humans/rf_knight_anointed", Faction = "noble",
      Normal = 25, Champ = 35, BaseMounts = ["knight_warhorse", "tamed_gryphon"], BaseMountWeights = [65, 35],
      UpgradeChance = 25, MaxTier = 4, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "noble_knight_mixed" },
    { Key = "rf_marshal", BaseScript = "scripts/entity/tactical/humans/rf_marshal", Faction = "noble",
      Normal = 30, Champ = 40, BaseMounts = ["warhorse", "royal_pegasus", "tamed_gryphon"], BaseMountWeights = [65, 20, 15],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "noble_marshal_mixed" },
    { Key = "rf_squire", BaseScript = "scripts/entity/tactical/humans/rf_squire", Faction = "noble",
      Normal = 25, BaseMounts = ["warhorse", "pegasus"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 1, PerkCountChamp = 2, Armor = "linen_caparison", RequiresMountedKnight = true },
    { Key = "rf_fencer", BaseScript = "scripts/entity/tactical/humans/rf_fencer", Faction = "noble",
      Normal = 10, Champ = 20, BaseMounts = ["nag", "pegasus"], BaseMountWeights = [65, 35],
      NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2, PerkCountNormal = 1, PerkCountChamp = 2, Armor = "fencer_mixed" },

    // §5.3 Ancient Empire, Zombie Hero & Draugr
    { Key = "rf_skeleton_legatus", BaseScript = "scripts/entity/tactical/enemies/rf_skeleton_legatus", Faction = "undead",
      Normal = 25, Champ = 35, BaseMounts = ["hellfire_destrier", "gilded_necroserpent", "bone_pegasus", "undead_gryphon"], BaseMountWeights = [35, 30, 23, 12],
      UpgradeChance = 100, MaxTier = 4, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "ancient_legatus" },
    { Key = "rf_skeleton_centurion", BaseScript = "scripts/entity/tactical/enemies/rf_skeleton_centurion", Faction = "undead",
      Normal = 20, Champ = 30, BaseMounts = ["bone_warhorse", "necroserpent", "undead_pegasus"], BaseMountWeights = [35, 30, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "ancient_serpent_elite" },
    { Key = "rf_zombie_hero", BaseScript = "scripts/entity/tactical/enemies/rf_zombie_hero", Faction = "undead",
      Normal = 25, Champ = 35, BaseMounts = ["rotten_warhorse", "undead_wyvern"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "zombie_hero_mixed" },
    { Key = "rf_draugr_shaman", BaseScript = "scripts/entity/tactical/enemies/rf_draugr_shaman", Faction = "draugr",
      Normal = 18, Champ = 28, BaseMounts = ["undead_eagle"],
      UpgradeChance = 50, MaxTier = 3, PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" },
    { Key = "rf_draugr_hero", BaseScript = "scripts/entity/tactical/enemies/rf_draugr_hero", Faction = "draugr",
      Normal = 20, Champ = 30, BaseMounts = ["hellhound", "frenzied_hellwolf", "undead_gryphon", "bone_eagle"], BaseMountWeights = [33, 32, 25, 10],
      UpgradeChance = 100, MaxTier = 4, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "draugr_hero_mixed" },
    { Key = "rf_draugr_huskarl", BaseScript = "scripts/entity/tactical/enemies/rf_draugr_huskarl", Faction = "draugr",
      Normal = 0, Champ = 25, BaseMounts = ["undead_direwolf", "hellhound", "undead_gryphon", "bone_eagle"], BaseMountWeights = [33, 32, 25, 10],
      UpgradeChance = 0, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "draugr_huskarl_mixed" },

    // §5.3 Goblins, Nomads, Mercenaries & Reforged Rogues
    { Key = "goblin_shaman", BaseScript = "scripts/entity/tactical/enemies/goblin_shaman", Faction = "goblin",
      Normal = 20, Champ = 30, BaseMounts = ["spider", "dire_mount_wolf", "cave_bat"], BaseMountWeights = [33, 32, 35],
      UpgradeChance = 50, MaxTier = 2, PerkCountNormal = 0, PerkCountChamp = 1, Armor = "goblin_t2" },
    { Key = "desert_stalker", BaseScript = "scripts/entity/tactical/humans/desert_stalker", Faction = "nomad",
      Normal = 20, Champ = 30, BaseMounts = ["nag", "camel", "desert_eagle"], BaseMountWeights = [33, 32, 35],
      UpgradeChance = 50, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "nomad_raptor_mixed" },
    { Key = "nomad_archer", BaseScript = "scripts/entity/tactical/humans/nomad_archer", Faction = "nomad",
      Normal = 10, Champ = 20, BaseMounts = ["camel", "nag", "desert_eagle"], BaseMountWeights = [33, 32, 35],
      NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 3, PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" },
    { Key = "master_archer", BaseScript = "scripts/entity/tactical/humans/master_archer", Faction = "mercenary",
      Normal = 20, Champ = 30, BaseMounts = ["warhorse", "tamed_eagle"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "merc_raptor_mixed" },
    { Key = "bounty_hunter_ranged", BaseScript = "scripts/entity/tactical/humans/bounty_hunter_ranged", Faction = "mercenary",
      Normal = 20, Champ = 30, BaseMounts = ["warhorse", "tamed_eagle"], BaseMountWeights = [65, 35],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "merc_raptor_mixed" },
    { Key = "rr_skeleton_archer", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_archer", Faction = "undead",
      Normal = 20, Champ = 30, BaseMounts = ["undead_eagle", "ash_vulture"], BaseMountWeights = [65, 35],
      UpgradeChance = 50, MaxTier = 3, PerkCountNormal = 2, PerkCountChamp = 3, Armor = "" },
    { Key = "rr_skeleton_chief", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_chief", Faction = "undead",
      Normal = 20, Champ = 30, BaseMounts = ["undead_direwolf", "bone_warhorse", "bone_pegasus", "undead_wyvern"], BaseMountWeights = [33, 32, 20, 15],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 4, PerkCountChamp = 4, Armor = "undead_assault" },
    { Key = "rr_skeleton_executioner", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_executioner", Faction = "undead",
      Normal = 20, Champ = 30, BaseMounts = ["undead_direwolf", "bone_warhorse", "bone_pegasus", "undead_wyvern"], BaseMountWeights = [33, 32, 20, 15],
      UpgradeChance = 100, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "undead_assault" },
    { Key = "rr_nomad_sand_stalker", BaseScript = "scripts/entity/tactical/enemies/rr_nomad_sand_stalker", Faction = "nomad",
      Normal = 20, Champ = 30, BaseMounts = ["serpent_mount", "carrion_vulture", "desert_eagle"], BaseMountWeights = [65, 18, 17],
      UpgradeChance = 50, MaxTier = 3, PerkCountNormal = 3, PerkCountChamp = 4, Armor = "nomad_raptor_mixed" }
];
foreach (ud in mixedEnemyUnits)
    E.registerUnit(ud);

// Saddle armor resolution for all flying & mixed-pool enemy variants
local origGetArmorFor = E.getArmorFor;
E.getArmorFor = function( _unitKey, _mountID )
{
    if (!(_unitKey in this.Units))
        return "";
    local spec = this.Units[_unitKey].Armor;
    local fam = this.mountFamilyOf(_mountID);

    if (spec == "crusader_mixed")
        return fam == "pegasus" ? "mail_barding" : "blessed_barding";
    if (spec == "noble_knight_mixed")
        return _mountID == "royal_gryphon" ? "gryphon_plate_barding" : (fam == "gryphon" ? "gryphon_mail_barding" : "knight_barding");
    if (spec == "noble_marshal_mixed")
        return fam == "gryphon" ? "gryphon_mail_barding" : "mail_barding";
    if (spec == "fencer_mixed")
        return fam == "pegasus" ? "linen_caparison" : "";
    if (spec == "zombie_hero_mixed")
        return fam == "wyvern" ? "bone_wyvern_barding" : "bone_barding";
    if (spec == "draugr_hero_mixed")
        return _mountID == "dread_gryphon" ? "nether_gryphon_barding" : ((fam == "gryphon" || fam == "raptor") ? "bone_wyvern_barding" : "bone_plate_beast_armor");
    if (spec == "draugr_huskarl_mixed")
        return (fam == "gryphon" || fam == "raptor") ? "bone_wyvern_barding" : "spiked_beast_armor";
    if (spec == "nomad_raptor_mixed")
        return _mountID == "golden_eagle" ? "raptor_scale_barding" : ((fam == "raptor" || fam == "vulture") ? "feathered_caparison" : "");
    if (spec == "merc_raptor_mixed")
        return fam == "raptor" ? "feathered_caparison" : "linen_caparison";
    if (spec == "ash_skeleton_mixed")
        return _mountID == "ash_vulture" ? "bone_wyvern_barding" : "";
    if (spec == "ancient_legatus")
    {
        if (_mountID == "dread_gryphon") return "nether_gryphon_barding";
        if (fam == "gryphon") return "bone_wyvern_barding";
        if (fam == "pegasus") return "bone_barding";
    }
    if (spec == "ancient_serpent_elite" && fam == "pegasus")
        return "bone_barding";
    if (spec == "goblin_t2" && fam == "giant_bat")
        return _mountID == "sky_hunter_bat" ? "bat_leather_harness" : "";
    if (spec == "undead_assault")
    {
        if (fam == "pegasus") return "bone_barding";
        if (fam == "wyvern") return "bone_wyvern_barding";
    }
    return origGetArmorFor.call(this, _unitKey, _mountID);
};

// §3.5 Lance Configurations for flying mounts & Noble dedicated air cavalry
foreach (lk in ["knight", "rf_knight_anointed"])
    if (lk in E.LanceConfigs && E.LanceConfigs[lk].Families.find("gryphon") == null)
        E.LanceConfigs[lk].Families.push("gryphon");
foreach (lk in ["rf_marshal", "rf_skeleton_legatus"])
{
    if (lk in E.LanceConfigs)
    {
        if (E.LanceConfigs[lk].Families.find("pegasus") == null) E.LanceConfigs[lk].Families.push("pegasus");
        if (E.LanceConfigs[lk].Families.find("gryphon") == null) E.LanceConfigs[lk].Families.push("gryphon");
    }
}
foreach (lk in ["rf_squire", "pale_crusader_paladin", "pale_crusader_paladin_exemplar", "pale_crusader_oathbringer", "rf_skeleton_centurion", "rr_skeleton_chief"])
    if (lk in E.LanceConfigs && E.LanceConfigs[lk].Families.find("pegasus") == null)
        E.LanceConfigs[lk].Families.push("pegasus");

E.LanceConfigs.noble_gryphon_knight <- {
    Chance = 30, Families = ["gryphon"], SpearTier = "A",
    Lances = ["scripts/items/weapons/pale_heavy_lance"],
    ChampNamed = "scripts/items/weapons/named/named_pale_heavy_lance",
    Shield = "scripts/items/shields/heater_shield",
    Backups = ["scripts/items/weapons/noble_sword", "scripts/items/weapons/warhammer"]
};
E.LanceConfigs.noble_pegasus_knight <- {
    Chance = 40, Families = ["pegasus"], SpearTier = "A",
    Lances = ["scripts/items/weapons/pale_heavy_lance", "scripts/items/weapons/pale_war_lance"],
    ChampNamed = "scripts/items/weapons/named/named_pale_heavy_lance",
    Shield = "scripts/items/shields/kite_shield",
    Backups = ["scripts/items/weapons/noble_sword", "scripts/items/weapons/winged_mace"]
};
E.LanceConfigs.noble_pegasus_scout <- {
    Chance = 30, Families = ["pegasus"], SpearTier = "C",
    Lances = ["scripts/items/weapons/pale_war_lance"],
    ChampLances = ["scripts/items/weapons/pale_heavy_lance"],
    Shield = "scripts/items/shields/kite_shield",
    Backups = ["scripts/items/weapons/arming_sword"]
};

// Runtime PaleFlight_Enabled == false guard & Day-gate filter on E.rollUnitMount,
// per-battle flying caps + rf_squire pegasus escort sync on E.rollTroopArray,
// and automatic battle-start Airborne activation on E.activateActor!
local isCatalogFlyingMountID = function( _mid )
{
    return (_mid in M.Mounts) && ("IsFlying" in M.Mounts[_mid]) && M.Mounts[_mid].IsFlying;
};

local origRollUnitMount = E.rollUnitMount;
E.rollUnitMount = function( _unitKey, _isChamp, _rng, _days = null, _rateMult = null, _hasMountedKnight = false, _garrison=false )
{
    if (!(_unitKey in this.Units))
        return null;
    local def = this.Units[_unitKey];
    local flightOn = F.isEnabled();
    local days = _days != null ? _days : this.getWorldDays();

    if (def.Fixed)
    {
        if (_unitKey == "pale_crusader_boss_grandmaster")
        {
            local gmMid = flightOn ? "sanctum_gryphon" : "unicorn";
            return { Unit = def.Key, Mount = gmMid, Script = def.BaseScript, Upgraded = false, Fixed = true };
        }
        return origRollUnitMount.call(this, _unitKey, _isChamp, _rng, _days, _rateMult, _hasMountedKnight);
    }

    // Filter out flying mounts when PaleFlight_Enabled == false, or when unit-specific flying Day gate isn't met
    // (§5.1: Crusader sanctum_pegasus Day 65+; §5.3: rf_zombie_hero undead_wyvern Champ or Day 100+).
    local savedMounts = def.BaseMounts;
    local savedWeights = def.BaseMountWeights;
    local needFilter = !flightOn
        || ((_unitKey == "pale_crusader_paladin" || _unitKey == "pale_crusader_paladin_exemplar" || _unitKey == "pale_crusader_oathbringer") && days < 65)
        || (_unitKey == "rf_zombie_hero" && !_isChamp && days < 100);

    if (needFilter)
    {
        local fMounts = [];
        local fWeights = [];
        foreach (idx, mid in savedMounts)
        {
            local fly = isCatalogFlyingMountID(mid);
            if (!fly)
            {
                fMounts.push(mid);
                fWeights.push((savedWeights != null && idx < savedWeights.len()) ? savedWeights[idx] : 1);
            }
        }
        if (fMounts.len() == 0)
            return null;
        def.BaseMounts = fMounts;
        def.BaseMountWeights = fWeights;
    }

    // Increase only the flying outcome, preserving the original probability of a ground horse.
    if (!needFilter && savedMounts.len()==2 && savedMounts[1]=="sanctum_pegasus" && savedWeights!=null)
    {
        local scale=_garrison?3:2;
        local weights=[savedWeights[0],savedWeights[1]*scale];
        local rate=_rateMult==null ? (this.isEnemyMountsEnabled()?this.getEnemyRateMult():0.0) : _rateMult;
        _rateMult=rate*(weights[0]+weights[1]).tofloat()/(savedWeights[0]+savedWeights[1]);
        def.BaseMountWeights=weights;
    }
    local rolled = null, caught = null;
    try { rolled = origRollUnitMount.call(this, _unitKey, _isChamp, _rng, _days, _rateMult, _hasMountedKnight); }
    catch (e) { caught = e; }

    def.BaseMounts = savedMounts;
    def.BaseMountWeights = savedWeights;
    if (caught != null)
        throw caught;

    if (rolled != null && !flightOn && isCatalogFlyingMountID(rolled.Mount))
        return null;
    // §5.3: royal_gryphon upgrade on knight / rf_knight_anointed requires Day 100+ or Champion
    if (rolled != null && rolled.Mount == "royal_gryphon" && !_isChamp && days < 100)
    {
        rolled.Mount = "tamed_gryphon";
        rolled.Script = this.mountedScriptOf(def.Key, "tamed_gryphon");
        rolled.Upgraded = false;
    }
    return rolled;
};

local origRollTroopArray = E.rollTroopArray;
E.rollTroopArray = function( _troops, _options = null )
{
    local summary = origRollTroopArray.call(this, _troops, _options);
    if (_troops == null || _troops.len() == 0 || !F.isEnabled())
        return summary;

    // 1. Check whether any Knight in this troop array mounted a flying mount -> sync mounted rf_squire to pegasus escort (§5.3)!
    local hasFlyingKnight = false;
    foreach (tr in _troops)
    {
        if (tr == null || !("Script" in tr) || !(tr.Script in this.MountedToMeta))
            continue;
        local meta = this.MountedToMeta[tr.Script];
        if (this.isKnightKey(meta.Unit) && isCatalogFlyingMountID(meta.Mount))
        {
            hasFlyingKnight = true;
            break;
        }
    }

    // Sync mounted rf_squire to pegasus escort whenever any Knight in this troop array mounted a flying mount (§5.3); no fixed per-battle flying caps!
    if (hasFlyingKnight)
    {
        foreach (tr in _troops)
        {
            if (tr == null || !("Script" in tr) || !(tr.Script in this.MountedToMeta))
                continue;
            local meta = this.MountedToMeta[tr.Script];
            if (meta.Unit == "rf_squire" && !isCatalogFlyingMountID(meta.Mount))
            {
                local pegScript = this.mountedScriptOf("rf_squire", "pegasus");
                if (pegScript in this.MountedToMeta)
                    tr.Script = pegScript;
            }
        }
    }
    return summary;
};

local origActivateActor = E.activateActor;
E.activateActor = function( _actor )
{
    local actor = FC.unwrap(_actor);
    if (actor != null)
    {
        // Keep Grandmaster candidate mount synced with current PaleFlight_Enabled toggle before Stage 2 activation
        local cand = null;
        try { cand = actor.m.PaleMountCandidate; } catch (e0) { cand = null; }
        if (cand != null && cand.Unit == "pale_crusader_boss_grandmaster" && !cand.Activated)
            cand.Mount = F.isEnabled() ? "sanctum_gryphon" : "unicorn";
    }
    local res = origActivateActor.call(this, _actor);
    if (res != null && res.OK && actor != null && F.isEnabled() && F.isFlyingRider(actor))
    {
        F.grantFlightSkills(actor);
        if (!F.isAirborne(actor))
            F.enterAirborne(actor, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
    }
    return res;
};
