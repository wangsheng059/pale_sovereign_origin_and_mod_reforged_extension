local S = ::PaleSovereign;

// 1.6.8 常驻亡灵的三种模板：征召、兵营、亡者之城和受缚亡灵共用
S.UndeadKinds <- {
    skeleton = { Name = "骷髅", Background = "pale_skeleton_background", Skeleton = true,
        Gear = ["weapons/ancient/ancient_sword", "shields/wooden_shield"] },
    archer = { Name = "骷髅弓手", Background = "pale_skeleton_archer_background", Skeleton = true,
        Gear = ["weapons/short_bow", "ammo/quiver_of_arrows"] },
    zombie = { Name = "行尸", Background = "pale_zombie_background", Skeleton = false,
        Gear = ["weapons/wooden_stick", "armor/tattered_sackcloth"] },
    // Ghost is deliberately NOT in UndeadKindOrder so recruitment/cities/barracks/bound_undead/captives never spawn it.
    ghost = { Name = "无根幽魂", Background = "pale_ghost_background", Skeleton = false, Ghost = true,
        Gear = ["weapons/ancient/ancient_sword"] }
};
S.UndeadKindOrder <- ["skeleton", "archer", "zombie"];

S.undeadKindOf <- function( _kind )
{
    if (typeof _kind == "bool")
        return _kind ? "skeleton" : "zombie";
    return _kind in this.UndeadKinds ? _kind : "skeleton";
};

// Combine appropriate vanilla traits with the origin-specific traits.
S.UndeadTraitPool <- {
    Both = ["iron_jaw_trait", "eagle_eyes_trait", "clumsy_trait", "dexterous_trait", "sure_footing_trait",
        "quick_trait", "strong_trait", "lucky_trait", "bloodthirsty_trait", "brute_trait", "bright_trait", "dumb_trait",
        "pale_undead_sleepless_trait", "pale_undead_grudge_trait", "pale_undead_soulfire_trait",
        "pale_undead_dim_soulfire_trait", "pale_undead_forgotten_drill_trait"],
    Zombie = ["huge_trait", "tough_trait", "fat_trait", "clubfooted_trait", "iron_lungs_trait",
        "pale_undead_salted_trait", "pale_undead_gnawing_trait", "pale_undead_deathgrip_trait", "pale_undead_putrid_trait",
        "pale_undead_embalmed_trait", "pale_undead_thick_hide_trait", "pale_undead_toxic_flesh_trait",
        "pale_undead_stiff_corpse_trait", "pale_undead_broken_fingers_trait", "pale_undead_maggot_ridden_trait"],
    Skeleton = ["tiny_trait", "fragile_trait", "athletic_trait",
        "pale_undead_dense_bone_trait", "pale_undead_hollow_skull_trait", "pale_undead_old_drill_trait",
        "pale_undead_legion_discipline_trait", "pale_undead_brittle_trait",
        "pale_undead_refined_joints_trait", "pale_undead_tall_frame_trait", "pale_undead_frail_bone_trait",
        "pale_undead_loose_skull_trait", "pale_undead_cracked_ribs_trait", "pale_undead_rusted_pins_trait"],
    Ghost = ["quick_trait", "bright_trait", "lucky_trait", "dexterous_trait", "clumsy_trait",
        "pale_undead_sleepless_trait", "pale_undead_grudge_trait", "pale_undead_soulfire_trait",
        "pale_undead_dim_soulfire_trait", "pale_undead_forgotten_drill_trait",
        "pale_ghost_ethereal_trait", "pale_ghost_wailing_trait", "pale_ghost_cold_edge_trait",
        "pale_ghost_nightmist_trait", "pale_ghost_condensed_trait", "pale_ghost_silent_glide_trait",
        "pale_ghost_frayed_trait", "pale_ghost_faint_echo_trait", "pale_ghost_sun_shy_trait",
        "pale_ghost_stagnant_trait"]
};

// 1.6.18 负面特质：队伍里等级最高的亡灵法师学会死灵精通后，新唤起的常驻亡灵不再抽到这些
S.UndeadNegativeTraits <- ["trait.clumsy", "trait.dumb", "trait.fat", "trait.clubfooted", "trait.tiny", "trait.fragile",
    "trait.pale_putrid", "trait.pale_brittle", "trait.pale_frail_bone",
    "trait.pale_stiff_corpse", "trait.pale_broken_fingers", "trait.pale_maggot_ridden",
    "trait.pale_loose_skull", "trait.pale_cracked_ribs", "trait.pale_rusted_pins",
    "trait.pale_dim_soulfire", "trait.pale_forgotten_drill",
    "trait.pale_ghost_frayed", "trait.pale_ghost_faint_echo", "trait.pale_ghost_sun_shy", "trait.pale_ghost_stagnant"];

// Origin-specific trait icons are derived from the stable trait keys.
S.UndeadTraits <- {
    salted = { Name = "盐渍之躯", Excluded = ["trait.fragile", "trait.pale_putrid"],
        Description = "这具尸身在盐坑里泡了整整一个冬天，皮肉硬得像腌过的皮革。",
        Effects = [["ui/icons/health.png", "生命 +12"]] },
    gnawing = { Name = "饥渴撕咬", Excluded = [],
        Description = "它的牙齿从没停止过咬合，每一次得手都像是在进食。",
        Effects = [["ui/icons/health.png", "近战攻击命中后恢复 5 点生命"]] },
    deathgrip = { Name = "亡者之握", Excluded = [],
        Description = "僵直的十指一旦扣进泥土，就再也扳不开。",
        Effects = [["ui/icons/special.png", "免疫击退与抓取"]] },
    putrid = { Name = "腐坏之躯", Excluded = ["trait.tough", "trait.huge", "trait.pale_salted"],
        Description = "盐没能留住这具身体，腐肉一碰就往下掉。",
        Effects = [["ui/icons/health.png", "生命 " + ::MSU.Text.colorNegative("-12")]] },
    dense_bone = { Name = "致密骨骼", Excluded = ["trait.fragile", "trait.pale_brittle", "trait.pale_frail_bone"],
        Description = "这副骨架沉得出奇，像是在墓土里慢慢长成了石头。",
        Effects = [["ui/icons/armor_body.png", "受到的伤害 -10%"]] },
    hollow_skull = { Name = "空鸣颅骨", Excluded = [],
        Description = "颅腔里早已空空如也，敲上去只有一声闷响。",
        Effects = [["ui/icons/armor_head.png", "头部受到的伤害 -25%"]] },
    old_drill = { Name = "旧日武艺", Excluded = ["trait.clumsy"],
        Description = "它忘了自己的名字，却没忘生前操练过千百遍的招式。",
        Effects = [["ui/icons/melee_skill.png", "近战技能 +4"], ["ui/icons/ranged_skill.png", "远程技能 +4"],
            ["ui/icons/melee_defense.png", "近战防御 +4"], ["ui/icons/ranged_defense.png", "远程防御 +4"]] },
    legion_discipline = { Name = "军团纪律", Excluded = [],
        Description = "古帝国军团的队列刻进了骨头里，身边有同袍时站得格外稳。",
        Effects = [["ui/icons/melee_defense.png", "每有 1 名相邻的友方亡灵，近战防御 +3（最多 +9）"]] },
    brittle = { Name = "朽坏关节", Excluded = ["trait.quick", "trait.dexterous", "trait.pale_soulfire", "trait.pale_dense_bone"],
        Description = "捆住关节的铜索早已锈蚀，每走一步都咯吱作响。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("-10")], ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("-3")]] },
    sleepless = { Name = "不眠者", Excluded = [],
        Description = "死人不需要喘息，它只是在等下一道命令。",
        Effects = [["ui/icons/fatigue.png", "每回合疲劳恢复 +3"]] },
    grudge = { Name = "不灭执念", Excluded = [],
        Description = "生前的某桩恨意仍旧缠着它，越是残破越是凶狠。",
        Effects = [["ui/icons/regular_damage.png", "生命低于 50% 时造成的伤害 +15%"]] },
    embalmed = { Name = "精良防腐", Excluded = ["trait.pale_putrid"],
        Description = "缝合它的人用足了药草和松脂，这具身体几乎看不出腐坏的痕迹。",
        Effects = [["ui/icons/health.png", "每日用防腐尸骸修补时额外恢复 10% 最大生命"], ["ui/icons/health.png", "战斗中受到死灵技能的治疗 +25%"]] },
    thick_hide = { Name = "硬皮", Excluded = [],
        Description = "盐痂结成了厚厚一层硬壳，刀砍上去像劈在老树皮上。",
        Effects = [["ui/icons/special.png", "受到重伤的阈值提高 25%"], ["ui/icons/armor_head.png", "被击中头部时的额外伤害降低 25%"]] },
    toxic_flesh = { Name = "腐毒血肉", Excluded = [],
        Description = "砍开它的皮肉，溅出来的不是血，而是一股呛人的腐毒。",
        Effects = [["ui/icons/fatigue.png", "每次受到近战生命伤害时，1 格内的非亡灵敌人疲劳 +5"]] },
    refined_joints = { Name = "精炼骨节", Excluded = [],
        Description = "关节被细细打磨过，铜索换成了上好的银线，动起来几乎没有声响。",
        Effects = [["ui/icons/fatigue.png", "疲劳值上限 +10，每回合额外恢复 2 点疲劳"]] },
    tall_frame = { Name = "高大骨架", Excluded = ["trait.tiny"],
        Description = "这副骨架生前属于一个异常高大的人，挥起兵器来分量十足，却也更容易被打中。",
        Effects = [["ui/icons/regular_damage.png", "近战伤害 +10%"], ["ui/icons/health.png", "生命 +8"],
            ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("-5")], ["ui/icons/ranged_defense.png", "远程防御 " + ::MSU.Text.colorNegative("-5")]] },
    frail_bone = { Name = "脆化骨质", Excluded = ["trait.pale_dense_bone"],
        Description = "骨头在墓里放得太久，已经发酥发脆，一锤下去就是一片裂纹。",
        Effects = [["ui/icons/health.png", "生命 " + ::MSU.Text.colorNegative("-10")], ["ui/icons/armor_body.png", "受到的钝击伤害 " + ::MSU.Text.colorNegative("+10%")]] },
    soulfire = { Name = "魂火炽烈", Excluded = ["trait.hesitant", "trait.pale_brittle"],
        Description = "眼窝里的魂火烧得比同类更旺，总是第一个动起来。",
        Effects = [["ui/icons/initiative.png", "主动值 +10"]] },
    // Eight negative traits with dedicated origin art.
    stiff_corpse = { Name = "僵直尸身", Excluded = ["trait.quick", "trait.dexterous", "trait.pale_soulfire"],
        Description = "尸僵从没真正褪去，关节像冻住的门轴，每个动作都慢半拍。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("-15")], ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("-3")]] },
    broken_fingers = { Name = "残缺手指", Excluded = ["trait.strong", "trait.pale_gnawing"],
        Description = "几根手指早已烂掉，剩下的勉强攥住兵器，砍下去总是使不上劲。",
        Effects = [["ui/icons/regular_damage.png", "近战伤害 " + ::MSU.Text.colorNegative("-10%")]] },
    maggot_ridden = { Name = "蛆虫蛀空", Excluded = ["trait.tough", "trait.pale_salted", "trait.pale_embalmed", "trait.pale_putrid"],
        Description = "蛆虫在它的腹腔里筑了巢，皮肉底下空了一大块，一刀就能捅穿。",
        Effects = [["ui/icons/health.png", "生命上限 " + ::MSU.Text.colorNegative("-10%")]] },
    loose_skull = { Name = "松脱颅骨", Excluded = ["trait.iron_jaw", "trait.pale_hollow_skull"],
        Description = "连着颈骨的铜丝早就锈断了，颅骨只是搁在上面，一碰就晃。",
        Effects = [["ui/icons/armor_head.png", "头部受到的伤害 " + ::MSU.Text.colorNegative("+15%")]] },
    cracked_ribs = { Name = "裂纹肋骨", Excluded = ["trait.pale_dense_bone", "trait.pale_frail_bone"],
        Description = "胸廓上布满细密的裂纹，再挨几下重击就会整片塌下去。",
        Effects = [["ui/icons/armor_body.png", "身体受到的伤害 " + ::MSU.Text.colorNegative("+10%")]] },
    rusted_pins = { Name = "锈蚀骨钉", Excluded = ["trait.athletic", "trait.pale_refined_joints", "trait.pale_brittle"],
        Description = "固定骨节的铁钉锈成了一团，每动一下都要多费一份力气。",
        Effects = [["ui/icons/fatigue.png", "疲劳值上限 " + ::MSU.Text.colorNegative("-10") + "，每回合疲劳恢复 " + ::MSU.Text.colorNegative("-2")]] },
    dim_soulfire = { Name = "魂火黯淡", Excluded = ["trait.quick", "trait.eagle_eyes", "trait.pale_soulfire"],
        Description = "眼窝里只剩一点将熄的余烬，它看不远，也总是最后一个动起来。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("-10")], ["ui/icons/vision.png", "视野 " + ::MSU.Text.colorNegative("-1")]] },
    // 1.7.0 活人与亡灵联动的特质（不进随机池）
    former_comrade = { Name = "旧日同袍", Excluded = [],
        Description = "它还记得自己活着时和谁并肩站过队。只要身边有活人弟兄，它站得比谁都稳。",
        Effects = [["ui/icons/melee_defense.png", "与任意活人兄弟（含导师）相邻时，自身与相邻的活人各获得近战防御 +3、决心 +5（不叠加）"]] },
    soul_scar = { Name = "裂魂印记", Excluded = [],
        Description = "它曾被锁链从死亡边缘硬拽回来，魂火上留着一道再也合不拢的裂口。",
        Effects = [["ui/icons/warning.png", "已被缚魂锁链召返过一次，不能再次召返；无法移除"]] },
    acclimated = { Name = "见怪不怪", Excluded = [],
        Description = "和死人同吃同住久了，这点阵仗早就吓不住他了。",
        Effects = [["ui/icons/bravery.png", "免疫亡灵相关事件的心情下降，免疫孤立心悸（身边只有亡灵时不 −2 决心）"], ["ui/icons/special.png", "友方亡灵（含常驻亡灵、亡灵宠物与召唤仆从）阵亡不再触发他的士气检定"]] },
    death_indenture = { Name = "生前死契", Excluded = [],
        Description = "他已经和导师签好了死后的去处。活着时少拿一半军饷，死了也还要跟着老弟兄们走。",
        Effects = [["ui/icons/asset_daily_money.png", "日常军饷 -50%"], ["ui/icons/bravery.png", "决心 +4"], ["ui/icons/special.png", "免疫亡灵相关事件的心情下降、孤立心悸（身边只有亡灵时不 −2 决心）及友方亡灵（含常驻亡灵、亡灵宠物与召唤仆从）阵亡士气检定；阵亡且遗体完整时，战后只需 2 点防腐尸骸即可转化为同名常驻亡灵"]] },
    fallen_saint = { Name = "堕落圣徒", Excluded = [],
        Description = "他亲手丢掉了旧护符。救下他的是一具行尸，而不是天上的神。",
        Effects = [["ui/icons/bravery.png", "决心 +4"], ["ui/icons/special.png", "免疫亡灵相关事件的心情下降、孤立心悸（身边只有亡灵时不 −2 决心），友方亡灵（含常驻亡灵、亡灵宠物与召唤仆从）阵亡不再触发他的士气检定"]] },
    gem_eyes = { Name = "宝石眼窝", Icon = "soulfire", Excluded = [],
        Description = "古堡魂炉将打磨过的宝石嵌进它的眼眶，幽冷的折光让它在暗夜与箭雨里也能一眼看清猎物。",
        Effects = [["ui/icons/initiative.png", "主动值 +10"], ["ui/icons/ranged_defense.png", "远程防御 +5"], ["ui/icons/vision.png", "视野 +3"], ["ui/icons/special.png", "古堡魂炉镶嵌，升阶保留，每名单位限镶嵌一次"]] },
    forgotten_drill = { Name = "遗忘武艺", Excluded = ["trait.bright", "trait.pale_old_drill"],
        Description = "生前学过的招式早已随魂魄散尽，它挥舞兵器的样子和村夫抡锄头没什么两样。",
        Effects = [["ui/icons/melee_skill.png", "近战技能 " + ::MSU.Text.colorNegative("-5")], ["ui/icons/ranged_skill.png", "远程技能 " + ::MSU.Text.colorNegative("-5")]] },
    ghost_ethereal = { Name = "虚相飘忽", Excluded = ["trait.pale_ghost_frayed", "trait.pale_ghost_stagnant"],
        Description = "它的轮廓总在半步之外微微晃动，刀锋劈过去往往只切中一团冷雾。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 +5"], ["ui/icons/initiative.png", "主动值 +10"]] },
    ghost_wailing = { Name = "怨嚎刺骨", Excluded = ["trait.pale_ghost_faint_echo"],
        Description = "风从它空洞的口鼻间穿行时，总带着一股令活人牙关打颤的尖厉回声。",
        Effects = [["ui/icons/bravery.png", "决心 +15"], ["ui/icons/special.png", "施加士气检定与相邻威胁时额外 −5 决心惩罚"]] },
    ghost_cold_edge = { Name = "噬魂冷锋", Excluded = [],
        Description = "它握过的刃口很快便会覆上一层白霜，顺着甲缝钻进活人的血肉。",
        Effects = [["ui/icons/direct_damage.png", "近战穿甲伤害比例 +10 个百分点"], ["ui/icons/regular_damage.png", "近战伤害 +5%"]] },
    ghost_nightmist = { Name = "夜雾化身", Excluded = ["trait.pale_ghost_sun_shy"],
        Description = "一旦暮色吞没原野，它与夜雾便再难分清彼此，出手既快又狠。",
        Effects = [["ui/icons/melee_skill.png", "夜战时近战技能 +8、近战防御 +8、伤害 +10%"]] },
    ghost_condensed = { Name = "凝灵不散", Excluded = ["trait.pale_ghost_frayed"],
        Description = "这缕游魂的执念格外厚重，寻常兵刃很难将它的魂火彻底打散。",
        Effects = [["ui/icons/health.png", "生命上限 +10"], ["ui/icons/armor_body.png", "受到的所有伤害 −10%"]] },
    ghost_silent_glide = { Name = "无声掠影", Excluded = ["trait.pale_ghost_stagnant"],
        Description = "它贴着草尖滑过，不留脚印，也从不为奔袭感到疲惫。",
        Effects = [["ui/icons/fatigue.png", "每回合疲劳恢复 +3，移动疲劳消耗 −50%"]] },
    ghost_frayed = { Name = "魂丝涣散", Excluded = ["trait.pale_ghost_ethereal", "trait.pale_ghost_condensed"],
        Description = "它边缘的幽雾一直在细细剥落，稍受震荡便摇晃欲散。",
        Effects = [["ui/icons/health.png", "生命上限 " + ::MSU.Text.colorNegative("-8")], ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("-4")]] },
    ghost_faint_echo = { Name = "怨意稀薄", Excluded = ["trait.pale_ghost_wailing"],
        Description = "它几乎快忘了自己为何停留人间，挥刃与哀嚎都少了半分狠劲。",
        Effects = [["ui/icons/bravery.png", "决心 " + ::MSU.Text.colorNegative("-20")], ["ui/icons/regular_damage.png", "近战伤害 " + ::MSU.Text.colorNegative("-10%")]] },
    ghost_sun_shy = { Name = "畏光残灵", Excluded = ["trait.pale_ghost_nightmist"],
        Description = "烈日照在它身上时，灵雾会发出细微的嘶响，形体也变得迟缓。",
        Effects = [["ui/icons/melee_defense.png", "白昼战斗时近战防御 " + ::MSU.Text.colorNegative("-5") + "、主动值 " + ::MSU.Text.colorNegative("-15")]] },
    ghost_stagnant = { Name = "凝滞灵核", Excluded = ["trait.pale_ghost_ethereal", "trait.pale_ghost_silent_glide"],
        Description = "一团沉甸甸的死气堵在它的灵核里，让它飘浮起来格外吃力。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("-15")], ["ui/icons/fatigue.png", "疲劳值上限 " + ::MSU.Text.colorNegative("-10")]] }
};

// 队伍里等级最高的亡灵法师（导师或死灵法师背景，可并列）中有人学会死灵精通
S.undeadTraitsPurified <- function()
{
    local best = -1;
    local mastered = false;
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        local skills = bro.getSkills();
        if (!skills.hasSkill(this.Chief) && !skills.hasSkill("background.bgp_necromancer"))
            continue;
        local level = bro.getLevel();
        local has = skills.hasSkill("perk.bgp_necro_mastery");
        if (level > best)
        {
            best = level;
            mastered = has;
        }
        else if (level == best && has)
            mastered = true;
    }
    return mastered;
};

S.isNegativeUndeadTrait <- function( _id )
{
    return this.UndeadNegativeTraits.find(_id) != null;
};

// 待选名单里已生成的亡灵：换成没有负面特质的版本（去掉负面特质，去完没有特质时补 1 个）
S.purgeNegativeUndeadTraits <- function( _bro )
{
    local flags = _bro.getFlags();
    if (flags.has("PaleTraitsPurified"))
        return;
    flags.set("PaleTraitsPurified", true);
    local skills = _bro.getSkills();
    local removed = false;
    foreach (trait in skills.query(::Const.SkillType.Trait))
        if (this.isNegativeUndeadTrait(trait.getID()))
        {
            skills.removeByID(trait.getID());
            removed = true;
        }
    if (!removed)
        return;
    skills.collectGarbage();
    local kind = this.UndeadKinds[this.undeadKindOf(flags.get("PaleUndeadKind"))];
    local left = 0;
    foreach (trait in this.pureTraits(_bro, false))
        if (!trait.isHidden())
            ++left;
    if (left == 0)
        this.addUndeadTraits(_bro, this.isGhost(_bro) ? "ghost" : kind.Skeleton, 1);
    // 头衔来自被去掉的负面特质时重新挑一个
    local titleTrait = flags.has("PaleTitleTrait") ? flags.get("PaleTitleTrait") : null;
    if (titleTrait != null && !skills.hasSkill(titleTrait))
        this.assignUndeadTitle(_bro);
    skills.update();
};

// 随机加 1–2 个特质（40% 两个），互斥的不会同时出现
S.traitExcludes <- function( _trait, _otherID )
{
    if (_trait == null || _otherID == null)
        return false;
    try
    {
        return _trait.isExcluded(_otherID);
    }
    catch (e)
    {
        try
        {
            return "Excluded" in _trait.m && _trait.m.Excluded != null && _trait.m.Excluded.find(_otherID) != null;
        }
        catch (e2)
        {
            return false;
        }
    }
};

S.addUndeadTraits <- function( _bro, _skeleton, _count = null, _purify = true )
{
    local pool = null;
    if (_skeleton == "ghost")
    {
        pool = clone this.UndeadTraitPool.Ghost;
    }
    else
    {
        pool = clone this.UndeadTraitPool.Both;
        pool.extend(_skeleton ? this.UndeadTraitPool.Skeleton : this.UndeadTraitPool.Zombie);
    }
    local count = _count != null ? _count : ::Math.rand(1, 100) <= 40 ? 2 : 1;
    local purified = false;
    try { purified = _purify && this.undeadTraitsPurified(); } catch (e) { purified = false; }
    local added = [];
    while (added.len() < count && pool.len() > 0)
    {
        local script = pool.remove(::Math.rand(0, pool.len() - 1));
        local trait = null;
        try { trait = ::new("scripts/skills/traits/" + script); } catch (e) { trait = null; }
        if (trait == null || _bro.getSkills().hasSkill(trait.getID()) || (purified && this.isNegativeUndeadTrait(trait.getID())))
            continue;
        local fits = true;
        foreach (other in added)
            if (this.traitExcludes(other, trait.getID()) || this.traitExcludes(trait, other.getID()))
                fits = false;
        if (!fits)
            continue;
        _bro.getSkills().add(trait);
        added.push(trait);
    }
    return added;
};

// 1.6.22 头衔与特质挂钩（支持每条特质多候选数组）；并新增与 15 段生前身世背景 1:1 对应的身世头衔池
S.UndeadTraitTitles <- {
    ["trait.pale_sleepless"] = { zombie = ["不眠尸卫", "永动行尸"], skeleton = ["长夜骨哨", "无歇骸卒"], archer = ["不眠弓骸", "彻夜弦骨"], ghost = ["不眠幽魂", "长夜游灵"] },
    ["trait.pale_grudge"] = { zombie = ["怨念死士", "残躯凶尸"], skeleton = ["含恨枯骨", "裂骨凶卒"], archer = ["怨火射手", "含恨弓骸"], ghost = ["含怨孤灵", "泣血怨影"] },
    ["trait.pale_soulfire"] = { zombie = ["炽魂行尸", "急步尸卒"], skeleton = ["炽魂骨卒", "抢先骸兵"], archer = ["炽魂射手", "急弦弓骸"], ghost = ["炽魂幽影", "疾火游灵"] },
    ["trait.pale_dim_soulfire"] = { zombie = ["残烛行尸", "暗火尸奴"], skeleton = ["残烛骸骨", "微火枯卒"], archer = ["残烛弓骸", "暗眶弓骨"], ghost = ["残烛孤魂", "微光残灵"] },
    ["trait.pale_forgotten_drill"] = { zombie = ["失忆尸卒", "拙武行尸"], skeleton = ["忘武骨兵", "荒疏骸卒"], archer = ["忘弦弓骨", "生疏箭骸"], ghost = ["忘武幽灵", "迷茫游魂"] },
    ["trait.pale_ghost_ethereal"] = { ghost = ["飘忽幽影", "半步虚灵"] },
    ["trait.pale_ghost_wailing"] = { ghost = ["泣嚎怨魂", "刺骨哀灵"] },
    ["trait.pale_ghost_cold_edge"] = { ghost = ["寒锋幽灵", "覆霜冷魂"] },
    ["trait.pale_ghost_nightmist"] = { ghost = ["夜雾游魂", "暮色杀灵"] },
    ["trait.pale_ghost_condensed"] = { ghost = ["凝魂幽影", "厚执冷灵"] },
    ["trait.pale_ghost_silent_glide"] = { ghost = ["静影游魂", "掠草轻灵"] },
    ["trait.pale_ghost_frayed"] = { ghost = ["散缕残魂", "剥雾孤灵"] },
    ["trait.pale_ghost_faint_echo"] = { ghost = ["淡影残灵", "失恨游魂"] },
    ["trait.pale_ghost_sun_shy"] = { ghost = ["畏日幽魂", "怯光寒影"] },
    ["trait.pale_ghost_stagnant"] = { ghost = ["滞灵孤魂", "沉核残灵"] },
    ["trait.pale_salted"] = { zombie = ["盐腌重尸", "盐坑硬躯"] },
    ["trait.pale_gnawing"] = { zombie = ["噬咬行尸", "饥齿死卒"] },
    ["trait.pale_deathgrip"] = { zombie = ["铁握尸卒", "扣地僵卫"] },
    ["trait.pale_putrid"] = { zombie = ["烂肉行尸", "塌肉臭尸"] },
    ["trait.pale_embalmed"] = { zombie = ["精腌尸卫", "松脂缝尸"] },
    ["trait.pale_thick_hide"] = { zombie = ["硬痂尸兵", "老皮重尸"] },
    ["trait.pale_toxic_flesh"] = { zombie = ["毒血行尸", "腐浆尸卒"] },
    ["trait.pale_stiff_corpse"] = { zombie = ["僵直尸卒", "冻节行尸"] },
    ["trait.pale_broken_fingers"] = { zombie = ["残指尸兵", "秃掌行尸"] },
    ["trait.pale_maggot_ridden"] = { zombie = ["蛆巢行尸", "空腹腐尸"] },
    ["trait.pale_dense_bone"] = { skeleton = ["石骨卫卒", "沉骨重骸"], archer = ["石骨弓手", "沉骨射骸"] },
    ["trait.pale_hollow_skull"] = { skeleton = ["空颅骨兵", "闷响颅卒"], archer = ["空颅射手", "空腔弓骸"] },
    ["trait.pale_old_drill"] = { skeleton = ["老练骨卒", "熟招骸卫"], archer = ["老练弓骨", "旧艺射骸"] },
    ["trait.pale_legion_discipline"] = { skeleton = ["军团骨卫", "并肩阵骨"], archer = ["军团弓卒", "列阵弓骸"] },
    ["trait.pale_brittle"] = { skeleton = ["朽节骸骨", "锈索枯兵"], archer = ["朽节弓骸", "松索箭骨"] },
    ["trait.pale_refined_joints"] = { skeleton = ["银线骨卒", "滑节骸兵"], archer = ["银线射手", "细磨弓骸"] },
    ["trait.pale_tall_frame"] = { skeleton = ["长骨巨卒", "高架重骸"], archer = ["长臂弓骸", "修骨射卒"] },
    ["trait.pale_frail_bone"] = { skeleton = ["酥骨残兵", "脆质枯卒"], archer = ["酥骨弓骸", "脆骨箭手"] },
    ["trait.pale_loose_skull"] = { skeleton = ["松颅骸骨", "晃首骨卒"], archer = ["松颅弓骨", "歪颅箭骸"] },
    ["trait.pale_cracked_ribs"] = { skeleton = ["裂肋骨兵", "碎胸枯卒"], archer = ["裂肋弓骸", "裂胸射骨"] },
    ["trait.pale_rusted_pins"] = { skeleton = ["锈钉枯骨", "滞节骨卒"], archer = ["锈钉弓骸", "涩节箭骨"] },
    ["trait.iron_jaw"] = { zombie = "铁颌尸卒", skeleton = "铁颌骨兵", archer = "铁颌弓骸" },
    ["trait.eagle_eyes"] = { zombie = "鹰眼行尸", skeleton = "鹰眼骨哨", archer = "鹰眼神射" },
    ["trait.clumsy"] = { zombie = "笨手尸奴", skeleton = "笨拙骨卒", archer = "拙手弓骸", ghost = "迟钝残灵" },
    ["trait.dexterous"] = { zombie = "巧手行尸", skeleton = "灵指骨卒", archer = "灵指射手", ghost = "灵手幽魂" },
    ["trait.sure_footing"] = { zombie = "稳步尸卫", skeleton = "稳足骨卒", archer = "稳足弓骸" },
    ["trait.quick"] = { zombie = "疾步行尸", skeleton = "疾骨骨卒", archer = "疾弦射手", ghost = "疾掠幽魂" },
    ["trait.strong"] = { zombie = "蛮力尸卒", skeleton = "重骨骨兵", archer = "强弓骸骨" },
    ["trait.lucky"] = { zombie = "命硬行尸", skeleton = "不散骸骨", archer = "福星弓骨", ghost = "不散灵影" },
    ["trait.bloodthirsty"] = { zombie = "嗜血行尸", skeleton = "嗜血骸骨", archer = "嗜血射手" },
    ["trait.brute"] = { zombie = "蛮横尸卒", skeleton = "粗野骨兵", archer = "粗野弓骸" },
    ["trait.bright"] = { zombie = "机敏行尸", skeleton = "慧眼骨卒", archer = "慧眼射手", ghost = "慧眼游灵" },
    ["trait.dumb"] = { zombie = "呆滞行尸", skeleton = "痴骨骨卒", archer = "痴骨弓骸" },
    ["trait.huge"] = { zombie = ["巨躯行尸", "魁梧重尸"] },
    ["trait.tough"] = { zombie = ["铁皮尸卫", "耐砍硬尸"] },
    ["trait.fat"] = { zombie = "臃肿行尸" },
    ["trait.clubfooted"] = { zombie = "跛足行尸" },
    ["trait.iron_lungs"] = { zombie = ["铁肺尸卒", "长息行尸"] },
    ["trait.tiny"] = { skeleton = "矮小骨卒", archer = "矮小弓骸" },
    ["trait.fragile"] = { skeleton = "薄骨残兵", archer = "薄骨弓骸" },
    ["trait.athletic"] = { skeleton = ["健骨骨卒", "轻步骸兵"], archer = ["健骨弓手", "疾步弓骸"] }
};

// Origin-matched titles indexed 1-to-1 with S.UndeadLore.Origins[family] (15 origins x 2 variants per family).
S.UndeadOriginTitles <- {
    zombie = [
        ["磨梁悬尸", "扛麦死徒"],
        ["守栅民尸", "百创村卒"],
        ["攥银矿尸", "塌井死徒"],
        ["芦荡溺尸", "夜渡冷尸"],
        ["灰坑抬尸徒", "疫镇屠徒"],
        ["攥钱冻尸", "雪路佃卒"],
        ["讨饷毒尸", "旧团冤卒"],
        ["缠网溺尸", "翻船渔尸"],
        ["烫疤铁尸", "粗臂锤尸"],
        ["驿道浅坟尸", "断途苦行尸"],
        ["独眼悬尸", "麻塞眶尸"],
        ["墓坑反葬尸", "掘坟死徒"],
        ["凹胸木工尸", "折肋伐木尸"],
        ["沙场斗奴尸", "败熊角斗尸"],
        ["反噬猎巫尸", "焚坟受咒尸"]
    ],
    skeleton = [
        ["磨肩戍骨", "长墙辅骸"],
        ["抓门墓匠", "封陵工骸"],
        ["沙磨玉骨", "荒漠信使骸"],
        ["三断肋骨斗士", "沙场百活骸"],
        ["守棺宫卫", "墓道宿卫骸"],
        ["断颈百夫", "荒山叛骨"],
        ["抬棺送葬骨", "狎药顺骸"],
        ["细腕农骨", "末世征夫骸"],
        ["嵌盐舰骨", "海风响节骸"],
        ["镣痕苦役骨", "铺道囚骸"],
        ["长短臂拼骨", "乱葬合骸"],
        ["不倒旗骨", "执旗少卒"],
        ["满痕百战骨", "善终老卒骸"],
        ["绿戒贵胄骨", "失宝陵骸"],
        ["灰坑白骨", "疫城闷响骸"]
    ],
    archer = [
        ["磨指戍弓", "箭楼枯哨"],
        ["握朽弓猎骸", "林根猎骨"],
        ["歪颈偷猎骸", "侧瞄吊骨"],
        ["厚肩城弩", "守夜重弩骸"],
        ["刻腕猎骨", "遗族投矛骸"],
        ["端姿射师", "宫廷教习骸"],
        ["孤塔望骨", "远眺哨骸"],
        ["海盐船弩", "三囊舰射骸"],
        ["箍铁跛弓", "守城断腿骸"],
        ["穿喉盗弓", "墓道亡弦"],
        ["坠马沙骑弓", "箍裂游射骸"],
        ["短弓雏骸", "未冠学徒骨"],
        ["雪原猎骨", "七狼灵指骸"],
        ["射马匪弓", "路吊劫射骸"],
        ["无棺雇弩", "七年边战骸"]
    ],
    ghost = [
        ["废堡守魂", "冻楼夜灵"],
        ["深谷溺魂", "失躯河灵"],
        ["烬歌残魂", "火刑吟灵"],
        ["断剑驿魂", "死殿烈灵"],
        ["锁库幽魂", "秘室寒灵"],
        ["破庙剑魂", "冷雨流亡灵"],
        ["沉礁舵魂", "咸风崖灵"],
        ["叩壁矿魂", "深巷寒石灵"],
        ["焦堂修士魂", "疫火孤灵"],
        ["黑潭怨魂", "泥雾寻银灵"],
        ["雪谷驿魂", "怀信孤灵"],
        ["钟楼哑灵", "守墓残魂"],
        ["含冤哨魂", "烬架孤灵"],
        ["绝壁岚魂", "坠渊药灵"],
        ["守冢忠魂", "塌祠孤灵"]
    ]
};

S.undeadTitleFamily <- function( _bro )
{
    if (this.isGhost(_bro))
        return "ghost";
    local kind = this.undeadKindOf(_bro.getFlags().get("PaleUndeadKind"));
    return kind == "archer" ? "archer" : kind == "zombie" ? "zombie" : "skeleton";
};

S.assignUndeadTitle <- function( _bro )
{
    local family = this.undeadTitleFamily(_bro);
    local picks = [];
    foreach (trait in _bro.getSkills().query(::Const.SkillType.Trait))
    {
        local id = trait.getID();
        if (id in this.UndeadTraitTitles && family in this.UndeadTraitTitles[id])
        {
            local entry = this.UndeadTraitTitles[id][family];
            local title = typeof entry == "array" ? entry[::Math.rand(0, entry.len() - 1)] : entry;
            picks.push([id, title]);
        }
    }
    local flags = _bro.getFlags();
    local originPicks = null;
    if (!flags.has("PaleFormerLiving") && flags.has("PaleLoreOrigin") && ("UndeadOriginTitles" in this) && (family in this.UndeadOriginTitles))
    {
        local oIdx = flags.getAsInt("PaleLoreOrigin");
        local oPool = this.UndeadOriginTitles[family];
        if (oIdx >= 0 && oIdx < oPool.len())
            originPicks = oPool[oIdx];
    }
    local roll = ::Math.rand(1, 100);
    if (picks.len() > 0 && roll <= 50)
    {
        local pick = picks[::Math.rand(0, picks.len() - 1)];
        _bro.setTitle(pick[1]);
        flags.set("PaleTitleTrait", pick[0]);
        return;
    }
    if (originPicks != null && originPicks.len() > 0 && roll <= 80)
    {
        _bro.setTitle(originPicks[::Math.rand(0, originPicks.len() - 1)]);
        flags.remove("PaleTitleTrait");
        return;
    }
    local titles = family == "ghost" ? this.GhostTitles : (family == "archer" ? this.ArcherTitles : family == "zombie" ? this.ZombieTitles : this.SkeletonTitles);
    _bro.setTitle(titles[::Math.rand(0, titles.len() - 1)]);
    flags.remove("PaleTitleTrait");
};

// Canonical base AP for permanent undead (excluding Soulbound, which stay 9 AP):
// Skeleton, Ranged, & Ghost branches (T1-T3) = 9 AP; Zombie T1 = 7 AP, T2 = 8 AP, T3 = 9 AP.
S.canonicalUndeadAP <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isSoulbound(_bro) || this.isGhost(_bro))
        return 9;
    local bg = _bro.getBackground();
    local branch = "";
    try { if (bg != null && "PaleBranch" in bg.m && bg.m.PaleBranch != "") branch = bg.m.PaleBranch; } catch (e) {}
    if (branch == "")
        try { local fb = _bro.getFlags().get("PaleBranch"); if (typeof fb == "string") branch = fb; } catch (e) {}
    if (branch != "" && ("TierBranches" in this) && (branch in this.TierBranches))
        return this.TierBranches[branch].Stats[5];
    local isSkel = false;
    try
    {
        if (bg != null && (("PaleSkeleton" in bg.m && bg.m.PaleSkeleton) || ("PaleRanged" in bg.m && bg.m.PaleRanged)))
            isSkel = true;
    }
    catch (e) {}
    if (!isSkel)
    {
        local kind = "";
        try { local fk = _bro.getFlags().get("PaleUndeadKind"); if (typeof fk == "string") kind = fk; } catch (e) {}
        if (kind == "skeleton" || kind == "archer")
            isSkel = true;
    }
    if (isSkel)
        return 9;
    local tier = 1;
    try { if ("getUndeadTier" in this) tier = this.getUndeadTier(_bro); } catch (e) { tier = 1; }
    if (tier >= 3) return 9;
    if (tier == 2) return 8;
    return 7;
};

S.syncUndeadBaseAP <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isSoulbound(_bro))
        return;
    local flags = _bro.getFlags();
    if (flags.has("PaleAPv3"))
        return;
    local targetAP = this.canonicalUndeadAP(_bro);
    local props = _bro.getBaseProperties();
    props.ActionPoints = targetAP;
    _bro.m.ActionPoints = targetAP;
    flags.set("PaleAPv3", 1);
    _bro.getSkills().update();
};

// One-time migration for pre-v3 saves: sync permanent undead base AP to canonical values (excluding Soulbound).
S.ensureUndeadBaseAP <- function()
{
    foreach (bro in this.undead())
        this.syncUndeadBaseAP(bro);
};

// 生成一名常驻亡灵：属性按背景范围随机，抽天赋星和特质
// _purify = false：不受“死灵精通后无负面特质”影响（受缚亡灵）
S.createUndead <- function( _kind, _roster = null, _purify = true )
{
    local kind = this.UndeadKinds[this.undeadKindOf(_kind)];
    local bro = this.spawnBrother(kind.Background, kind.Gear, -1, false, _roster);
    local baseAP = kind.Skeleton ? 9 : 7;
    bro.getBaseProperties().ActionPoints = baseAP;
    bro.m.ActionPoints = baseAP;
    bro.getFlags().set("PaleAPv3", 1);
    bro.getFlags().set("PaleUndeadKind", this.undeadKindOf(_kind));
    bro.getFlags().set("PalePermanentUndead", true);
    bro.getFlags().set("undead", true);
    if ("ensureUndeadInjurySupport" in this)
        this.ensureUndeadInjurySupport(bro);
    try { bro.fillTalentValues(); } catch (e) { ::logError("[PaleSovereign] 常驻亡灵天赋: " + e); }
    this.addUndeadTraits(bro, kind.Skeleton, null, _purify);
    bro.m.Attributes = [];
    bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
    this.assignUndeadTitle(bro);
    bro.m.MoraleState = ::Const.MoraleState.Ignore;
    bro.getSkills().update();
    // Rebuild perk tree after rolling talents and traits so Reforged projection/special groups see final state.
    try
    {
        local tree = bro.getBackground().createPerkTreeBlueprint();
        tree.setActor(bro);
        bro.m.PerkTree = tree;
        tree.build();
    }
    catch (e)
    {
        ::logError("[PaleSovereign] 常驻亡灵技能树: " + e);
    }
    this.applyUndeadLook(bro);
    bro.getSkills().update();
    bro.setHitpointsPct(1.0);
    return bro;
};

S.hasUndeadSlot <- function()
{
    local limit = this.permanentUndeadLimit();
    return (limit == null || this.undead().len() < limit) && ::World.getPlayerRoster().getSize() < ::World.Assets.getBrothersMax();
};

// Create a Level 1 permanent Unrooted Ghost (only via misc.pale_bound_ghost).
S.createGhost <- function( _purify = true )
{
    local kind = this.UndeadKinds.ghost;
    local bro = this.spawnBrother(kind.Background, kind.Gear, -1, false, null);
    local props = bro.getBaseProperties();
    props.Hitpoints = ::Math.rand(35, 45);
    props.Stamina = ::Math.rand(90, 100);
    props.Bravery = ::Math.rand(75, 85);
    props.Initiative = ::Math.rand(85, 95);
    props.MeleeSkill = ::Math.rand(45, 57);
    props.RangedSkill = 0;
    props.MeleeDefense = ::Math.rand(2, 12);
    props.RangedDefense = 999;
    props.ActionPoints = 9;
    props.Vision = 7;
    bro.m.ActionPoints = 9;
    bro.m.ActionPointCosts = ::Const.SameMovementAPCost;
    bro.m.MaxTraversibleLevels = 3;
    local flags = bro.getFlags();
    flags.set("PaleAPv3", 1);
    flags.set("PaleUndeadKind", "ghost");
    flags.set("PalePermanentUndead", true);
    flags.set("PaleGhost", true);
    flags.set("undead", true);
    try { bro.fillTalentValues(); } catch (e) { ::logError("[PaleSovereign] 无根幽魂天赋: " + e); }
    this.addUndeadTraits(bro, "ghost", null, _purify);
    bro.m.Attributes = [];
    bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
    this.assignUndeadTitle(bro);
    bro.m.MoraleState = ::Const.MoraleState.Ignore;
    bro.getSkills().update();
    try
    {
        local tree = bro.getBackground().createPerkTreeBlueprint();
        tree.setActor(bro);
        bro.m.PerkTree = tree;
        tree.build();
    }
    catch (e)
    {
        ::logError("[PaleSovereign] 无根幽魂技能树: " + e);
    }
    this.applyUndeadLook(bro);
    bro.getSkills().update();
    bro.setHitpointsPct(1.0);
    return bro;
};

S.recruitBoundGhost <- function( _item )
{
    if (!this.isActive() || (::Tactical != null && ::Tactical.isActive()) || !this.hasUndeadSlot())
        return false;
    this.createGhost(true);
    ::World.Assets.updateFormation(true);
    return true;
};

// 受缚亡灵（攻破亡灵营地获得）：在仓库里右键使用即可收编
S.recruitBoundUndead <- function( _item )
{
    if (!this.isActive() || (::Tactical != null && ::Tactical.isActive()) || !this.hasUndeadSlot())
        return false;
    this.createUndead(_item.m.PaleKind, null, false);
    ::World.Assets.updateFormation(true);
    return true;
};

// 精良防腐：战斗中受到死灵技能（BGP.heal）的治疗 +25%
local bgpHeal = ::BGP.heal;
::BGP.heal = function( _a, _amount )
{
    try
    {
        if (_amount > 0 && _a.getSkills().hasSkill("trait.pale_embalmed"))
            _amount = ::Math.floor(_amount * 1.25);
    }
    catch (e)
    {
    }
    return bgpHeal(_a, _amount);
};

S.isUndeadCamp <- function( _location )
{
    local faction = ::World.FactionManager.getFaction(_location.getFaction());
    return faction != null && [::Const.FactionType.Undead, ::Const.FactionType.Zombies].find(faction.getType()) != null;
};

// 亡灵营地的征召子页（在登记地点附近，每处一次）
S.RecruitSite <- null;
S.recruitPanel <- function( _screen )
{
    local site = this.RecruitSite;
    if (site == null || !this.canRecruitUndead(site))
    {
        _screen.Text = "现在无法在这里征召。";
        this.option(_screen, "返回营地", @() "@camp");
        return;
    }
    _screen.Text = "在 " + site.Name + " 选择要从盐封棺里唤起的亡灵，花费 " + this.recruitCost() + " 点防腐尸骸，每处登记地点只能征召一次。属性按种类在范围内随机，另有天赋星和 1–2 个特质，升阶后特质保留。"
        + (this.undeadTraitsPurified() ? "队伍里等级最高的亡灵法师已学会亡灵法术精通，新唤起的亡灵不会带负面特质。" : "队伍里等级最高的亡灵法师学会亡灵法术精通后，新唤起的亡灵不再带负面特质。");
    foreach (kind in this.UndeadKindOrder)
    {
        local recruitKind = kind;
        this.option(_screen, "征召常驻" + this.UndeadKinds[recruitKind].Name, function()
        {
            S.RecruitSite = null;
            return S.recruitUndead(site, recruitKind) ? "一具" + S.UndeadKinds[recruitKind].Name + "从盐封棺中站起，加入了战团。" : "无法征召。";
        });
    }
    this.option(_screen, "返回营地", @() "@camp");
};

// 1.6.12 亡者之城和古堡兵营的待选名单：每处 8 名（尸妖王侍卫长 2 级时 16 名），每 7 天刷新，征召后从名单移除。
// 待选亡灵放在每处地点自己的花名册里（编号存在城镇标记 PaleRecruitRoster），和要塞模组存放本地花名册的做法相同。
S.RecruitPoolDays <- 7;
S.RecruitPerPage <- 8;
S.RecruitPage <- 0;
S.RecruitTalentNames <- [
    ["Hitpoints", "生命"], ["Bravery", "决心"], ["Fatigue", "疲劳值"], ["Initiative", "主动值"],
    ["MeleeSkill", "近战"], ["RangedSkill", "远程"], ["MeleeDefense", "近防"], ["RangedDefense", "远防"]
];

S.recruitPoolSize <- function()
{
    return this.followerRank("wight_captain") >= 2 ? 16 : 8;
};

S.recruitRoster <- function( _town, _create )
{
    local flags = _town.getFlags();
    local id = flags.getAsInt("PaleRecruitRoster");
    local roster = null;
    if (id != 0)
    {
        try { roster = ::World.getRoster(id); } catch (e) { roster = null; }
    }
    if (roster == null && _create)
    {
        id = ::Math.rand(100000000, 999999999);
        roster = ::World.createRoster(id);
        flags.set("PaleRecruitRoster", id);
        flags.set("PaleRecruitDay", -100);
        flags.set("PaleRecruitSize", 0);
    }
    return roster;
};

S.clearRecruitPool <- function( _town )
{
    local roster = this.recruitRoster(_town, false);
    if (roster != null)
        roster.clear();
    _town.getFlags().set("PaleRecruitDay", -100);
    _town.getFlags().set("PaleRecruitSize", 0);
};

// 到期刷新；侍卫长升到 2 级后，本期名单当场补足到 16 名
S.recruitPool <- function( _town )
{
    local roster = this.recruitRoster(_town, true);
    local flags = _town.getFlags();
    local day = ::World.getTime().Days;
    if (day >= flags.getAsInt("PaleRecruitDay") + this.RecruitPoolDays)
    {
        roster.clear();
        flags.set("PaleRecruitDay", day);
        flags.set("PaleRecruitSize", 0);
    }
    local made = flags.getAsInt("PaleRecruitSize");
    local size = this.recruitPoolSize();
    for (local i = made; i < size; ++i)
    {
        // 新一期的前 3 名各是一种亡灵，其余随机
        local kind = i < this.UndeadKindOrder.len() ? this.UndeadKindOrder[i] : this.UndeadKindOrder[::Math.rand(0, this.UndeadKindOrder.len() - 1)];
        try { this.createUndead(kind, roster); } catch (e) { ::logError("[PaleSovereign] 待选亡灵: " + e); }
    }
    if (made < size)
        flags.set("PaleRecruitSize", size);
    local list = roster.getAll();
    if (this.undeadTraitsPurified())
        foreach (bro in list)
            this.purgeNegativeUndeadTraits(bro);
    local order = this.UndeadKindOrder;
    list.sort(function( _a, _b )
    {
        local ka = order.find(S.undeadKindOf(_a.getFlags().get("PaleUndeadKind")));
        local kb = order.find(S.undeadKindOf(_b.getFlags().get("PaleUndeadKind")));
        return ka != kb ? ka <=> kb : _a.getID() <=> _b.getID();
    });
    return list;
};

S.joinRecruitText <- function( _parts )
{
    if (_parts.len() == 0)
        return "无";
    local text = _parts[0];
    for (local i = 1; i < _parts.len(); ++i)
        text += "、" + _parts[i];
    return text;
};

S.recruitCandidateText <- function( _bro, _index )
{
    local kind = this.UndeadKinds[this.undeadKindOf(_bro.getFlags().get("PaleUndeadKind"))];
    local text = _index + ". " + _bro.getName() + "（" + kind.Name + "）";
    try
    {
        local p = _bro.getCurrentProperties();
        text += "\n生命 " + _bro.getHitpointsMax() + "　决心 " + p.getBravery() + "　疲劳值 " + _bro.getFatigueMax() + "　主动值 " + p.getInitiative()
            + "\n近战 " + p.getMeleeSkill() + "　远程 " + p.getRangedSkill() + "　近防 " + p.getMeleeDefense() + "　远防 " + p.getRangedDefense();
    }
    catch (e)
    {
    }
    local stars = [];
    try
    {
        local talents = _bro.getTalents();
        foreach (entry in this.RecruitTalentNames)
        {
            local index = ::Const.Attributes[entry[0]];
            if (index < talents.len() && talents[index] > 0)
            {
                local mark = "";
                for (local i = 0; i < talents[index]; ++i)
                    mark += "★";
                stars.push(entry[1] + mark);
            }
        }
    }
    catch (e)
    {
    }
    text += "\n天赋：" + this.joinRecruitText(stars);
    local traits = [];
    foreach (trait in this.pureTraits(_bro, false))
        if (!trait.isHidden())
            traits.push(trait.getName());
    text += "\n特质：" + this.joinRecruitText(traits);
    return text;
};

S.recruitCandidate <- function( _town, _bro, _price, _levels )
{
    local roster = this.recruitRoster(_town, false);
    if (roster == null || !this.canRecruitUndead(null, _price) || roster.getAll().find(_bro) == null)
        return false;
    ::World.getPlayerRoster().add(_bro);
    roster.remove(_bro);
    _bro.m.HireTime = ::Time.getVirtualTimeF();
    this.changeReserve(-_price);
    if (_levels > 0)
        this.castleTrain(_bro, _levels);
    _bro.setHitpointsPct(1.0);
    ::World.Assets.updateFormation(true);
    return true;
};

// 亡者之城（_levels = 0）与古堡兵营（升级后 _levels = 2）共用的名单页
S.recruitPoolPanel <- function( _screen, _town, _price, _levels )
{
    local list = this.recruitPool(_town);
    local per = this.RecruitPerPage;
    local totalPages = ::Math.max(1, (list.len() + per - 1) / per);
    local page = ::Math.max(0, ::Math.min(this.RecruitPage, totalPages - 1));
    this.LastPageHint = totalPages > 1 ? ((page + 1) + " / " + totalPages) : "";
    local nextDay = _town.getFlags().getAsInt("PaleRecruitDay") + this.RecruitPoolDays;
    _screen.Text += "\n\n待选亡灵 " + list.len() + " 名，每名 " + _price + " 点防腐尸骸（现有 " + this.get("Reserve") + " 点）"
        + (_levels > 0 ? "，征召后起始等级 +" + _levels : "") + "。名单每 " + this.RecruitPoolDays + " 天刷新，还有 " + ::Math.max(1, nextDay - ::World.getTime().Days) + " 天。"
        + (this.followerRank("wight_captain") >= 2 ? "尸妖王侍卫长在场，名单扩充到 16 名。" : "");
    if (list.len() == 0)
    {
        _screen.Text += "\n\n本期名单已经征召完了。";
        return;
    }
    local canRecruit = this.canRecruitUndead(null, _price);
    if (!canRecruit)
        _screen.Text += "\n\n防腐尸骸不足、常驻亡灵已达上限或战团已满，暂时无法征召。";
    local pageID = _screen.ID;
    for (local i = page * per; i < ::Math.min(list.len(), (page + 1) * per); ++i)
    {
        local bro = list[i];
        _screen.Text += "\n\n" + this.recruitCandidateText(bro, i + 1);
        if (!canRecruit)
            continue;
        local kindName = this.UndeadKinds[this.undeadKindOf(bro.getFlags().get("PaleUndeadKind"))].Name;
        this.option(_screen, "征召 " + (i + 1) + " 号 · " + kindName + "（" + _price + " 点尸骸）", function()
        {
            local name = bro.getName();
            return S.recruitCandidate(_town, bro, _price, _levels) ? name + " 从盐封棺中站起，加入了战团。" : "无法征召。";
        });
    }
    if (page > 0)
        this.option(_screen, "上一页", function() { S.RecruitPage = page - 1; return "@" + pageID; });
    if ((page + 1) * per < list.len())
        this.option(_screen, "下一页", function() { S.RecruitPage = page + 1; return "@" + pageID; });
};
