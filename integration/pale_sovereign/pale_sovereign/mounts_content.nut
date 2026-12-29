// Pale Sovereign Cavalry System P2 Content Module.
// Registers all 34 mounts & 14 armors, family movement tables, FactoryArmor issuance,
// mount/armor combat specials, Spectral Phase Charge, town armorsmith shop refresh,
// Horsemanship perk chances & old-save backfill (universal, not gated by isActive),
// and Pale Sovereign exclusive economy (workshop, 5-day Soul Furnace, consecrated barding
// desecration, 4 Bone-Binding paths, and Castle Horsemanship Teaching).
local S = ::PaleSovereign;
local M = S.Mounts;
local mod = S.Mod;

local MC = {
    SpectralChargeID = "actives.pale_spectral_charge",
    BiteID = "actives.pale_mount_bite",
    SerpentBiteID = "actives.pale_mount_serpent_bite",
    DevourID = "actives.pale_mount_devour",
    WebID = "actives.pale_mount_web",
    TeachHours = 72,
    TeachJade = 1,
    TeachMoney = 1000,
    WorkshopMountCooldownHours = 120,
    WorkshopMountCooldownFlag = "Pale.MountWorkshopNextHour",
    ItemScripts = {
        werewolf_pelt = "scripts/items/misc/werewolf_pelt_item",
        hyena_fur = "scripts/items/misc/hyena_fur_item",
        spider_silk = "scripts/items/misc/spider_silk_item",
        serpent_skin = "scripts/items/misc/serpent_skin_item",
        hollenhund_bones = "scripts/items/loot/rf_hollenhund_bones_item",
        pale_jade = "scripts/items/misc/pale_jade_item",
        salt = "scripts/items/trade/salt_item"
    },
    ItemRelPaths = {
        werewolf_pelt = "misc/werewolf_pelt_item",
        hyena_fur = "misc/hyena_fur_item",
        spider_silk = "misc/spider_silk_item",
        serpent_skin = "misc/serpent_skin_item",
        hollenhund_bones = "loot/rf_hollenhund_bones_item",
        pale_jade = "misc/pale_jade_item",
        salt = "trade/salt_item"
    },
    ItemNames = {
        werewolf_pelt = "恐狼毛皮",
        hyena_fur = "鬣狗毛皮",
        spider_silk = "蛛丝",
        serpent_skin = "蛇皮",
        hollenhund_bones = "地狱犬骸骨",
        pale_jade = "古代魂玉",
        salt = "矿盐"
    },
    // Bone-Binding mapping for all 16 living mounts -> undead counterparts (35th draft §5.2).
    BoneBindMap = {
        nag = "bone_nag",
        camel = "bone_camel",
        dire_mount_wolf = "rotten_wolf",
        tamed_hyena = "rotten_hyena",
        spider = "rotten_spider",
        warhorse = "bone_warhorse",
        war_camel = "bone_war_camel",
        tamed_direwolf = "undead_direwolf",
        frenzied_hyena = "frenzied_rotten_hyena",
        venomfang_spider = "undead_spider",
        serpent_mount = "necroserpent",
        war_boar = "rotten_boar",
        knight_warhorse = "hellfire_destrier",
        sanctum_warhorse = "hellfire_destrier",
        frenzied_direwolf = "frenzied_hellwolf",
        ironmane_boar = "ironmane_rotten_boar",
        unicorn = "nightmare"
    }
};
M.Content <- MC;

// Enable natural Horsemanship perk-group rolling once mount sources are active.
M.NaturalPerkRolls = true;

// Register spectral_knight tint in GhostBranchTints so ghost look fallback applies cleanly.
if ("GhostBranchTints" in S)
    S.GhostBranchTints["spectral_knight"] <- "#a8d8ff";

// ───────────────────────── Utilities ─────────────────────────
MC.unwrap <- function( _obj )
{
    if (_obj == null || ::MSU.isNull(_obj))
        return null;
    return _obj instanceof ::WeakTableRef ? _obj.get() : _obj;
};

MC.unwrapStashEntry <- function( _entry )
{
    if (_entry == null)
        return null;
    if (typeof _entry == "table" && !("m" in _entry) && ("item" in _entry))
        return this.unwrap(_entry.item);
    return this.unwrap(_entry);
};

MC.registerSettings <- function()
{
    try
    {
        if (!("MSU" in S) || S.MSU == null || S.MSU.ModSettings == null)
            return;
        local page = null;
        try { page = S.MSU.ModSettings.getPage("Mounts"); }
        catch (e) { page = null; }
        if (page == null)
            page = S.MSU.ModSettings.addPage("Mounts", "骑兵系统");
        if (!S.MSU.ModSettings.hasSetting("PaleMounts_Enabled"))
            page.addBooleanSetting("PaleMounts_Enabled", true,
                "启用骑兵系统与骑术刷出",
                "关闭后停止新招募的骑术特技组掷骰与古堡骑术传授，但保留已有骑术与坐骑记录。");
    }
    catch (e) {}
};
MC.registerSettings();

MC.arePerkRollsEnabled <- function()
{
    try
    {
        if ("MSU" in S && S.MSU != null && S.MSU.ModSettings != null && S.MSU.ModSettings.hasSetting("PaleMounts_Enabled"))
            return S.MSU.ModSettings.getSetting("PaleMounts_Enabled").getValue() == true;
    }
    catch (e) {}
    return true;
};

MC.isNightBattle <- @() S.Flight.isNightBattle();

MC.itemMatchesKey <- function( _item, _key )
{
    if (_item == null || !(_key in this.ItemScripts))
        return false;
    local expectedScript = this.ItemScripts[_key];
    try
    {
        if (::IO.scriptFilenameByHash(_item.ClassNameHash) == expectedScript)
            return true;
    }
    catch (e) {}
    // Secondary fallback on well-known IDs.
    local id = "";
    try { id = _item.getID(); } catch (e) { id = ""; }
    if (_key == "pale_jade") return id == "misc.pale_jade";
    if (_key == "salt") return id == "misc.salt";
    if (_key == "spider_silk") return id == "misc.spider_silk";
    if (_key == "serpent_skin") return id == "misc.serpent_skin";
    if (_key == "hollenhund_bones") return id == "misc.rf_hollenhund_bones";
    if (_key == "werewolf_pelt") return id == "misc.werewolf_pelt" || id == "misc.direwolf_pelt";
    if (_key == "hyena_fur") return id == "misc.hyena_fur";
    return false;
};

MC.countKeyItems <- function( _key )
{
    local stash = ::World.Assets.getStash();
    if (stash == null)
        return 0;
    local count = 0;
    foreach (raw in stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item != null && this.itemMatchesKey(item, _key))
            ++count;
    }
    return count;
};

MC.takeKeyItems <- function( _key, _count )
{
    if (_count <= 0)
        return true;
    local stash = ::World.Assets.getStash();
    if (stash == null)
        return false;
    local matches = [];
    foreach (raw in stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item != null && this.itemMatchesKey(item, _key))
            matches.push(item);
    }
    if (matches.len() < _count)
        return false;
    for (local i = 0; i < _count; ++i)
        stash.remove(matches[i]);
    return true;
};

MC.refundKeyItems <- function( _key, _count )
{
    if (_count <= 0 || !(_key in this.ItemRelPaths))
        return;
    local relPath = this.ItemRelPaths[_key];
    if ("pendingItem" in S)
        S.pendingItem(relPath, _count);
    else
    {
        local stash = ::World.Assets.getStash();
        for (local i = 0; i < _count; ++i)
            if (stash != null && stash.hasEmptySlot())
                stash.add(::new(S.ItemDir + relPath));
    }
};

// ───────────────────────── 1. Family Movement Tables ─────────────────────────
MC.buildSpiderAP <- function( _pathfinder = false )
{
    local ap = clone (_pathfinder ? ::Const.PathfinderMovementAPCost : ::Const.DefaultMovementAPCost);
    local terrain = ::Const.Tactical.TerrainType;
    for (local i = 0; i < ap.len(); ++i)
    {
        if (i == terrain.Impassable || i == terrain.DeepWater || ap[i] >= 9)
            continue;
        if (i == terrain.Swamp)
            ap[i] = _pathfinder ? 2 : 3;
        else
            ap[i] = 2;
    }
    return ap;
};

MC.buildSpiderFatigue <- function( _pathfinder = false )
{
    local fat = clone (_pathfinder ? ::Const.PathfinderMovementFatigueCost : ::Const.DefaultMovementFatigueCost);
    local terrain = ::Const.Tactical.TerrainType;
    local flat = fat[terrain.FlatGround];
    for (local i = 0; i < fat.len(); ++i)
    {
        if (i == terrain.Impassable || i == terrain.DeepWater)
            continue;
        if (i == terrain.Swamp)
            fat[i] = _pathfinder ? flat : ::Math.max(flat, fat[terrain.Swamp] / 2);
        else
            fat[i] = flat;
    }
    return fat;
};

MC.buildCamelAP <- function( _pathfinder = false )
{
    local ap = clone (_pathfinder ? ::Const.PathfinderMovementAPCost : ::Const.DefaultMovementAPCost);
    local terrain = ::Const.Tactical.TerrainType;
    ap[terrain.Sand] = ap[terrain.FlatGround];
    return ap;
};

MC.buildCamelFatigue <- function( _pathfinder = false )
{
    local fat = clone (_pathfinder ? ::Const.PathfinderMovementFatigueCost : ::Const.DefaultMovementFatigueCost);
    local terrain = ::Const.Tactical.TerrainType;
    fat[terrain.Sand] = fat[terrain.FlatGround];
    return fat;
};

MC.buildSerpentAP <- function( _pathfinder = false )
{
    local ap = clone (_pathfinder ? ::Const.PathfinderMovementAPCost : ::Const.DefaultMovementAPCost);
    local terrain = ::Const.Tactical.TerrainType;
    ap[terrain.Sand] = ap[terrain.FlatGround];
    if ("RoughGround" in terrain)
        ap[terrain.RoughGround] = ap[terrain.FlatGround];
    return ap;
};

MC.buildSerpentFatigue <- function( _pathfinder = false )
{
    local fat = clone (_pathfinder ? ::Const.PathfinderMovementFatigueCost : ::Const.DefaultMovementFatigueCost);
    local terrain = ::Const.Tactical.TerrainType;
    fat[terrain.Sand] = fat[terrain.FlatGround];
    if ("RoughGround" in terrain)
        fat[terrain.RoughGround] = fat[terrain.FlatGround];
    return fat;
};

// Populate default Spider, Camel & Serpent movement tables on M.Families.
if ("DefaultMovementAPCost" in ::Const && "DefaultMovementFatigueCost" in ::Const)
{
    M.Families["spider"].MaxLevels = 2;
    M.Families["spider"].MovementAP = MC.buildSpiderAP(false);
    M.Families["spider"].MovementFatigue = MC.buildSpiderFatigue(false);
    M.Families["camel"].MovementAP = MC.buildCamelAP(false);
    M.Families["camel"].MovementFatigue = MC.buildCamelFatigue(false);
    M.Families["serpent"].MovementAP = MC.buildSerpentAP(false);
    M.Families["serpent"].MovementFatigue = MC.buildSerpentFatigue(false);
}

// Unified movement table resolver coordinating mount families, Spectral Knight, Pathfinder, and Tendon rite (§8.1 #12, #30).
MC.applyTendonOffset <- function( _ap, _fat, _hasPathfinder )
{
    if (!_hasPathfinder)
        return { AP = _ap, Fatigue = _fat };
    local apOut = [];
    foreach (c in _ap)
        apOut.push(c <= 0 ? c : ::Math.max(1, c - 1));
    local fatOut = [];
    foreach (c in _fat)
        fatOut.push(c <= 0 ? c : ::Math.max(1, ::Math.floor(c / 2)));
    return { AP = apOut, Fatigue = fatOut };
};

local origApplyMovement = M.applyMovement;
M.applyMovement = function( _actor, _state )
{
    _actor = MC.unwrap(_actor);
    if (_actor == null || _state == null)
        return;

    local skills = _actor.getSkills();
    local rite = skills.getSkillByID("effects.pale_embalm_rite");
    local hasTendon = rite != null && rite.hasRite("tendon");
    local hasPathfinder = skills.hasSkill("perk.pathfinder");
    local effectivePF = hasPathfinder || hasTendon;

    if (_state.Rider == "spectral")
    {
        if (_state.SavedMovement == null)
            _state.SavedMovement = { AP = _actor.m.ActionPointCosts, Fatigue = _actor.m.FatigueCosts, Levels = _actor.m.MaxTraversibleLevels };
        local ap = ::Const.SameMovementAPCost;
        local fat = ::Const.DefaultMovementFatigueCost;
        if (hasTendon)
        {
            local adj = MC.applyTendonOffset(ap, fat, hasPathfinder);
            ap = adj.AP;
            fat = adj.Fatigue;
        }
        _actor.m.ActionPointCosts = ap;
        _actor.m.FatigueCosts = fat;
        _actor.m.MaxTraversibleLevels = 3;
        if (hasTendon && rite != null)
            rite.m.MoveApplied = { AP = ap, Fatigue = fat };
        return;
    }

    local famID = _state.Family.ID;
    if (famID == "spider" || famID == "camel" || famID == "serpent")
    {
        if (_state.SavedMovement == null)
            _state.SavedMovement = { AP = _actor.m.ActionPointCosts, Fatigue = _actor.m.FatigueCosts, Levels = _actor.m.MaxTraversibleLevels };
        local ap = famID == "spider" ? MC.buildSpiderAP(effectivePF) : (famID == "serpent" ? MC.buildSerpentAP(effectivePF) : MC.buildCamelAP(effectivePF));
        local fat = famID == "spider" ? MC.buildSpiderFatigue(effectivePF) : (famID == "serpent" ? MC.buildSerpentFatigue(effectivePF) : MC.buildCamelFatigue(effectivePF));
        if (hasTendon)
        {
            local adj = MC.applyTendonOffset(ap, fat, hasPathfinder);
            ap = adj.AP;
            fat = adj.Fatigue;
        }
        _actor.m.ActionPointCosts = ap;
        _actor.m.FatigueCosts = fat;
        _actor.m.MaxTraversibleLevels = _state.Family.MaxLevels;
        if (hasTendon && rite != null)
            rite.m.MoveApplied = { AP = ap, Fatigue = fat };
        return;
    }

    origApplyMovement.call(this, _actor, _state);
    if (hasTendon && rite != null)
    {
        local ap = effectivePF ? ::Const.PathfinderMovementAPCost : _actor.m.ActionPointCosts;
        local fat = effectivePF ? ::Const.PathfinderMovementFatigueCost : _actor.m.FatigueCosts;
        local adj = MC.applyTendonOffset(ap, fat, hasPathfinder);
        _actor.m.ActionPointCosts = adj.AP;
        _actor.m.FatigueCosts = adj.Fatigue;
        rite.m.MoveApplied = { AP = adj.AP, Fatigue = adj.Fatigue };
    }
};

mod.hook("scripts/skills/effects/pale_embalm_rite_effect", function(q)
{
    q.applyMovement = @(__original) function()
    {
        __original();
        local actor = MC.unwrap(this.getContainer() != null ? this.getContainer().getActor() : null);
        if (actor != null && M.isMounted(actor))
            M.applyMovement(actor, M.getState(actor));
    };
});

// ───────────────────────── 2. All 37 Ground Mounts (V4.4 Balance: +17% Living Dur, +8–10% Rotten Dur, 13 Skeletal Piercing Resist) ─────────────────────────
// Undead Mounts (20: 13 Skeletal with Reforged skeleton piercing resistance + 7 Pure-Flesh Rotten with +8–10% durability)
M.registerMount("bone_nag", {
    Name = "骸骨驽马", Family = "horse", Tier = 1, Undead = true, Durability = 35, Value = 600,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_bone_nag_70x70.png",
    Description = "勉强拼合起来的枯骨瘦马，动作僵硬却不知疲倦。",
    TraitText = ["枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%"]
});
M.registerMount("bone_warhorse", {
    Name = "骸骨战马", Family = "horse", Tier = 2, Undead = true, Durability = 50, Value = 1100,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_bone_warhorse_70x70.png",
    Description = "以旧日战马的骸骨重新缀合而成，奔跑时听不见喘息，只有骨节相叩。",
    TraitText = ["枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%"]
});
M.registerMount("rotten_warhorse", {
    Name = "腐尸战马", Family = "horse", Tier = 2, Undead = true, Durability = 54, Value = 1000,
    Icon = "mounts/pale_mount_rotten_warhorse_70x70.png",
    Description = "半腐的战马尸骸在死灵黑线牵引下再次迈步，沉重而麻木。",
    TraitText = []
});
M.registerMount("hellfire_destrier", {
    Name = "冥火重骑马", Family = "horse", Tier = 3, Undead = true, Durability = 81, Value = 2200,
    SkeletalPiercingResist = true, FactoryArmor = "bone_barding", Icon = "mounts/pale_mount_hellfire_destrier_70x70.png",
    Description = "肋骨缝隙间跃动着冷冽冥火的高大亡灵战马，每次踏地都溅起幽蓝火星。",
    TraitText = [
        "出厂配甲：附带「骸骨马甲」",
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "冥火：近战命中骑手身体的敌人受到 10–18 点火焰伤害"
    ]
});
M.registerMount("nightmare", {
    Name = "梦魇兽", Family = "horse", Tier = 4, Undead = true, Durability = 127, Value = 3800,
    SkeletalPiercingResist = true, FactoryArmor = "nether_iron_barding", ExtraRam = 26, Icon = "mounts/pale_mount_nightmare_70x70.png",
    Description = "骸骨战马的最高阶形态，眼窝与四蹄燃烧着摄人心魄的死界幽焰。",
    TraitText = [
        "出厂配甲：附带「冥铁重铠」",
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "噩梦缠身：冲锋命中使目标决心 −15，每回合开始强制士气检定，持续 2 回合（无士气与祝圣者免疫）",
        "夜行：夜战冲锋最远 +1 格，5 格冲撞伤害 26",
        "驭主：3 阶常驻亡灵、11 级以上锁魂者、导师或尸妖王"
    ]
});
M.registerMount("rotten_wolf", {
    Name = "腐尸狼", Family = "wolf", Tier = 1, Undead = true, Durability = 33, Value = 500,
    Icon = "mounts/pale_mount_rotten_wolf_70x70.png",
    Description = "被黑线与死气缝合的恶狼尸骸，仍在夜色中嗅着血味疾奔。",
    TraitText = []
});
M.registerMount("undead_direwolf", {
    Name = "亡灵恐狼", Family = "wolf", Tier = 2, Undead = true, Durability = 40, Value = 950,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_undead_direwolf_70x70.png",
    Description = "高大凶戾的死灵恐狼，利齿间渗出令人血脉凝滞的墓地寒霜。",
    TraitText = [
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "寒牙：「撕咬」命中使目标主动值 −20，持续 1 回合"
    ]
});
M.registerMount("frenzied_hellwolf", {
    Name = "狂暴冥狼", Family = "wolf", Tier = 3, Undead = true, Durability = 68, Value = 1800,
    SkeletalPiercingResist = true, FactoryArmor = "bone_plate_beast_armor", Icon = "mounts/pale_mount_frenzied_hellwolf_70x70.png",
    Description = "在魂炉烈焰中重塑的凶暴冥狼，一旦见血便会顺势扑咬下一个猎物。",
    TraitText = [
        "出厂配甲：附带「骨片兽甲」",
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "狂猎冥牙：冲锋或撕咬击杀敌人后，本回合可再撕咬 1 次，不耗行动点（每回合限 1 次）"
    ]
});
M.registerMount("hellwolf_king", {
    Name = "冥府狼王", Family = "wolf", Tier = 4, Undead = true, Durability = 105, Value = 3200,
    SkeletalPiercingResist = true, FactoryArmor = "bone_plate_beast_armor", PassZones = 1, Icon = "mounts/pale_mount_hellwolf_king_70x70.png",
    Description = "堪比战马体格的冥府巨狼，在刀枪林立的敌阵间隙中肆意纵跃。",
    TraitText = [
        "出厂配甲：附带「骨片兽甲」",
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "狼王突进：冲锋可多穿过 1 格敌方控制区（与「铁蹄冲阵」叠加为 2 格）"
    ]
});
M.registerMount("rotten_hyena", {
    Name = "腐尸鬣狗", Family = "hyena", Tier = 1, Undead = true, Durability = 33, Value = 500,
    Icon = "mounts/pale_mount_rotten_hyena_70x70.png",
    Description = "在死灵秘术下复生的荒漠鬣狗，颚骨咬合力不减生前。",
    TraitText = []
});
M.registerMount("frenzied_rotten_hyena", {
    Name = "狂暴腐尸鬣狗", Family = "hyena", Tier = 2, Undead = true, Durability = 49, Value = 1000,
    Icon = "mounts/pale_mount_frenzied_rotten_hyena_70x70.png",
    Description = "被魂炉死气催至狂躁的巨型腐尸鬣狗，吞食尸体时连骑手也会受其死气反哺。",
    TraitText = ["反哺：「食腐」同时为骑手恢复 15 点生命值"]
});
M.registerMount("rotten_boar", {
    Name = "腐尸战猪", Family = "boar", Tier = 2, Undead = true, Durability = 65, Value = 1000,
    Icon = "mounts/pale_mount_rotten_boar_70x70.png",
    Description = "披满伤疤的死灵巨猪，冲撞时只知闷头向前碾碎一切阻挡。",
    TraitText = []
});
M.registerMount("ironmane_rotten_boar", {
    Name = "铁鬃尸猪", Family = "boar", Tier = 3, Undead = true, Durability = 108, Value = 2000,
    Icon = "mounts/pale_mount_ironmane_rotten_boar_70x70.png",
    Description = "脊背长满铁刺般钢鬃的巨型尸猪，躯壳愈是残破，冲杀愈是凶狂。",
    TraitText = ["垂死狂怒：坐骑耐久低于 50% 时，骑手近战伤害 +10%"]
});
M.registerMount("bone_camel", {
    Name = "骸骨骆驼", Family = "camel", Tier = 1, Undead = true, Durability = 40, Value = 600,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_bone_camel_70x70.png",
    Description = "沙海死气拼凑出的枯骨骆驼，行过流沙如履平地，令生马惊惧。",
    TraitText = ["枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%"]
});
M.registerMount("bone_war_camel", {
    Name = "骸骨战驼", Family = "camel", Tier = 2, Undead = true, Durability = 55, Value = 1100,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_bone_war_camel_70x70.png",
    Description = "高大沉稳的枯骨战驼，肋骨间隙任凭羽箭穿过而难伤筋骨。",
    TraitText = ["枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%"]
});
M.registerMount("rotten_spider", {
    Name = "腐尸蛛魔", Family = "spider", Tier = 1, Undead = true, Durability = 33, Value = 500,
    Icon = "mounts/pale_mount_rotten_spider_70x70.png",
    Description = "八足在死气驱动下重新爬行的亡灵蛛魔，能翻越高坡与密林。",
    TraitText = ["畏火：受到火焰伤害时额外损失 5 点耐久"]
});
M.registerMount("undead_spider", {
    Name = "亡灵蛛魔", Family = "spider", Tier = 2, Undead = true, Durability = 40, Value = 1050,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_undead_spider_70x70.png",
    Description = "魂炉强化的高阶亡灵蛛魔，每场战斗可喷吐两次黏网封锁敌阵。",
    TraitText = [
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "畏火：受到火焰伤害时额外损失 5 点耐久"
    ]
});
M.registerMount("hellhound", {
    Name = "地狱犬", Family = "hellhound", Tier = 3, Undead = true, Durability = 50, Value = 1900,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_hellhound_70x70.png",
    Description = "由死界冥犬骸骨重塑的幽冥猎犬，能径直掠过敌方控制区与矛墙直扑后排。",
    TraitText = [
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "幽冥穿行：冲锋无视控制区与矛墙，命中附带「墓森骨寒」"
    ]
});
M.registerMount("necroserpent", {
    Name = "亡灵大蛇", Family = "serpent", Tier = 2, Undead = true, Durability = 65, Value = 1350,
    SkeletalPiercingResist = true, Icon = "mounts/pale_mount_necroserpent_70x70.png",
    Description = "以黑曜骨片与古沙冢亡灵大蛇重塑的巨型蛇骑，兜帽展张时透出森寒冥光，游弋沙地与乱石如履平地。",
    TraitText = [
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "沙岩游行：沙地与崎岖地形按平地计移动消耗",
        "毒牙突咬：3 行动点、坐骑疲劳 12，射程 1–2 格，造成 35–55 点伤害并施加 2 回合「冥蛇蚀毒」"
    ]
});
M.registerMount("gilded_necroserpent", {
    Name = "鎏金墓蛇", Family = "serpent", Tier = 3, Undead = true, Durability = 100, Value = 2400,
    SkeletalPiercingResist = true, FactoryArmor = "bone_scale_serpent_armor", Icon = "mounts/pale_mount_gilded_necroserpent_70x70.png",
    Description = "在魂炉烈焰中镀上古墓暗金与绿松石徽纹的高阶亡灵大蛇，威压堪比古代沙冢卫队座驾。",
    TraitText = [
        "出厂配甲：附带「骨鳞蛇甲」",
        "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%",
        "沙岩游行：沙地与崎岖地形按平地计移动消耗",
        "毒牙突咬：3 行动点、坐骑疲劳 12，射程 1–2 格，造成 45–65 点伤害并施加 2 回合「冥蛇蚀毒」"
    ]
});

// Living Mounts (17)
M.registerMount("nag", {
    Name = "驽马", Family = "horse", Tier = 1, Undead = false, Durability = 41, Value = 350,
    Icon = "mounts/pale_mount_nag_70x70.png",
    Description = "强盗与游牧骑手常见的普通挽马，耐力一般但胜在便宜易得。",
    TraitText = []
});
M.registerMount("warhorse", {
    Name = "军马", Family = "horse", Tier = 2, Undead = false, Durability = 59, Value = 800,
    NoDaze = true, Icon = "mounts/pale_mount_warhorse_70x70.png",
    Description = "受过战阵训练的坐骑，听得懂号角，也不怕刀剑相击的声响。",
    TraitText = ["训练有素：坠马时免疫「茫然」"]
});
M.registerMount("knight_warhorse", {
    Name = "骑士战马", Family = "horse", Tier = 3, Undead = false, Durability = 95, Value = 1600,
    NoDaze = true, KeepAP = true, Icon = "mounts/pale_mount_knight_warhorse_70x70.png",
    Description = "领主马厩里精心挑选的高大战马，足以驮着全身板甲的骑士冲锋。",
    TraitText = ["驯熟：坠马时免疫「茫然」，骑手保留剩余行动点"]
});
M.registerMount("sanctum_warhorse", {
    Name = "圣廷战马", Family = "horse", Tier = 3, Undead = false, Consecrated = true, Durability = 95, Value = 1800,
    Icon = "mounts/pale_mount_sanctum_warhorse_70x70.png",
    Description = "沐浴过圣廷净世祝圣仪式的白色骏马，周身散溢着令亡灵畏缩的微光。",
    TraitText = ["圣教祝圣：排斥亡灵与亡灵法师，可缚骨转化", "圣辉：相邻亡灵的近战技能 −5"]
});
M.registerMount("unicorn", {
    Name = "独角兽", Family = "horse", Tier = 4, Undead = false, Consecrated = true, Durability = 150, Value = 3600,
    FactoryArmor = "blessed_barding", Icon = "mounts/pale_mount_unicorn_70x70.png",
    Description = "圣廷大团长所骑乘的传奇净世圣兽，额间螺旋圣角足以涤荡一切污秽死气。",
    TraitText = [
        "圣教祝圣：排斥亡灵与亡灵法师，缚骨后转化为「梦魇兽」",
        "出厂配甲：附带「祝圣马铠」",
        "圣角净化：回合开始时清除自身及 1 名相邻友军各 1 项负面状态",
        "圣辉冲锋：冲锋落点 1 格内亡灵近战技能 −10（1 回合）"
    ]
});
M.registerMount("war_boar", {
    Name = "战猪", Family = "boar", Tier = 2, Undead = false, Durability = 70, Value = 850,
    Icon = "mounts/pale_mount_war_boar_70x70.png",
    Description = "兽人驯养的凶猛巨型野猪，皮糙肉厚，冲撞力惊人。",
    TraitText = []
});
M.registerMount("ironmane_boar", {
    Name = "铁鬃战猪", Family = "boar", Tier = 3, Undead = false, Durability = 118, Value = 1700,
    Icon = "mounts/pale_mount_ironmane_boar_70x70.png",
    Description = "兽人军阀座下的庞然巨猪，受伤越重越是狂怒难当。",
    TraitText = ["垂死狂怒：坐骑耐久低于 50% 时，骑手近战伤害 +10%"]
});
M.registerMount("camel", {
    Name = "骆驼", Family = "camel", Tier = 1, Undead = false, Durability = 47, Value = 380,
    Icon = "mounts/pale_mount_camel_70x70.png",
    Description = "南方城邦与游牧民的沙漠坐骑，耐走沙地且天生令战马惊慌。",
    TraitText = []
});
M.registerMount("war_camel", {
    Name = "战驼", Family = "camel", Tier = 2, Undead = false, Durability = 65, Value = 850,
    BogTolerance = 1, Icon = "mounts/pale_mount_war_camel_70x70.png",
    Description = "城邦军官所乘的高大战驼，高耸的战鞍令骑手不易陷入轻度围困。",
    TraitText = ["高鞍：恰好 2 名相邻敌人时仍按未陷阵处理"]
});
M.registerMount("dire_mount_wolf", {
    Name = "座狼", Family = "wolf", Tier = 1, Undead = false, Durability = 35, Value = 300,
    Icon = "mounts/pale_mount_dire_mount_wolf_70x70.png",
    Description = "地精驯养的骑乘用狼，体型不大，但在林间穿行时比任何马都快。",
    TraitText = []
});
M.registerMount("tamed_direwolf", {
    Name = "驯化恐狼", Family = "wolf", Tier = 2, Undead = false, Durability = 47, Value = 750,
    Icon = "mounts/pale_mount_tamed_direwolf_70x70.png",
    Description = "经残酷驯服的北方恐狼，嗅见鲜血后撕咬格外狠辣。",
    TraitText = ["嗜血：「撕咬」对正在流血的目标伤害 +25%"]
});
M.registerMount("frenzied_direwolf", {
    Name = "狂暴恐狼", Family = "wolf", Tier = 3, Undead = false, Durability = 80, Value = 1450,
    Icon = "mounts/pale_mount_frenzied_direwolf_70x70.png",
    Description = "百战余生的凶暴恐狼坐骑，凶性难驯却能在瞬息间连续撕咬猎物。",
    TraitText = ["狂猎：「撕咬」每回合可使用 2 次"]
});
M.registerMount("tamed_hyena", {
    Name = "驯化鬣狗", Family = "hyena", Tier = 1, Undead = false, Durability = 35, Value = 300,
    Icon = "mounts/pale_mount_tamed_hyena_70x70.png",
    Description = "南方游牧民驯养的骑乘鬣狗，冲锋时极擅啃裂敌军甲胄。",
    TraitText = []
});
M.registerMount("frenzied_hyena", {
    Name = "狂暴鬣狗", Family = "hyena", Tier = 2, Undead = false, Durability = 53, Value = 800,
    Icon = "mounts/pale_mount_frenzied_hyena_70x70.png",
    Description = "嗜血成性的巨型狂暴鬣狗，借冲势扑咬时会狠狠撕开目标喉颈。",
    TraitText = ["裂喉：冲锋武器命中附带流血（每回合 10 点，持续 2 回合）"]
});
M.registerMount("spider", {
    Name = "蛛魔", Family = "spider", Tier = 1, Undead = false, Durability = 35, Value = 320,
    Icon = "mounts/pale_mount_spider_70x70.png",
    Description = "被地精套上缰绳的巨型织网蛛魔，善于在密林与高坡间吐网猎敌。",
    TraitText = ["畏火：受到火焰伤害时额外损失 5 点耐久"]
});
M.registerMount("venomfang_spider", {
    Name = "毒牙蛛魔", Family = "spider", Tier = 2, Undead = false, Durability = 47, Value = 820,
    Icon = "mounts/pale_mount_venomfang_spider_70x70.png",
    Description = "毒腺充盈的高阶织网蛛魔，喷出的黏网间混杂着致命毒液。",
    TraitText = [
        "毒牙：「吐网」定住的目标同时感染蛛毒",
        "畏火：受到火焰伤害时额外损失 5 点耐久"
    ]
});
M.registerMount("serpent_mount", {
    Name = "大蛇", Family = "serpent", Tier = 2, Undead = false, Durability = 76, Value = 950,
    Icon = "mounts/pale_mount_serpent_mount_70x70.png",
    Description = "被南方城邦精锐与荒漠游牧头目驯服的巨型荒漠毒蛇，体格粗壮矫健，穿梭沙丘与乱石毫不减速。",
    TraitText = [
        "沙岩游行：沙地与崎岖地形按平地计移动消耗",
        "毒牙突咬：3 行动点、坐骑疲劳 12，射程 1–2 格，造成 35–55 点伤害并施加 2 回合「冥蛇蚀毒」"
    ]
});

// ───────────────────────── 3. All 14 Mount Armors (35th Draft §4.6 & §5.1) ─────────────────────────
M.registerArmor("linen_caparison", {
    Name = "棉麻马衣", Families = ["horse"], Class = "light", Armor = 40, MinTier = 1, Value = 480,
    Icon = "mounts/armor/pale_marmor_linen_caparison.png",
    Description = "多层粗麻与棉絮缝成的马衣，能挡下一些划砍。"
});
M.registerArmor("mail_barding", {
    Name = "链甲马铠", Families = ["horse"], Class = "medium", Armor = 75, MinTier = 2, Value = 1200,
    Icon = "mounts/armor/pale_marmor_mail_barding.png",
    Description = "覆盖马颈与胸腹的链甲，需要受过训练的战马才能披着奔跑。"
});
M.registerArmor("knight_barding", {
    Name = "骑士板铠", Families = ["horse"], Class = "heavy", Armor = 160, MinTier = 3, Value = 2600,
    BlocksSpears = true, Icon = "mounts/armor/pale_marmor_knight_barding.png",
    Description = "整片锻打的胸铠与面甲，专为迎着枪林冲锋的骑士打造。",
    TraitText = ["挡矛：冲锋时被矛墙或迎刺命中的伤害 −25%"]
});
M.registerArmor("blessed_barding", {
    Name = "祝圣马铠", Families = ["horse"], Class = "heavy", Armor = 150, MinTier = 3, Consecrated = true, Value = 2420,
    Icon = "mounts/armor/pale_marmor_blessed_barding.png",
    Description = "刻满净世圣徽的精钢重马铠，圣光灼得亡灵坐骑不敢近身。可在古堡 3 级魂炉中堕圣重铸为「冥铁重铠」。",
    TraitText = ["圣徽护佑：鞍甲有效时骑手决心 +10", "圣教祝圣：只能给活坐骑披挂"]
});
M.registerArmor("bone_barding", {
    Name = "骸骨马甲", Families = ["horse"], Class = "medium", Armor = 65, MinTier = 2, UndeadOnly = true, BoneRepair = true, Value = 570,
    Icon = "mounts/armor/pale_marmor_bone_barding.png",
    Description = "由肋骨与肩胛叠缀成的马甲，只有不会疼痛的亡灵战马才肯披上。",
    TraitText = ["骨修：装在亡灵坐骑上时随每日防腐自动修复"]
});
M.registerArmor("nether_iron_barding", {
    Name = "冥铁重铠", Families = ["horse"], Class = "heavy", Armor = 160, MinTier = 3, UndeadOnly = true, BoneRepair = true,
    BlocksSpears = true, Value = 1450, Icon = "mounts/armor/pale_marmor_nether_iron_barding.png",
    Description = "以魂炉冥铁与兽骨叠铸的森寒重铠，胸甲正中压着一道死灵铭文。",
    TraitText = ["挡矛：冲锋时被矛墙或迎刺命中的伤害 −25%", "骨修：装在亡灵坐骑上时随每日防腐自动修复"]
});
M.registerArmor("leather_beast_armor", {
    Name = "皮革兽甲", Families = ["wolf", "hyena", "hellhound"], Class = "light", Armor = 35, MinTier = 1, Value = 230,
    Icon = "mounts/armor/pale_marmor_leather_beast.png",
    Description = "贴合猛兽肩背的厚实鞣皮护甲，不妨碍林间奔袭。"
});
M.registerArmor("spiked_beast_armor", {
    Name = "刺钉兽甲", Families = ["wolf", "hyena", "hellhound"], Class = "light", Armor = 30, MinTier = 1,
    PullThreshold = 25, PullLoss = 5, Value = 200, Icon = "mounts/armor/pale_marmor_spiked_beast.png",
    Description = "钉满倒刺与铁环的轻兽甲，令敌方长钩难以拉动坐骑。",
    TraitText = ["防抓：被钩拉或击退时坐骑只损 5 点耐久，坠马门槛降至 25%"]
});
M.registerArmor("bone_plate_beast_armor", {
    Name = "骨片兽甲", Families = ["wolf", "hyena", "hellhound"], Class = "medium", Armor = 60, MinTier = 2,
    BoneRepair = false, BoneRepairIfUndead = true, Value = 530, Icon = "mounts/armor/pale_marmor_bone_plate_beast.png",
    Description = "紧密拼合的硬骨片护甲，护住狼犬与鬣狗的颈腹要害。",
    TraitText = ["骨修：装在亡灵坐骑上时随每日防腐自动修复，装在活坐骑上时用工具修理"]
});
M.registerArmor("crude_boar_armor", {
    Name = "粗铁猪铠", Families = ["boar"], Class = "medium", Armor = 80, MinTier = 2, Value = 1280,
    Icon = "mounts/armor/pale_marmor_crude_boar.png",
    Description = "兽人铁匠砸出的厚重粗铁护片，粗糙却极其耐砸。"
});
M.registerArmor("ironmane_boar_armor", {
    Name = "铁鬃重铠", Families = ["boar"], Class = "heavy", Armor = 170, MinTier = 3,
    ChargeRange = 0, Value = 2860, Icon = "mounts/armor/pale_marmor_ironmane_boar.png",
    Description = "覆满獠牙铁板与撞角的巨型战猪重铠，令战猪全速碾撞时更具毁灭性。",
    TraitText = ["全距：鞍甲有效时保持最远冲锋距离", "猛撞：战猪冲锋撞停目标时额外造成 20–35 点冲击伤害"]
});
M.registerArmor("carpet_saddle", {
    Name = "织毯鞍衣", Families = ["camel"], Class = "light", Armor = 40, MinTier = 1,
    ChargeFatigue = -2, Value = 480, Icon = "mounts/armor/pale_marmor_carpet_saddle.png",
    Description = "南方巧匠以厚实绒毯与软革缝制的华丽鞍衣，冲锋时坐得更稳。",
    TraitText = ["稳鞍：鞍甲有效时冲锋疲劳消耗 −2"]
});
M.registerArmor("scale_camel_barding", {
    Name = "鳞甲驼铠", Families = ["camel"], Class = "medium", Armor = 75, MinTier = 2, Value = 1200,
    Icon = "mounts/armor/pale_marmor_scale_camel.png",
    Description = "南方城邦制式青铜鳞甲驼铠，甲片间隙垂着铜铃，走动时叮当作响。"
});
M.registerArmor("spider_carapace", {
    Name = "蛛甲壳片", Families = ["spider"], Class = "medium", Armor = 50, MinTier = 2,
    BoneRepair = false, BoneRepairIfUndead = true, Value = 440, Icon = "mounts/armor/pale_marmor_spider_carapace.png",
    Description = "贴合蛛魔节肢与甲壳的轻巧骨甲片，攀爬高坡时仍能随关节开合。",
    TraitText = ["轻巧贴合：保留蛛魔全地形移动", "骨修：装在亡灵蛛魔上时随每日防腐自动修复，装在活蛛魔上时用工具修理"]
});
M.registerArmor("bone_scale_serpent_armor", {
    Name = "骨鳞蛇甲", Families = ["serpent"], Class = "medium", Armor = 75, MinTier = 2,
    UndeadOnly = false, BoneRepair = false, BoneRepairIfUndead = true, Value = 650, Icon = "mounts/armor/pale_marmor_bone_scale_serpent.png",
    Description = "以打磨过的兽骨鳞片与青铜扣环串联而成的蛇颈蛇腹护甲，南方行刑官与墓地骑士都爱用它。",
    TraitText = ["骨修：装在亡灵大蛇上时随每日防腐自动修复，装在活大蛇上时用工具修理"]
});
M.registerArmor("nether_gold_serpent_armor", {
    Name = "冥金圣棺蛇铠", Families = ["serpent"], Class = "heavy", Armor = 155, MinTier = 3,
    UndeadOnly = true, BoneRepair = true, BlocksSpears = true, ChargeRange = 0, Value = 1550, Icon = "mounts/armor/pale_marmor_nether_gold_serpent.png",
    Description = "以魂炉冥金与古沙冢圣棺护板重铸的巨蛇重铠，甲片随蛇身屈伸，扑击时听得见金铁相磨。",
    TraitText = ["全距：鞍甲有效时保持最远冲锋距离", "挡矛：冲锋时被矛墙或迎刺命中的伤害 −25%", "骨修：装在亡灵坐骑上时随每日防腐自动修复"]
});

// Helper for daily maintenance modules: returns true iff this armor uses Bone Repair on the given mount.
MC.isArmorBoneRepair <- function( _armorID, _mountID = null )
{
    if (!(_armorID in M.Armors))
        return false;
    local def = M.Armors[_armorID];
    if (def.BoneRepair)
        return true;
    if (("BoneRepairIfUndead" in def) && def.BoneRepairIfUndead && _mountID != null && (_mountID in M.Mounts))
        return M.Mounts[_mountID].Undead;
    return false;
};

// ───────────────────────── 4. FactoryArmor One-Time Issuance ─────────────────────────
// Ensures FactoryArmor is granted at most once on initial mount creation (sets FactoryGiven = true).
// If _reusedArmorRecord is provided and matches def.FactoryArmor, reuses it with existing wear instead of duplicating.
MC.issueFactoryArmor <- function( _record, _reusedArmorRecord = null )
{
    if (_record == null || !(_record.Mount in M.Mounts))
        return false;
    if (_record.FactoryGiven)
        return false;
    local def = M.Mounts[_record.Mount];
    if (def.FactoryArmor == null || !(def.FactoryArmor in M.Armors))
    {
        _record.FactoryGiven = true;
        return false;
    }
    if (_record.Wreck)
    {
        _record.FactoryGiven = true;
        return false;
    }
    if (_record.Armor == def.FactoryArmor)
    {
        _record.FactoryGiven = true;
        return false;
    }
    if (_reusedArmorRecord != null && _reusedArmorRecord.Armor == def.FactoryArmor && _record.Armor == "")
    {
        M.putArmor(_record, _reusedArmorRecord);
        _record.FactoryGiven = true;
        return false;
    }
    if (_record.Armor == "")
    {
        local factory = M.newArmorRecord(def.FactoryArmor, { Source = "factory" });
        M.putArmor(_record, factory);
        _record.FactoryArmorUID <- factory.UID;
        _record.FactoryGiven = true;
        return true;
    }
    _record.FactoryGiven = true;
    return false;
};

// Locate an existing same-type factory armor either attached to _oldRecord or still unequipped in stash
// (prevents unequip-then-upgrade/bind factory armor duplication per 35th draft §5.5).
MC.claimMatchingOwnedFactoryArmor <- function( _oldRecord, _oldAttachedArmor, _targetArmorID )
{
    if (_targetArmorID == null || _targetArmorID == "")
        return null;
    if (_oldAttachedArmor != null && _oldAttachedArmor.Armor == _targetArmorID)
        return _oldAttachedArmor;
    if (_oldRecord != null && ("FactoryArmorUID" in _oldRecord) && typeof _oldRecord.FactoryArmorUID == "string" && _oldRecord.FactoryArmorUID != "")
    {
        local stashed = this.findStashArmorByUID(_oldRecord.FactoryArmorUID);
        if (stashed != null)
        {
            local aRec = stashed.getRecord();
            if (aRec != null && aRec.Armor == _targetArmorID)
            {
                ::World.Assets.getStash().remove(stashed);
                return aRec;
            }
        }
    }
    return null;
};

// Wrap M.newRecord so newly created non-pet/non-wreck/non-temp mounts automatically receive
// their FactoryArmor once and set record.FactoryGiven = true.
local origNewRecord = M.newRecord;
M.newRecord = function( _mountID, _options = null )
{
    local explicitNoFactory = _options != null && (
        ("FactoryGiven" in _options && _options.FactoryGiven)
        || ("Wreck" in _options && _options.Wreck)
        || ("Temporary" in _options && _options.Temporary)
        || ("PetOrigin" in _options && _options.PetOrigin != null && _options.PetOrigin != "")
        || ("PetUID" in _options && _options.PetUID != null && _options.PetUID != "")
        || ("PetTypeKey" in _options && _options.PetTypeKey != null && _options.PetTypeKey != "")
        || ("Source" in _options && (
            _options.Source == "pet"
            || _options.Source == "pet_saddle"
            || _options.Source == "raised_temp"
            || _options.Source == "spectral_recondense"
            || _options.Source == "temp"
            || _options.Source == "native"
        ))
    );
    local rec = origNewRecord.call(this, _mountID, _options);
    if (explicitNoFactory)
        rec.FactoryGiven = true;
    else if (!rec.FactoryGiven && !rec.Wreck && rec.Armor == "")
        MC.issueFactoryArmor(rec);
    return rec;
};

// ───────────────────────── 5. Night Charge Range, Startle Block & Rider Checks ─────────────────────────
// Camel Startle (§4.1 & §12 #30): enemy camel within 2 tiles blocks horse-family riders from charging
// (covers both physical pale_mounted_charge and Spectral Phase Charge).
local origGetChargeBlock = M.getChargeBlock;
M.getChargeBlock = function( _actor )
{
    local block = origGetChargeBlock.call(this, _actor);
    if (block != null)
        return block;
    local state = this.getState(_actor);
    if (state != null && state.Riding && (state.Family.ID == "horse" || state.Family.IsHorse) && this.isStartled(_actor))
        return "附近有敌方骆驼惊马";
    return null;
};
local origChargeRange = M.chargeRange;
M.chargeRange = function( _state )
{
    local range = origChargeRange.call(this, _state);
    if (_state != null && _state.Mount != null && _state.Mount.ID == "nightmare" && MC.isNightBattle())
        range += 1;
    return range;
};

// Gate Nightmare's 5th-tile ExtraRam (26) to night battles so daytime Wheel About caps at normal Horse max (18).
local origRamInput = M.ramInput;
M.ramInput = function( _actor, _state, _distance, _turned, _startled, _pincerTier = 0, _target = null )
{
    local input = origRamInput.call(this, _actor, _state, _distance, _turned, _startled, _pincerTier, _target);
    if (_state != null && _state.Mount != null && _state.Mount.ID == "nightmare" && !MC.isNightBattle())
        input.ExtraRam = null;
    return input;
};

MC.canRideNightmare <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    if (M.isMentor(_actor))
        return true;
    // Enemy champion Ancient Legatus or captured Nightmare pet rider.
    if (!_actor.isPlayerControlled() && _actor.m.IsMiniboss)
        return true;
    local flags = _actor.getFlags();
    if (flags.has("PaleCapturedNightmare") || flags.has("PaleIsLich"))
        return true;
    // Promoted Lich King pet entity.
    try
    {
        if (_actor.getSkills().hasSkill("effects.pale_dead_command") && !_actor.isPlayerControlled())
            return true;
        if ("isLich" in S && "mainPet" in S && S.mainPet() != null && S.isLich(S.mainPet())
            && "isDeployed" in S && S.isDeployed(S.mainPet(), _actor))
            return true;
    }
    catch (e) {}
    // Registered Legatus variants have an explicit mount and no roster background.
    local candidate = null;
    try { candidate = _actor.m.PaleMountCandidate; } catch (e) {}
    if (!_actor.isPlayerControlled() && candidate != null && candidate.Unit == "rf_skeleton_legatus"
        && candidate.Mount == "nightmare")
        return true;
    // Scourge Lv >= 11 Soulbound.
    if ("isSoulbound" in S && S.isSoulbound(_actor))
        return _actor.getLevel() >= 11;
    // Champion T3 permanent undead.
    if ("getUndeadTier" in S && S.getUndeadTier(_actor) >= 3)
        return true;
    return false;
};

M.on("ride.check", function( _context )
{
    if (!_context.Result.OK)
        return;
    local actor = MC.unwrap(_context.Actor);
    local mount = _context.Mount;
    if (actor == null || mount == null)
        return;

    // Consecrated mounts reject undead and necromancers (including the Mentor) until bone-bound.
    if (mount.Consecrated && ("isForbiddenFromConsecrated" in S) && S.isForbiddenFromConsecrated(actor))
    {
        _context.Result.OK = false;
        _context.Result.Reason = "祝圣坐骑排斥亡灵与亡灵法师，须先缚骨转化";
        return;
    }

    // Nightmare requires T3 permanent undead, Lv>=11 Soulbound, Mentor, or promoted Lich King.
    if (mount.ID == "nightmare" && !MC.canRideNightmare(actor))
    {
        _context.Result.OK = false;
        _context.Result.Reason = "梦魇兽只听命于 3 阶常驻亡灵、11 级以上锁魂者、导师或已晋升的尸妖王";
        return;
    }
});

// ───────────────────────── 6. Family Active Skills & Rules ─────────────────────────
M.SkillRules[MC.BiteID] <- { Mounted = false, Locked = false, Disengage = false };
M.SkillRules[MC.SerpentBiteID] <- { Mounted = false, Locked = false, Disengage = false };
M.SkillRules[MC.DevourID] <- { Mounted = false, Locked = false, Disengage = false };
M.SkillRules[MC.WebID] <- { Mounted = false, Locked = false, Disengage = false };
M.SkillRules[MC.SpectralChargeID] <- { Mounted = false, Locked = false, Disengage = false };
M.NonPhysicalSkills[MC.SpectralChargeID] <- true;

MC.isSpectralKnight <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    if (_actor.getSkills().hasSkill("effects.pale_spectral_ride"))
        return true;
    try
    {
        local bg = _actor.getBackground();
        if (bg != null && bg.getID() == "background.pale_spectral_knight")
            return true;
    }
    catch (e) {}
    return false;
};

MC.syncFamilySkills <- function( _actor, _state )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return;
    local skills = _actor.getSkills();
    local riding = _state != null && _state.Riding;
    local famID = riding ? _state.Family.ID : "";

    if (famID == "wolf")
    {
        if (!skills.hasSkill(this.BiteID))
            skills.add(::new("scripts/skills/actives/pale_mount_bite"));
    }
    else
        skills.removeByID(this.BiteID);

    if (famID == "serpent")
    {
        if (!skills.hasSkill(this.SerpentBiteID))
            skills.add(::new("scripts/skills/actives/pale_mount_serpent_bite"));
    }
    else
        skills.removeByID(this.SerpentBiteID);

    if (famID == "hyena")
    {
        if (!skills.hasSkill(this.DevourID))
            skills.add(::new("scripts/skills/actives/pale_mount_devour"));
    }
    else
        skills.removeByID(this.DevourID);

    if (famID == "spider")
    {
        if (!skills.hasSkill(this.WebID))
            skills.add(::new("scripts/skills/actives/pale_mount_web"));
    }
    else
        skills.removeByID(this.WebID);

    if (riding && _state.Rider == "spectral" && _state.Family.Charge != null)
    {
        if (!skills.hasSkill(this.SpectralChargeID))
        {
            local sk = ::new("scripts/skills/actives/pale_mounted_charge");
            try
            {
                sk.configureSpectralPhase();
            }
            catch (e)
            {
                ::logError("[PaleSovereign] configureSpectralPhase failed: " + e);
            }
            skills.add(sk);
        }
    }
    else if (!riding)
    {
        skills.removeByID(this.SpectralChargeID);
    }
};

M.on("rider.attached", function( _context )
{
    local actor = MC.unwrap(_context.Actor);
    local state = _context.State;
    if (actor == null || state == null)
        return;
    if (MC.isSpectralKnight(actor))
    {
        state.Rider = "spectral";
        M.applyMovement(actor, state);
    }
    MC.syncFamilySkills(actor, state);
});

M.on("rider.detached", function( _context )
{
    local actor = MC.unwrap(_context.Actor);
    if (actor == null)
        return;
    MC.syncFamilySkills(actor, null);
});

M.on("rider.dismounting", function( _context )
{
    local actor = MC.unwrap(_context.Actor);
    if (actor == null)
        return;
    local spectral = actor.getSkills().getSkillByID("effects.pale_spectral_ride");
    if (spectral != null)
        spectral.handleDismounting(_context);
});

M.on("rider.dismounted", function( _context )
{
    local actor = MC.unwrap(_context.Actor);
    if (actor == null)
        return;
    MC.syncFamilySkills(actor, null);
    MC.refreshHolyAuras();
});

// ───────────────────────── 7. Mount & Armor Combat Specials ─────────────────────────
// Extend pale_tier_status to support the 4 mount status effects with real icons & tooltips.
mod.hook("scripts/skills/effects/pale_tier_status", function(q)
{
    q.m.VenomRound <- -1;
    q.m.StrongVenom <- false;

    q.configure = @(__original) function( _kind )
    {
        __original(_kind);
        switch (_kind)
        {
            case "mount_nightmare_haunt":
                this.m.Name = "噩梦缠身";
                this.m.Description = "梦魇幽焰侵蚀心智：决心 −15，每回合开始强制士气检定。";
                this.m.Icon = "skills/pale_mount_nightmare_haunt.png";
                this.m.IconDisabled = "skills/pale_mount_nightmare_haunt.png";
                this.m.Turns = 2;
                break;
            case "mount_frost_fang":
                this.m.Name = "寒牙";
                this.m.Description = "冰寒利齿麻痹筋骨：主动值 −20。";
                this.m.Icon = "skills/pale_mount_frost_fang.png";
                this.m.IconDisabled = "skills/pale_mount_frost_fang.png";
                this.m.Turns = 1;
                break;
            case "mount_holy_aura":
                this.m.Name = "圣辉压制";
                this.m.Description = "相邻圣廷战马的净世圣辉灼烧死躯：近战技能 −5。";
                this.m.Icon = "skills/pale_mount_holy_aura.png";
                this.m.IconDisabled = "skills/pale_mount_holy_aura.png";
                this.m.Turns = 1;
                break;
            case "mount_holy_dive":
            case "mount_holy_charge":
                // Both sources share one debuff slot. A gryphon also dazzles ranged attackers.
                this.m.ID = "effects.pale_mount_holy_charge_status";
                this.m.Name = _kind == "mount_holy_dive" ? "圣裁天降" : "圣辉冲锋";
                this.m.Description = _kind == "mount_holy_dive" ? "圣廷狮鹫俯冲的圣光晃乱魂火，近战与远程技能各 −10。" : "独角兽的冲锋圣光晃乱魂火：近战技能 −10。";
                this.m.Icon = "skills/pale_mount_holy_charge.png";
                this.m.IconDisabled = "skills/pale_mount_holy_charge.png";
                this.m.Turns = 1;
                break;
            case "mount_serpent_venom":
                this.m.Name = "冥蛇蚀毒";
                this.m.Description = "巨蛇剧毒渗入血脉：每回合结束或等待时受到 10 点无视护甲毒伤，主动值 −15。";
                this.m.Icon = "skills/pale_mount_serpent_venom.png";
                this.m.IconDisabled = "skills/pale_mount_serpent_venom.png";
                this.m.Turns = 2;
                break;
        }
    };

    q.onUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        switch (this.m.Kind)
        {
            case "mount_nightmare_haunt":
                _properties.Bravery -= 15;
                break;
            case "mount_frost_fang":
                _properties.Initiative -= 20;
                break;
            case "mount_holy_aura":
                _properties.MeleeSkill -= 5;
                break;
            case "mount_holy_dive":
                _properties.RangedSkill -= 10;
                _properties.MeleeSkill -= 10;
                break;
            case "mount_holy_charge":
                _properties.MeleeSkill -= 10;
                break;
            case "mount_serpent_venom":
                _properties.Initiative -= this.m.StrongVenom?19:15;
                break;
        }
    };

    q.onRefresh = @(__original) function()
    {
        if (this.m.Kind == "mount_nightmare_haunt" || this.m.Kind == "mount_serpent_venom")
        {
            this.m.Turns = 2;
            return;
        }
        if (this.m.Kind == "mount_frost_fang" || this.m.Kind == "mount_holy_charge" || this.m.Kind == "mount_holy_dive" || this.m.Kind == "mount_holy_aura")
        {
            this.m.Turns = 1;
            return;
        }
        __original();
    };

    q.onTurnStart = @(__original) function()
    {
        if (__original != null)
            __original();
        if (this.m.Kind == "mount_nightmare_haunt")
        {
            local actor = MC.unwrap(this.getContainer() != null ? this.getContainer().getActor() : null);
            if (actor != null && actor.isAlive() && !actor.isDying() && !MC.isNightmareHauntImmune(actor))
                actor.checkMorale(-1, 0);
        }
    };

    // 蛇毒和流血一样在行动结束或等待时发作，每轮一次。放在回合开始会把刚轮到的人当场毒死，行动条随之锁住，战斗卡死
    q.applyVenom <- function()
    {
        if (this.m.VenomRound == ::Time.getRound())
            return;
        this.m.VenomRound = ::Time.getRound();
        local actor = MC.unwrap(this.getContainer() != null ? this.getContainer().getActor() : null);
        if (actor == null || !actor.isAlive() || actor.isDying() || actor.getCurrentProperties().IsImmuneToPoison)
            return;
        local hit = clone ::Const.Tactical.HitInfo;
        hit.DamageRegular = this.m.StrongVenom?12:10;
        hit.DamageArmor = 0;
        hit.DamageDirect = 1.0;
        hit.DamageFatigue = 0;
        hit.BodyPart = ::Const.BodyPart.Body;
        hit.BodyDamageMult = 1.0;
        hit.Injuries = null;
        hit.InjuryThresholdMult = 0.0;
        hit.FatalityChanceMult = 0.0;
        hit.Tile = actor.isPlacedOnMap() ? actor.getTile() : null;
        hit.PaleMountPhysical <- false;
        actor.onDamageReceived(actor, this, hit);
    };

    q.onWaitTurn = @(__original) function()
    {
        if (__original != null)
            __original();
        if (this.m.Kind == "mount_serpent_venom")
            this.applyVenom();
    };

    q.onTurnEnd = @(__original) function()
    {
        if (this.m.Kind == "mount_holy_aura")
            return;
        __original();
        if (this.m.Kind == "mount_serpent_venom")
            this.applyVenom();
    };

    q.getTooltip = @(__original) function()
    {
        if (this.m.Kind == "mount_holy_aura")
            return this.skill.getTooltip();
        return __original();
    };
});

MC.applyMountStatus <- function( _target, _kind, strong=false )
{
    _target = this.unwrap(_target);
    if (_target == null || !_target.isAlive() || _target.isDying())
        return false;
    local skills = _target.getSkills();
    local id = "effects.pale_" + (_kind == "mount_holy_dive" ? "mount_holy_charge" : _kind) + "_status";
    local function enhance(eff)
    {
        if (strong && _kind=="mount_serpent_venom")
        {
            eff.m.StrongVenom=true;
            eff.m.Description="巨蛇的鼓毒囊使毒性增强。每回合结束或等待时受到 12 点无视护甲的毒伤，主动值 −19。";
        }
    }
    local existing = skills.getSkillByID(id);
    if (existing != null)
    {
        enhance(existing);
        if (strong) skills.update();
        if (_kind == "mount_holy_dive" && existing.m.Kind == "mount_holy_charge")
        {
            existing.configure(_kind);
            skills.update();
        }
        existing.onRefresh();
        return true;
    }
    local eff = ::new("scripts/skills/effects/pale_tier_status");
    eff.configure(_kind);
    enhance(eff);
    skills.add(eff);
    return true;
};

MC.isNightmareHauntImmune <- function( _target )
{
    _target = this.unwrap(_target);
    if (_target == null || _target.getMoraleState() == ::Const.MoraleState.Ignore)
        return true;
    local skills = _target.getSkills();
    foreach (effID in M.MoraleImmuneEffects)
        if (skills.hasSkill(effID))
            return true;
    return false;
};

MC.isUndeadEntity <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    return _actor.getFlags().has("undead") || _actor.getFlags().has("PalePermanentUndead")
        || ("isUndeadTarget" in S && S.isUndeadTarget(_actor));
};

// Sanctum Warhorse Holy Aura: adjacent enemy undead get MeleeSkill -5.
MC.refreshHolyAuras <- function()
{
    if (!::Tactical.isActive() || M.Battle == null || !M.Battle.HasRiders)
        return;
    local sources = [];
    foreach (riderRef in M.Battle.Riders)
    {
        local r = this.unwrap(riderRef);
        if (r == null || !r.isAlive() || r.isDying() || !r.isPlacedOnMap())
            continue;
        local st = M.getState(r);
        if (st != null && st.Riding && st.Mount.ID == "sanctum_warhorse")
            sources.push(r);
    }
    local hadAura = ("HadHolyAura" in M.Battle) && M.Battle.HadHolyAura;
    if (sources.len() == 0 && !hadAura)
        return;
    M.Battle.HadHolyAura <- sources.len() > 0;

    foreach (faction in ::Tactical.Entities.getAllInstances())
    {
        foreach (actor in faction)
        {
            if (actor == null || !actor.isAlive() || actor.isDying() || !actor.isPlacedOnMap())
                continue;
            local skills = actor.getSkills();
            local hasAura = skills.hasSkill("effects.pale_mount_holy_aura_status");
            if (!this.isUndeadEntity(actor))
            {
                if (hasAura)
                    skills.removeByID("effects.pale_mount_holy_aura_status");
                continue;
            }
            local nearSource = false;
            foreach (src in sources)
            {
                if (!actor.isAlliedWith(src) && actor.getTile().getDistanceTo(src.getTile()) == 1)
                {
                    nearSource = true;
                    break;
                }
            }
            if (nearSource && !hasAura)
                this.applyMountStatus(actor, "mount_holy_aura");
            else if (!nearSource && hasAura)
                skills.removeByID("effects.pale_mount_holy_aura_status");
        }
    }
};

// Unicorn Horn Cleanse priority: stun > net/web/root > daze > stagger > bleed > poison.
MC.CleanseGroups <- [
    ["effects.stunned"],
    ["effects.net", "effects.web", "effects.rooted"],
    ["effects.dazed"],
    ["effects.staggered"],
    ["effects.bleeding", "effects.pale_mounted_bleed"],
    ["effects.spider_poison", "effects.goblin_poison", "effects.pale_corpse_poison", "effects.pale_mount_serpent_venom_status"]
];

MC.findHighestCleanseDebuff <- function( _actor )
{
    if (_actor == null || !_actor.isAlive() || _actor.isDying())
        return null;
    local skills = _actor.getSkills();
    foreach (prio, group in this.CleanseGroups)
    {
        foreach (id in group)
        {
            local sk = skills.getSkillByID(id);
            if (sk != null && !sk.isGarbage())
                return { Priority = prio, Skill = sk, ID = id };
        }
    }
    return null;
};

MC.cleanseOneDebuff <- function( _actor, _pick )
{
    if (_actor == null || _pick == null)
        return null;
    local name = _pick.Skill.getName();
    local skills = _actor.getSkills();
    skills.removeByID(_pick.ID);
    if (_pick.ID == "effects.net" || _pick.ID == "effects.web" || _pick.ID == "effects.rooted")
    {
        skills.removeByID("actives.break_free");
        try
        {
            _actor.getSprite("status_rooted").Visible = false;
            _actor.getSprite("status_rooted_back").Visible = false;
        }
        catch (e) {}
    }
    skills.collectGarbage();
    skills.update();
    _actor.setDirty(true);
    return name;
};

MC.runUnicornCleanse <- function( _rider )
{
    if (_rider == null || !_rider.isAlive() || _rider.isDying() || !_rider.isPlacedOnMap())
        return;

    local selfPick = this.findHighestCleanseDebuff(_rider);
    if (selfPick != null)
    {
        local removed = this.cleanseOneDebuff(_rider, selfPick);
        if (removed != null && !_rider.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_rider) + " 的独角兽圣角净化了自身的【" + removed + "】");
    }

    // Choose at most 1 adjacent ally: highest priority debuff -> lowest HP% -> lowest entity ID.
    local bestAlly = null;
    local bestPick = null;
    local tile = _rider.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        local ally = next.getEntity();
        if (ally == null || !ally.isAlive() || ally.isDying() || !ally.isAlliedWith(_rider) || ally.getID() == _rider.getID())
            continue;
        local pick = this.findHighestCleanseDebuff(ally);
        if (pick == null)
            continue;
        if (bestAlly == null
            || pick.Priority < bestPick.Priority
            || (pick.Priority == bestPick.Priority && ally.getHitpointsPct() < bestAlly.getHitpointsPct())
            || (pick.Priority == bestPick.Priority && ally.getHitpointsPct() == bestAlly.getHitpointsPct() && ally.getID() < bestAlly.getID()))
        {
            bestAlly = ally;
            bestPick = pick;
        }
    }
    if (bestAlly != null && bestPick != null)
    {
        local removed = this.cleanseOneDebuff(bestAlly, bestPick);
        if (removed != null && (!_rider.isHiddenToPlayer() || !bestAlly.isHiddenToPlayer()))
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_rider) + " 的独角兽圣角净化了 " + ::Const.UI.getColorizedEntityName(bestAlly) + " 身上的【" + removed + "】");
    }
};

// Charge hit & end listeners for Nightmare Haunt, Frenzied Hyena Throat Tear, Ironmane Boar Armor collision,
// Frenzied Hellwolf kill free bite, and Unicorn Holy Charge.
M.on("charge.hit", function( _context )
{
    local charge = _context.Charge;
    if (charge == null || charge.State == null)
        return;
    local rider = MC.unwrap(charge.Rider);
    local target = MC.unwrap(charge.Target);
    if (rider == null || target == null || !target.isAlive() || target.isDying())
        return;

    local mountID = charge.State.Mount.ID;

    // Nightmare Haunt (-15 Bravery 2t + turn-start morale check; refresh only; immune if Ignore or blessed).
    if (mountID == "nightmare" && !MC.isNightmareHauntImmune(target))
        MC.applyMountStatus(target, "mount_nightmare_haunt");

    // Frenzied Hyena Throat Tear (10/turn bleed for 2 turns).
    if (mountID == "frenzied_hyena" && !target.getCurrentProperties().IsImmuneToBleeding)
    {
        local bleed = ::new("scripts/skills/effects/pale_mounted_bleed_effect");
        bleed.m.Damage = 10;
        target.getSkills().add(bleed);
    }

    // Ironmane Boar Armor collision bonus: +20-35 blunt impact damage when target is blocked (requires ArmorVal > 0).
    local activeArmor = M.getActiveArmor(charge.State);
    if (activeArmor != null && activeArmor.ID == "ironmane_boar_armor" && charge.Blocked)
    {
        local bonus = ::Math.rand(20, 35);
        local hit = M.makeHit(bonus, 0.2);
        hit.Injuries = ::Const.Injury.BluntBody;
        target.onDamageReceived(rider, charge.Skill, hit);
        M.log(rider, "的铁鬃重铠将受阻的" + ::Const.UI.getColorizedEntityName(target) + "撞出额外 [b]" + bonus + "[/b] 点冲击伤害");
    }
});

M.on("charge.end", function( _context )
{
    local charge = _context.Charge;
    if (charge == null || charge.State == null)
        return;
    local rider = MC.unwrap(charge.Rider);
    if (rider == null || !rider.isAlive() || rider.isDying())
        return;
    local mountID = charge.State.Mount.ID;

    // Frenzied Hellwolf: charge kill grants up to 1 free bite this turn (still costs Fatigue).
    if (mountID == "frenzied_hellwolf" && charge.Killed && charge.Ram != null && charge.State.Riding)
    {
        local bite = rider.getSkills().getSkillByID(MC.BiteID);
        if (bite != null)
        {
            try
            {
                bite.grantFreeBite();
            }
            catch (e)
            {
                ::logError("[PaleSovereign] grantFreeBite failed: " + e);
            }
        }
    }

    // One non-stacking Holy Charge per adjacent undead enemy.
    local holyDive = mountID == "sanctum_gryphon" && M.isDiveCharge(charge);
    if ((mountID == "unicorn" || holyDive) && !charge.Repelled && charge.Ram != null && rider.isPlacedOnMap())
    {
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
                MC.applyMountStatus(enemy, holyDive ? "mount_holy_dive" : "mount_holy_charge");
        }
    }
});

// Hook pale_mounted_racial for Blessed Barding (+10 Bravery), Ironmane Boar Dying Fury (+10% melee dmg <50% dur),
// Unicorn Horn Cleanse (onTurnStart), and Sanctum Warhorse Holy Aura refresh.
mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        __original();
        MC.refreshHolyAuras();
    };

    q.onTurnStart = @(__original) function()
    {
        __original();
        local state = this.getRide();
        if (state != null && state.Mount.ID == "unicorn")
            MC.runUnicornCleanse(this.getRider());
        MC.refreshHolyAuras();
    };

    q.onUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        local state = this.getRide();
        if (state == null)
            return;
        local activeArmor = M.getActiveArmor(state);
        if (activeArmor != null && activeArmor.ID == "blessed_barding")
            _properties.Bravery += 10;
    };

    q.onAnySkillUsed = @(__original) function( _skill, _targetEntity, _properties )
    {
        __original(_skill, _targetEntity, _properties);
        local state = this.getRide();
        if (state == null || _skill == null || !_skill.isAttack() || _skill.isRanged())
            return;
        local id = state.Mount.ID;
        if ((id == "ironmane_boar" || id == "ironmane_rotten_boar") && state.Record.Dur * 2 < state.Record.DurMax)
            _properties.DamageTotalMult *= 1.10;
    };
});

// Hook actor for Hellfire Destrier fire reflect (melee body hit -> 10-18 fire dmg to attacker),
// Spider fire vulnerability (+5 durability loss on actual >0 fire damage), and Holy Aura movement/death refresh.
MC.isFireDamageHit <- function( _skill, _hitInfo )
{
    try
    {
        if ("DamageType" in _hitInfo && _hitInfo.DamageType == ::Const.Damage.DamageType.Burning)
            return true;
    }
    catch (e) {}
    if (_skill != null)
    {
        try
        {
            if (_skill.getDamageType().contains(::Const.Damage.DamageType.Burning))
                return true;
        }
        catch (e) {}
        local sid = "";
        try { sid = _skill.getID(); } catch (e) {}
        if (sid == "actives.throw_fire_bomb" || sid == "actives.fire_handgonne" || sid == "effects.pale_coldfire")
            return true;
    }
    try
    {
        if (_hitInfo.Injuries == ::Const.Injury.Burning)
            return true;
    }
    catch (e) {}
    return false;
};

MC.ReflectingHellfire <- false;

mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
    {
        local state = this.m.PaleMountState;
        local ridingBefore = state != null && state.Riding;
        local shell = ridingBefore && M.giantShellIntact(state);
        local ret = __original(_attacker, _skill, _hitInfo);
        if (!ridingBefore || state == null)
            return ret;

        local actualDmg = (_hitInfo.DamageInflictedHitpoints + _hitInfo.DamageInflictedArmor).tointeger();

        // Spider fire vulnerability: actual fire damage > 0 causes extra 5 mount durability loss (immune/0 skips).
        if (!("FHHit" in _hitInfo) && !shell && state.Riding && state.Family.ID == "spider" && actualDmg > 0
            && !this.getCurrentProperties().IsImmuneToFire && MC.isFireDamageHit(_skill, _hitInfo))
        {
            local loss = ::Math.min(state.Record.Dur, M.Traits.hasTrait(state.Record,"spider_dry_shell")?8:5);
            if (loss > 0)
            {
                state.Record.Dur -= loss;
                M.log(this, "的" + state.Mount.Name + "畏火灼伤，额外损失 [b]" + loss + "[/b] 点耐久（" + state.Record.Dur + " / " + state.Record.DurMax + "）");
                M.emit("mount.damaged", { Actor = this, State = state, Durability = loss, Armor = 0 });
                if (state.Record.Dur <= 0)
                {
                    state.Record.Dur = 0;
                    state.Destroyed = true;
                    state.PendingDismount = "destroyed";
                    if (this.isAlive() && !this.isDying())
                        M.dismount(this, "destroyed");
                }
            }
        }

        // Hellfire Destrier: melee body hit reflects 10-18 fire damage to melee attacker.
        if (!MC.ReflectingHellfire && state.Mount.ID == "hellfire_destrier"
            && _hitInfo.BodyPart == ::Const.BodyPart.Body && _skill != null && _skill.isAttack() && !_skill.isRanged()
            && _attacker != null && !::MSU.isNull(_attacker) && _attacker.isAlive() && !_attacker.isDying()
            && _attacker.getID() != this.getID() && !_attacker.getCurrentProperties().IsImmuneToFire)
        {
            local dmg = ::Math.rand(10, 18);
            local fireHit = clone ::Const.Tactical.HitInfo;
            fireHit.DamageRegular = dmg * _attacker.getCurrentProperties().DamageReceivedFireMult;
            fireHit.DamageArmor = dmg;
            fireHit.DamageDirect = 0.25;
            try { fireHit.DamageType = ::Const.Damage.DamageType.Burning; } catch (e) {}
            fireHit.BodyPart = ::Const.BodyPart.Body;
            fireHit.BodyDamageMult = 1.0;
            fireHit.FatalityChanceMult = 0.0;
            fireHit.Injuries = ::Const.Injury.Burning;
            fireHit.PaleMountPhysical <- false;
            MC.ReflectingHellfire = true;
            try
            {
                if (!this.isHiddenToPlayer() || !_attacker.isHiddenToPlayer())
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(this) + " 的冥火重骑马冥火反噬，灼伤 " + ::Const.UI.getColorizedEntityName(_attacker));
                if (::Elemental.enabled()) ::Elemental.deal(_attacker,this,null,2,dmg,"reflect",-1,false);
                else _attacker.onDamageReceived(this, null, fireHit);
            }
            catch (e) {}
            MC.ReflectingHellfire = false;
        }

        return ret;
    };

    q.onMovementFinish = @(__original) function( _tile )
    {
        __original(_tile);
        MC.refreshHolyAuras();
    };

    q.kill = @(__original) function( _killer = null, _skill = null, _fatalityType = ::Const.FatalityType.None, _silent = false )
    {
        __original(_killer, _skill, _fatalityType, _silent);
        MC.refreshHolyAuras();
    };
});

// ───────────────────────── 8. Spectral Phase Charge (灵体贯阵, §7.3) ─────────────────────────
MC.canSpectralTraverse <- function( _actor, _from, _to, _targetTile )
{
    if (_to == null || ::Math.abs(_to.Level - _from.Level) > 3)
        return false;
    if (_actor.isPlayerControlled() && !_to.IsVisibleForPlayer)
        return false;
    local terrain = ::Const.Tactical.TerrainType;
    if (_to.Type == terrain.Impassable || _to.Type == terrain.DeepWater)
        return false;
    // Cannot pass through the main target itself.
    if (_to.ID == _targetTile.ID)
        return false;
    // Empty tiles or actor-occupied tiles are traversable; non-actor obstacles are blocked.
    return _to.IsEmpty || _to.IsOccupiedByActor;
};

MC.spectralPassDamage <- function( _actor )
{
    local bravery = 0;
    try { bravery = _actor.getCurrentProperties().getBravery(); } catch (e) { bravery = _actor.getBaseProperties().Bravery; }
    local phase=M.isMounted(_actor) && _actor.getSkills().hasSkill("trait.pale_ghost_phase_ride");
    return ::Math.max(0, M.floor(bravery * 0.15 * (phase?1.05:1.0)).tointeger());
};

MC.spectralSoulImpact <- function( _actor )
{
    local bravery = 0;
    try { bravery = _actor.getCurrentProperties().getBravery(); } catch (e) { bravery = _actor.getBaseProperties().Bravery; }
    local phase=M.isMounted(_actor) && _actor.getSkills().hasSkill("trait.pale_ghost_phase_ride");
    return ::Math.max(0, M.floor(bravery * (M.hasPerk(_actor, "Hooves") ? 0.20 : 0.15) * (phase?1.05:1.0)).tointeger());
};

MC.planSpectralCharge <- function( _actor, _targetTile, _origin = null )
{
    local plans = [], state = M.getState(_actor);
    if (state == null || !state.Riding || state.Rider != "spectral" || state.Family.Charge == null || !_targetTile.IsOccupiedByActor)
        return plans;
    local target = _targetTile.getEntity(), attack = M.getChargeAttack(_actor);
    if (!target.isAlive() || !target.isAttackable() || target.isAlliedWith(_actor) || attack == null)
        return plans;
    local origin = _origin == null ? _actor.getTile() : _origin;
    local range = M.chargeRange(state);
    if (range < 2 || origin.getDistanceTo(_targetTile) > range + 1)
        return plans;
    local brace = M.canBrace(target, _actor);
    local walkers = M.getPincerWalkers(_actor, target);

    for (local dir = 0; dir < 6; ++dir)
    {
        for (local length = 2; length <= range; ++length)
        {
            local turns = [[-1, dir]];
            for (local at = 1; at < length; ++at)
            {
                turns.push([at, (dir + 1) % 6]);
                turns.push([at, (dir + 5) % 6]);
            }
            foreach (turn in turns)
            {
                local path = [], tile = origin, curDir = dir, ok = true;
                local passedEnemies = [], seenEnemyIDs = {};
                for (local i = 0; i < length; ++i)
                {
                    if (i == turn[0])
                        curDir = turn[1];
                    if (!tile.hasNextTile(curDir))
                    {
                        ok = false;
                        break;
                    }
                    local next = tile.getNextTile(curDir);
                    local isLast = (i == length - 1);
                    if (isLast)
                    {
                        // Landing tile must be strictly empty and passable.
                        if (!next.IsEmpty || ::Math.abs(next.Level - tile.Level) > 3
                            || (_actor.isPlayerControlled() && !next.IsVisibleForPlayer)
                            || next.Type == ::Const.Tactical.TerrainType.Impassable
                            || next.Type == ::Const.Tactical.TerrainType.DeepWater)
                        {
                            ok = false;
                            break;
                        }
                    }
                    else
                    {
                        if (!this.canSpectralTraverse(_actor, tile, next, _targetTile))
                        {
                            ok = false;
                            break;
                        }
                        if (next.IsOccupiedByActor)
                        {
                            local occ = next.getEntity();
                            if (occ != null && occ.isAlive() && !occ.isDying() && !occ.isAlliedWith(_actor))
                            {
                                local oid = occ.getID();
                                if (oid in seenEnemyIDs)
                                {
                                    ok = false;
                                    break;
                                }
                                seenEnemyIDs[oid] <- true;
                                passedEnemies.push(occ);
                                if (passedEnemies.len() > 2)
                                {
                                    ok = false;
                                    break;
                                }
                            }
                        }
                    }
                    path.push(next);
                    tile = next;
                }
                if (!ok)
                    continue;
                local landing = path.top();
                if (landing.getDistanceTo(_targetTile) != 1 || ::Math.abs(landing.Level - _targetTile.Level) > 1)
                    continue;
                local facing = (landing.getDirectionTo(_targetTile) - curDir + 6) % 6;
                if ((facing != 0 && facing != 1 && facing != 5) || !attack.onVerifyTarget(landing, _targetTile))
                    continue;

                local startled = M.isStartledAt(_actor, landing) && !M.isStartledAt(_actor, origin);
                // Spectral Phase Charge does NOT downgrade distance on 60-degree turn.
                local ramInput = M.ramInput(_actor, state, length, false, startled);
                ramInput.AttackerMass = 0;
                ramInput.Weight = 0;
                ramInput.SaddleWeight = 0;   // 灵体贯阵没有实体冲撞，重量不算
                local ram = M.ram(ramInput);
                local bonusDmg = ram.Distance + ram.Tier;
                local hazard = state.Family.Charge.IgnoreSpearwall ? 0 : M.countSpearwalls(_actor, landing);
                local pincerTier = M.getPincerTier(walkers, target, landing);
                local pincer = pincerTier > 0;
                local passDmg = this.spectralPassDamage(_actor);
                local soulImpact = this.spectralSoulImpact(_actor);
                local plan = {
                    Target = target, TargetTile = _targetTile, Landing = landing, Path = path,
                    Distance = length, Turned = turn[0] >= 0, TurnAt = turn[0],
                    PassedEnemies = passedEnemies, PassDamage = passDmg, SoulImpact = soulImpact,
                    WeaponBonus = bonusDmg, Startled = startled, Zones = 0, Hazard = hazard,
                    Brace = brace, Pincer = pincer, PincerTier = pincerTier, Ram = ram,
                    Braced = { Distance = 0, Tier = 0, Weight = 0, Speed = 0, BaseTotal = 0, PincerTier = 0, PincerBonus = 0, Total = 0 },
                    Spectral = true, Score = 0
                };
                plan.Score = (bonusDmg + soulImpact + passedEnemies.len() * passDmg) * 10
                    + (pincerTier == 2 ? 60 : (pincerTier == 1 ? 30 : 0)) - hazard * 150 - M.countHostilesAround(_actor, landing) * 15 - length;
                plans.push(plan);
            }
        }
    }
    plans.sort(@(_a, _b) _b.Score <=> _a.Score);
    return plans;
};

MC.startSpectralCharge <- function( _skill, _rider, _plan )
{
    local state = M.getState(_rider), round = ::Time.getRound();
    local atkSk = M.getChargeAttack(_rider);
    local paidRiderFat = _skill != null ? _skill.getFatigueCost() : 0;
    local paidWeaponFat = atkSk != null ? ::Math.min(paidRiderFat, atkSk.getFatigueCost()) : 0;
    local charge = {
        Skill = _skill, Container = _rider.getSkills(), Rider = _rider, State = state,
        Target = _plan.Target, TargetID = _plan.Target.getID(), Plan = _plan,
        ChargeMode = "ChargeMode" in _plan ? _plan.ChargeMode : "ground",
        Tiles = [_rider.getTile()], Stops = [], Next = 0, Phase = "spectral_move",
        Walkers = M.getPincerWalkers(_rider, _plan.Target), WheelBonus = M.hasWheelBonus(state),
        Pincer = false, PincerTier = 0, Reacted = {}, Braced = false, Repelled = false,
        WeaponRolled = false, WeaponHit = false, WasStaggered = false, DeathCharge = false, DeathRide = false,
        Blocked = false, Control = null, Killed = false, Ram = null, Trample = 0,
        PaidAP = _rider.getActionPoints(), Spectral = true, PassDamaged = {},
        WeaponBonus = _plan.WeaponBonus,
        StartMountFat = state.MountFat,
        PaidRiderFat = paidRiderFat,
        PaidWeaponFat = paidWeaponFat
    };
    M.addMountFatigue(_rider, M.getChargeMountFatigue(_rider, true));
    foreach (t in _plan.Path)
        charge.Tiles.push(t);

    state.ChargeRound = round;
    state.WheelUntil = null;
    state.Turn.Charged = true;
    state.Locked = false;
    state.Exposed = true;
    M.spendFirstSkill(_rider);
    M.Battle.Charge = charge;
    charge.Container.setBusy(true);
    if (charge.ChargeMode == "dive" || charge.ChargeMode == "air")
        ::PaleSovereign.Flight.fire("dive_start", { Actor = _rider, Target = _plan.Target, Plan = _plan });
    M.emit("charge.start", { Charge = charge });
    M.log(_rider, "化雾贯阵冲向" + ::Const.UI.getColorizedEntityName(_plan.Target));
    M.spawnChargeDust(charge);

    // Apply pass-through soul damage once per distinct passed-through enemy before landing.
    local passDmg = this.spectralPassDamage(_rider);
    foreach (enemy in _plan.PassedEnemies)
    {
        if (enemy == null || ::MSU.isNull(enemy) || !enemy.isAlive() || enemy.isDying())
            continue;
        local eid = enemy.getID();
        if (eid in charge.PassDamaged)
            continue;
        charge.PassDamaged[eid] <- true;
        if (passDmg > 0)
            this.dealSoulDamage(_rider, _skill, enemy, passDmg, false);
        if (enemy.isAlive() && !enemy.isDying() && enemy.getMoraleState() != ::Const.MoraleState.Ignore)
            enemy.checkMorale(-1, 0);
        M.log(_rider, "化雾穿过" + ::Const.UI.getColorizedEntityName(enemy) + "，造成 [b]" + passDmg + "[/b] 点魂伤");
    }

    // Teleport directly to the empty landing tile, then resolve Spearwall / Brace / Weapon + Soul Impact.
    _rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
    M.Battle.FreeMove = _rider.getID();
    state.OwnTeleport = true;
    ::Tactical.getNavigator().teleport(_rider, _plan.Landing, function( _entity, _tag )
    {
        M.Battle.FreeMove = null;
        state.OwnTeleport = false;
        ::Time.scheduleEvent(::TimeUnit.Virtual, M.ChargeDelay.Step, function( _t )
        {
            if (M.Battle.Charge == charge)
                MC.arriveSpectralCharge(charge);
        }, null);
    }, null, false, 2.5);
    return true;
};

MC.dealSoulDamage <- function( _user, _skill, _target, _amount, _impact=true )
{
    if (::Elemental.enabled()) return ::Elemental.deal(_target,_user,_skill,7,M.floor(_amount),_impact?"direct":"echo",0,_impact);
    local dmg = M.floor(_amount).tointeger();
    if (dmg <= 0 || _target == null || ::MSU.isNull(_target) || !_target.isAlive() || _target.isDying())
        return;
    local hit = clone ::Const.Tactical.HitInfo;
    hit.DamageRegular = dmg;
    hit.DamageArmor = 0;
    hit.DamageDirect = 1.0;
    hit.DamageFatigue = 0;
    hit.BodyPart = ::Const.BodyPart.Body;
    hit.BodyDamageMult = 1.0;
    hit.Injuries = null;
    hit.InjuryThresholdMult = 0.0;
    hit.FatalityChanceMult = 0.0;
    hit.Tile = _target.getTile();
    hit.PaleMountPhysical <- false;
    _target.onDamageReceived(_user, _skill, hit);
};

MC.repelSpectralCharge <- function( _charge )
{
    _charge.Repelled = true;
    M.log(_charge.Rider, "的灵体贯阵被矛墙逼退，攻击作废");
    // Find nearest empty tile along the path (never stop on a passed-through unit).
    for (local i = _charge.Tiles.len() - 2; i >= 0; --i)
    {
        if (_charge.Tiles[i].IsEmpty)
        {
            local dest = _charge.Tiles[i];
            local rider = _charge.Rider, state = _charge.State;
            rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
            M.Battle.FreeMove = rider.getID();
            state.OwnTeleport = true;
            ::Tactical.getNavigator().teleport(rider, dest, function( _entity, _tag )
            {
                M.Battle.FreeMove = null;
                state.OwnTeleport = false;
                if (M.Battle.Charge == _charge)
                    M.endCharge(_charge);
            }, null, false, 2.0);
            return;
        }
    }
    M.endCharge(_charge);
};

MC.arriveSpectralCharge <- function( _charge )
{
    local rider = _charge.Rider, rules = _charge.State.Family.Charge;
    if (!M.isChargerFit(_charge))
        return M.endCharge(_charge);

    // Check landing Spearwall reactions (unless family ignores Spearwall).
    if (!rules.IgnoreSpearwall)
    {
        foreach (enemy in M.hostilesAt(rider))
        {
            if (enemy.getID() in _charge.Reacted || !enemy.onMovementInZoneOfControl(rider, true))
                continue;
            _charge.Reacted[enemy.getID()] <- "spearwall";
            local isHit = enemy.onAttackOfOpportunity(rider, true);
            if (rider.isAlive())
                rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
            if (!M.isChargerFit(_charge))
                return M.endCharge(_charge);
            if (isHit && !rules.IgnorePushback && !S.Flight.resistsWallRepel(rider, "ChargeMode" in _charge ? _charge.ChargeMode : "ground"))
                return this.repelSpectralCharge(_charge);
        }
    }

    if (!M.isTargetFit(_charge))
        return M.endCharge(_charge);

    // Check Brace on main target.
    M.braceCharge(_charge);
    if (!M.isChargerFit(_charge) || !M.isTargetFit(_charge))
        return M.endCharge(_charge);

    if (_charge.Braced)
        _charge.WeaponBonus = 0;

    // Execute main weapon strike (no physical ram, no physical trample, no family charge physical effects).
    local skill = M.getChargeAttack(rider), target = _charge.Target;
    if (skill == null)
        return M.endCharge(_charge);

    _charge.Phase = "spectral_weapon";
    _charge.PincerTier = M.getPincerTier(_charge.Walkers, target, rider.getTile());
    _charge.Pincer = _charge.PincerTier > 0;
    _charge.WeaponRolled = true;
    skill.useForFree(target.getTile());

    ::Time.scheduleEvent(::TimeUnit.Virtual, M.ChargeDelay.Resolve, function( _t )
    {
        if (M.Battle.Charge == _charge)
            MC.resolveSpectralCharge(_charge);
    }, null);
};

MC.resolveSpectralCharge <- function( _charge )
{
    _charge.Phase = "spectral_resolve";
    local rider = _charge.Rider, target = _charge.Target;
    if (_charge.WeaponHit && M.isChargerFit(_charge)
        && target != null && !::MSU.isNull(target) && target.isAlive() && !target.isDying())
    {
        local impact = this.spectralSoulImpact(rider);
        if (impact > 0)
        {
            local impactTile = target.isPlacedOnMap() ? target.getTile() : null;
            this.dealSoulDamage(rider, _charge.Skill, target, impact);
            if ("playFlightSkillFX" in ::PaleSovereign)
                ::PaleSovereign.playFlightSkillFX("spectral_soul_impact", rider.isPlacedOnMap() ? rider.getTile() : null, impactTile, { Airborne = _charge.ChargeMode != "ground" });
            M.log(rider, "的灵体贯阵触发冲魂，对" + ::Const.UI.getColorizedEntityName(target) + "额外造成 [b]" + impact + "[/b] 点魂伤");
        }
        // Spectral Phase Charge receives Rear-Charge morale (120° -10 / -18, 180° -15 / -22) without ram multiplier.
        local pTier = ("PincerTier" in _charge) ? _charge.PincerTier : (_charge.Pincer ? 1 : 0);
        if (pTier > 0 && target.isAlive() && !target.isDying() && target.getMoraleState() != ::Const.MoraleState.Ignore)
        {
            local round = ::Time.getRound();
            local hooves = M.hasPerk(rider, "Hooves");
            local isHooves = hooves && !(target.getID() in M.Battle.MoraleRounds && M.Battle.MoraleRounds[target.getID()] == round);
            if (isHooves)
            {
                foreach (eff in M.MoraleImmuneEffects)
                    if (target.getSkills().hasSkill(eff))
                    {
                        isHooves = false;
                        break;
                    }
            }
            local rule = M.PincerRules[pTier];
            local pen = isHooves ? rule.MoraleHooves : rule.Morale;
            if (isHooves)
                M.Battle.MoraleRounds[target.getID()] <- round;
            target.checkMorale(-1, pen);
        }
    }
    ::Time.scheduleEvent(::TimeUnit.Virtual, M.ChargeDelay.Finish, function( _t )
    {
        if (M.Battle.Charge == _charge)
            M.endCharge(_charge);
    }, null);
};

// Spectral Phase Charge ignores starting engagement ZoC ("已接战") per §7.3 while sharing all other charge blocks.
MC.getSpectralChargeBlock <- function( _actor )
{
    local state = M.getState(_actor);
    if (state == null || !state.Riding || state.Rider != "spectral")
        return "没有骑乘";
    if (state.Family.Charge == null)
        return state.Family.Name + "不能贯阵";
    if (M.isArenaChargeLocked())
        return "竞技场第 1 回合禁止贯阵";
    local cooldown = M.chargeCooldownLeft(state, _actor);
    if (cooldown > 0)
        return "还需 " + cooldown + " 回合";
    if (state.Turn.Charged)
        return "本回合已冲锋";
    if (state.Turn.Wheeled)
        return "本回合已用过回马";
    if (state.Turn.Disengaged)
        return "本回合已主动脱离接战";
    local properties = _actor.getCurrentProperties();
    if (properties.IsRooted)
        return "被网住";
    if (properties.IsStunned)
        return "被击晕";
    if (M.getChargeAttack(_actor) == null)
        return "需要主手近战武器";
    if (M.getMountFatigueAvailable(_actor) < M.MountFatSpectralCharge)
        return M.mountTiredText(_actor, M.MountFatSpectralCharge);
    return null;
};

// Hook pale_mounted_charge to support Spectral Phase Charge mode when m.SpectralPhase == true.
mod.hook("scripts/skills/actives/pale_mounted_charge", function(q)
{
    q.m.SpectralPhase <- false;

    q.configureSpectralPhase <- function()
    {
        this.m.SpectralPhase = true;
        this.m.ID = MC.SpectralChargeID;
        this.m.Name = "灵体贯阵";
        this.m.Description = "人马化作寒雾穿透队列直取目标，与「骑兵冲锋」共用冷却。";
        this.m.Icon = "skills/pale_spectral_charge.png";
        this.m.IconDisabled = "skills/pale_spectral_charge_sw.png";
        this.m.Overlay = "pale_spectral_charge";
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 1;
        this.m.InjuriesOnBody = null;
        if (this.m.DamageType != null)
        {
            this.m.DamageType.clear();
            this.m.DamageType.add(::Const.Damage.DamageType.None);
        }
    };

    q.isHidden = @(__original) function()
    {
        if (!this.m.SpectralPhase)
            return __original();
        local state = this.getState();
        return state == null || !state.Riding || state.Rider != "spectral" || state.Family.Charge == null;
    };

    q.isUsable = @(__original) function()
    {
        if (!this.m.SpectralPhase)
            return __original();
        return !this.isHidden() && this.skill.isUsable() && MC.getSpectralChargeBlock(this.getContainer().getActor()) == null;
    };

    q.getPlans = @(__original) function( _targetTile, _origin = null )
    {
        if (!this.m.SpectralPhase)
            return __original(_targetTile, _origin);
        return MC.planSpectralCharge(this.getContainer().getActor(), _targetTile, _origin);
    };

    q.getMountFatigueCost = @(__original) function()
    {
        if (this.m.SpectralPhase)
            return this.isHidden() ? 0 : M.MountFatSpectralCharge;
        return __original();
    };

    q.getTooltip = @(__original) function()
    {
        if (!this.m.SpectralPhase)
            return __original();
        local ret = this.getDefaultUtilityTooltip(), actor = this.getContainer().getActor(), state = this.getState();
        if (this.isHidden() || state == null)
            return ret;
        local range = M.chargeRange(state);
        local passDmg = MC.spectralPassDamage(actor);
        local impact = MC.spectralSoulImpact(actor);
        ret.push({ id = 9, type = "text", icon = "ui/icons/fatigue.png", text = "消耗坐骑（灵体）疲劳 " + ::MSU.Text.colorNegative("" + M.MountFatSpectralCharge) + " 点（骑手另耗 10 + 主手 1 技能疲劳）" });
        ret.push({ id = 10, type = "text", icon = "ui/icons/direct_damage.png", text = "最远 " + range + " 格，途中可转向 60° 一次；可穿过友军及至多 2 名敌人，每名途经敌人受 " + ::MSU.Text.colorPositive("" + passDmg) + " 点无视护甲魂伤（决心 × 15%）并检定士气" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = "无物理冲撞；距离与坐骑阶值并入主手攻击伤害（被迎刺命中则清零）" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/direct_damage.png", text = "主攻命中追加 " + ::MSU.Text.colorPositive("" + impact) + " 点无视护甲冲魂（决心 × 15%；有铁蹄冲阵时 × 20%）" });
        local block = MC.getSpectralChargeBlock(actor);
        if (block == null)
        {
            local cdTurns = ::Math.max(1, M.chargeCooldownOf(state, actor) - 1);
            ret.push({ id = 13, type = "text", icon = "ui/icons/action_points.png", text = "冷却 " + cdTurns + " 回合" + (M.hasPerk(actor, "Combat") ? "（骑战 −1）" : "") });
        }
        else
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能贯阵：" + block) });
        return ret;
    };

    q.getHitFactors = @(__original) function( _targetTile )
    {
        return [];
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (!this.m.SpectralPhase)
            return __original(_user, _targetTile);
        local plan = this.getPaidPlan(_targetTile);
        return plan != null && MC.startSpectralCharge(this, _user, plan);
    };
});

// Track weapon hit & add distance+tier weapon bonus during spectral_weapon phase.
mod.hook("scripts/skills/skill_container", function(q)
{
    q.buildPropertiesForUse = @(__original) function( _caller, _targetEntity )
    {
        local properties = __original(_caller, _targetEntity);
        local charge = M.Battle != null ? M.Battle.Charge : null;
        if (charge != null && ("Spectral" in charge) && charge.Spectral && charge.Phase == "spectral_weapon"
            && _targetEntity != null && ::MSU.isEqual(charge.Rider, this.getActor()) && ::MSU.isEqual(charge.Target, _targetEntity))
        {
            if (charge.WeaponBonus > 0)
            {
                properties.DamageRegularMin += charge.WeaponBonus;
                properties.DamageRegularMax += charge.WeaponBonus;
            }
            local pTier = ("PincerTier" in charge) ? charge.PincerTier : (charge.Pincer ? 1 : 0);
            if (pTier > 0)
            {
                local pInfo = M.getPincerBonus(pTier, _targetEntity, _caller);
                M.addHitChance(properties, pInfo.Hit + pInfo.ShieldBypass);
            }
        }
        return properties;
    };
});

mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
        local charge = M.Battle != null ? M.Battle.Charge : null;
        if (charge != null && ("Spectral" in charge) && charge.Spectral && charge.Phase == "spectral_weapon"
            && ::MSU.isEqual(charge.Rider, this.getRider()) && ::MSU.isEqual(charge.Target, _targetEntity))
            charge.WeaponHit = true;
    };
});

// Record spectral_weapon roll & per-round Pincer deduplication (§3.8).
M.on("attack.rolled", function( _context )
{
    local info = _context != null && ("Info" in _context) ? _context.Info : null;
    local charge = M.Battle != null ? M.Battle.Charge : null;
    if (info == null || charge == null || !("Spectral" in charge) || !charge.Spectral || charge.Phase != "spectral_weapon")
        return;
    if (::MSU.isEqual(charge.Rider, info.User) && ::MSU.isEqual(charge.Target, info.Target))
    {
        charge.WeaponRolled = true;
        if ("PaleDeathCharge" in info)
            charge.DeathCharge = true;
        if (charge.Pincer)
            M.Battle.PincerRounds[info.Target.getID()] <- ::Time.getRound();
    }
});

// ───────────────────────── 9. Horsemanship Perk Chances & Backfill (§7.2) ─────────────────────────
// Ensure beast_hunter alias matches §7.2 table alongside beast_slayer.
M.PerkChances.Backgrounds["background.beast_hunter"] <- 15;

MC.BranchPerkChances <- {
    grave_guard = 20,
    tomb_halberdier = 25,
    bone_blade = 25,
    skeleton_king = 40,
    barrow_knight = 100,
    tomb_blademaster = 30,
    necropolis_knight = 100,
    headless_rider = 100,
    spectral_knight = 100
};

MC.SoulboundPerkChances <- {
    knight = 75,
    legion = 40,
    barrow = 30,
    blood = 20,
    hex = 10
};

MC.getBranchPerkChance <- function( _branchKey, _branchDef = null )
{
    if (_branchKey in this.BranchPerkChances)
        return this.BranchPerkChances[_branchKey];
    return 15;
};

M.on("perk.chance", function( _context )
{
    local actor = MC.unwrap(_context.Actor);
    if (actor == null)
        return;
    local flags = actor.getFlags();
    if (flags.has("PaleHorsemanshipOwned") || flags.has("PaleHorsemanshipTaught") || flags.has("PaleHorsemanshipForced"))
    {
        _context.Chance = 100;
        return;
    }
    if (M.isMentor(actor))
    {
        _context.Chance = 100;
        return;
    }
    if ("isSoulbound" in S && S.isSoulbound(actor))
    {
        local cls = flags.get("PaleSoulbound");
        _context.Chance = (typeof cls == "string" && cls in MC.SoulboundPerkChances) ? MC.SoulboundPerkChances[cls] : 15;
        return;
    }
    if (flags.has("PalePermanentUndead"))
    {
        local bg = null;
        try { bg = actor.getBackground(); } catch (e) { bg = null; }
        local branch = "";
        try { if (bg != null) branch = bg.m.PaleBranch; } catch (e) { branch = ""; }
        if (typeof branch != "string")
            branch = "";
        if (branch in MC.BranchPerkChances)
            _context.Chance = MC.BranchPerkChances[branch];
        else
            _context.Chance = 15;
    }
});

// One-time old-save backfill (universal across all origins; never re-rolls once flagged,
// except upgrading existing V4.0-V4.4 Mentors who previously lost the old 50% roll to 100%).
MC.backfillHorsemanshipBro <- function( _bro )
{
    _bro = this.unwrap(_bro);
    if (_bro == null || !_bro.isAlive())
        return false;
    local flags = _bro.getFlags();
    local isMentor = M.isMentor(_bro);
    if (!isMentor && (flags.has("PaleHorsemanshipRolled") || flags.has("PaleHorsemanshipBackfilled")))
        return false;
    local tree = null;
    try { tree = _bro.getPerkTree(); } catch (e) { tree = null; }
    if (tree == null)
        return false;
    if (tree.hasPerkGroup(M.PerkGroupID) || (!isMentor && (flags.has("PaleHorsemanshipOwned") || flags.has("PaleHorsemanshipTaught"))))
    {
        flags.set("PaleHorsemanshipOwned", true);
        flags.set("PaleHorsemanshipRolled", true);
        flags.set("PaleHorsemanshipBackfilled", true);
        return false;
    }
    if (!isMentor)
    {
        flags.set("PaleHorsemanshipRolled", true);
        flags.set("PaleHorsemanshipBackfilled", true);
    }
    if (!M.NaturalPerkRolls || !this.arePerkRollsEnabled())
        return false;
    local chance = M.getPerkChance(_bro) * 1.0;
    local bps = ::Math.floor(chance * 100.0 + 0.5).tointeger();
    local won = bps >= 10000 ? true : (bps > 0 && ::Math.rand(1, 10000) <= bps);
    if (!won)
        return false;
    flags.set("PaleHorsemanshipOwned", true);
    flags.set("PaleHorsemanshipRolled", true);
    flags.set("PaleHorsemanshipBackfilled", true);
    try
    {
        tree.addPerkGroup(M.PerkGroupID);
        return true;
    }
    catch (e)
    {
        ::logError("[PaleSovereign] Horsemanship backfill failed: " + e);
    }
    return false;
};

MC.backfillHorsemanshipRoster <- function()
{
    local roster = null;
    try { roster = ::World.getPlayerRoster(); } catch (e) { roster = null; }
    if (roster == null)
        return 0;
    local added = 0;
    foreach (bro in roster.getAll())
        if (this.backfillHorsemanshipBro(bro))
            ++added;
    return added;
};

mod.hook("scripts/states/world_state", function(q)
{
    q.onDeserialize = @(__original) function( _in )
    {
        __original(_in);
        try { MC.backfillHorsemanshipRoster(); } catch (e) { ::logError("[PaleSovereign] Horsemanship onDeserialize backfill: " + e); }
    };
});

// Preserve Horsemanship when a living brother is snapshotted & converted to permanent undead (§7.2).
if ("RecallFlagKeys" in S)
{
    foreach (fk in ["PaleHorsemanshipOwned", "PaleHorsemanshipTaught", "PaleHorsemanshipRolled"])
        if (S.RecallFlagKeys.find(fk) == null)
            S.RecallFlagKeys.push(fk);
}
if ("snapshotBro" in S)
{
    local origSnapshotBro = S.snapshotBro;
    S.snapshotBro = function( _bro )
    {
        if (_bro != null && !::MSU.isNull(_bro) && MC.hasHorsemanshipGroup(_bro))
            _bro.getFlags().set("PaleHorsemanshipOwned", true);
        return origSnapshotBro.call(this, _bro);
    };
}
if ("convertToUndead" in S)
{
    local origConvertToUndead = S.convertToUndead;
    S.convertToUndead = function( _rec, _tier2, _roster = null, _kind = null )
    {
        local bro = origConvertToUndead.call(this, _rec, _tier2, _roster, _kind);
        if (bro != null && _rec != null && ("Flags" in _rec) && typeof _rec.Flags == "string"
            && (_rec.Flags.find("PaleHorsemanshipOwned") != null || _rec.Flags.find("PaleHorsemanshipTaught") != null))
        {
            bro.getFlags().set("PaleHorsemanshipOwned", true);
            bro.getFlags().set("PaleHorsemanshipRolled", true);
            try
            {
                local tree = bro.getPerkTree();
                if (tree != null && !tree.hasPerkGroup(M.PerkGroupID))
                    tree.addPerkGroup(M.PerkGroupID);
            }
            catch (e) {}
        }
        return bro;
    };
}

// ───────────────────────── 10. Town Armorsmith & Weaponsmith Shop Refresh (Universal, §5.1) ─────────────────────────
MC.shopHasArmor <- function( _stash, _armorID )
{
    if (_stash == null)
        return false;
    foreach (raw in _stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item == null || item.getID() != M.ArmorItemID)
            continue;
        local rec = item.getRecord();
        if (rec != null && rec.Armor == _armorID)
            return true;
    }
    return false;
};

MC.stashCanAcceptItem <- function( _stash )
{
    if (_stash == null)
        return false;
    try
    {
        if (_stash.isResizable())
            return true;
    }
    catch (e) {}
    return _stash.hasEmptySlot();
};

MC.tryAddShopArmor <- function( _stash, _armorID, _chancePct )
{
    if (!(_armorID in M.Armors) || !this.stashCanAcceptItem(_stash))
        return false;
    if (this.shopHasArmor(_stash, _armorID))
        return false;
    if (_chancePct < 100 && ::Math.rand(1, 100) > _chancePct)
        return false;
    local rec = M.newArmorRecord(_armorID, { Source = "shop" });
    local item=M.makeArmorItem(rec);
    if ("FH" in S && S.FH.Enabled && S.FH.ShopCtx!=null) return S.FH.acceptShelf(_stash,_armorID,item);
    _stash.add(item);
    return true;
};

// Register Named Heavy Lance in vanilla/Reforged NamedWeapons pool (universal across all origins).
if ("Items" in ::Const && "NamedWeapons" in ::Const.Items && ::Const.Items.NamedWeapons != null)
{
    if (::Const.Items.NamedWeapons.find("weapons/named/named_pale_heavy_lance") == null)
        ::Const.Items.NamedWeapons.push("weapons/named/named_pale_heavy_lance");
}

MC.shopHasWeaponID <- function( _stash, _weaponID )
{
    if (_stash == null)
        return false;
    foreach (raw in _stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item == null)
            continue;
        try
        {
            if (item.getID() == _weaponID)
                return true;
        }
        catch (e) {}
    }
    return false;
};

MC.tryAddShopWeapon <- function( _stash, _script, _weaponID, _chancePct )
{
    if (!this.stashCanAcceptItem(_stash))
        return false;
    if (this.shopHasWeaponID(_stash, _weaponID))
        return false;
    if (_chancePct < 100 && ::Math.rand(1, 100) > _chancePct)
        return false;
    local item=::new(_script);
    if ("FH" in S && S.FH.Enabled && S.FH.ShopCtx!=null)
        return S.FH.acceptShelf(_stash,_weaponID=="weapon.pale_heavy_lance"?"heavy_lance":"war_lance",item);
    _stash.add(item);
    return true;
};

// Append saddle armors and lances after building.fillStash clears and populates the shop stash.
// Dispatching once by building ID prevents inherited oriental buildings from rolling twice.
MC.populateShopBuilding <- function( _building, _stash )
{
    if (_building == null || _stash == null)
        return 0;
    local bid = "";
    try { bid = _building.getID(); } catch (e) { bid = ""; }
    if (bid != "building.armorsmith" && bid != "building.armorsmith_oriental"
        && bid != "building.weaponsmith" && bid != "building.weaponsmith_oriental")
        return 0;
    local settlement = null;
    try { settlement = _building.getSettlement(); } catch (e2) { settlement = null; }
    local size = 1;
    local isMilitary = false;
    local isSouthern = (bid == "building.armorsmith_oriental" || bid == "building.weaponsmith_oriental");
    if (settlement != null)
    {
        try { size = settlement.getSize(); } catch (e3) {}
        try { isMilitary = settlement.isMilitary(); } catch (e4) {}
        if (!isSouthern)
            try { isSouthern = settlement.isSouthern(); } catch (e5) {}
    }
    local added = 0;
    if (bid == "building.armorsmith" || bid == "building.armorsmith_oriental")
    {
        if (isSouthern)
        {
            if (this.tryAddShopArmor(_stash, "carpet_saddle", 70)) ++added;
            if (this.tryAddShopArmor(_stash, "scale_camel_barding", 55)) ++added;
            if (this.tryAddShopArmor(_stash, "bone_scale_serpent_armor", 45)) ++added;
        }
        else
        {
            if (this.tryAddShopArmor(_stash, "linen_caparison", 70)) ++added;
            if (size >= 3 && this.tryAddShopArmor(_stash, "mail_barding", 55)) ++added;
            if ((size >= 3 || isMilitary) && this.tryAddShopArmor(_stash, "knight_barding", 20)) ++added;
        }
    }
    else
    {
        if (isSouthern)
        {
            if (this.tryAddShopWeapon(_stash, "scripts/items/weapons/pale_war_lance", "weapon.pale_war_lance", 35)) ++added;
        }
        else
        {
            if ((size >= 2 || isMilitary) && this.tryAddShopWeapon(_stash, "scripts/items/weapons/pale_war_lance", "weapon.pale_war_lance", 45)) ++added;
            if ((size >= 3 || isMilitary) && this.tryAddShopWeapon(_stash, "scripts/items/weapons/pale_heavy_lance", "weapon.pale_heavy_lance", 30)) ++added;
        }
    }
    if (added > 0)
        try { _stash.sort(); } catch (e6) {}
    return added;
};

mod.hook("scripts/entity/world/settlements/buildings/building", function(q)
{
    q.fillStash = @(__original) function( _list, _stash, _priceMult, _allowDamagedEquipment = false )
    {
        local fh="FH" in S && S.FH.Enabled ? S.FH : null;
        local previous=fh!=null?fh.ShopCtx:null, ret=null;
        try
        {
            if (fh!=null) fh.shopBegin(this,_stash);
            ret=__original(_list,_stash,_priceMult,_allowDamagedEquipment);
            local ownStash=null;
            try { ownStash=this.m.Stash; } catch (e) {}
            if (_stash!=null && _stash==ownStash && (fh==null || !fh.fillStrategic(this,_stash)))
                MC.populateShopBuilding(this,_stash);
        }
        catch (e) { if (fh!=null) fh.ShopCtx=previous; throw e; }
        if (fh!=null) fh.ShopCtx=previous;
        return ret;
    };
});

// ───────────────────────── 11. Economy Tables (§5.1–§5.3, Pale Sovereign Only) ─────────────────────────
// Workshop mount crafting recipes (T1 only, oath-gated, 1 mount per 5 days / 120h cooldown).
MC.WorkshopMountRecipes <- [
    { ID = "bone_nag", Reserve = 6, Money = 1200, Items = [], RequireOath = true },
    { ID = "rotten_wolf", Reserve = 6, Money = 900, Items = [["werewolf_pelt", 1]], RequireOath = true },
    { ID = "rotten_hyena", Reserve = 6, Money = 900, Items = [["hyena_fur", 1]], RequireOath = true },
    { ID = "rotten_spider", Reserve = 6, Money = 900, Items = [["spider_silk", 1]], RequireOath = true }
];

// Workshop mount upgrade recipes (T2 upgrades moved to Castle Level 1 Soul Furnace; kept empty for API compatibility).
MC.WorkshopUpgradeRecipes <- [];

// Workshop armor crafting recipes (immediate).
MC.WorkshopArmorRecipes <- [
    { ID = "leather_beast_armor", Reserve = 2, Money = 230, Items = [], RequireOath = false },
    { ID = "spiked_beast_armor", Reserve = 2, Money = 200, Items = [], RequireOath = false },
    { ID = "bone_plate_beast_armor", Reserve = 4, Money = 530, Items = [], RequireOath = true },
    { ID = "bone_barding", Reserve = 5, Money = 570, Items = [], RequireOath = true },
    { ID = "bone_scale_serpent_armor", Reserve = 5, Money = 600, Items = [], RequireOath = true }
];

// Castle Soul Furnace recipes (all 5 days = 120 hours, Castle Level 1-4; T2 Bone Warhorse & T1->T2 bone upgrades live at Lv1).
MC.ForgeRecipes <- [
    { Key = "bone_warhorse", Kind = "mount", Output = "bone_warhorse", MinCastle = 1, ReqMount = null, Reserve = 10, Money = 2200, Items = [] },
    { Key = "bone_warhorse_upgrade", Kind = "mount", Output = "bone_warhorse", MinCastle = 1, ReqMount = "bone_nag", IsUpgrade = true, Reserve = 5, Money = 1300, Items = [] },
    { Key = "bone_war_camel_upgrade", Kind = "mount", Output = "bone_war_camel", MinCastle = 1, ReqMount = "bone_camel", IsUpgrade = true, Reserve = 5, Money = 1300, Items = [] },
    { Key = "undead_direwolf", Kind = "mount", Output = "undead_direwolf", MinCastle = 1, ReqMount = null, Reserve = 8, Money = 1500, Items = [["werewolf_pelt", 2]] },
    { Key = "frenzied_rotten_hyena", Kind = "mount", Output = "frenzied_rotten_hyena", MinCastle = 2, ReqMount = null, Reserve = 8, Money = 1600, Items = [["hyena_fur", 2]] },
    { Key = "undead_spider", Kind = "mount", Output = "undead_spider", MinCastle = 2, ReqMount = null, Reserve = 10, Money = 1700, Items = [["spider_silk", 3]] },
    { Key = "necroserpent", Kind = "mount", Output = "necroserpent", MinCastle = 2, ReqMount = null, Reserve = 10, Money = 1900, Items = [["serpent_skin", 2], ["pale_jade", 1]] },
    { Key = "hellfire_destrier", Kind = "mount", Output = "hellfire_destrier", MinCastle = 2, ReqMount = "bone_warhorse", Reserve = 8, Money = 1800, Items = [["pale_jade", 1]] },
    { Key = "spider_carapace", Kind = "armor", Output = "spider_carapace", MinCastle = 2, ReqMount = null, Reserve = 4, Money = 440, Items = [["spider_silk", 1]] },
    { Key = "gilded_necroserpent", Kind = "mount", Output = "gilded_necroserpent", MinCastle = 3, ReqMount = "necroserpent", Reserve = 12, Money = 2200, Items = [] },
    { Key = "frenzied_hellwolf", Kind = "mount", Output = "frenzied_hellwolf", MinCastle = 3, ReqMount = null, ReqWreck = false, Reserve = 12, Money = 2200, Items = [["werewolf_pelt", 3], ["pale_jade", 1]] },
    { Key = "frenzied_hellwolf_wreck", Kind = "mount", Output = "frenzied_hellwolf", MinCastle = 3, ReqMount = "direwolf_champion_wreck", ReqWreck = true, ReqLabel = "恐狼冠军/亡灵恐狼残骸", Reserve = 12, Money = 2200, Items = [["pale_jade", 1]] },
    { Key = "hellhound", Kind = "mount", Output = "hellhound", MinCastle = 3, ReqMount = null, Reserve = 10, Money = 2400, Items = [["hollenhund_bones", 2], ["pale_jade", 1]] },
    { Key = "nether_iron_barding", Kind = "armor", Output = "nether_iron_barding", MinCastle = 3, ReqMount = null, Reserve = 10, Money = 1450, Items = [] },
    { Key = "nether_gold_serpent_armor", Kind = "armor", Output = "nether_gold_serpent_armor", MinCastle = 3, ReqMount = null, Reserve = 10, Money = 1450, Items = [] },
    { Key = "pale_nether_lance", Kind = "weapon", Output = "scripts/items/weapons/pale_nether_lance", Card = {
          group = "gear", name = "冥铁骑枪", icon = "ui/items/pale/pale_nether_lance_70.png", kind = "3 阶重骑枪 · 单手，可配盾",
          lore = "以魂炉冥铁与古冢兽骨合铸的重骑枪，锯棱血槽间透出森寒死界霜纹。",
          stats = [
              { icon = "ui/icons/regular_damage.png", name = "伤害", value = "38–46" }, { icon = "ui/icons/direct_damage.png", name = "穿甲伤害比例", value = "30%" },
              { icon = "ui/icons/armor_damage.png", name = "护甲伤害", value = "105%" }, { icon = "ui/icons/rf_reach.png", name = "触及距离", value = "6" },
              { icon = "ui/icons/repair_item.png", name = "耐久", value = "56" }, { icon = "ui/icons/bag.png", name = "负重", value = "−12" }
          ],
          traits = [
              { name = "骑枪冲锋", desc = "每跑 1 格伤害 +15%、穿甲伤害比例 +5%、护甲伤害 +10%，命中附加「墓森骨寒」", bad = false },
              { name = "砸盾", desc = "冲锋被盾牌格挡时造成 55–75 点盾牌破坏", bad = false },
              { name = "骨修", desc = "亡灵持有时随每日防腐自动修复", bad = false }
          ]
      },
      MinCastle = 3, ReqMount = null, Reserve = 8, Money = 1450, Items = [["pale_jade", 1]] },
    { Key = "hellwolf_king", Kind = "mount", Output = "hellwolf_king", MinCastle = 4, ReqMount = null, Reserve = 20, Money = 4000, Items = [["pale_jade", 2]] },
    { Key = "nightmare", Kind = "mount", Output = "nightmare", MinCastle = 4, ReqMount = "hellfire_destrier", Reserve = 20, Money = 4000, Items = [["pale_jade", 2]] }
];

// Base Bone-Binding cost table (§5.2).
// _mode: "furnace", "soulburn", "saltseal", "carrion"
MC.getBoneBindCost <- function( _mountID, _mode )
{
    if (!(_mountID in M.Mounts) || !(_mountID in this.BoneBindMap))
        return null;
    local def = M.Mounts[_mountID];
    local spec = { Reserve = 0, Money = 0, Jade = 0, Salt = 0, WeakKind = "", WeakDays = 0, Allowed = true, Reason = "" };

    if (_mountID == "unicorn")
    {
        if (_mode == "saltseal")
            return { Allowed = false, Reason = "矿盐压不住祝圣坐骑" };
        if (_mode == "soulburn")
        {
            spec.Reserve = 24; spec.Money = 4500; spec.Jade = 3; spec.WeakKind = "heavy"; spec.WeakDays = 5;
        }
        else
        {
            spec.Reserve = 12; spec.Money = 2500; spec.Jade = 2;
        }
    }
    else if (_mountID == "sanctum_warhorse")
    {
        if (_mode == "saltseal")
            return { Allowed = false, Reason = "矿盐压不住祝圣坐骑" };
        if (_mode == "soulburn")
        {
            spec.Reserve = 16; spec.Money = 2600; spec.Jade = 1; spec.WeakKind = "heavy"; spec.WeakDays = 4;
        }
        else
        {
            spec.Reserve = 8; spec.Money = 1600; spec.Jade = 1;
        }
    }
    else if (def.Tier == 1)
    {
        if (_mode == "soulburn")
        {
            spec.Reserve = 4; spec.Money = 700; spec.WeakKind = "mild"; spec.WeakDays = 1;
        }
        else if (_mode == "saltseal")
        {
            spec.Reserve = 4; spec.Money = 700; spec.Salt = 1;
        }
        else
        {
            spec.Reserve = 2; spec.Money = 400;
        }
    }
    else if (def.Tier == 2)
    {
        if (_mode == "soulburn")
        {
            spec.Reserve = 8; spec.Money = 1500; spec.WeakKind = "mild"; spec.WeakDays = 1;
        }
        else if (_mode == "saltseal")
        {
            spec.Reserve = 8; spec.Money = 1500; spec.Salt = 1;
        }
        else
        {
            spec.Reserve = 4; spec.Money = 850;
        }
    }
    else
    {
        if (_mode == "soulburn")
        {
            spec.Reserve = 16; spec.Money = 2600; spec.WeakKind = "mild"; spec.WeakDays = 1;
        }
        else if (_mode == "saltseal")
        {
            spec.Reserve = 16; spec.Money = 2600; spec.Salt = 3;
        }
        else
        {
            spec.Reserve = 8; spec.Money = 1600;
        }
    }

    // "Avenge Sanctum" halves positive Soul Furnace desecration costs (floor; 0 stays 0) for consecrated mounts only.
    if (_mode == "furnace" && def.Consecrated && ("ambitionDone" in S) && S.ambitionDone("avenge_sanctum"))
    {
        spec.Reserve = ::Math.floor(spec.Reserve * 0.5).tointeger();
        spec.Money = ::Math.floor(spec.Money * 0.5).tointeger();
        spec.Jade = ::Math.floor(spec.Jade * 0.5).tointeger();
    }
    return spec;
};

// Consecrated Barding Desecration cost (§5.1: 5 Res + 700 Cr, halved floor -> 2 Res + 350 Cr after avenge_sanctum; 0 Jade, 0 Gold).
MC.getBardingDesecrateCost <- function()
{
    local res = 5, money = 700;
    if (("ambitionDone" in S) && S.ambitionDone("avenge_sanctum"))
    {
        res = ::Math.floor(res * 0.5).tointeger();
        money = ::Math.floor(money * 0.5).tointeger();
    }
    return { Reserve = res, Money = money, Jade = 0, Gold = 0, Hours = ("ForgeHours" in S) ? S.ForgeHours : 120 };
};

// Wreck repair cost (§5.3): 50% of direct recipe (ceil per indivisible item, no prerequisite mount),
// or 50% of same-tier soulburn bone-binding for undead mounts without a direct recipe (no weakness).
MC.getWreckRepairCost <- function( _mountID )
{
    if (!(_mountID in M.Mounts))
        return null;
    local halfUp = function( _n ) { return (_n + 1) / 2; };

    foreach (r in this.WorkshopMountRecipes)
    {
        if (r.ID == _mountID)
        {
            local items = [];
            foreach (pair in r.Items)
                items.push([pair[0], halfUp(pair[1])]);
            return { Reserve = halfUp(r.Reserve), Money = halfUp(r.Money), Items = items };
        }
    }
    foreach (r in this.ForgeRecipes)
    {
        if (("IsUpgrade" in r) && r.IsUpgrade)
            continue;
        if (r.Kind == "mount" && r.Output == _mountID)
        {
            local items = [];
            foreach (pair in r.Items)
                items.push([pair[0], halfUp(pair[1])]);
            return { Reserve = halfUp(r.Reserve), Money = halfUp(r.Money), Items = items };
        }
    }
    // Mounts without a direct crafting recipe (rotten_warhorse, rotten_boar, ironmane_rotten_boar, bone_camel, bone_war_camel):
    // half of same-tier soulburn bone-binding cost, no weakness.
    local tier = M.Mounts[_mountID].Tier;
    if (tier == 1)
        return { Reserve = 2, Money = 350, Items = [] };
    if (tier == 2)
        return { Reserve = 4, Money = 750, Items = [] };
    return { Reserve = 8, Money = 1300, Items = [] };
};

MC.formatCost <- function( _res, _money, _items )
{
    local parts = [];
    if (_res > 0) parts.push(_res + " 尸骸");
    if (_money > 0) parts.push(_money + " 克朗");
    if (_items != null)
        foreach (pair in _items)
            if (pair[1] > 0)
                parts.push(pair[1] + " " + (pair[0] in this.ItemNames ? this.ItemNames[pair[0]] : pair[0]));
    local out = "";
    foreach (i, p in parts)
        out += (i == 0 ? "" : " + ") + p;
    return out;
};

MC.carrionCostText <- function( _mountID )
{
    local cost = this.getBoneBindCost(_mountID, "carrion");
    return cost == null ? "" : this.formatCost(cost.Reserve, cost.Money, [["pale_jade", cost.Jade]]);
};

MC.canAffordCost <- function( _res, _money, _items )
{
    if (_res > 0 && S.get("Reserve") < _res)
        return false;
    if (_money > 0 && ::World.Assets.getMoney() < _money)
        return false;
    if (_items != null)
        foreach (pair in _items)
            if (pair[1] > 0 && this.countKeyItems(pair[0]) < pair[1])
                return false;
    return true;
};

// ---------------- 配方详情卡（工坊、魂炉共用） ----------------

MC.ItemSources <- { flamewing_wyvern_remains = "击败炎翼双足飞龙取得" };
MC.isFlying <- @(_mountID) M.UI.Flight.isCatalogFlyingMount(_mountID);
MC.isWingArmor <- @(_armorID) M.UI.Flight.isCatalogWingArmor(_armorID);
MC.signed <- @(_n) (_n > 0 ? "+" : (_n < 0 ? "−" : "")) + ::Math.abs(_n);

// 材料条目：先列要投进去的坐骑或鞍甲（_feed），再列材料、尸骸、克朗
MC.costList <- function( _cost, _feed = null )
{
    local out = _feed == null ? [] : clone _feed, jade = 0;
    foreach (pair in _cost.Items)
    {
        if (pair[0] == "pale_jade")
            jade += pair[1];
        else if (pair[1] > 0)
            out.push({ icon = S.ledgerItemIcon(this.ItemRelPaths[pair[0]]), name = this.ItemNames[pair[0]], need = pair[1], have = this.countKeyItems(pair[0]),
                tip = pair[0] in this.ItemSources ? this.ItemSources[pair[0]] : "" });
    }
    out.extend(S.craftCost(_cost.Reserve, _cost.Money, jade));
    return out;
};

MC.feedMount <- @(_mountID, _need, _have, _name = null, _tip = "") { icon = "ui/items/" + M.Mounts[_mountID].Icon, name = _name != null ? _name : M.Mounts[_mountID].Name, need = _need, have = _have, tip = _tip };
MC.feedArmor <- @(_armorID, _need, _have) { icon = "ui/items/" + M.Armors[_armorID].Icon, name = M.Armors[_armorID].Name, need = _need, have = _have, tip = "" };

MC.cardTraits <- function( _lines )
{
    local good = [], bad = [];
    foreach (line in _lines)
    {
        local weak = line.find("易燃") == 0 || line.find("畏火") == 0 || line.find("畏圣") == 0;
        (weak ? bad : good).push(S.craftTrait(line, weak));
    }
    good.extend(bad);
    return good;
};

MC.mountCard <- function( _mountID )
{
    local def = M.Mounts[_mountID], fam = M.Families[def.Family], fly = this.isFlying(_mountID), size = M.UI.Flight.mountSizeOf(_mountID);
    local stats = [
        { icon = "ui/icons/health.png", name = "耐久", value = "" + def.Durability },
        { icon = "ui/icons/sturdiness.png", name = "分担伤害", value = M.shareOf(def.Family, "normal", _mountID) + "%" },
        { icon = "ui/icons/fatigue.png", name = "坐骑疲劳值上限", value = "" + M.calcMountFatigueMax(_mountID) },
        { icon = "ui/icons/fatigue.png", name = "每回合恢复", value = "" + M.calcMountFatigueRec(_mountID) },
        { icon = "ui/icons/rf_reach.png", name = "触及距离", value = this.signed(fam.Reach) },
        { icon = "ui/icons/initiative.png", name = "主动值", value = this.signed(fam.Initiative) }
    ];
    if (fly)
    {
        stats.push({ icon = "ui/icons/action_points.png", name = "冲锋 空中 / 落地", value = S.Flight.airChargeRange(_mountID) + " / 3 格" });
        stats.push({ icon = "ui/icons/fatigue.png", name = "冲锋疲劳", value = S.Flight.AirChargeFatigue + " / " + fam.Charge.Fatigue });
        stats.push({ icon = "ui/icons/vision.png", name = "空载滞空费", value = "" + S.Flight.getHoverFatigue(0, _mountID, "", false, false) });
    }
    else
    {
        if (fam.Charge != null)
        {
            stats.push({ icon = "ui/icons/action_points.png", name = "冲锋距离", value = (fam.Charge.Max + def.ExtraChargeRange) + " 格" });
            stats.push({ icon = "ui/icons/fatigue.png", name = "冲锋疲劳", value = "" + fam.Charge.Fatigue });
        }
        stats.push({ icon = "ui/icons/bag.png", name = "坐骑底重", value = "" + M.sizeMass(size) });
    }
    return {
        group = fly ? "fly" : "ground", icon = "ui/items/" + def.Icon, name = def.Name, lore = def.Description,
        kind = def.Tier + " 阶" + fam.Name + " · " + M.UI.Flight.mountSizeLabelOf(_mountID) + (fly ? " · 会飞" : ""),
        stats = stats, traits = this.cardTraits(def.TraitText)
    };
};

MC.armorCard <- function( _armorID )
{
    local def = M.Armors[_armorID], fits = "", penalty = M.saddlePenalty(def), wing = this.isWingArmor(_armorID);
    foreach (family in def.Families)
        fits += (fits == "" ? "" : "、") + M.Families[family].Name;
    local stats = [{ icon = "ui/icons/armor_body.png", name = "甲值", value = "" + def.Armor }];
    if (penalty > 0)
    {
        stats.push({ icon = "ui/icons/fatigue.png", name = "坐骑疲劳值上限", value = "−" + penalty });
        stats.push({ icon = "ui/icons/bag.png", name = "冲撞重量", value = "+" + penalty });
    }
    if (def.ChargeFatigue != 0)
        stats.push({ icon = "ui/icons/fatigue.png", name = "冲锋疲劳", value = this.signed(def.ChargeFatigue) });
    if (def.Initiative != 0)
        stats.push({ icon = "ui/icons/initiative.png", name = "主动值", value = this.signed(def.Initiative) });
    if (def.ChargeRange != 0)
        stats.push({ icon = "ui/icons/action_points.png", name = "冲锋距离", value = this.signed(def.ChargeRange) + " 格" });
    if (wing && M.floor(penalty * 0.15) > 0)
        stats.push({ icon = "ui/icons/vision.png", name = "滞空费", value = "+" + M.floor(penalty * 0.15).tointeger() });
    return {
        group = "gear", icon = "ui/items/" + def.Icon, name = def.Name, lore = def.Description,
        kind = M.ArmorClasses[def.Class].Name + "型" + (wing ? "翼鞍" : "鞍甲") + " · " + (def.MinTier > 1 ? def.MinTier + " 阶以上" : "") + (def.UndeadOnly ? "亡灵" : "") + fits,
        stats = stats, traits = this.cardTraits(def.TraitText.filter(@(_, line) line.find("翼鞍：") != 0))
    };
};

// 祝圣鞍甲 → 冥铁鞍甲；仓库里一件都没有时也列出一条，写明缺什么
MC.desecrateRows <- function( _screen, _town, _job, _from, _to, _castle, _cost )
{
    local list = this.stashArmorItems(_from), pay = S.craftCost(_cost.Reserve, _cost.Money), full = M.Armors[_from].Armor;
    if (list.len() == 0)
        list.push(null);
    foreach (entry in list)
    {
        local uid = entry == null ? "" : entry.Record.UID, cost = [this.feedArmor(_from, 1, entry == null ? 0 : 1)];
        cost.extend(pay);
        this.recipeRow(_screen, _to, { verb = "重铸", sub = "由" + M.Armors[_from].Name + (entry == null ? "重铸" : "（甲值 " + entry.Record.Val + " / " + full + "）重铸"),
            need = [_castle, S.forgeSlotNeed(_town)], cost = cost, time = S.forgeDays() }, @() S.queueCastleForge(_town, _job, null, false, uid));
    }
};

// 登记一条配方。_out 是产物标识（坐骑、鞍甲或配方自带的 Card），_more 覆盖卡片上的字段
MC.recipeRow <- function( _screen, _out, _more, _apply )
{
    local row = _out in M.Armors ? this.armorCard(_out) : (_out in M.Mounts ? this.mountCard(_out) : {});
    foreach (key, value in _more)
        row[key] <- value;
    S.craftRow(_screen, row, _apply);
};

MC.payCost <- function( _res, _money, _items )
{
    if (!this.canAffordCost(_res, _money, _items))
        return false;
    local paidItems = [];
    if (_items != null)
    {
        foreach (pair in _items)
        {
            if (pair[1] <= 0)
                continue;
            if (!this.takeKeyItems(pair[0], pair[1]))
            {
                foreach (done in paidItems)
                    this.refundKeyItems(done[0], done[1]);
                return false;
            }
            paidItems.push(pair);
        }
    }
    if (_res > 0 && !S.changeReserve(-_res))
    {
        foreach (done in paidItems)
            this.refundKeyItems(done[0], done[1]);
        return false;
    }
    if (_money > 0)
        ::World.Assets.addMoney(-_money);
    return true;
};

MC.refundCost <- function( _res, _money, _items )
{
    if (_res > 0)
        S.changeReserve(_res);
    if (_money > 0)
        ::World.Assets.addMoney(_money);
    if (_items != null)
        foreach (pair in _items)
            if (pair[1] > 0)
                this.refundKeyItems(pair[0], pair[1]);
};

// Mentor weakness helpers (shares RefineWeakUntil & RitualUntil, mutual exclusion with Jade Refining, §5.2).
MC.nowDays <- function()
{
    return ::World.getTime().Days + ::World.getTime().Hours / 24.0;
};

MC.isMentorWeak <- function()
{
    if (S.isAscended())
        return false;
    local now = this.nowDays();
    return ::World.Flags.getAsFloat("Pale.RefineWeakUntil") > now || ::World.Flags.getAsFloat("Pale.RitualUntil") > now;
};

MC.applyMentorWeakness <- function( _kind, _days )
{
    if (_days <= 0 || _kind == "" || S.isAscended())
        return;
    local key = _kind == "heavy" ? "Pale.RitualUntil" : "Pale.RefineWeakUntil";
    local target = this.nowDays() + _days * 1.0;
    local current = ::World.Flags.getAsFloat(key);
    if (target > current)
        ::World.Flags.set(key, target);
    local chief = S.chief();
    if (chief != null)
        chief.getSkills().update();
};

// Wrap S.isRefineWeak so heavy weakness from Soul-Burn also blocks Jade Refining (§5.2).
if ("isRefineWeak" in S)
{
    local origIsRefineWeak = S.isRefineWeak;
    S.isRefineWeak = function()
    {
        return origIsRefineWeak.call(this) || MC.isMentorWeak();
    };
}

// ───────────────────────── 12. Stash Item Finders & Operations ─────────────────────────
MC.stashMountItems <- function( _filterFn = null )
{
    local out = [];
    local stash = ::World.Assets.getStash();
    if (stash == null)
        return out;
    foreach (raw in stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item == null || item.getID() != M.MountItemID)
            continue;
        local rec = item.getRecord();
        if (rec == null || !M.isKnown(rec))
            continue;
        if (_filterFn == null || _filterFn(item, rec))
            out.push({ Item = item, Record = rec });
    }
    return out;
};

MC.stashArmorItems <- function( _armorID = null )
{
    local out = [];
    local stash = ::World.Assets.getStash();
    if (stash == null)
        return out;
    foreach (raw in stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item == null || item.getID() != M.ArmorItemID)
            continue;
        local rec = item.getRecord();
        if (rec == null || !(rec.Armor in M.Armors))
            continue;
        if (_armorID == null || rec.Armor == _armorID)
            out.push({ Item = item, Record = rec });
    }
    return out;
};

MC.findStashMountByUID <- function( _uid )
{
    local stash = ::World.Assets.getStash();
    if (stash == null || _uid == null || _uid == "")
        return null;
    foreach (raw in stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item == null || item.getID() != M.MountItemID)
            continue;
        local rec = item.getRecord();
        if (rec != null && rec.UID == _uid)
            return item;
    }
    return null;
};

MC.findStashArmorByUID <- function( _uid )
{
    local stash = ::World.Assets.getStash();
    if (stash == null || _uid == null || _uid == "")
        return null;
    foreach (raw in stash.getItems())
    {
        local item = this.unwrapStashEntry(raw);
        if (item == null || item.getID() != M.ArmorItemID)
            continue;
        local rec = item.getRecord();
        if (rec != null && rec.UID == _uid)
            return item;
    }
    return null;
};

// Workshop mount crafting cooldown helpers (1 mount per 5 days / 120 hours).
MC.workshopMountCooldownLeftHours <- function()
{
    local nextHour = 0;
    try
    {
        local raw = ::World.Flags.get(this.WorkshopMountCooldownFlag);
        if (typeof raw != "bool" && raw != null)
            nextHour = raw.tointeger();
    }
    catch (e) { nextHour = 0; }
    if (nextHour <= 0)
        return 0;
    local now = S.worldHours();
    return nextHour > now ? (nextHour - now) : 0;
};

MC.formatWorkshopCooldown <- function( _hours )
{
    local h = ::Math.max(0, _hours.tointeger());
    local days = h / 24;
    local rem = h % 24;
    if (days > 0 && rem > 0)
        return "还需 " + days + " 天 " + rem + " 小时";
    if (days > 0)
        return "还需 " + days + " 天";
    return "还需 " + ::Math.max(1, rem) + " 小时";
};

// Execute immediate workshop crafting, upgrade, slaughter, wreck repair, or camp bone-binding.
MC.craftWorkshopMount <- function( _recipe )
{
    if (_recipe.RequireOath && S.oath() == S.Oath.None)
        return "需立下誓约后才能制作这匹坐骑。";
    local cdLeft = this.workshopMountCooldownLeftHours();
    if (cdLeft > 0)
        return "营地坐骑工坊每 5 天限造 1 匹坐骑，当前仍在整备冷却中（" + this.formatWorkshopCooldown(cdLeft) + "）。";
    if (!this.payCost(_recipe.Reserve, _recipe.Money, _recipe.Items))
        return "材料或克朗不足。";
    local rec = M.newRecord(_recipe.ID, { Source = "craft" });
    M.storeRecord(rec, false);
    ::World.Flags.set(this.WorkshopMountCooldownFlag, S.worldHours() + this.WorkshopMountCooldownHours);
    S.followerAwardXP("embalmer", 2);
    ::World.State.updateTopbarAssets();
    return "防腐师用盐浆与黑线缀好最后一节骨梁，【" + M.Mounts[_recipe.ID].Name + "】缓缓站起身来。\n\n（已放入仓库，满仓则转入待领取；工坊需整备 5 天后方可再次造骑）";
};

MC.craftWorkshopArmor <- function( _recipe )
{
    if (_recipe.RequireOath && S.oath() == S.Oath.None)
        return "需立下誓约后才能制作这件鞍甲。";
    if (!this.payCost(_recipe.Reserve, _recipe.Money, _recipe.Items))
        return "材料或克朗不足。";
    local rec = M.newArmorRecord(_recipe.ID, { Source = "craft" });
    M.storeRecord(rec, true);
    S.followerAwardXP("embalmer", 2);
    ::World.State.updateTopbarAssets();
    return "铁钉与骨片严丝合缝地扣在一起，【" + M.Armors[_recipe.ID].Name + "】已打制完成。\n\n（已放入仓库，满仓则转入待领取）";
};

MC.upgradeWorkshopMount <- function( _recipe, _mountUID )
{
    if (_recipe.RequireOath && S.oath() == S.Oath.None)
        return "需立下誓约后才能升级这匹坐骑。";
    local item = this.findStashMountByUID(_mountUID);
    if (item == null)
        return "作为素材的坐骑已经不在仓库里。";
    local oldRec = item.getRecord();
    if (oldRec == null || oldRec.Mount != _recipe.From || oldRec.Wreck)
        return "这匹坐骑不符合升级条件。";
    if (!this.payCost(_recipe.Reserve, _recipe.Money, _recipe.Items))
        return "材料或克朗不足。";

    local oldRecSnap = M.cloneRecord(oldRec);
    local oldArmor = M.takeArmor(oldRec);
    local stash = ::World.Assets.getStash();
    stash.remove(item);

    local outDef = M.Mounts[_recipe.To];
    local reused = this.claimMatchingOwnedFactoryArmor(oldRec, oldArmor, outDef.FactoryArmor);
    local newRec = M.deriveMount(oldRecSnap, _recipe.To, "upgrade");
    if (reused != null)
    {
        M.putArmor(newRec, reused);
        newRec.FactoryArmorUID <- reused.UID;
        if (oldArmor != null && oldArmor != reused)
            M.storeRecord(oldArmor, true);
    }
    else
    {
        if (oldArmor != null)
            M.storeRecord(oldArmor, true);
        if (outDef.FactoryArmor != null)
        {
            newRec.FactoryGiven = false;
            this.issueFactoryArmor(newRec);
        }
    }
    M.storeRecord(newRec, false);
    S.followerAwardXP("embalmer", 2);
    ::World.State.updateTopbarAssets();
    if ("triggerMountUpgradeAnimation" in S)
        S.triggerMountUpgradeAnimation(oldRecSnap, newRec, "upgrade");
    return "旧骨架被拆开重锻，【" + M.Mounts[_recipe.From].Name + "】已升级为【" + outDef.Name + "】！";
};

MC.slaughterLivingMount <- function( _mountUID )
{
    local item = this.findStashMountByUID(_mountUID);
    if (item == null)
        return "这匹坐骑已经不在仓库里。";
    local rec = item.getRecord();
    if (rec == null || !(rec.Mount in M.Mounts))
        return "无效的坐骑记录。";
    local def = M.Mounts[rec.Mount];
    if (def.Undead)
        return "亡灵坐骑不可宰杀。";
    if (def.ID == "unicorn")
        return "独角兽不可宰杀，请改用缚骨转化为梦魇兽。";
    if (S.get("Reserve") >= S.reserveLimit())
        return "防腐尸骸已满，暂时无法宰杀。";

    local armor = M.takeArmor(rec);
    ::World.Assets.getStash().remove(item);
    if (armor != null)
        M.storeRecord(armor, true);

    local gain = def.Tier == 1 ? 2 : (def.Tier == 2 ? 3 : 4);
    local before = S.get("Reserve");
    S.changeReserve(gain);
    ::World.State.updateTopbarAssets();
    return "盐桶合拢，【" + def.Name + "】已化作战团的储备。\n\n（防腐尸骸 +" + (S.get("Reserve") - before) + "，现有 " + S.get("Reserve") + " / " + S.reserveLimit() + " 点"
        + (armor != null ? "；原有鞍甲已退回仓库" : "") + "）";
};

MC.repairWreckMount <- function( _mountUID )
{
    local item = this.findStashMountByUID(_mountUID);
    if (item == null)
        return "这具坐骑残骸已经不在仓库里。";
    local rec = item.getRecord();
    if (rec == null || !rec.Wreck || !(rec.Mount in M.Mounts) || !M.Mounts[rec.Mount].Undead)
        return "这匹坐骑不需要残骸修复。";
    local cost = this.getWreckRepairCost(rec.Mount);
    if (!this.payCost(cost.Reserve, cost.Money, cost.Items))
        return "修复所需材料或克朗不足。";

    rec.Wreck = false;
    rec.Repairs <- ("Repairs" in rec?rec.Repairs:0)+1;
    local scar=M.Traits.scar(rec);
    rec.OwnershipState <- "saddled";
    rec.Dur = ::Math.max(1, M.floor(rec.DurMax * 0.50).tointeger());
    rec.FactoryGiven = true;
    item.setRecord(rec);
    S.followerAwardXP("embalmer", 2);
    ::World.State.updateTopbarAssets();
    return "断骨接续、魂火重燃，【" + M.Mounts[rec.Mount].Name + "】已修复至 50% 耐久（" + rec.Dur + " / " + rec.DurMax + "），可重新绑定出战。" + (scar?"断骨包上了铁箍，留下了【铁箍骨】。":"");
};

// Perform Camp Bone-Binding (Soul-Burn or Salt-Seal) on a stash or bound living mount (§5.2).
MC.executeCampBoneBind <- function( _sourceKind, _ref, _mode )
{
    if (S.oath() == S.Oath.None)
        return "立下誓约后才能进行营地缚骨。";
    local chief = S.chief();
    if (_mode == "soulburn")
    {
        if (chief == null || !chief.isAlive())
            return "导师不在队中，无法进行燃魂缚骨。";
        if (this.isMentorWeak())
            return "导师正处于虚弱期，期间不能再次燃魂缚骨（可用盐封、魂炉或战后收殓）。";
    }

    local rec = null, stashItem = null, ownerBro = null;
    if (_sourceKind == "stash")
    {
        stashItem = this.findStashMountByUID(_ref);
        if (stashItem == null)
            return "这匹活坐骑已经不在仓库里。";
        rec = stashItem.getRecord();
    }
    else if (_sourceKind == "bound")
    {
        ownerBro = S.findBroByID(_ref);
        if (ownerBro == null)
            return "原骑手已经不在队列中。";
        rec = M.getBoundRecord(ownerBro);
        if (rec == null)
            return "该骑手已没有绑定坐骑。";
    }
    if (rec == null || !(rec.Mount in this.BoneBindMap))
        return "这匹坐骑无法缚骨转化。";

    local cost = this.getBoneBindCost(rec.Mount, _mode);
    if (cost == null || !cost.Allowed)
        return cost != null ? cost.Reason : "无法用此途径转化。";

    local itemsNeeded = [];
    if (cost.Jade > 0) itemsNeeded.push(["pale_jade", cost.Jade]);
    if (cost.Salt > 0) itemsNeeded.push(["salt", cost.Salt]);
    if (!this.payCost(cost.Reserve, cost.Money, itemsNeeded))
        return "材料或克朗不足。";

    local oldDef = M.Mounts[rec.Mount];
    local outID = this.BoneBindMap[rec.Mount];
    local outDef = M.Mounts[outID];
    local durPct = rec.DurMax > 0 ? ::Math.maxf(0.50, rec.Dur.tofloat() / rec.DurMax.tofloat()) : 0.50;

    local oldRecSnap = M.cloneRecord(rec);
    local oldArmor = M.takeArmor(rec);
    if (stashItem != null)
        ::World.Assets.getStash().remove(stashItem);
    else if (ownerBro != null)
        M.unbind(ownerBro);

    local newRec = M.deriveMount(oldRecSnap, outID, "bone_bound");
    if ("Pets" in M && "stripPetOrigin" in M.Pets)
        M.Pets.stripPetOrigin(newRec);
    newRec.Dur = ::Math.max(1, ::Math.min(newRec.DurMax, M.floor(newRec.DurMax * durPct).tointeger()));

    // Return old armor to stash (or reuse if identical to output FactoryArmor to prevent armor farming).
    local reused = this.claimMatchingOwnedFactoryArmor(rec, oldArmor, outDef.FactoryArmor);
    if (reused != null)
    {
        M.putArmor(newRec, reused);
        newRec.FactoryArmorUID <- reused.UID;
        if (oldArmor != null && oldArmor != reused)
            M.storeRecord(oldArmor, true);
    }
    else
    {
        if (oldArmor != null)
            M.storeRecord(oldArmor, true);
        if (outDef.FactoryArmor != null)
        {
            newRec.FactoryGiven = false;
            this.issueFactoryArmor(newRec);
        }
    }

    local bindMsg = "";
    if (ownerBro != null && M.isMentor(ownerBro) && M.bind(ownerBro, newRec))
        bindMsg = "导师继续保持绑定";
    else
    {
        M.storeRecord(newRec, false);
        bindMsg = ownerBro != null ? "已为活人骑手自动解绑并存入仓库" : "已存入仓库";
    }

    if (_mode == "soulburn" && cost.WeakDays > 0)
        this.applyMentorWeakness(cost.WeakKind, cost.WeakDays);

    S.followerAwardXP("embalmer", 2);
    ::World.State.updateTopbarAssets();
    if ("triggerMountUpgradeAnimation" in S)
        S.triggerMountUpgradeAnimation(oldRecSnap, newRec, _mode == "saltseal" ? "bind_salt" : "bind");
    local weakMsg = (_mode == "soulburn" && cost.WeakDays > 0 && !S.isAscended())
        ? ("；导师陷入" + (cost.WeakKind == "heavy" ? "重度" : "轻度") + "虚弱 " + cost.WeakDays + " 天")
        : "";
    return "阴火与粗盐封住最后一缕生息，【" + oldDef.Name + "】已转化为【" + outDef.Name + "】（耐久 " + newRec.Dur + " / " + newRec.DurMax + "，" + bindMsg + weakMsg + "）。";
};

// Post-battle Carrion resolution (§5.2): bury into undead wreck or abandon/expire for Remains reserve.
MC.buryCarrion <- function( _uid )
{
    local entry = null;
    foreach (c in M.getCarrion())
        if (c.Record.UID == _uid)
        {
            entry = c;
            break;
        }
    if (entry == null)
        return "这具坐骑遗骸已过期或已处理。";
    local rec = entry.Record;
    if (!(rec.Mount in this.BoneBindMap))
        return "这具坐骑遗骸无法收殓。";
    local cost = this.getBoneBindCost(rec.Mount, "carrion");
    local itemsNeeded = cost.Jade > 0 ? [["pale_jade", cost.Jade]] : [];
    if (!this.payCost(cost.Reserve, cost.Money, itemsNeeded))
        return "材料或克朗不足。";

    local resolved = M.resolveCarrion(_uid, "bury");
    if (resolved == null)
    {
        this.refundCost(cost.Reserve, cost.Money, itemsNeeded);
        ::World.State.updateTopbarAssets();
        return "遗骸状态已改变。";
    }

    local outID = this.BoneBindMap[resolved.Mount];
    local outRec = M.deriveMount(resolved, outID, "carrion");
    M.makeWreck(outRec);
    M.storeRecord(outRec, false);
    S.followerAwardXP("embalmer", 2);
    ::World.State.updateTopbarAssets();
    return "你收殓了阵亡的【" + M.Mounts[resolved.Mount].Name + "】，转化为【" + M.Mounts[outID].Name + "残骸】（修复后即可骑乘）。";
};

MC.abandonCarrion <- function( _uid )
{
    local resolved = M.resolveCarrion(_uid, "abandon");
    if (resolved == null)
        return "这具坐骑遗骸已经处理过了。";
    ::World.State.updateTopbarAssets();
    return "你放弃了收殓【" + M.Mounts[resolved.Mount].Name + "】，已按坐骑种类折算为防腐尸骸。";
};

M.on("carrion.resolved", function( _context )
{
    if (_context.Choice != "abandon" && _context.Choice != "expired")
        return;
    if (!S.isActive() || _context.Record == null || !(_context.Record.Mount in M.Mounts))
        return;
    local fam = M.Families[M.Mounts[_context.Record.Mount].Family];
    if (fam != null && fam.Remains > 0)
        S.changeReserve(fam.Remains);
});

// ───────────────────────── 13. Workshop Camp UI Pages ─────────────────────────
MC.workshopHubPanel <- function( _event, _screen )
{
    if ("flushPendingMountUpgradeAnim" in S)
        S.flushPendingMountUpgradeAnim();
    local carrion = M.getCarrion().len(), wrecks = this.stashMountItems(@(it, r) r.Wreck && M.Mounts[r.Mount].Undead).len();
    local living = this.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && r.Mount != "unicorn").len(), cooldown = this.workshopMountCooldownLeftHours();
    S.craftPage(_screen, "造骑、缚骨、修补与收殓都在这里办。高阶坐骑在古堡魂炉锻造。");
    local page = @(_id, _row) S.craftRow(_screen, _row, function() { return "@" + _id; });
    page("x_mount_craft", { verb = "进入", open = true, name = "制作坐骑与鞍甲", icon = "skills/pale_mounted_status.png", sub = "1 阶亡灵坐骑、鞍甲与翼鞍", kind = "坐骑与鞍甲", state = cooldown > 0 ? this.formatWorkshopCooldown(cooldown) : "工坊空闲",
        lore = "骨架棚下吊着拆散的马骨，防腐师正按长短一根根排好。", traits = [{ name = "工期", desc = "每 5 天可造 1 匹坐骑，鞍甲随时能做。", bad = false }] });
    page("x_mount_bind", { verb = "进入", name = "营地缚骨", icon = "skills/pale_soul_bind.png", sub = "活坐骑转为同阶亡灵坐骑", kind = "缚骨", state = living + " 匹活坐骑",
        lore = "黑线穿过皮肉，活物的心跳停下，骨头却还记得怎么跑。", traits = [{ name = "燃魂", desc = "导师陷入虚弱。", bad = false }, { name = "盐封", desc = "消耗矿盐，导师不受影响。", bad = false }], need = [{ text = "立下誓约", short = "未立誓", ok = S.oath() != S.Oath.None }] });
    page("x_mount_repair", { verb = "进入", name = "修复残骸", icon = "skills/pale_rot_regen.png", sub = "用一半材料修好残骸", kind = "亡灵坐骑残骸", state = wrecks > 0 ? wrecks + " 具" : "",
        lore = "散架的骨头还认得原来的位置，缺的只是几颗钉子。", need = [{ text = "仓库里有亡灵坐骑残骸", short = "没有残骸", ok = wrecks > 0 }] });
    page("x_mount_carrion", { verb = "进入", name = "战后收殓", icon = "skills/pale_barrow_dread_status.png", sub = "阵亡活坐骑制成残骸", kind = "坐骑遗骸 · 保留 3 天", state = carrion > 0 ? carrion + " 具" : "",
        lore = "倒在战场上的坐骑被拖回营地，撒上粗盐，等待处置。", need = [{ text = "有待收殓的坐骑遗骸", short = "没有遗骸", ok = carrion > 0 }] });
    page("x_mount_slaughter", { verb = "进入", name = "宰杀活坐骑", icon = "skills/pale_flesh_frenzy.png", sub = "换 2–4 点防腐尸骸", kind = "防腐尸骸 +2–4", state = living > 0 ? living + " 匹" : "",
        lore = "屠刀磨了两遍，马槽已经提前冲洗干净。", need = [{ text = "仓库里有活坐骑", short = "没有活坐骑", ok = living > 0 }] });
};

MC.workshopCraftPanel <- function( _event, _screen )
{
    local cdLeft = this.workshopMountCooldownLeftHours(), sworn = S.oath() != S.Oath.None;
    S.craftPage(_screen, "工坊每 5 天可造 1 匹坐骑，鞍甲随时能做。高阶坐骑在古堡魂炉锻造。");
    local oath = @(_r) _r.RequireOath ? [{ text = "立下誓约", short = "未立誓", ok = sworn }] : [];
    foreach (r in this.WorkshopMountRecipes)
    {
        local recipe = r, need = oath(recipe);
        need.push({ text = "工坊空闲" + (cdLeft > 0 ? "（" + this.formatWorkshopCooldown(cdLeft) + "）" : ""), short = "工坊歇工", ok = cdLeft <= 0 });
        this.recipeRow(_screen, recipe.ID, { verb = "制作", sub = "1 阶坐骑", need = need, cost = this.costList(recipe), time = "立即完成" }, @() MC.craftWorkshopMount(recipe));
    }
    foreach (u in this.WorkshopUpgradeRecipes)
    {
        local up = u, mats = this.stashMountItems(@(it, rec) rec.Mount == up.From && !rec.Wreck), uid = mats.len() > 0 ? mats[0].Record.UID : "";
        this.recipeRow(_screen, up.To, { verb = "升级", sub = "由" + M.Mounts[up.From].Name + "升级", need = oath(up), cost = this.costList(up, [this.feedMount(up.From, 1, mats.len())]), time = "立即完成" },
            @() MC.upgradeWorkshopMount(up, uid));
    }
    foreach (a in this.WorkshopArmorRecipes)
    {
        local recipe = a, card = this.armorCard(recipe.ID);
        this.recipeRow(_screen, recipe.ID, { verb = "制作", sub = card.kind, need = oath(recipe), cost = this.costList(recipe), time = "立即完成" }, @() MC.craftWorkshopArmor(recipe));
    }
};

MC.workshopSlaughterPanel <- function( _event, _screen )
{
    local living = this.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && r.Mount != "unicorn");
    S.craftPage(_screen, "宰杀仓库里的活坐骑换取防腐尸骸，鞍甲退回仓库。", living.len() == 0 ? "仓库里没有可宰杀的活坐骑。" : "");
    local full = S.get("Reserve") >= S.reserveLimit();
    foreach (entry in living)
    {
        local uid = entry.Record.UID, def = M.Mounts[entry.Record.Mount], gain = def.Tier == 1 ? 2 : (def.Tier == 2 ? 3 : 4);
        this.recipeRow(_screen, def.ID, { verb = "宰杀", name = M.nameOf(entry.Record), sub = "防腐尸骸 +" + gain, state = full ? "" : "防腐尸骸 +" + gain, time = "得 " + gain + " 点防腐尸骸",
            need = full ? [{ text = "防腐尸骸低于上限", short = "防腐尸骸已满", ok = false }] : [],
            warn = entry.Record.Source == "pet" ? "这匹坐骑由宠物上鞍而来，宰杀后宠物一并失去。" : "" }, @() MC.slaughterLivingMount(uid));
    }
};

MC.workshopRepairPanel <- function( _event, _screen )
{
    local wrecks = this.stashMountItems(@(it, r) r.Wreck && M.Mounts[r.Mount].Undead);
    S.craftPage(_screen, "收取原配方一半的材料，修好后恢复到 50% 耐久。", wrecks.len() == 0 ? "仓库里没有待修复的亡灵坐骑残骸。" : "");
    foreach (entry in wrecks)
    {
        local uid = entry.Record.UID, def = M.Mounts[entry.Record.Mount];
        this.recipeRow(_screen, def.ID, { verb = "修复", name = M.nameOf(entry.Record), sub = def.Tier + " 阶残骸", cost = this.costList(this.getWreckRepairCost(def.ID)), time = "立即完成" }, @() MC.repairWreckMount(uid));
    }
};

MC.workshopBindPanel <- function( _event, _screen )
{
    local chief = S.chief(), weak = this.isMentorWeak(), candidates = [];
    foreach (entry in this.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && (r.Mount in MC.BoneBindMap)))
        candidates.push({ Kind = "stash", Ref = entry.Record.UID, Record = entry.Record, Owner = "" });
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        local rec = M.getBoundRecord(bro);
        if (rec != null && !M.Mounts[rec.Mount].Undead && (rec.Mount in this.BoneBindMap))
            candidates.push({ Kind = "bound", Ref = bro.getID(), Record = rec, Owner = bro.getName() });
    }
    S.craftPage(_screen, "把活坐骑就地转化为同阶亡灵坐骑：沿用原耐久比例，至少 50%，鞍甲退回仓库。", candidates.len() == 0 ? "没有可缚骨的活坐骑。" : "");
    foreach (c in candidates)
    {
        local cand = c, id = cand.Record.Mount, out = this.BoneBindMap[id], where = cand.Owner == "" ? "" : " · " + cand.Owner + "的坐骑";
        local warn = cand.Record.Source == "pet" ? "这匹坐骑由宠物上鞍而来，缚骨后无法变回宠物。" : "";
        if (cand.Owner != "" && !M.isMentor(S.findBroByID(cand.Ref)))
            warn += "缚骨后与" + cand.Owner + "解绑，存入仓库。";
        local sb = this.getBoneBindCost(id, "soulburn"), ss = this.getBoneBindCost(id, "saltseal"), feed = [this.feedMount(id, 1, 1)];
        this.recipeRow(_screen, out, { verb = "燃魂缚骨", sub = "燃魂 · 由" + M.Mounts[id].Name + "转化" + where,
            cost = this.costList({ Reserve = sb.Reserve, Money = sb.Money, Items = [["pale_jade", sb.Jade]] }, feed), time = "立即完成",
            need = [{ text = chief == null ? "导师在队中" : "导师摆脱虚弱", short = chief == null ? "导师不在" : "导师虚弱", ok = chief != null && !weak }],
            warn = (S.isAscended() ? "" : "导师" + (sb.WeakKind == "heavy" ? "重度" : "轻度") + "虚弱 " + sb.WeakDays + " 天，期间不能炼化古代魂玉。") + warn },
            @() MC.executeCampBoneBind(cand.Kind, cand.Ref, "soulburn"));
        if (ss != null && ss.Allowed)
            this.recipeRow(_screen, out, { verb = "盐封缚骨", sub = "盐封 · 由" + M.Mounts[id].Name + "转化" + where,
                cost = this.costList({ Reserve = ss.Reserve, Money = ss.Money, Items = [["salt", ss.Salt]] }, feed), time = "立即完成", warn = warn },
                @() MC.executeCampBoneBind(cand.Kind, cand.Ref, "saltseal"));
    }
};

MC.workshopCarrionPanel <- function( _event, _screen )
{
    local list = M.getCarrion();
    S.craftPage(_screen, "阵亡的活坐骑可收殓为同阶亡灵残骸。放弃或过期会折算成防腐尸骸。", list.len() == 0 ? "没有待收殓的坐骑遗骸。" : "");
    foreach (e in list)
    {
        local uid = e.Record.UID, def = M.Mounts[e.Record.Mount], name = M.nameOf(e.Record), left = "留到第 " + e.Expires + " 天", gain = M.Families[def.Family].Remains;
        local cost = this.getBoneBindCost(def.ID, "carrion");
        if (cost != null && def.ID in this.BoneBindMap)
        {
            local out = this.BoneBindMap[def.ID];
            this.recipeRow(_screen, out, { verb = "收殓", name = M.Mounts[out].Name + "残骸", sub = "由" + name + "收殓 · " + left,
                cost = this.costList({ Reserve = cost.Reserve, Money = cost.Money, Items = [["pale_jade", cost.Jade]] }), time = "修复后可骑乘" }, @() MC.buryCarrion(uid));
        }
        this.recipeRow(_screen, def.ID, { verb = "放弃", name = name, sub = "折算 " + gain + " 点防腐尸骸 · " + left, state = "防腐尸骸 +" + gain, time = "得 " + gain + " 点防腐尸骸" }, @() MC.abandonCarrion(uid));
    }
};

if ("addPage" in S)
{
    S.addPage("x_mount_workshop", "坐骑工坊", "mounts_bonecraft", @(_event, _screen) MC.workshopHubPanel(_event, _screen), "@x_reserve");
    S.addPage("x_mount_craft", "坐骑与鞍甲制作", "mounts_bonecraft", @(_event, _screen) MC.workshopCraftPanel(_event, _screen), "@x_mount_workshop");
    S.addPage("x_mount_slaughter", "宰杀活坐骑", "mounts_bonecraft", @(_event, _screen) MC.workshopSlaughterPanel(_event, _screen), "@x_mount_workshop");
    S.addPage("x_mount_repair", "残骸修复", "mounts_bonecraft", @(_event, _screen) MC.workshopRepairPanel(_event, _screen), "@x_mount_workshop");
    S.addPage("x_mount_bind", "营地缚骨", "mounts_bonecraft", @(_event, _screen) MC.workshopBindPanel(_event, _screen), "@x_mount_workshop");
    S.addPage("x_mount_carrion", "战后收殓", "mounts_bonecraft", @(_event, _screen) MC.workshopCarrionPanel(_event, _screen), "@x_mount_workshop");
}

if ("reserveWorkshopPanel" in S)
{
    local origWorkshopPanel = S.reserveWorkshopPanel;
    S.reserveWorkshopPanel = function( _event, _screen )
    {
        if ("flushPendingMountUpgradeAnim" in this)
            this.flushPendingMountUpgradeAnim();
        origWorkshopPanel.call(this, _event, _screen);
        local carrionCnt = M.getCarrion().len();
        this.craftRow(_screen, { verb = "进入工坊", open = true, name = "坐骑工坊", icon = "skills/pale_mounted_status.png", sub = "造骑、制甲、修残骸、缚骨", state = carrionCnt > 0 ? "待收殓 " + carrionCnt : " ", kind = "坐骑与鞍甲",
            lore = "制作亡灵坐骑与鞍甲，修复残骸，就地缚骨。" }, @() "@x_mount_workshop");
    };
}

// ───────────────────────── 14. Castle Soul Furnace Integration (5 Days / 120h, 1-4 Slots) ─────────────────────────
// Appends 3 jobs at indices >= 8 without altering castle_forge.nut or indices 0..7.
// Upfront payment removes input mount/barding from stash and stores packed record in slot flags for exact refund.
MC.ForgeJobKeys <- { mount_craft = true, mount_desecrate = true, mount_bind = true };
MC.ForgeTargetLabels <- {};

MC.isDirewolfChampionWreck <- function( _rec )
{
    if (_rec == null || !_rec.Wreck)
        return false;
    if (_rec.Mount == "undead_direwolf" || _rec.Mount == "frenzied_hellwolf" || _rec.Mount == "hellwolf_king")
        return true;
    foreach (k in ["PetTypeKey", "PetOrigin", "PetOrig", "PetShort"])
    {
        if (k in _rec && typeof _rec[k] == "string")
        {
            local v = _rec[k];
            if (v.find("direwolf_champion") != null || v.find("direwolf_high") != null)
                return true;
        }
    }
    return false;
};

MC.matchesForgeReqMount <- function( _recipe, _rec )
{
    if (_recipe == null || _recipe.ReqMount == null)
        return true;
    if (_rec == null)
        return false;
    if (_recipe.ReqMount == "direwolf_champion_wreck")
        return this.isDirewolfChampionWreck(_rec);
    local wantWreck = ("ReqWreck" in _recipe) && _recipe.ReqWreck;
    return _rec.Mount == _recipe.ReqMount && _rec.Wreck == wantWreck;
};

MC.isMountForgeJob <- function( _job )
{
    return _job >= 0 && _job < S.CastleJobs.len() && (S.CastleJobs[_job].Key in this.ForgeJobKeys);
};

MC.findForgeRecipe <- function( _key )
{
    foreach (r in this.ForgeRecipes)
        if (r.Key == _key)
            return r;
    return null;
};

MC.castleTierOf <- function( _town )
{
    if (_town == null || !S.isCastle(_town))
        return 0;
    return ("effectiveCastleTier" in S) ? S.effectiveCastleTier(_town)
        : ::Math.max(1, ::Math.min(4, _town.getSize() - (_town.isUpgrading() ? 1 : 0)));
};

MC.parseForgeExtra <- function( _extra )
{
    if (typeof _extra != "string" || _extra == "")
        return { First = "", Second = "" };
    local sep = _extra.find(":");
    if (sep == null)
        return { First = _extra, Second = "" };
    return { First = _extra.slice(0, sep), Second = _extra.slice(sep + 1) };
};

MC.refundMountForgeSlot <- function( _town, _slot )
{
    local flags = _town.getFlags();
    if (flags.getAsInt(S.forgeSlotFlag(_slot, "Paid")) != 1)
        return;

    // Refund exact upfront-removed mount(s) or armor record first.
    local packedMount = flags.get(S.forgeSlotFlag(_slot, "PaidMountRec"));
    if (typeof packedMount == "string" && packedMount != "")
    {
        local mRec = M.unpack(packedMount);
        if (mRec != null)
            M.storeRecord(mRec, false);
        flags.set(S.forgeSlotFlag(_slot, "PaidMountRec"), "");
    }
    local packedMount2 = flags.get(S.forgeSlotFlag(_slot, "PaidMountRec2"));
    if (typeof packedMount2 == "string" && packedMount2 != "")
    {
        local mRec2 = M.unpack(packedMount2);
        if (mRec2 != null)
            M.storeRecord(mRec2, false);
        flags.set(S.forgeSlotFlag(_slot, "PaidMountRec2"), "");
    }
    local packedArmor = flags.get(S.forgeSlotFlag(_slot, "PaidArmorRec"));
    if (typeof packedArmor == "string" && packedArmor != "")
    {
        local aRec = M.unpackArmor(packedArmor);
        if (aRec != null)
            M.storeRecord(aRec, true);
        flags.set(S.forgeSlotFlag(_slot, "PaidArmorRec"), "");
    }

    // Refund custom mount-forge key items (werewolf_pelt, hyena_fur, spider_silk, hollenhund_bones, pale_jade, salt).
    foreach (k, _ in this.ItemRelPaths)
    {
        local flagKey = S.forgeSlotFlag(_slot, "PaidMKey." + k);
        local cnt = flags.getAsInt(flagKey);
        if (cnt > 0)
            this.refundKeyItems(k, cnt);
        flags.set(flagKey, 0);
    }

    // Refund reserve & crowns.
    local res = flags.getAsInt(S.forgeSlotFlag(_slot, "PaidReserve"));
    if (res > 0)
        S.changeReserve(res);
    flags.set(S.forgeSlotFlag(_slot, "PaidReserve"), 0);

    local money = flags.getAsInt(S.forgeSlotFlag(_slot, "PaidMoney"));
    if (money > 0)
        ::World.Assets.addMoney(money);
    flags.set(S.forgeSlotFlag(_slot, "PaidMoney"), 0);
    flags.set(S.forgeSlotFlag(_slot, "Paid"), 0);
};

MC.clearMountForgeFlags <- function( _town, _slot )
{
    local flags = _town.getFlags();
    flags.set(S.forgeSlotFlag(_slot, "PaidMountRec"), "");
    flags.set(S.forgeSlotFlag(_slot, "PaidMountRec2"), "");
    flags.set(S.forgeSlotFlag(_slot, "PaidArmorRec"), "");
    foreach (k, _ in this.ItemRelPaths)
        flags.set(S.forgeSlotFlag(_slot, "PaidMKey." + k), 0);
};

MC.payMountForgeUpfront <- function( _town, _slot, _job, _extra )
{
    local key = S.CastleJobs[_job].Key;
    local flags = _town.getFlags();
    local tier = this.castleTierOf(_town);

    if (key == "mount_craft")
    {
        local parsed = this.parseForgeExtra(_extra);
        local recipe = this.findForgeRecipe(parsed.First);
        if (recipe == null || tier < recipe.MinCastle)
            return false;
        if (("ReqAscended" in recipe) && recipe.ReqAscended && !("isAscended" in S && S.isAscended()))
            return false;

        local reqCount = ("ReqMountCount" in recipe && recipe.ReqMountCount != null)
            ? recipe.ReqMountCount.tointeger()
            : (recipe.ReqMount != null ? 1 : 0);
        local reqItems = [];
        local reqRecs = [];
        if (recipe.ReqMount != null && reqCount > 0)
        {
            if (reqCount >= 2)
            {
                local rawUids = parsed.Second;
                local commaIdx = rawUids.find(",");
                if (commaIdx != null)
                {
                    local u1 = rawUids.slice(0, commaIdx);
                    local u2 = rawUids.slice(commaIdx + 1);
                    if (u1 == "" || u2 == "" || u1 == u2)
                        return false;
                    local it1 = this.findStashMountByUID(u1);
                    local it2 = this.findStashMountByUID(u2);
                    if (it1 == null || it2 == null || it1 == it2)
                        return false;
                    local r1 = it1.getRecord(), r2 = it2.getRecord();
                    if (r1 == null || r2 == null || r1.UID == r2.UID || !this.matchesForgeReqMount(recipe, r1) || !this.matchesForgeReqMount(recipe, r2))
                        return false;
                    reqItems.push(it1);
                    reqItems.push(it2);
                    reqRecs.push(r1);
                    reqRecs.push(r2);
                }
                else
                {
                    local allMats = this.stashMountItems(@(it, rec) MC.matchesForgeReqMount(recipe, rec));
                    local it1 = rawUids != "" ? this.findStashMountByUID(rawUids) : (allMats.len() > 0 ? allMats[0].Item : null);
                    if (it1 == null || !this.matchesForgeReqMount(recipe, it1.getRecord()))
                        return false;
                    local r1 = it1.getRecord();
                    local it2 = null, r2 = null;
                    foreach (cand in allMats)
                    {
                        if (cand.Record != null && cand.Record.UID != r1.UID && cand.Item != it1)
                        {
                            it2 = cand.Item;
                            r2 = cand.Record;
                            break;
                        }
                    }
                    if (it2 == null || r2 == null)
                        return false;
                    reqItems.push(it1);
                    reqItems.push(it2);
                    reqRecs.push(r1);
                    reqRecs.push(r2);
                }
            }
            else
            {
                local it1 = this.findStashMountByUID(parsed.Second);
                if (it1 == null)
                    return false;
                local r1 = it1.getRecord();
                if (!this.matchesForgeReqMount(recipe, r1))
                    return false;
                reqItems.push(it1);
                reqRecs.push(r1);
            }
        }
        if (!this.payCost(recipe.Reserve, recipe.Money, recipe.Items))
            return false;

        if (reqItems.len() >= 2)
        {
            // Strip any attached bardings from both prerequisite mounts back to stash upfront before consuming them.
            for (local mi = 0; mi < reqRecs.len(); ++mi)
            {
                local strippedArm = M.takeArmor(reqRecs[mi]);
                if (strippedArm != null)
                    M.storeRecord(strippedArm, true);
            }
            flags.set(S.forgeSlotFlag(_slot, "PaidMountRec"), M.pack(reqRecs[0]));
            flags.set(S.forgeSlotFlag(_slot, "PaidMountRec2"), M.pack(reqRecs[1]));
            foreach (rmIt in reqItems)
                ::World.Assets.getStash().remove(rmIt);
        }
        else if (reqItems.len() == 1)
        {
            flags.set(S.forgeSlotFlag(_slot, "PaidMountRec"), M.pack(reqRecs[0]));
            flags.set(S.forgeSlotFlag(_slot, "PaidMountRec2"), "");
            ::World.Assets.getStash().remove(reqItems[0]);
        }
        foreach (pair in recipe.Items)
            if (pair[1] > 0)
                flags.set(S.forgeSlotFlag(_slot, "PaidMKey." + pair[0]), pair[1]);
        flags.set(S.forgeSlotFlag(_slot, "PaidReserve"), recipe.Reserve);
        flags.set(S.forgeSlotFlag(_slot, "PaidMoney"), recipe.Money);
        flags.set(S.forgeSlotFlag(_slot, "Paid"), 1);
        return true;
    }

    if (key == "mount_desecrate")
    {
        if (tier < 3)
            return false;
        local item = this.findStashArmorByUID(_extra);
        if (item == null)
            return false;
        local rec = item.getRecord();
        if (rec == null || rec.Armor != "blessed_barding")
            return false;
        local cost = this.getBardingDesecrateCost();
        if (!this.payCost(cost.Reserve, cost.Money, []))
            return false;

        flags.set(S.forgeSlotFlag(_slot, "PaidArmorRec"), M.pack(rec));
        ::World.Assets.getStash().remove(item);
        flags.set(S.forgeSlotFlag(_slot, "PaidReserve"), cost.Reserve);
        flags.set(S.forgeSlotFlag(_slot, "PaidMoney"), cost.Money);
        flags.set(S.forgeSlotFlag(_slot, "Paid"), 1);
        return true;
    }

    if (key == "mount_bind")
    {
        local item = this.findStashMountByUID(_extra);
        if (item == null)
            return false;
        local rec = item.getRecord();
        if (rec == null || !(rec.Mount in this.BoneBindMap))
            return false;
        local cost = this.getBoneBindCost(rec.Mount, "furnace");
        if (cost == null || !cost.Allowed)
            return false;
        local itemsNeeded = cost.Jade > 0 ? [["pale_jade", cost.Jade]] : [];
        if (!this.payCost(cost.Reserve, cost.Money, itemsNeeded))
            return false;

        // Cache target label BEFORE removing mount from stash so resolveForgeTargetLabel reads exact pair.
        this.ForgeTargetLabels[_extra] <- M.Mounts[rec.Mount].Name + " → " + M.Mounts[this.BoneBindMap[rec.Mount]].Name;
        flags.set(S.forgeSlotFlag(_slot, "PaidMountRec"), M.pack(rec));
        ::World.Assets.getStash().remove(item);
        if (cost.Jade > 0)
            flags.set(S.forgeSlotFlag(_slot, "PaidMKey.pale_jade"), cost.Jade);
        flags.set(S.forgeSlotFlag(_slot, "PaidReserve"), cost.Reserve);
        flags.set(S.forgeSlotFlag(_slot, "PaidMoney"), cost.Money);
        flags.set(S.forgeSlotFlag(_slot, "Paid"), 1);
        return true;
    }

    return null;
};

MC.completeMountForgeSlot <- function( _town, _slot, _job )
{
    local flags = _town.getFlags();
    local key = S.CastleJobs[_job].Key;
    local extra = flags.get(S.forgeSlotFlag(_slot, "Extra"));
    if (typeof extra != "string")
        extra = "";
    local paid = flags.getAsInt(S.forgeSlotFlag(_slot, "Paid")) == 1;

    if (!S.castleHas(_town, "pale_soul_furnace") || !paid)
    {
        if (paid)
            this.refundMountForgeSlot(_town, _slot);
        return "炉火熄灭，坐骑淬炼被迫取消（预扣材料与原物已退回）。";
    }

    if (key == "mount_craft")
    {
        local parsed = this.parseForgeExtra(extra);
        local recipe = this.findForgeRecipe(parsed.First);
        if (recipe == null)
        {
            this.refundMountForgeSlot(_town, _slot);
            return "炉火熄灭，配方异常，预扣材料已退回。";
        }
        if (recipe.Kind == "weapon")
        {
            local wItem = ::new(recipe.Output);
            local stash = ::World.Assets.getStash();
            if (stash != null && stash.hasEmptySlot())
                stash.add(wItem);
            else if ("pendingItem" in S)
            {
                local rel = recipe.Output.find("scripts/items/") == 0 ? recipe.Output.slice("scripts/items/".len()) : recipe.Output;
                S.pendingItem(rel, 1);
            }
            S.followerAwardXP("embalmer", 2);
            return "魂炉寒焰散尽，【" + recipe.Card.name + "】已淬炼成器！";
        }
        if (recipe.Kind == "armor")
        {
            local aRec = M.newArmorRecord(recipe.Output, { Source = "forge" });
            M.storeRecord(aRec, true);
            S.followerAwardXP("embalmer", 2);
            return "魂炉寒焰散尽，【" + M.Armors[recipe.Output].Name + "】已淬炼成器！";
        }
        local oldMountRec = null;
        local packedMount = flags.get(S.forgeSlotFlag(_slot, "PaidMountRec"));
        if (typeof packedMount == "string" && packedMount != "")
            oldMountRec = M.unpack(packedMount);
        local oldRecSnap = oldMountRec != null ? M.cloneRecord(oldMountRec) : null;
        local packedMount2 = flags.get(S.forgeSlotFlag(_slot, "PaidMountRec2"));
        if (typeof packedMount2 == "string" && packedMount2 != "")
        {
            local oldMountRec2 = M.unpack(packedMount2);
            local oldArmor2 = oldMountRec2 != null ? M.takeArmor(oldMountRec2) : null;
            if (oldArmor2 != null)
                M.storeRecord(oldArmor2, true);
        }
        local oldArmor = oldMountRec != null ? M.takeArmor(oldMountRec) : null;
        local outDef = M.Mounts[recipe.Output];
        local reused = this.claimMatchingOwnedFactoryArmor(oldMountRec, oldArmor, outDef.FactoryArmor);
        local upgrade=oldRecSnap!=null && M.Mounts[oldRecSnap.Mount].Family==outDef.Family && (typeof packedMount2!="string" || packedMount2=="");
    local newRec = upgrade ? M.deriveMount(oldRecSnap,recipe.Output,"forge",this.castleTierOf(_town))
        : M.newRecord(recipe.Output, { FactoryGiven = true, Source = "forge", ForgeTier=this.castleTierOf(_town) });
        if (reused != null)
        {
            M.putArmor(newRec, reused);
            newRec.FactoryArmorUID <- reused.UID;
            if (oldArmor != null && oldArmor != reused)
                M.storeRecord(oldArmor, true);
        }
        else
        {
            if (oldArmor != null)
                M.storeRecord(oldArmor, true);
            if (outDef.FactoryArmor != null)
            {
                newRec.FactoryGiven = false;
                this.issueFactoryArmor(newRec);
            }
        }
        M.storeRecord(newRec, false);
        S.followerAwardXP("embalmer", 2);
        local isUpgradeRecipe = (("IsUpgrade" in recipe) && recipe.IsUpgrade) || recipe.ReqMount != null;
        if (isUpgradeRecipe && ("triggerMountUpgradeAnimation" in S))
        {
            local reqCnt = ("ReqMountCount" in recipe && recipe.ReqMountCount != null) ? recipe.ReqMountCount.tointeger() : 1;
            S.triggerMountUpgradeAnimation(oldRecSnap, newRec, "upgrade", { Count = reqCnt, ReqMount = recipe.ReqMount, RecipeKey = recipe.Key });
        }
        return "魂炉幽火熄灭，【" + outDef.Name + "】踏出炉膛，已归入仓库！";
    }

    if (key == "mount_desecrate")
    {
        local packedArmor = flags.get(S.forgeSlotFlag(_slot, "PaidArmorRec"));
        local origArmor = (typeof packedArmor == "string" && packedArmor != "") ? M.unpackArmor(packedArmor) : null;
        if (origArmor == null || origArmor.Armor != "blessed_barding")
        {
            this.refundMountForgeSlot(_town, _slot);
            return "炉火熄灭，祝圣马铠记录异常，预扣资源已退回。";
        }
        local outArmor = M.newArmorRecord("nether_iron_barding", { Source = "desecrate" });
        M.storeRecord(outArmor, true);
        S.followerAwardXP("embalmer", 2);
        return "圣徽在寒焰中彻底焦黑龟裂，【祝圣马铠】已堕圣重铸为【冥铁重铠】！";
    }

    if (key == "mount_bind")
    {
        local packedMount = flags.get(S.forgeSlotFlag(_slot, "PaidMountRec"));
        local origMount = (typeof packedMount == "string" && packedMount != "") ? M.unpack(packedMount) : null;
        if (origMount == null || !(origMount.Mount in this.BoneBindMap))
        {
            this.refundMountForgeSlot(_town, _slot);
            return "炉火熄灭，待缚骨坐骑记录异常，预扣资源已退回。";
        }
        local outID = this.BoneBindMap[origMount.Mount];
        local outDef = M.Mounts[outID];
        local oldRecSnap = M.cloneRecord(origMount);
        local oldArmor = M.takeArmor(origMount);
        local reused = this.claimMatchingOwnedFactoryArmor(origMount, oldArmor, outDef.FactoryArmor);
        local newRec = M.deriveMount(oldRecSnap, outID, "forge_bind",this.castleTierOf(_town));
        if ("Pets" in M && "stripPetOrigin" in M.Pets)
            M.Pets.stripPetOrigin(newRec);
        // Soul Furnace Bone-Binding delivers full durability (§5.2).
        newRec.Dur = newRec.DurMax;
        if (reused != null)
        {
            M.putArmor(newRec, reused);
            newRec.FactoryArmorUID <- reused.UID;
            if (oldArmor != null && oldArmor != reused)
                M.storeRecord(oldArmor, true);
        }
        else
        {
            if (oldArmor != null)
                M.storeRecord(oldArmor, true);
            if (outDef.FactoryArmor != null)
            {
                newRec.FactoryGiven = false;
                this.issueFactoryArmor(newRec);
            }
        }
        M.storeRecord(newRec, false);
        S.followerAwardXP("embalmer", 2);
        if ("triggerMountUpgradeAnimation" in S)
            S.triggerMountUpgradeAnimation(oldRecSnap, newRec, "bind");
        return "魂炉缚骨成器，【" + M.Mounts[origMount.Mount].Name + "】已化为满耐久的【" + outDef.Name + "】！";
    }

    return null;
};

MC.isMountForgeJobAffordable <- function( _key, _town = null )
{
    local town = _town != null ? _town : S.castleHere();
    local tier = town != null ? this.castleTierOf(town) : 4;
    if (_key == "mount_craft")
    {
        foreach (r in this.ForgeRecipes)
        {
            if (tier < r.MinCastle)
                continue;
            if (("ReqAscended" in r) && r.ReqAscended && !("isAscended" in S && S.isAscended()))
                continue;
            if (!this.canAffordCost(r.Reserve, r.Money, r.Items))
                continue;
            if (r.ReqMount != null)
            {
                local reqCnt = ("ReqMountCount" in r && r.ReqMountCount != null) ? r.ReqMountCount.tointeger() : 1;
                local mats = this.stashMountItems(@(it, rec) MC.matchesForgeReqMount(r, rec));
                if (mats.len() < reqCnt)
                    continue;
            }
            return true;
        }
        return false;
    }
    if (_key == "mount_desecrate")
    {
        if (tier < 3 || this.stashArmorItems("blessed_barding").len() == 0)
            return false;
        local cost = this.getBardingDesecrateCost();
        return this.canAffordCost(cost.Reserve, cost.Money, []);
    }
    if (_key == "mount_bind")
    {
        foreach (entry in this.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && (r.Mount in MC.BoneBindMap)))
        {
            local cost = this.getBoneBindCost(entry.Record.Mount, "furnace");
            if (cost == null || !cost.Allowed)
                continue;
            local itemsNeeded = cost.Jade > 0 ? [["pale_jade", cost.Jade]] : [];
            if (this.canAffordCost(cost.Reserve, cost.Money, itemsNeeded))
                return true;
        }
        return false;
    }
    return false;
};

if ("CastleJobs" in S)
{
    local addJob = @(_key, _name, _cost, _desc) S.CastleJobs.push({ Key = _key, Name = _name, Cost = _cost, Items = [], Reserve = 0, Hours = S.ForgeHours, Pet = false, Unit = false, Route = 0, Desc = _desc });
    addJob("mount_craft", "造骑与铸铠", "亡灵坐骑、鞍甲与冥铁骑枪", "锻造和升级亡灵坐骑，铸造鞍甲、翼鞍与冥铁骑枪。");
    addJob("mount_desecrate", "祝圣鞍甲重铸", "1 件祝圣鞍甲 + 防腐尸骸与克朗", "把卸下的祝圣鞍甲堕圣重铸为冥铁鞍甲。");
    addJob("mount_bind", "魂炉缚骨", "1 匹活坐骑 + 防腐尸骸与克朗", "把仓库里的活坐骑转化为满耐久的同阶亡灵坐骑，鞍甲退回仓库。");

    local origCastleCanForge = S.castleCanForge;
    S.castleCanForge = function( _job, _target, _isPet )
    {
        if (MC.isMountForgeJob(_job))
            return !_isPet && this.jobRouteOK(_job);
        return origCastleCanForge.call(this, _job, _target, _isPet);
    };

    local origIsForgeTargetBusy = S.isForgeTargetBusy;
    S.isForgeTargetBusy = function( _town, _job, _target, _isPet, _extra = "" )
    {
        if (MC.isMountForgeJob(_job))
        {
            local key = this.CastleJobs[_job].Key;
            if ((key == "mount_desecrate" || key == "mount_bind") && _extra != "")
            {
                foreach (slot in this.activeCastleForgeSlots(_town))
                    if (slot.Recipe.Key == key && slot.Extra == _extra)
                        return true;
            }
            return false;
        }
        return origIsForgeTargetBusy.call(this, _town, _job, _target, _isPet, _extra);
    };

    local origJobAffordable = S.jobAffordable;
    S.jobAffordable = function( _job, _altGold = false )
    {
        if (MC.isMountForgeJob(_job))
            return MC.isMountForgeJobAffordable(this.CastleJobs[_job].Key);
        return origJobAffordable.call(this, _job, _altGold);
    };

    local origForgeMenuPanel = S.forgeMenuPanel;
    S.forgeMenuPanel = function( _screen, _town )
    {
        if ("flushPendingMountUpgradeAnim" in this)
            this.flushPendingMountUpgradeAnim();
        origForgeMenuPanel.call(this, _screen, _town);
    };

    local origForgeCustomPay = ("forgeCustomPayUpfront" in S) ? S.forgeCustomPayUpfront : null;
    S.forgeCustomPayUpfront <- function( _town, _slot, _job, _extra = "" )
    {
        if (MC.isMountForgeJob(_job))
            return MC.payMountForgeUpfront(_town, _slot, _job, _extra);
        return origForgeCustomPay != null ? origForgeCustomPay.call(this, _town, _slot, _job, _extra) : null;
    };

    local origForgeRefundSlot = S.forgeRefundSlot;
    S.forgeRefundSlot = function( _town, _slot )
    {
        local job = _town.getFlags().getAsInt(this.forgeSlotFlag(_slot, "Job")) - 1;
        if (MC.isMountForgeJob(job))
        {
            MC.refundMountForgeSlot(_town, _slot);
            return;
        }
        origForgeRefundSlot.call(this, _town, _slot);
    };

    local origClearCastleForgeSlot = S.clearCastleForgeSlot;
    S.clearCastleForgeSlot = function( _town, _slot )
    {
        MC.clearMountForgeFlags(_town, _slot);
        origClearCastleForgeSlot.call(this, _town, _slot);
    };

    local origResolveForgeTargetLabel = S.resolveForgeTargetLabel;
    S.resolveForgeTargetLabel = function( _job, _target, _isPet, _extra = "" )
    {
        if (MC.isMountForgeJob(_job))
        {
            local key = this.CastleJobs[_job].Key;
            if (key == "mount_craft")
            {
                local parsed = MC.parseForgeExtra(_extra);
                local recipe = MC.findForgeRecipe(parsed.First);
                if (recipe != null)
                {
                    if (recipe.Kind == "weapon")
                        return recipe.Card.name;
                    return recipe.Kind == "armor" ? M.Armors[recipe.Output].Name : M.Mounts[recipe.Output].Name;
                }
                return "坐骑/鞍甲";
            }
            if (key == "mount_desecrate")
                return "祝圣马铠 → 冥铁重铠";
            if (key == "mount_bind")
            {
                if (_extra in MC.ForgeTargetLabels)
                {
                    local cached = MC.ForgeTargetLabels[_extra];
                    delete MC.ForgeTargetLabels[_extra];
                    return cached;
                }
                local it = MC.findStashMountByUID(_extra);
                local r = it != null ? it.getRecord() : null;
                if (r != null && r.Mount in MC.BoneBindMap)
                    return M.Mounts[r.Mount].Name + " → " + M.Mounts[MC.BoneBindMap[r.Mount]].Name;
                local town = this.castleHere();
                if (town != null)
                {
                    local flags = town.getFlags();
                    for (local s = 0; s < this.MaxForgeSlots; ++s)
                    {
                        local packed = flags.get(this.forgeSlotFlag(s, "PaidMountRec"));
                        if (typeof packed != "string" || packed == "")
                            continue;
                        local pr = M.unpack(packed);
                        if (pr != null && pr.UID == _extra && pr.Mount in MC.BoneBindMap)
                            return M.Mounts[pr.Mount].Name + " → " + M.Mounts[MC.BoneBindMap[pr.Mount]].Name;
                    }
                }
                return "活坐骑缚骨";
            }
        }
        return origResolveForgeTargetLabel.call(this, _job, _target, _isPet, _extra);
    };

    local origCastleForgeTick = S.castleForgeTick;
    S.castleForgeTick = function( _town, _present, _now )
    {
        if (this.isCastle(_town))
        {
            this.migrateLegacyCastleForge(_town);
            local flags = _town.getFlags();
            local notices = [];
            local prevNotice = flags.get("PaleForgeNotice");
            if (typeof prevNotice == "string" && prevNotice != "")
                notices.push(prevNotice);
            local changed = false;

            for (local s = 0; s < this.MaxForgeSlots; ++s)
            {
                local job = flags.getAsInt(this.forgeSlotFlag(s, "Job")) - 1;
                if (!MC.isMountForgeJob(job))
                    continue;
                local endHour = flags.getAsInt(this.forgeSlotFlag(s, "End"));
                if (_now < endHour)
                    continue;
                changed = true;
                local msg = MC.completeMountForgeSlot(_town, s, job);
                this.clearCastleForgeSlot(_town, s);
                if (msg != null && msg != "")
                    notices.push(msg);
            }
            if (changed)
            {
                while (notices.len() > 4)
                    notices.remove(0);
                flags.set("PaleForgeNotice", notices.len() == 0 ? "" : notices.reduce(@(a, b) a + "\n" + b));
                ::World.State.updateTopbarAssets();
            }
        }
        origCastleForgeTick.call(this, _town, _present, _now);
    };

    local origForgeJobPanel = S.forgeJobPanel;
    S.forgeJobPanel = function( _event, _screen )
    {
        local town = this.castleHere();
        if (town != null && this.castleHas(town, "pale_soul_furnace") && MC.isMountForgeJob(this.ForgeJob))
        {
            local job = this.ForgeJob, tier = MC.castleTierOf(town), days = this.forgeDays(), slot = this.forgeSlotNeed(town);
            local castle = @(_level) { text = "古堡 " + _level + " 级", short = "需古堡 " + _level + " 级", ok = tier >= _level };
            switch (this.CastleJobs[job].Key)
            {
                case "mount_craft":
                    this.craftPage(_screen, this.CastleJobs[job].Desc + "本堡 " + tier + " 级。");
                    foreach (fr in MC.ForgeRecipes)
                    {
                        local r = fr, extra = r.Key, feed = [], need = [castle(r.MinCastle)];
                        if ("ReqAscended" in r && r.ReqAscended)
                            need.push({ text = "导师飞升", short = "需导师飞升", ok = S.isAscended() });
                        need.push(slot);
                        local name = "", count = "ReqMountCount" in r ? r.ReqMountCount : 1;
                        if (r.ReqMount != null)
                        {
                            // 同一匹坐骑只算一次
                            local uids = [];
                            foreach (mat in MC.stashMountItems(@(it, rec) MC.matchesForgeReqMount(r, rec)))
                                if (mat.Record.UID != "" && uids.find(mat.Record.UID) == null)
                                    uids.push(mat.Record.UID);
                            local wreck = "ReqWreck" in r && r.ReqWreck, src = r.ReqMount in M.Mounts ? r.ReqMount : "undead_direwolf";
                            name = "ReqLabel" in r ? r.ReqLabel : M.Mounts[src].Name + (wreck ? "残骸" : "");
                            feed.push(MC.feedMount(src, count, uids.len(), name));
                            if (uids.len() >= count)
                                extra += ":" + uids.slice(0, count).reduce(@(a, b) a + "," + b);
                        }
                        local upgrade = "IsUpgrade" in r && r.IsUpgrade, more = { verb = upgrade ? "升级" : "淬炼", need = need, cost = MC.costList(r, feed), time = days };
                        if ("Card" in r)
                            foreach (key, value in r.Card)
                                more[key] <- value;
                        local card = "Card" in r ? r.Card : (r.Kind == "armor" ? MC.armorCard(r.Output) : MC.mountCard(r.Output));
                        more.sub <- name == "" ? card.kind : "由" + (count > 1 ? " " + count + " 匹" : "") + name + (upgrade ? "升级" : "淬炼");
                        MC.recipeRow(_screen, r.Output, more, @() S.queueCastleForge(town, job, null, false, extra));
                    }
                    break;
                case "mount_desecrate":
                    this.craftPage(_screen, this.CastleJobs[job].Desc + "「报仇雪恨」达成后材料减半。");
                    MC.desecrateRows(_screen, town, job, "blessed_barding", "nether_iron_barding", castle(3), MC.getBardingDesecrateCost());
                    break;
                case "mount_bind":
                    local living = MC.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && (r.Mount in MC.BoneBindMap));
                    this.craftPage(_screen, this.CastleJobs[job].Desc, living.len() == 0 ? "仓库里没有可缚骨的活坐骑，先从骑手身上卸下。" : "");
                    foreach (entry in living)
                    {
                        local uid = entry.Record.UID, id = entry.Record.Mount, cost = MC.getBoneBindCost(id, "furnace");
                        MC.recipeRow(_screen, MC.BoneBindMap[id], { verb = "缚骨", sub = "由" + M.nameOf(entry.Record) + "转化", need = [slot], time = days,
                            cost = MC.costList({ Reserve = cost.Reserve, Money = cost.Money, Items = [["pale_jade", cost.Jade]] }, [MC.feedMount(id, 1, 1)]),
                            warn = entry.Record.Source == "pet" ? "这匹坐骑由宠物上鞍而来，缚骨后无法变回宠物。" : "" }, @() S.queueCastleForge(town, job, null, false, uid));
                    }
                    break;
            }
            return "fort_forge";
        }
        return origForgeJobPanel.call(this, _event, _screen);
    };
}

// ───────────────────────── 15. Castle Event: Horsemanship Teaching (§7.2) ─────────────────────────
MC.TeachInstructorID <- 0;

MC.countHorsemanshipPerks <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return 0;
    local skills = _bro.getSkills(), cnt = 0;
    foreach (k, perkID in M.Perk)
        if (skills.hasSkill(perkID))
            ++cnt;
    return cnt;
};

MC.hasHorsemanshipGroup <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return false;
    local flags = _bro.getFlags();
    if (flags.has("PaleHorsemanshipOwned") || flags.has("PaleHorsemanshipTaught"))
        return true;
    try
    {
        local tree = _bro.getPerkTree();
        if (tree != null && tree.hasPerkGroup(M.PerkGroupID))
            return true;
    }
    catch (e) {}
    return false;
};

MC.teachActive <- function()
{
    return ::World.Flags.getAsInt("Pale.MountTeach.Active") == 1;
};

MC.clearTeach <- function()
{
    foreach (k in ["Active", "Instructor", "Trainee", "End", "PaidJade", "PaidMoney"])
        ::World.Flags.set("Pale.MountTeach." + k, 0);
};

MC.refundTeach <- function( _reason )
{
    local jade = ::World.Flags.getAsInt("Pale.MountTeach.PaidJade");
    local money = ::World.Flags.getAsInt("Pale.MountTeach.PaidMoney");
    if (jade > 0)
        this.refundKeyItems("pale_jade", jade);
    if (money > 0)
        ::World.Assets.addMoney(money);
    this.clearTeach();
    ::World.Flags.set("Pale.MountTeach.Notice", _reason + "（预付的 1 枚古代魂玉与 1000 克朗已退还）。");
    ::World.State.updateTopbarAssets();
};

MC.startHorsemanshipTeach <- function( _instructorID, _traineeID )
{
    if (this.teachActive())
        return "当前已有正在进行的骑术传授。";
    if (!this.arePerkRollsEnabled())
        return "骑乘系统已关闭，无法开启骑术传授。";
    local inst = S.findBroByID(_instructorID), trainee = S.findBroByID(_traineeID);
    if (inst == null || trainee == null || inst.getID() == trainee.getID())
        return "教官或受训者状态已改变。";
    if (this.countHorsemanshipPerks(inst) < 3)
        return "教官须已学会至少 3 项骑术特技。";
    if (trainee.getLevel() < 7 || this.hasHorsemanshipGroup(trainee))
        return "受训者须达到 7 级且尚未拥有骑术特技组。";
    if (!this.payCost(0, this.TeachMoney, [["pale_jade", this.TeachJade]]))
        return "材料或克朗不足（需 1 枚古代魂玉 + 1000 克朗）。";

    local endHour = S.worldHours() + this.TeachHours;
    ::World.Flags.set("Pale.MountTeach.Active", 1);
    ::World.Flags.set("Pale.MountTeach.Instructor", inst.getID());
    ::World.Flags.set("Pale.MountTeach.Trainee", trainee.getID());
    ::World.Flags.set("Pale.MountTeach.End", endHour);
    ::World.Flags.set("Pale.MountTeach.PaidJade", this.TeachJade);
    ::World.Flags.set("Pale.MountTeach.PaidMoney", this.TeachMoney);
    ::World.Flags.set("Pale.MountTeach.Notice", "");
    ::World.State.updateTopbarAssets();
    local day = endHour / 24 + 1;
    local hour = endHour % 24;
    return inst.getName() + " 开始向 " + trainee.getName() + " 传授骑术。\n\n（预扣 1 枚古代魂玉与 1000 克朗，耗时 3 天，预计战役第 " + day + " 天 " + hour + " 时结业）";
};

MC.tickHorsemanshipTeach <- function()
{
    if (!S.isActive() || !this.teachActive())
        return;
    local inst = S.findBroByID(::World.Flags.getAsInt("Pale.MountTeach.Instructor"));
    local trainee = S.findBroByID(::World.Flags.getAsInt("Pale.MountTeach.Trainee"));
    if (inst == null || !inst.isAlive() || trainee == null || !trainee.isAlive())
    {
        this.refundTeach("骑术传授中止：教官或受训者已不在战团队列中");
        return;
    }
    if (this.hasHorsemanshipGroup(trainee))
    {
        this.refundTeach("骑术传授中止：" + trainee.getName() + " 已通过其他途径获得骑术特技组");
        return;
    }
    local endHour = ::World.Flags.getAsInt("Pale.MountTeach.End");
    if (S.worldHours() < endHour)
        return;

    trainee.getFlags().set("PaleHorsemanshipOwned", true);
    trainee.getFlags().set("PaleHorsemanshipTaught", true);
    trainee.getFlags().set("PaleHorsemanshipRolled", true);
    try
    {
        local tree = trainee.getPerkTree();
        if (tree != null && !tree.hasPerkGroup(M.PerkGroupID))
            tree.addPerkGroup(M.PerkGroupID);
    }
    catch (e)
    {
        ::logError("[PaleSovereign] Horsemanship teaching grant failed: " + e);
    }
    this.clearTeach();
    ::World.Flags.set("Pale.MountTeach.Notice", "骑术传授结业：" + trainee.getName() + " 已解锁【骑术】特技组（仍需花费特技点学习）。");
};

MC.teachPanel <- function( _event, _screen )
{
    local notice = ::World.Flags.get("Pale.MountTeach.Notice"), roster = ::World.getPlayerRoster().getAll(), traits = [];
    foreach (key in ["Combat", "Archery", "Trample", "Wheel", "Hooves"])
    {
        local perk = ::Const.Perks.findById(M.Perk[key]);
        traits.push({ name = perk.Name, desc = S.stripBBCodeSimple(perk.Tooltip), bad = false });
    }
    local instructors = roster.filter(@(_, b) b.isAlive() && MC.countHorsemanshipPerks(b) >= 3), active = this.teachActive();
    local trainees = roster.filter(@(_, b) b.isAlive() && b.getLevel() >= 7 && !MC.hasHorsemanshipGroup(b));
    S.craftPage(_screen, "学会 3 项骑术特技的教官，可以给 7 级以上的弟兄解锁骑术特技组。",
        active ? "" : (instructors.len() == 0 ? "队中没有学会 3 项骑术特技的教官。" : (trainees.len() == 0 ? "队中没有 7 级以上、尚未解锁骑术的弟兄。" : "")));
    if (typeof notice == "string")
        S.CraftPage.news = notice;
    local card = { icon = "ui/perks/pale_mounted_combat.png", kind = "解锁骑术特技组，特技点另算", traits = traits };
    local row = function( _more, _apply )
    {
        foreach (key, value in card)
            if (!(key in _more))
                _more[key] <- value;
        S.craftRow(_screen, _more, _apply);
    };
    if (active)
    {
        local inst = S.findBroByID(::World.Flags.getAsInt("Pale.MountTeach.Instructor")), tr = S.findBroByID(::World.Flags.getAsInt("Pale.MountTeach.Trainee")), end = ::World.Flags.getAsInt("Pale.MountTeach.End");
        local done = "第 " + (end / 24 + 1) + " 天 " + (end % 24) + " 时结业";
        row({ verb = "中止传授", name = tr != null ? tr.getName() : "受训者", sub = "教官 " + (inst != null ? inst.getName() : "已离队"), state = done, time = done, warn = "中止后退还全部费用。" },
            function() { MC.refundTeach("你中止了本次骑术传授"); return "已中止骑术传授并退还全部费用。"; });
        return "mounts_drill";
    }
    local cost = S.craftCost(0, this.TeachMoney, this.TeachJade), days = (this.TeachHours / 24) + " 天";
    foreach (inst in instructors)
        foreach (t in trainees)
        {
            if (t.getID() == inst.getID())
                continue;
            local instID = inst.getID(), trID = t.getID();
            row({ verb = "传授骑术", name = t.getName(), sub = t.getLevel() + " 级 · 教官 " + inst.getName(), cost = cost, time = days }, @() MC.startHorsemanshipTeach(instID, trID));
        }
    return "mounts_drill";
};

if ("addPage" in S)
    S.addPage("x_mount_teach", "骑术传授", "mounts_drill", @(_event, _screen) MC.teachPanel(_event, _screen), "@castle");

if ("castleWorldTick" in S)
{
    local origCastleWorldTick = S.castleWorldTick;
    S.castleWorldTick = function()
    {
        origCastleWorldTick.call(this);
        MC.tickHorsemanshipTeach();
    };
}

if ("castlePanel" in S)
{
    local origCastlePanel = S.castlePanel;
    S.castlePanel = function( _screen )
    {
        origCastlePanel.call(this, _screen);
        if (_screen.ID == "castle" && this.castleHere() != null)
            this.craftRow(_screen, { verb = "进入", open = true, name = "校场", icon = "skills/pale_unyielding.png", sub = "传授骑术特技", state = MC.teachActive() ? "传授中" : "", kind = "骑术传授",
                lore = "骸骨靶场上插满折断的骑枪，马蹄印一层叠着一层。", traits = [{ name = "用途", desc = "由学会 3 项骑术特技的教官，给 7 级以上的弟兄解锁骑术特技组。", bad = false }], cost = this.craftCost(0, MC.TeachMoney, MC.TeachJade), time = (MC.TeachHours / 24) + " 天" }, @() "@x_mount_teach");
    };
}
