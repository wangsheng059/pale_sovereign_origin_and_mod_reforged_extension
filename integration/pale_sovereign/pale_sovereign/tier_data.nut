local S = ::PaleSovereign;

// Hitpoints, melee skill, melee defense, ranged defense, initiative, action points.
// Perk groups are listed by collection in TierPerkCollections.
S.TierPerkCollections <- ["pgc.rf_weapon", "pgc.rf_fighting_style", "pgc.rf_armor", "pgc.rf_shared_1", "pgc.rf_exclusive_1"];
S.TierCommonExclusions <- ["bow", "crossbow", "throwing", "dagger", "ranged"];
S.TierCost <- { Level = 7, LevelsSpent = 6, Jade = 1, Reserve = 12, Money = 500 };
// Stat fluctuation rules for mid/high-tier permanent undead and Soulbound:
// Zombies, Ghosts, and Soulbound roll 95-120 Stamina; permanent Skeletons (melee & ranged) roll 85-110 Stamina;
// T3 physical undead knights (barrow_knight / necropolis_knight / headless_rider) unify at 100-125 Stamina via branch.StaminaRange.
S.TierStaminaRange <- [95, 120];
S.SkeletonTierStaminaRange <- [85, 110];
S.TierStatSpread <- {
    Hitpoints = 14,
    Bravery = 10,
    Initiative = 14,
    MeleeSkill = 12,
    RangedSkill = 12,
    MeleeDefense = 10,
    RangedDefense = 10
};
S.statRange <- function( _base, _span, _floor = 1 )
{
    local lo = ::Math.max(_floor, _base - ::Math.floor(_span / 2));
    return [lo, lo + _span];
};
S.rollStat <- function( _base, _span, _floor = 1 )
{
    local r = this.statRange(_base, _span, _floor);
    return ::Math.rand(r[0], r[1]);
};
// Support per-branch exact [lo, hi] overrides via optional StatRanges table while falling back to TierStatSpread.
S.branchStatRange <- function( _branch, _key, _idx, _span, _floor = 1 )
{
    if ("StatRanges" in _branch && _key in _branch.StatRanges)
        return _branch.StatRanges[_key];
    return this.statRange(_branch.Stats[_idx], _span, _floor);
};
S.rollBranchStat <- function( _branch, _key, _idx, _span, _floor = 1 )
{
    local r = this.branchStatRange(_branch, _key, _idx, _span, _floor);
    return ::Math.rand(r[0], r[1]);
};
S.tierStaminaRangeFor <- function( _branch = null )
{
    if (_branch != null && ("StaminaRange" in _branch) && _branch.StaminaRange != null)
        return _branch.StaminaRange;
    if (_branch != null && ("Skeleton" in _branch) && _branch.Skeleton)
        return this.SkeletonTierStaminaRange;
    return this.TierStaminaRange;
};
S.rollTierStamina <- function( _branch = null )
{
    local r = this.tierStaminaRangeFor(_branch);
    return ::Math.rand(r[0], r[1]);
};
// 防腐师 6 级：升阶少退 2 级（7 级升阶为 3 级）
S.tierLevelsSpent <- @() this.TierCost.LevelsSpent - (this.followerLevel("embalmer") >= 6 ? 2 : 0);
S.tierReserveCost <- @() this.TierCost.Reserve;
S.tierCostFor <- function( _branchKey, _isGhost = null )
{
    local b = (_branchKey != null && _branchKey in this.TierBranches) ? this.TierBranches[_branchKey] : null;
    local isGhost = _isGhost != null ? _isGhost : (b != null && ("Ghost" in b) && b.Ghost);
    if (b != null && "Cost" in b && b.Cost != null)
    {
        local c = b.Cost;
        return {
            Jade = "Jade" in c ? c.Jade : 0,
            GeistTear = "GeistTear" in c ? c.GeistTear : 0,
            Reserve = "Reserve" in c ? c.Reserve : 0,
            Money = "Money" in c ? c.Money : 0
        };
    }
    return {
        Jade = this.TierCost.Jade,
        GeistTear = isGhost ? 1 : 0,
        Reserve = isGhost ? 0 : this.tierReserveCost(),
        Money = this.TierCost.Money
    };
};
S.isCavalryBranch <- function( _branchKey )
{
    if (_branchKey == null || !(_branchKey in this.TierBranches))
        return false;
    local b = this.TierBranches[_branchKey];
    return ("Cavalry" in b) && b.Cavalry == true;
};
S.isHeadlessRider <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    try
    {
        if (_actor.getFlags().has("PaleHeadless"))
            return true;
    }
    catch (e) {}
    try
    {
        local bg = _actor.getBackground();
        if (bg != null && ::MSU.isKindOf(bg, "pale_undead_background") && bg.m.PaleBranch == "headless_rider")
            return true;
    }
    catch (e) {}
    try
    {
        if (_actor.getSkills().hasSkill("effects.pale_headless_ride"))
            return true;
    }
    catch (e) {}
    return false;
};
S.TierBrushStems <- {
    tomb_blademaster = "blademaster", bloated_corpse = "bloated", frenzied_corpse = "frenzied",
    dread_corpse_lord = "dread_lord", corpse_colossus = "colossus", carnage_fiend = "carnage"
};
S.TierBranches <- {
    grave_guard = {
        Name = "墓穴卫士", Tier = 2, Skeleton = true, Stats = [78, 56, 5, 0, 75, 9], Scale = 1.10,
        Description = "幽绿的魂火在锈蚀的鳞甲下跳动。它生前大概守过某位帝王的陵墓，死后依旧举盾站在阵线最前方，用剑刃替同袍撕开破绽。",
        Skills = ["grave_blade"],
        Groups = [["sword", "mace"], ["shield", "power"], ["heavy_armor", "medium_armor"], ["tough", "unstoppable"], ["soldier"]],
        Excluded = ["polearm", "swift", "light_armor"], Weighted = ["spear"]
    },
    tomb_halberdier = {
        Name = "古墓戟卫", Tier = 2, Skeleton = true, Stats = [58, 52, 4, 0, 80, 9], StatRanges = { MeleeDefense = [1, 7] }, Scale = 1.10,
        Description = "高冠之下，枯骨披着褪色的长袍。它习惯站在第二排，越过同伴的肩头递出长戟，一击便能砸散敌人的架势。",
        Skills = ["bone_break"],
        Groups = [["polearm", "axe"], ["power", "swift"], ["medium_armor", "heavy_armor"], ["trained", "vicious"], ["soldier"]],
        Excluded = ["shield"], Weighted = ["spear", "hammer"]
    },
    bone_blade = {
        Name = "骨刃斗士", Tier = 2, Skeleton = true, Stats = [53, 56, 4, 10, 125, 9], StatRanges = { MeleeDefense = [1, 7] }, Scale = 1.09,
        Description = "一条褪色的红布束在脊骨上，像是某场早已被人遗忘的角斗留下的彩头。它总抢在号角声落下前出刀，敌人一倒便踏前一步，去找下一个。",
        Skills = ["chain_slash"],
        Groups = [["sword", "cleaver"], ["swift", "power"], ["light_armor", "medium_armor"], ["fast", "vicious"], ["raider"]],
        Excluded = ["shield", "heavy_armor", "polearm"], Weighted = ["axe", "agile"]
    },
    skeleton_king = {
        Name = "骷髅王", Tier = 3, Skeleton = true, Stats = [63, 58, 9, 20, 85, 9], Scale = 1.16,
        Description = "王冠下的魂火已变成冷蓝色。它还记得自己统领过军团，号令一出，周围的枯骨与行尸会一同举起武器。",
        Skills = ["dead_command"],
        Groups = [["sword", "mace"], ["shield", "power"], ["heavy_armor", "medium_armor"], ["tactician", "tough"], ["noble"]],
        Excluded = ["light_armor"], Weighted = []
    },
    barrow_knight = {
        Name = "死亡骑士", Tier = 3, Skeleton = true, Cavalry = true,
        MountGift = "bone_warhorse",
        Cost = { Jade = 2, Reserve = 20, Money = 1200 },
        Stats = [88, 63, 9, 15, 110, 9], StaminaRange = [100, 125], Scale = 1.18,
        Description = "黑铁板甲落地时震开了肩上的墓土。它在冲锋中死去，也在冲锋中醒来，盔缝里的魂火一亮，第一个要撞倒的敌人便已选好。",
        Skills = ["death_charge"],
        Groups = [["flail", "hammer"], ["power", "shield"], ["heavy_armor", "medium_armor"], ["unstoppable", "vigorous"], ["noble"]],
        Excluded = ["light_armor", "swift"], Weighted = ["sword", "spear"]
    },
    tomb_blademaster = {
        Name = "墓影剑圣", Tier = 3, Skeleton = true, Stats = [62, 63, 7, 15, 148, 9], StatRanges = { MeleeSkill = [58, 68] }, Scale = 1.15,
        Description = "长刀出鞘时，暗红色的火沿着刃口掠过。它生前是一代剑术名家，如今从黑斗篷下踏出一步，敌人往往还来不及举刀。",
        Skills = ["first_strike"],
        Groups = [["sword", "axe"], ["swift", "power"], ["light_armor", "medium_armor"], ["agile", "vicious"], ["swordmaster"]],
        Excluded = ["shield", "heavy_armor"], Weighted = ["cleaver", "fast"]
    },
    necropolis_knight = {
        Name = "墓地骑士", Tier = 3, Skeleton = true, Cavalry = true,
        MountGift = "necroserpent",
        Cost = { Jade = 2, Reserve = 22, Money = 1500 },
        Stats = [82, 62, 9, 12, 110, 9], StaminaRange = [100, 125],
        StatRanges = { Hitpoints = [75, 89], MeleeSkill = [56, 68], MeleeDefense = [4, 14], RangedDefense = [7, 17], Initiative = [103, 117], Bravery = [95, 105] },
        Scale = 1.17,
        Description = "鎏金古骨端坐于黑曜亡灵大蛇之上，手持沙冢长戟专破重骑与巨兽。凡沾染剧毒的猎物，在它冷酷精准的追锋下更无半分喘息余地。",
        Skills = ["necropolis_ride"],
        Groups = [["polearm", "spear"], ["power", "shield"], ["heavy_armor", "medium_armor"], ["trained", "unstoppable"], ["noble"]],
        Excluded = ["light_armor", "swift"], Weighted = ["sword", "axe", "vigorous"]
    },
    bloated_corpse = {
        Name = "浮肿行尸", Tier = 2, Skeleton = false, Stats = [135, 51, 3, 0, 60, 8], Scale = 1.12,
        Description = "发青的腹部把缝线撑得紧绷，被砍开的腐肉还会蠕动着合拢。围住它的人要当心，它倒下的那一刻，满腹的腐液会泼向四周。",
        Skills = ["rot_regen", "death_burst"],
        Groups = [["cleaver", "mace"], ["power", "shield"], ["medium_armor", "heavy_armor"], ["tough", "vigorous"], ["laborer"]],
        Excluded = ["swift", "agile", "fast", "light_armor"], Weighted = ["flail"]
    },
    fallen_hero = {
        Name = "堕落英雄", Tier = 2, Skeleton = false, Stats = [155, 52, 3, 0, 60, 8], StatRanges = { MeleeSkill = [49, 55], MeleeDefense = [1, 5] }, Scale = 1.11,
        Description = "一张半腐的脸藏在旧骑士盔下。支撑它作战的黑线随着伤口一道道绷紧，伤得越重，它越难被彻底打倒。",
        Skills = ["unyielding"],
        Groups = [["sword", "axe"], ["shield", "power"], ["heavy_armor", "medium_armor"], ["tough", "trained"], ["soldier"]],
        Excluded = ["light_armor"], Weighted = ["hammer"]
    },
    frenzied_corpse = {
        Name = "狂怒行尸", Tier = 2, Skeleton = false, Stats = [105, 56, 0, 0, 115, 8], StatRanges = { MeleeDefense = [-3, 3] }, Scale = 1.09,
        Description = "额前的缝线还在渗血，来不及打结。它一闻到活人的气味就扑上去，身上越是血肉模糊，挥砍越是凶狠。",
        Skills = ["flesh_frenzy"],
        Groups = [["axe", "cleaver"], ["swift", "power"], ["light_armor", "medium_armor"], ["fast", "vicious"], ["wildling"]],
        Excluded = ["shield", "heavy_armor"], Weighted = ["flail", "unstoppable"]
    },
    dread_corpse_lord = {
        Name = "冥尸霸主", Tier = 3, Skeleton = false, Stats = [130, 53, 2, 0, 70, 9], Scale = 1.19,
        Description = "骨刺牢牢钉穿了肩甲，这具高大的缝合尸每踏一步，地面都跟着震动。挡路的人会被它连盾带骨一起踩进泥里。",
        Skills = ["heavy_stomp"],
        Groups = [["hammer", "mace"], ["power", "shield"], ["heavy_armor", "medium_armor"], ["unstoppable", "vicious"], ["raider"]],
        Excluded = ["swift", "light_armor"], Weighted = ["axe", "flail"]
    },
    corpse_colossus = {
        Name = "尸山巨像", Tier = 3, Skeleton = false, Stats = [290, 43, 9, 0, 45, 9], Scale = 1.24,
        Description = "由数具尸体缝合而成，背上的几只手仍在无意识地抓握。它散发的腐臭让贴近的敌人头晕目眩，先耗尽力气的往往是对手。",
        Skills = ["stench_aura"],
        Groups = [["cleaver", "flail"], ["shield", "power"], ["heavy_armor", "medium_armor"], ["tough", "vigorous"], ["laborer"]],
        Excluded = ["swift", "agile", "fast", "light_armor"], Weighted = ["hammer"]
    },
    carnage_fiend = {
        Name = "屠戮尸魔", Tier = 3, Skeleton = false, Stats = [140, 63, 2, 5, 138, 9], Scale = 1.14,
        Description = "指骨被拉长成钩爪，瘦长的身躯总是伏在地上。它会突然越过挡路的人，扑到真正的猎物身旁，把对方撕得鲜血淋漓。",
        Skills = ["rending_pounce"],
        Groups = [["cleaver", "axe"], ["swift", "power"], ["light_armor", "medium_armor"], ["fast", "agile"], ["wildling"]],
        Excluded = ["shield", "heavy_armor"], Weighted = ["sword", "vicious"]
    },
    headless_rider = {
        Name = "无头骑士", Tier = 3, Skeleton = false, Cavalry = true, Headless = true,
        MountGift = "rotten_warhorse",
        Cost = { Jade = 2, Reserve = 20, Money = 1200 },
        Stats = [100, 58, 5, 5, 110, 9], StaminaRange = [100, 125],
        StatRanges = { Hitpoints = [93, 107], MeleeSkill = [52, 64], MeleeDefense = [0, 10], RangedDefense = [0, 10], Initiative = [103, 117], Bravery = [95, 105] },
        Scale = 1.16,
        Description = "断颈处没有头颅，只有一簇在铁领间翻腾的幽绿魂火。它无法佩戴头盔，所有瞄向头部的攻击都只会徒劳掠过那团空洞火焰。",
        Skills = ["headless_ride"],
        Groups = [["axe", "cleaver"], ["power", "shield"], ["medium_armor", "heavy_armor"], ["unstoppable", "vicious"], ["raider"]],
        Excluded = ["swift"], Weighted = ["flail", "sword", "tough", "light_armor"]
    },
    // Unrooted Ghost Tier-2 & Tier-3 promotion branches (Champion route exclusive; RDef stays 999, AP stays 9, no armor/offhand).
    wailing_wraith = {
        Name = "嚎哭怨灵", Tier = 2, Skeleton = false, Ghost = true, Bravery = 90, Stats = [55, 54, 5, 999, 105, 9], Scale = 1.0,
        Description = "撕裂夜空的怨嚎在它的轮廓间层层回荡。它最擅长将敌人的胆气拆成碎片，让战栗本身成为最致命的伤口。",
        Skills = ["grief_echo"],
        Groups = [["sword", "polearm"], ["swift", "power"], ["light_armor"], ["vicious", "tactician"], []],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["fast", "agile"]
    },
    soul_reaver = {
        Name = "斩魂幽刃", Tier = 2, Skeleton = false, Ghost = true, Bravery = 90, Stats = [50, 58, 8, 999, 135, 9], Scale = 1.0,
        Description = "白霜沿着兵刃悄然凝结，它总能绕过沉重的板甲，把一缕冰冷的魂火直接送进尚未回神的敌手胸腔。",
        Skills = ["cold_pierce"],
        Groups = [["dagger", "sword"], ["swift", "power"], ["light_armor"], ["fast", "agile"], []],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["vicious", "cleaver"]
    },
    frost_shade = {
        Name = "霜雾幽影", Tier = 2, Skeleton = false, Ghost = true, Bravery = 90, Stats = [70, 52, 9, 999, 115, 9], Scale = 1.0,
        Description = "稀薄的灵体重新聚成了浓稠的寒雾。刀锋一次次劈空，徒劳挥砍的活人很快就会被彻骨的寒意抽干体力。",
        Skills = ["mist_ward"],
        Groups = [["sword", "cleaver"], ["swift", "power"], ["light_armor"], ["agile", "vigorous"], []],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["fast", "tough"]
    },
    mourning_banshee = {
        Name = "哀伤圣母", Tier = 3, Skeleton = false, Ghost = true, Bravery = 100, Stats = [75, 59, 10, 999, 120, 9], Scale = 1.0,
        Description = "披着苍白雾纱的绝望咏者。她的悲泣能让一整排阵线在瞬间溃散，胆气动摇的近战者甚至举不起手中的刀剑。",
        Skills = ["banshee_wail"],
        Groups = [["sword", "polearm"], ["swift", "power"], ["light_armor"], ["vicious", "tactician"], []],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["fast", "agile"]
    },
    nether_reaper = {
        Name = "冥镰收割者", Tier = 3, Skeleton = false, Ghost = true, Bravery = 100, Stats = [70, 67, 11, 999, 153, 9], Scale = 1.0,
        Description = "它是雾中的断魂影，总在敌人以为阵线尚稳时无声滑到身旁，一击破甲取命，旋即再度隐入凝实的灵雾。",
        Skills = ["nether_step"],
        Groups = [["cleaver", "polearm"], ["swift", "power"], ["light_armor"], ["agile", "fast"], ["swordmaster"]],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["vicious", "sword"]
    },
    void_walker = {
        Name = "虚空行者", Tier = 3, Skeleton = false, Ghost = true, Bravery = 100, Stats = [95, 62, 12, 999, 130, 9], Scale = 1.0,
        Description = "它半身留在死界、半身踏在沙场。凡试图贴身挥刃的生者，无论劈空还是命中，都将被刺骨的墓寒冻僵筋骨。",
        Skills = ["void_duality"],
        Groups = [["sword", "axe"], ["swift", "power"], ["light_armor"], ["agile", "tough"], []],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["vicious", "vigorous"]
    },
    spectral_knight = {
        Name = "缚灵骑士", Tier = 3, Skeleton = false, Ghost = true, Cavalry = true,
        MountGift = "bone_warhorse",
        Cost = { Jade = 2, GeistTear = 1, Reserve = 8, Money = 1200 },
        Bravery = 100, Stats = [75, 63, 11, 999, 143, 9],
        StatRanges = { Hitpoints = [70, 80], MeleeSkill = [58, 68], MeleeDefense = [6, 16], Initiative = [138, 148], Bravery = [95, 105] },
        Scale = 1.0,
        Description = "它生前战死在冲锋的半途，魂魄和坐骑至今没有分开。战马凝实时踏碎盾墙，化雾时穿过军阵。",
        Skills = ["spectral_ride"],
        Groups = [["sword", "polearm"], ["swift", "power"], ["light_armor"], ["fast", "agile"], ["noble"]],
        Excluded = ["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"], Weighted = ["spear", "vicious"]
    }
};

S.TierChoices <- [
    [["bloated_corpse", "fallen_hero", "frenzied_corpse"], ["dread_corpse_lord", "corpse_colossus", "carnage_fiend", "headless_rider"]],
    [["grave_guard", "tomb_halberdier", "bone_blade"], ["skeleton_king", "barrow_knight", "tomb_blademaster", "necropolis_knight"]]
];
S.GhostTierChoices <- [
    ["wailing_wraith", "soul_reaver", "frost_shade"],
    ["mourning_banshee", "nether_reaper", "void_walker", "spectral_knight"]
];

S.TierTalents <- {
    grave_blade = { Flavor = "锈蚀的剑刃划开的伤口，从来不会真正愈合。", Name = "墓之刃", Description = "攻击命中后，目标受到的伤害提高 10%，持续 2 回合。重复命中刷新持续时间。", Script = "effects/pale_tier_attack_effect" },
    bone_break = { Flavor = "长戟的分量足以砸裂盾牌后面的骨头。", Name = "断骨", Description = "长柄武器攻击命中后，目标的近战防御降低 5 点，持续 2 回合。", Script = "effects/pale_tier_attack_effect" },
    chain_slash = { Flavor = "倒下一个，就立刻去找下一个。", Name = "连斩", Description = "每回合首次击杀敌人时回复 4 点行动点。", Script = "effects/pale_tier_attack_effect" },
    dead_command = { Flavor = "王冠所在之处，死者便列队听令。", Name = "号令亡魂", Description = "3 格内友方亡灵的近战技能 +3，对敌人造成的伤害 +6%。同名光环不叠加。", Script = "effects/pale_tier_aura" },
    death_charge = { Flavor = "死亡骑士的第一击，总是最重的那一击。", Name = "死亡冲锋", Description = "每场战斗第一次攻击的伤害 +30%，命中使敌人踉跄。", Script = "effects/pale_tier_attack_effect" },
    first_strike = { Flavor = "敌人还没拔刀，胜负就已经分出。", Name = "先手斩", Description = "攻击本回合尚未行动的敌人时伤害 +15%。命中生命低于 50% 的敌人时命中头部概率 +30%。", Script = "effects/pale_tier_attack_effect" },
    rot_regen = { Flavor = "砍开的腐肉会自己慢慢合拢。", Name = "腐肉再生", Description = "每回合开始时恢复最大生命值的 5%。", Script = "effects/pale_tier_body_effect" },
    death_burst = { Flavor = "就算倒下，也要把围攻者一起拖进坟墓。", Name = "死亡自爆", Description = "死亡时自爆，对 2 格内敌人造成两倍尸爆伤害，不伤友军。", Script = "effects/pale_tier_body_effect" },
    unyielding = { Flavor = "黑线越绷越紧，这具残躯就越难倒下。", Name = "不屈残躯", Description = "生命低于 50% 时受到的伤害降低 15%。", Script = "effects/pale_tier_body_effect" },
    flesh_frenzy = { Flavor = "流出的血越多，它就越疯狂。", Name = "血肉狂热", Description = "每损失 10% 最大生命值，攻击伤害 +5%，最多 +30%。", Script = "effects/pale_tier_attack_effect" },
    heavy_stomp = { Flavor = "一脚下去，盾牌和骨头一起碎裂。", Name = "沉重践踏", Description = "沉重一脚踏向身前敌人，震晕主目标并波及旁人。对护甲伤害 115%，穿甲伤害比例 30%，冷却 1 回合。", Script = "actives/pale_heavy_stomp" },
    stench_aura = { Flavor = "离得太近的人，很快就会喘不过气。", Name = "腐臭光环", Description = "相邻敌人在回合开始时获得 8 点疲劳，本回合决心 −5。", Script = "effects/pale_tier_aura" },
    rending_pounce = { Flavor = "它总能越过挡路的人，扑向真正的猎物。", Name = "撕裂扑击", Description = "跃至 2 格内敌人身旁的空格并连续砍击，每次命中叠加流血。", Script = "actives/pale_rending_pounce" },
    grief_echo = { Flavor = "哭嚎落定之处，连甲胄里的心跳都跟着乱了拍。", Name = "悲恸回响", Description = "使用哀嚎或击杀敌人时，使 3 格内士气低于「稳定」的敌人陷入「悲痛萎靡」；敌人因本单位技能士气检定失败时，对其造成 12 点无视护甲魂伤。", Script = "effects/pale_ghost_tier_effect" },
    cold_pierce = { Flavor = "寒锋穿过铁甲，只挑魂魄最脆的那一寸下手。", Name = "透甲寒锋", Description = "近战武器穿甲伤害比例 +10%；攻击本回合尚未行动或士气低于「稳定」的目标时，额外附加 6 点无视护甲魂伤。", Script = "effects/pale_ghost_tier_effect" },
    mist_ward = { Flavor = "散去的寒雾总会重新拢起，徒劳挥刀的活人先喘不过气。", Name = "凝雾重盾", Description = "每 3 回合开始时，若「物理护盾」已耗尽则恢复 1 层；每次闪避近战攻击时，令攻击者疲劳 +8。", Script = "effects/pale_ghost_tier_effect" },
    banshee_wail = { Flavor = "她的悲泣里没有愤怒，只有让人放下兵刃的冰冷绝望。", Name = "哀伤尖嚎", Description = "主动（6 行动点，22 疲劳，每场 1 次）：4 格内敌人进行士气检定，士气下降者陷入「悲痛萎靡」。\n被动【呜咽微帷】：每回合 1 次，士气低于「稳定」的近战攻击者须先通过士气检定，失败则攻击无效。", Script = "actives/pale_banshee_wail" },
    nether_step = { Flavor = "寒影掠过队列的缝隙，只留下一声迟来的惨呼。", Name = "幽冥穿行", Description = "主动（4 行动点，18 疲劳，冷却 1 回合）：无视控制区滑到 2 格内目标身旁，以主手武器攻击，穿甲伤害比例 +15%。击杀时「物理护盾」恢复至 1 层。", Script = "actives/pale_nether_step" },
    void_duality = { Flavor = "半身归虚、半身临阵，凡近身挥刃者皆为墓寒所蚀。", Name = "虚实相生", Description = "战斗开始时获得 2 层「物理护盾」（随从女妖 6 级时为 4 层）；被近战攻击命中时，对攻击者施加 2 回合「墓森骨寒」。", Script = "effects/pale_ghost_tier_effect" },
    spectral_ride = { Flavor = "它生前战死在冲锋的半途，魂魄和坐骑至今没有分开。战马凝实时踏碎盾墙，化雾时穿过军阵。", Name = "魂骑贯阵", Description = "骑乘亡灵坐骑时保留幽魂穿行、位移与定身免疫，坐骑承伤上限 30%；耐久归零化雾散去（不茫然），3 回合后以 30% 临时耐久重凝一次，并解锁「灵体贯阵」。", Script = "effects/pale_spectral_ride_effect" },
    headless_ride = { Flavor = "没有头颅的骑手，无从被斩首，也无惧任何瞄向面门的冷箭与重锤。", Name = "断颈无首", Description = "无法佩戴头盔；敌人所有命中头部的攻击完全失效（不造成生命、护甲、疲劳、伤势、武器耐久消耗，且不触发击晕、晕眩、流血、中毒等附带效果）。", Script = "effects/pale_headless_ride_effect" },
    necropolis_ride = { Flavor = "沙冢古戟专为劈开骑阵与巨兽而生，毒发迟缓的猎物更难躲过它的追锋。", Name = "沙冢戟锋", Description = "装备长柄或长矛武器时，对骑兵与大型怪物（巨魔、林德蠕龙、成年树人、大蛇、三阶食尸鬼、大型血肉魔像、克拉肯；不含恐狼）伤害 +15%。对中毒目标近战命中 +5%、近战伤害 +10%。", Script = "effects/pale_necropolis_ride_effect" }
};

S.tierTalentID <- function( _key )
{
    return (::PaleSovereign.TierTalents[_key].Script.find("actives/") == 0 ? "actives.pale_" : "effects.pale_") + _key;
};
