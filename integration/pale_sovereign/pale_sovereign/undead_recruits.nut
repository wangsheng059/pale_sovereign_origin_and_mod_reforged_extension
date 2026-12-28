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

// Combine appropriate vanilla traits (physical/motor only) with the origin-specific traits, split into 4 family pools.
S.UndeadTraitPool <- {
    Both = ["clumsy_trait", "dexterous_trait", "sure_footing_trait", "quick_trait", "brute_trait",
        "pale_undead_sleepless_trait", "pale_undead_grudge_trait", "pale_undead_soulfire_trait",
        "pale_undead_dim_soulfire_trait", "pale_undead_forgotten_drill_trait", "pale_undead_old_saddle_trait", "pale_undead_vertigo_trait"],
    Zombie = ["huge_trait", "tough_trait", "strong_trait", "clubfooted_trait",
        "pale_undead_salted_trait", "pale_undead_gnawing_trait", "pale_undead_deathgrip_trait", "pale_undead_putrid_trait",
        "pale_undead_embalmed_trait", "pale_undead_thick_hide_trait", "pale_undead_toxic_flesh_trait",
        "pale_undead_stiff_corpse_trait", "pale_undead_broken_fingers_trait", "pale_undead_maggot_ridden_trait",
        "pale_undead_zombie_charred_crust_trait", "pale_undead_zombie_dead_weight_trait", "pale_undead_zombie_iron_sinew_trait",
        "pale_undead_zombie_slaughter_instinct_trait", "pale_undead_zombie_leaden_gait_trait", "pale_undead_zombie_seeping_ichor_trait", "pale_undead_zombie_bulwark_mass_trait", "pale_undead_zombie_crooked_neck_trait", "pale_undead_zombie_holy_dread_trait"],
    SkeletonShared = ["tiny_trait",
        "pale_undead_dense_bone_trait", "pale_undead_hollow_skull_trait", "pale_undead_old_drill_trait",
        "pale_undead_brittle_trait", "pale_undead_refined_joints_trait", "pale_undead_frail_bone_trait",
        "pale_undead_loose_skull_trait", "pale_undead_cracked_ribs_trait", "pale_undead_rusted_pins_trait",
        "pale_undead_skel_warped_hip_trait", "pale_undead_sky_watcher_trait"],
    Skeleton = ["pale_undead_legion_discipline_trait", "pale_undead_tall_frame_trait",
        "pale_undead_skel_shield_lock_trait", "pale_undead_skel_armor_breaker_trait",
        "pale_undead_skel_frost_marrow_trait", "pale_undead_skel_duelist_wrist_trait",
        "pale_undead_skel_heavy_frame_trait", "pale_undead_skel_pole_hand_trait", "pale_undead_skel_dune_marrow_trait", "pale_undead_skel_tight_rein_trait"],
    Archer = ["pale_undead_archer_slit_aim_trait", "pale_undead_archer_hollow_watch_trait",
        "pale_undead_archer_swift_nock_trait", "pale_undead_archer_venom_bodkin_trait",
        "pale_undead_archer_damp_string_trait", "pale_undead_archer_fractured_clavicle_trait", "pale_undead_archer_wing_clipper_trait", "pale_undead_archer_heavy_draw_trait", "pale_undead_archer_shaky_wrist_trait"],
    Ghost = ["quick_trait", "dexterous_trait", "clumsy_trait",
        "pale_undead_sleepless_trait", "pale_undead_grudge_trait", "pale_undead_soulfire_trait",
        "pale_undead_dim_soulfire_trait", "pale_undead_forgotten_drill_trait",
        "pale_ghost_ethereal_trait", "pale_ghost_wailing_trait", "pale_ghost_cold_edge_trait",
        "pale_ghost_nightmist_trait", "pale_ghost_condensed_trait", "pale_ghost_silent_glide_trait",
        "pale_ghost_frayed_trait", "pale_ghost_faint_echo_trait", "pale_ghost_sun_shy_trait",
        "pale_ghost_stagnant_trait",
        "pale_ghost_ice_shroud_trait", "pale_ghost_flaw_gaze_trait", "pale_ghost_dread_flute_trait",
        "pale_ghost_shackle_breaker_trait", "pale_ghost_beacon_mist_trait", "pale_ghost_storm_rift_trait", "pale_undead_old_saddle_trait", "pale_undead_sky_watcher_trait", "pale_undead_vertigo_trait", "pale_ghost_mist_shield_trait", "pale_ghost_phase_ride_trait", "pale_ghost_sanctum_burn_trait"]
};

S.SoulboundTraitPool <- {
    Shared = ["pale_undead_sleepless_trait", "pale_undead_grudge_trait", "pale_undead_soulfire_trait",
        "pale_undead_dim_soulfire_trait", "pale_undead_sb_chain_resonator_trait",
        "pale_undead_sb_chain_backlash_trait", "pale_undead_sb_cracked_shackle_trait", "pale_undead_old_saddle_trait", "pale_undead_vertigo_trait", "pale_undead_sb_soul_burn_trait"],
    legion = ["sure_footing_trait", "dexterous_trait", "clumsy_trait",
        "pale_undead_dense_bone_trait", "pale_undead_hollow_skull_trait", "pale_undead_old_drill_trait",
        "pale_undead_legion_discipline_trait", "pale_undead_refined_joints_trait",
        "pale_undead_skel_shield_lock_trait", "pale_undead_skel_armor_breaker_trait", "pale_undead_skel_frost_marrow_trait",
        "pale_undead_brittle_trait", "pale_undead_frail_bone_trait", "pale_undead_rusted_pins_trait",
        "pale_undead_skel_heavy_frame_trait", "pale_undead_skel_warped_hip_trait",
        "pale_undead_sb_imperial_aegis_trait", "pale_undead_sb_legion_anti_cav_trait"],
    knight = ["huge_trait", "tough_trait", "strong_trait", "brute_trait", "sure_footing_trait", "clumsy_trait",
        "pale_undead_salted_trait", "pale_undead_deathgrip_trait", "pale_undead_thick_hide_trait", "pale_undead_old_drill_trait",
        "pale_undead_zombie_charred_crust_trait", "pale_undead_zombie_dead_weight_trait",
        "pale_undead_zombie_iron_sinew_trait", "pale_undead_zombie_slaughter_instinct_trait",
        "pale_undead_stiff_corpse_trait", "pale_undead_broken_fingers_trait", "pale_undead_zombie_leaden_gait_trait",
        "pale_undead_sb_rusted_caparison_trait", "pale_undead_sb_knight_old_steed_trait"],
    barrow = ["huge_trait", "tough_trait", "strong_trait", "brute_trait", "quick_trait", "clumsy_trait",
        "pale_undead_gnawing_trait", "pale_undead_deathgrip_trait", "pale_undead_thick_hide_trait", "pale_undead_toxic_flesh_trait",
        "pale_undead_zombie_dead_weight_trait", "pale_undead_zombie_slaughter_instinct_trait", "pale_undead_skel_frost_marrow_trait",
        "pale_undead_putrid_trait", "pale_undead_stiff_corpse_trait", "pale_undead_broken_fingers_trait",
        "pale_undead_zombie_seeping_ichor_trait", "pale_undead_sb_barrow_frostbite_trait", "pale_undead_sb_barrow_giant_bane_trait"],
    hex = ["dexterous_trait", "quick_trait", "clumsy_trait",
        "pale_undead_hollow_skull_trait", "pale_undead_refined_joints_trait", "pale_undead_skel_frost_marrow_trait",
        "pale_ghost_wailing_trait", "pale_ghost_flaw_gaze_trait", "pale_ghost_dread_flute_trait",
        "pale_undead_frail_bone_trait", "pale_undead_loose_skull_trait", "pale_undead_cracked_ribs_trait",
        "pale_undead_rusted_pins_trait", "pale_undead_sb_cursed_scripture_trait", "pale_undead_sb_hex_blight_gaze_trait"],
    blood = ["quick_trait", "dexterous_trait",
        "pale_undead_gnawing_trait", "pale_undead_embalmed_trait", "pale_undead_skel_duelist_wrist_trait",
        "pale_undead_zombie_slaughter_instinct_trait", "pale_ghost_nightmist_trait", "pale_ghost_cold_edge_trait",
        "pale_ghost_silent_glide_trait", "pale_ghost_sun_shy_trait", "pale_undead_forgotten_drill_trait",
        "pale_undead_broken_fingers_trait", "pale_undead_sb_crimson_aristocrat_trait", "pale_undead_sb_blood_night_wing_trait"]
};

S.SoulboundSignatureTraits <- {
    legion = ["trait.pale_sb_chain_resonator", "trait.pale_sb_imperial_aegis", "trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_sb_legion_anti_cav", "trait.pale_sb_soul_burn"],
    knight = ["trait.pale_sb_chain_resonator", "trait.pale_sb_rusted_caparison", "trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_sb_knight_old_steed", "trait.pale_sb_soul_burn"],
    barrow = ["trait.pale_sb_chain_resonator", "trait.pale_sb_barrow_frostbite", "trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_sb_barrow_giant_bane", "trait.pale_sb_soul_burn"],
    hex = ["trait.pale_sb_chain_resonator", "trait.pale_sb_cursed_scripture", "trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_sb_hex_blight_gaze", "trait.pale_sb_soul_burn"],
    blood = ["trait.pale_sb_chain_resonator", "trait.pale_sb_crimson_aristocrat", "trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_sb_blood_night_wing", "trait.pale_sb_soul_burn"]
};

S.undeadPoolKey <- function( _bro )
{
    if (_bro != null && !::MSU.isNull(_bro) && _bro.getFlags().has("PaleSoulbound"))
    {
        local cls = _bro.getFlags().get("PaleSoulbound");
        if (typeof cls == "string" && cls in this.SoulboundTraitPool)
            return "sb_" + cls;
    }
    return this.undeadTitleFamily(_bro);
};

S.traitPoolForKind <- function( _kind )
{
    if (typeof _kind == "string" && _kind.find("sb_") == 0)
    {
        local cls = _kind.slice(3);
        local pool = clone this.SoulboundTraitPool.Shared;
        if (cls in this.SoulboundTraitPool)
            pool.extend(this.SoulboundTraitPool[cls]);
        return pool;
    }
    if (_kind == "ghost")
        return clone this.UndeadTraitPool.Ghost;
    local pool = clone this.UndeadTraitPool.Both;
    if (_kind == "zombie" || _kind == false)
    {
        pool.extend(this.UndeadTraitPool.Zombie);
    }
    else if (_kind == "archer")
    {
        pool.extend(this.UndeadTraitPool.SkeletonShared);
        pool.extend(this.UndeadTraitPool.Archer);
    }
    else
    {
        pool.extend(this.UndeadTraitPool.SkeletonShared);
        pool.extend(this.UndeadTraitPool.Skeleton);
    }
    return pool;
};

// 2.1.2 负面特质：队伍里等级最高的亡灵法师学会死灵精通后，新征召的亡灵与锁魂者有 50% 概率过滤这些负面特质
S.NecroMasteryNegFilterPct <- 50;
S.UndeadNegativeTraits <- ["trait.clumsy", "trait.dumb", "trait.fat", "trait.clubfooted", "trait.tiny", "trait.fragile",
    "trait.pale_putrid", "trait.pale_brittle", "trait.pale_frail_bone",
    "trait.pale_stiff_corpse", "trait.pale_broken_fingers", "trait.pale_maggot_ridden",
    "trait.pale_loose_skull", "trait.pale_cracked_ribs", "trait.pale_rusted_pins",
    "trait.pale_dim_soulfire", "trait.pale_forgotten_drill",
    "trait.pale_ghost_frayed", "trait.pale_ghost_faint_echo", "trait.pale_ghost_sun_shy", "trait.pale_ghost_stagnant",
    "trait.pale_zombie_leaden_gait", "trait.pale_zombie_seeping_ichor",
    "trait.pale_skel_heavy_frame", "trait.pale_skel_warped_hip",
    "trait.pale_archer_damp_string", "trait.pale_archer_fractured_clavicle",
    "trait.pale_ghost_beacon_mist", "trait.pale_ghost_storm_rift",
    "trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_vertigo", "trait.pale_zombie_holy_dread", "trait.pale_archer_shaky_wrist", "trait.pale_ghost_sanctum_burn", "trait.pale_sb_soul_burn"];

// Origin-specific trait icons are derived from the stable trait keys.
S.UndeadTraits <- {
    salted = { Name = "盐腌尸", Excluded = ["trait.fragile", "trait.pale_putrid", "trait.pale_maggot_ridden", "trait.pale_zombie_seeping_ichor"],
        Description = "这具尸身在盐坑里泡了整整一个冬天，皮肉硬得像腌过的皮革。",
        Effects = [["ui/icons/health.png", "生命 +7"]] },
    gnawing = { Name = "嗜咬", Excluded = ["trait.pale_broken_fingers"],
        Description = "它的牙齿从没停止过咬合，每一次得手都像是在进食。",
        Effects = [["ui/icons/health.png", "近战攻击命中后恢复 3 点生命"]] },
    deathgrip = { Name = "死攥", Excluded = [],
        Description = "僵直的十指一旦扣进泥土，就再也扳不开。",
        Effects = [["ui/icons/special.png", "免疫击退与抓取"]] },
    putrid = { Name = "烂肉", Excluded = ["trait.tough", "trait.huge", "trait.pale_salted", "trait.pale_embalmed", "trait.pale_maggot_ridden", "trait.pale_zombie_charred_crust"],
        Description = "盐没能留住这具身体，腐肉一碰就往下掉。",
        Effects = [["ui/icons/health.png", "生命 " + ::MSU.Text.colorNegative("−7")]] },
    dense_bone = { Name = "石骨", Excluded = ["trait.fragile", "trait.pale_brittle", "trait.pale_frail_bone", "trait.pale_cracked_ribs", "trait.pale_sb_cracked_shackle"],
        Description = "这副骨架沉得出奇，像是在墓土里慢慢长成了石头。",
        Effects = [["ui/icons/armor_body.png", "受到的伤害 −6%"]] },
    hollow_skull = { Name = "空颅", Excluded = ["trait.pale_loose_skull"],
        Description = "颅腔里早已空空如也，敲上去只有一声闷响。",
        Effects = [["ui/icons/armor_head.png", "头部受到的伤害 −15%"]] },
    old_drill = { Name = "老操练", Excluded = ["trait.clumsy", "trait.pale_forgotten_drill", "trait.pale_archer_fractured_clavicle"],
        Description = "它忘了自己的名字，却没忘生前操练过千百遍的招式。",
        Effects = [["ui/icons/melee_skill.png", "近战技能 +2"], ["ui/icons/ranged_skill.png", "远程技能 +2"],
            ["ui/icons/melee_defense.png", "近战防御 +2"], ["ui/icons/ranged_defense.png", "远程防御 +2"]] },
    legion_discipline = { Name = "列阵骨", Excluded = [],
        Description = "古帝国军团的队列刻进了骨头里，身边有同袍时站得格外稳。",
        Effects = [["ui/icons/melee_defense.png", "每有 1 名相邻的友方亡灵，近战防御 +2（最多 +4）"]] },
    brittle = { Name = "朽关节", Excluded = ["trait.quick", "trait.dexterous", "trait.pale_soulfire", "trait.pale_dense_bone", "trait.pale_rusted_pins", "trait.pale_skel_shield_lock"],
        Description = "捆住关节的铜索早已锈蚀，每走一步都咯吱作响。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("−6")], ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("−2")]] },
    sleepless = { Name = "不眠者", Excluded = ["trait.pale_sb_chain_backlash"],
        Description = "死人不需要喘息，它只是在等下一道命令。",
        Effects = [["ui/icons/fatigue.png", "每回合疲劳恢复 +2"]] },
    grudge = { Name = "死恨", Excluded = [],
        Description = "生前的某桩恨意仍旧缠着它，越是残破越是凶狠。",
        Effects = [["ui/icons/regular_damage.png", "生命低于 50% 时造成的伤害 +8%"]] },
    embalmed = { Name = "精腌", Excluded = ["trait.pale_putrid", "trait.pale_maggot_ridden", "trait.pale_zombie_seeping_ichor"],
        Description = "缝合它的人用足了药草和松脂，这具身体几乎看不出腐坏的痕迹。",
        Effects = [["ui/icons/health.png", "每日修补额外恢复 6% 最大生命值"], ["ui/icons/health.png", "战斗中受到死灵技能的治疗 +15%"]] },
    thick_hide = { Name = "老尸皮", Excluded = [],
        Description = "盐痂结成了厚厚一层硬壳，刀砍上去像劈在老树皮上。",
        Effects = [["ui/icons/special.png", "受到重伤的阈值提高 15%"], ["ui/icons/armor_head.png", "被击中头部时的额外伤害降低 15%"]] },
    toxic_flesh = { Name = "毒腐肉", Excluded = [],
        Description = "砍开它的皮肉，溅出来的不是血，而是一股呛人的腐毒。",
        Effects = [["ui/icons/fatigue.png", "每次受到近战生命伤害时，相邻的非亡灵敌人疲劳 +3"]] },
    refined_joints = { Name = "滑骨节", Excluded = ["trait.pale_rusted_pins", "trait.pale_skel_heavy_frame", "trait.pale_skel_warped_hip"],
        Description = "关节被细细打磨过，铜索换成了上好的银线，动起来几乎没有声响。",
        Effects = [["ui/icons/fatigue.png", "疲劳值上限 +6，每回合疲劳恢复 +1"]] },
    tall_frame = { Name = "大骨架", Excluded = ["trait.tiny", "trait.pale_skel_duelist_wrist"],
        Description = "这副骨架生前属于一个异常高大的人，挥起兵器来分量十足，却也更容易被打中。",
        Effects = [["ui/icons/regular_damage.png", "近战伤害 +6%"], ["ui/icons/health.png", "生命 +5"],
            ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("−3")], ["ui/icons/ranged_defense.png", "远程防御 " + ::MSU.Text.colorNegative("−3")]] },
    frail_bone = { Name = "脆骨", Excluded = ["trait.pale_dense_bone", "trait.pale_cracked_ribs", "trait.pale_skel_armor_breaker"],
        Description = "骨头在墓里放得太久，已经发酥发脆，一锤下去就是一片裂纹。",
        Effects = [["ui/icons/health.png", "生命 " + ::MSU.Text.colorNegative("−6")], ["ui/icons/armor_body.png", "受到的钝击伤害 " + ::MSU.Text.colorNegative("+6%")]] },
    soulfire = { Name = "旺魂火", Excluded = ["trait.hesitant", "trait.pale_brittle", "trait.pale_stiff_corpse", "trait.pale_dim_soulfire", "trait.pale_zombie_leaden_gait"],
        Description = "眼窝里的魂火烧得比同类更旺，总是第一个动起来。",
        Effects = [["ui/icons/initiative.png", "主动值 +6"]] },
    // Eight negative traits with dedicated origin art.
    stiff_corpse = { Name = "尸僵", Excluded = ["trait.quick", "trait.dexterous", "trait.pale_soulfire", "trait.pale_zombie_iron_sinew"],
        Description = "尸僵从没真正褪去，关节像冻住的门轴，每个动作都慢半拍。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("−9")], ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("−2")]] },
    broken_fingers = { Name = "秃手指", Excluded = ["trait.strong", "trait.pale_gnawing", "trait.pale_zombie_dead_weight"],
        Description = "几根手指早已烂掉，剩下的勉强攥住兵器，砍下去总是使不上劲。",
        Effects = [["ui/icons/regular_damage.png", "近战伤害 " + ::MSU.Text.colorNegative("−6%")]] },
    maggot_ridden = { Name = "生蛆", Excluded = ["trait.tough", "trait.pale_salted", "trait.pale_embalmed", "trait.pale_putrid", "trait.pale_zombie_bulwark_mass", "trait.pale_zombie_charred_crust", "trait.pale_zombie_dead_weight"],
        Description = "蛆虫在它的腹腔里筑了巢，皮肉底下空了一大块，一刀就能捅穿。",
        Effects = [["ui/icons/health.png", "生命上限 " + ::MSU.Text.colorNegative("−6%")]] },
    loose_skull = { Name = "晃脑壳", Excluded = ["trait.iron_jaw", "trait.pale_hollow_skull", "trait.pale_zombie_crooked_neck"],
        Description = "连着颈骨的铜丝早就锈断了，颅骨只是搁在上面，一碰就晃。",
        Effects = [["ui/icons/armor_head.png", "头部受到的伤害 " + ::MSU.Text.colorNegative("+9%")]] },
    cracked_ribs = { Name = "裂肋", Excluded = ["trait.pale_dense_bone", "trait.pale_frail_bone"],
        Description = "胸廓上布满细密的裂纹，再挨几下重击就会整片塌下去。",
        Effects = [["ui/icons/armor_body.png", "身体受到的伤害 " + ::MSU.Text.colorNegative("+6%")]] },
    rusted_pins = { Name = "锈钉子", Excluded = ["trait.athletic", "trait.pale_refined_joints", "trait.pale_brittle", "trait.pale_skel_frost_marrow", "trait.pale_archer_swift_nock"],
        Description = "固定骨节的铁钉锈成了一团，每动一下都要多费一份力气。",
        Effects = [["ui/icons/fatigue.png", "疲劳值上限 " + ::MSU.Text.colorNegative("−6") + "，每回合疲劳恢复 " + ::MSU.Text.colorNegative("−1")]] },
    dim_soulfire = { Name = "残火", Excluded = ["trait.quick", "trait.eagle_eyes", "trait.pale_soulfire", "trait.pale_sky_watcher", "trait.pale_archer_hollow_watch"],
        Description = "眼窝里只剩一点将熄的余烬，它看不远，也总是最后一个动起来。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("−6")], ["ui/icons/vision.png", "视野 " + ::MSU.Text.colorNegative("−1")]] },
    // 1.7.0 活人与亡灵联动的特质（不进随机池）
    former_comrade = { Name = "旧日同袍", Excluded = [],
        Description = "它还记得自己活着时和谁并肩站过队。只要身边有活人弟兄，它站得比谁都稳。",
        Effects = [["ui/icons/melee_defense.png", "与活人兄弟（含导师）相邻时，自身与相邻活人近战防御 +2、决心 +3（多个不叠加）"]] },
    soul_scar = { Name = "裂魂印记", Excluded = [],
        Description = "它曾被锁链从死亡边缘硬拽回来，魂火上留着一道再也合不拢的裂口。",
        Effects = [["ui/icons/warning.png", "无法再被缚魂锁链召返；不可移除"]] },
    acclimated = { Name = "见怪不怪", Excluded = [],
        Description = "和死人同吃同住久了，这点阵仗早就吓不住他了。",
        Effects = [["ui/icons/bravery.png", "免疫亡灵事件心情下降、孤立心悸与友方亡灵阵亡士气检定"]] },
    death_indenture = { Name = "生前死契", Excluded = [],
        Description = "他已经和导师签好了死后的去处。活着时少拿一半军饷，死了也还要跟着老弟兄们走。",
        Effects = [["ui/icons/asset_daily_money.png", "日常军饷 −50%"], ["ui/icons/bravery.png", "决心 +4"], ["ui/icons/special.png", "含【见怪不怪】效果"], ["ui/icons/special.png", "阵亡且遗体完整时，战后只需 2 点防腐尸骸即可转化为同名常驻亡灵"]] },
    fallen_saint = { Name = "堕落圣徒", Excluded = [],
        Description = "他亲手丢掉了旧护符。救下他的是一具行尸，而不是天上的神。",
        Effects = [["ui/icons/bravery.png", "决心 +4"], ["ui/icons/special.png", "含【见怪不怪】效果"]] },
    gem_eyes = { Name = "宝石眼窝", Icon = "soulfire", Excluded = [],
        Description = "古堡魂炉将打磨过的宝石嵌进它的眼眶，幽冷的折光让它在暗夜与箭雨里也能一眼看清猎物。",
        Effects = [["ui/icons/initiative.png", "主动值 +6"], ["ui/icons/ranged_defense.png", "远程防御 +3"], ["ui/icons/vision.png", "视野 +2"], ["ui/icons/special.png", "每名限镶嵌 1 次"]] },
    forgotten_drill = { Name = "忘招", Excluded = ["trait.bright", "trait.pale_old_drill", "trait.pale_skel_pole_hand", "trait.pale_zombie_slaughter_instinct", "trait.pale_skel_shield_lock", "trait.pale_skel_armor_breaker", "trait.pale_archer_slit_aim"],
        Description = "生前学过的招式早已随魂魄散尽，它挥舞兵器的样子和村夫抡锄头没什么两样。",
        Effects = [["ui/icons/melee_skill.png", "近战技能 " + ::MSU.Text.colorNegative("−3")], ["ui/icons/ranged_skill.png", "远程技能 " + ::MSU.Text.colorNegative("−3")]] },
    ghost_ethereal = { Name = "飘忽", Excluded = ["trait.pale_ghost_frayed", "trait.pale_ghost_stagnant", "trait.pale_ghost_beacon_mist"],
        Description = "它的轮廓总在半步之外微微晃动，刀锋劈过去往往只切中一团冷雾。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 +3"], ["ui/icons/initiative.png", "主动值 +6"]] },
    ghost_wailing = { Name = "刺骨嚎", Excluded = ["trait.pale_ghost_faint_echo"],
        Description = "风从它空洞的口鼻间穿行时，总带着一股令活人牙关打颤的尖厉回声。",
        Effects = [["ui/icons/bravery.png", "决心 +9"], ["ui/icons/special.png", "施加士气检定与相邻威胁时额外 −3 决心惩罚"]] },
    ghost_cold_edge = { Name = "冷锋", Excluded = [],
        Description = "它握过的刃口很快便会覆上一层白霜，顺着甲缝钻进活人的血肉。",
        Effects = [["ui/icons/direct_damage.png", "近战穿甲伤害比例 +6%"], ["ui/icons/regular_damage.png", "近战伤害 +3%"]] },
    ghost_nightmist = { Name = "夜雾", Excluded = ["trait.pale_ghost_sun_shy", "trait.pale_ghost_beacon_mist"],
        Description = "一旦暮色吞没原野，它与夜雾便再难分清彼此，出手既快又狠。",
        Effects = [["ui/icons/melee_skill.png", "夜战时近战技能 +4、近战防御 +4、伤害 +5%"]] },
    ghost_condensed = { Name = "厚雾", Excluded = ["trait.pale_ghost_frayed", "trait.pale_ghost_sanctum_burn", "trait.pale_ghost_storm_rift"],
        Description = "这缕游魂的执念格外厚重，寻常兵刃很难将它的魂火彻底打散。",
        Effects = [["ui/icons/health.png", "生命上限 +6"], ["ui/icons/armor_body.png", "受到的所有伤害 −6%"]] },
    ghost_silent_glide = { Name = "轻掠", Excluded = ["trait.pale_ghost_stagnant"],
        Description = "它贴着草尖滑过，不留脚印，也从不为奔袭感到疲惫。",
        Effects = [["ui/icons/fatigue.png", "每回合疲劳恢复 +2，移动疲劳消耗 −30%"]] },
    ghost_frayed = { Name = "散雾", Excluded = ["trait.pale_ghost_ethereal", "trait.pale_ghost_condensed", "trait.pale_ghost_mist_shield", "trait.pale_ghost_ice_shroud"],
        Description = "它边缘的幽雾一直在细细剥落，稍受震荡便摇晃欲散。",
        Effects = [["ui/icons/health.png", "生命上限 " + ::MSU.Text.colorNegative("−5")], ["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("−2")]] },
    ghost_faint_echo = { Name = "淡怨", Excluded = ["trait.pale_ghost_wailing", "trait.pale_ghost_flaw_gaze", "trait.pale_ghost_dread_flute"],
        Description = "它几乎快忘了自己为何停留人间，挥刃与哀嚎都少了半分狠劲。",
        Effects = [["ui/icons/bravery.png", "决心 " + ::MSU.Text.colorNegative("−12")], ["ui/icons/regular_damage.png", "近战伤害 " + ::MSU.Text.colorNegative("−6%")]] },
    ghost_sun_shy = { Name = "畏日", Excluded = ["trait.pale_ghost_nightmist", "trait.pale_sb_blood_night_wing"],
        Description = "烈日照在它身上时，灵雾会发出细微的嘶响，形体也变得迟缓。",
        Effects = [["ui/icons/melee_defense.png", "白昼战斗时近战防御 " + ::MSU.Text.colorNegative("−3") + "、主动值 " + ::MSU.Text.colorNegative("−9")]] },
    ghost_stagnant = { Name = "滞核", Excluded = ["trait.pale_ghost_ethereal", "trait.pale_ghost_silent_glide", "trait.pale_ghost_shackle_breaker", "trait.pale_ghost_phase_ride"],
        Description = "一团沉甸甸的死气堵在它的灵核里，让它飘浮起来格外吃力。",
        Effects = [["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("−9")], ["ui/icons/fatigue.png", "疲劳值上限 " + ::MSU.Text.colorNegative("−6")]] },
    // 2.1.2 Expanded 4-way linkage traits (24 new traits: 4 positive + 2 negative per family)
    zombie_charred_crust = { Name = "焦痂皮", Excluded = ["trait.pale_putrid", "trait.pale_maggot_ridden", "trait.pale_zombie_seeping_ichor", "trait.pale_zombie_holy_dread"],
        Description = "烈火与松烟在它体表焙出一层漆黑发硬的焦痂，刀斧砍上去只发出一声闷响。",
        Effects = [["ui/icons/armor_body.png", "受到的火焰伤害 −20%，受到的劈砍伤害 −6%"]] },
    zombie_dead_weight = { Name = "死沉劲", Excluded = ["trait.pale_broken_fingers", "trait.pale_maggot_ridden"],
        Description = "生前扛惯了百斤重负的肩背仍保留着蛮横死劲，抡起兵器沉实有力。",
        Effects = [["ui/icons/regular_damage.png", "近战伤害 +3%"], ["ui/icons/fatigue.png", "疲劳值上限 +3"]] },
    zombie_iron_sinew = { Name = "铜缝筋", Excluded = ["trait.pale_stiff_corpse", "trait.pale_zombie_leaden_gait"],
        Description = "缝尸人用细密铜线把断筋重新绞紧，让这具死躯站得更稳，砸甲也更狠。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 +2"], ["ui/icons/fatigue.png", "每回合疲劳恢复 +1"], ["ui/icons/armor_body.png", "近战对护甲伤害 +6%"]] },
    zombie_slaughter_instinct = { Name = "趁伤砍", Excluded = ["trait.pale_forgotten_drill", "trait.clumsy"],
        Description = "血腥味能轻易唤醒它生前的宰杀本能，对手一旦负伤，它的挥砍便愈发毒辣。",
        Effects = [["ui/icons/melee_skill.png", "攻击生命值低于 75% 的目标时，近战技能 +3、近战伤害 +6%"]] },
    zombie_leaden_gait = { Name = "拖烂脚", Excluded = ["trait.quick", "trait.athletic", "trait.pale_soulfire", "trait.pale_zombie_iron_sinew"],
        Description = "坏死的脚筋拖得它步履沉重，每跨出一步都要耗去格外多的气力。",
        Effects = [["ui/icons/fatigue.png", "移动疲劳消耗 " + ::MSU.Text.colorNegative("+20%")], ["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("−6")]] },
    zombie_seeping_ichor = { Name = "渗腐水", Excluded = ["trait.tough", "trait.pale_salted", "trait.pale_embalmed", "trait.pale_zombie_charred_crust"],
        Description = "旧缝线底下不停渗出浑浊腐水，利刃一挑便容易扯开大口。",
        Effects = [["ui/icons/health.png", "生命 " + ::MSU.Text.colorNegative("−4")], ["ui/icons/armor_body.png", "受到的穿刺与劈砍伤害 " + ::MSU.Text.colorNegative("+6%")]] },
    skel_shield_lock = { Name = "铁盾臂", Excluded = ["trait.pale_brittle", "trait.pale_forgotten_drill", "trait.pale_skel_duelist_wrist"],
        Description = "即便血肉消尽，左臂骨节仍死死记着顶盾架枪的古军团角度。",
        Effects = [["ui/icons/melee_defense.png", "装备盾牌时，近战防御额外 +2、远程防御额外 +2"]] },
    skel_armor_breaker = { Name = "凿甲手", Excluded = ["trait.pale_forgotten_drill", "trait.pale_frail_bone"],
        Description = "它出招专挑板甲接缝与锁环铆钉，几下便能撬松精钢防具。",
        Effects = [["ui/icons/armor_body.png", "近战对护甲伤害 +9%"], ["ui/icons/direct_damage.png", "近战穿甲伤害比例 +3%"]] },
    skel_frost_marrow = { Name = "寒骨髓", Excluded = ["trait.pale_rusted_pins"],
        Description = "千年寒气封在它的骨髓深处，每次劈砍都会令生者的筋骨随之发僵。",
        Effects = [["ui/icons/fatigue.png", "疲劳值上限 +4"], ["ui/icons/special.png", "近战攻击命中非亡灵敌人时，使其疲劳 +4"]] },
    skel_duelist_wrist = { Name = "细腕骨", Excluded = ["trait.clumsy", "trait.pale_tall_frame", "trait.pale_skel_shield_lock", "trait.pale_skel_heavy_frame", "trait.pale_skel_tight_rein"],
        Description = "细长轻灵的腕骨生来便适合快剑决斗，卸下重盾时出手格外刁钻。",
        Effects = [["ui/icons/melee_skill.png", "近战技能 +2"], ["ui/icons/initiative.png", "主动值 +5"], ["ui/icons/regular_damage.png", "未装备盾牌时近战伤害 +3%"]] },
    skel_heavy_frame = { Name = "沉骨脚", Excluded = ["trait.athletic", "trait.pale_refined_joints", "trait.pale_skel_duelist_wrist", "trait.pale_skel_dune_marrow"],
        Description = "厚重的青铜销钉与沉骨让它步履迟缓，行军变阵颇费气力。",
        Effects = [["ui/icons/fatigue.png", "移动疲劳消耗 " + ::MSU.Text.colorNegative("+18%")], ["ui/icons/initiative.png", "主动值 " + ::MSU.Text.colorNegative("−6")]] },
    skel_warped_hip = { Name = "歪胯骨", Excluded = ["trait.sure_footing", "trait.pale_refined_joints"],
        Description = "歪斜拼合的髋骨令它站姿失衡，迎击挥砍与冷箭时总露破绽。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("−2")], ["ui/icons/ranged_defense.png", "远程防御 " + ::MSU.Text.colorNegative("−2")]] },
    archer_slit_aim = { Name = "穿缝眼", Excluded = ["trait.pale_forgotten_drill", "trait.pale_archer_damp_string"],
        Description = "空洞的眼眶里只盯着头盔眼缝与甲片缺口，每一箭都奔着要害而去。",
        Effects = [["ui/icons/ranged_skill.png", "远程技能 +3"], ["ui/icons/direct_damage.png", "远程穿甲伤害比例 +5%"]] },
    archer_hollow_watch = { Name = "远眶", Excluded = ["trait.pale_dim_soulfire"],
        Description = "眼眶深处那点魂火习惯死盯地平线，越是远处的靶子越看得真切。",
        Effects = [["ui/icons/vision.png", "视野 +1"], ["ui/icons/ranged_skill.png", "攻击距离 ≥ 5 格的目标时，远程技能 +3、远程伤害 +6%"]] },
    archer_swift_nock = { Name = "熟弦指", Excluded = ["trait.pale_rusted_pins", "trait.pale_archer_fractured_clavicle", "trait.pale_archer_heavy_draw", "trait.pale_archer_shaky_wrist"],
        Description = "常年摸索弓弦与箭羽的指骨早已摸透省力诀窍，连射亦不显吃力。",
        Effects = [["ui/icons/fatigue.png", "远程技能疲劳消耗 −12%"]] },
    archer_venom_bodkin = { Name = "毒箭簇", Excluded = ["trait.pale_archer_damp_string"],
        Description = "它习惯在箭簇倒刺上抹一层腐泥尸毒，见血便顺着伤口往里钻。",
        Effects = [["ui/icons/special.png", "远程攻击造成至少 6 点生命伤害时，35% 概率使非亡灵目标中尸毒"], ["ui/icons/regular_damage.png", "攻击已中毒的目标时远程伤害 +6%"]] },
    archer_damp_string = { Name = "潮弦", Excluded = ["trait.pale_archer_slit_aim", "trait.pale_archer_venom_bodkin", "trait.pale_archer_wing_clipper"],
        Description = "久受海盐与湿气浸润的旧筋弦弹性大减，射出的箭矢少了几分力道。",
        Effects = [["ui/icons/regular_damage.png", "远程伤害 " + ::MSU.Text.colorNegative("−6%")]] },
    archer_fractured_clavicle = { Name = "裂锁骨", Excluded = ["trait.dexterous", "trait.pale_old_drill", "trait.pale_archer_swift_nock"],
        Description = "带有旧裂痕的肩锁骨令它每次开弓拉弦都要多费一份死劲。",
        Effects = [["ui/icons/fatigue.png", "远程技能疲劳消耗 " + ::MSU.Text.colorNegative("+12%")]] },
    ghost_ice_shroud = { Name = "寒纱", Excluded = ["trait.pale_ghost_frayed", "trait.pale_ghost_storm_rift"],
        Description = "周身灵雾夹着沉湖碎冰般的彻骨寒意，劈空的活人只会白白耗空体力。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 +2"], ["ui/icons/fatigue.png", "敌方对其发动近战攻击落空时，非亡灵攻击者疲劳 +4"]] },
    ghost_flaw_gaze = { Name = "窥怯", Excluded = ["trait.pale_ghost_faint_echo"],
        Description = "它死死盯着生者眼里闪过的每一丝胆怯，越是动摇的猎物越难逃其刃。",
        Effects = [["ui/icons/melee_skill.png", "近战技能 +3"], ["ui/icons/regular_damage.png", "攻击士气动摇或溃退的敌人时造成的伤害 +9%"]] },
    ghost_dread_flute = { Name = "断笛声", Excluded = ["trait.pale_ghost_faint_echo"],
        Description = "冷风穿过它的雾躯总会卷起一声凄厉裂响，劈落之际足以动摇军心。",
        Effects = [["ui/icons/bravery.png", "决心 +6"], ["ui/icons/special.png", "近战攻击命中非亡灵目标时，额外触发一次带 −3 决心惩罚的士气检定"]] },
    ghost_shackle_breaker = { Name = "挣枷灵", Excluded = ["trait.pale_ghost_stagnant"],
        Description = "生前尝尽铁链枷锁之苦的怨魂，绝不容许任何绳网与抓握再困住自己。",
        Effects = [["ui/icons/special.png", "免疫击退与抓取"], ["ui/icons/initiative.png", "主动值 +5"], ["ui/icons/fatigue.png", "移动疲劳消耗 −15%"]] },
    ghost_beacon_mist = { Name = "亮雾", Excluded = ["trait.pale_ghost_ethereal", "trait.pale_ghost_nightmist"],
        Description = "这缕灵核在暗雾里亮得过分显眼，反倒令敌手更容易捉住实处挥刀。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 " + ::MSU.Text.colorNegative("−2")], ["ui/icons/armor_body.png", "受到的近战伤害 " + ::MSU.Text.colorNegative("+6%")]] },
    ghost_storm_rift = { Name = "雷裂雾", Excluded = ["trait.pale_ghost_condensed", "trait.pale_ghost_ice_shroud"],
        Description = "雷劈留下的躁动裂痕让它的雾躯极不稳当，一旦受创便摇晃欲散。",
        Effects = [["ui/icons/health.png", "生命上限 " + ::MSU.Text.colorNegative("−4")], ["ui/icons/warning.png", "生命低于 75% 时，近战防御 " + ::MSU.Text.colorNegative("−2") + "、主动值 " + ::MSU.Text.colorNegative("−6")]] },
    // 2.1.2 Soulbound exclusive traits (6 positive, 2 negative)
    sb_chain_resonator = { Name = "随链旺", Excluded = ["trait.pale_sb_chain_backlash", "trait.pale_sb_soul_burn"],
        Description = "缠在脊骨上的黄铜缚魂链与导师法杖同频震颤，离导师越近魂火越炽盛。",
        Effects = [["ui/icons/special.png", "与导师距离 ≤ 4 格时，近战技能 +3、近战防御 +2、决心 +6"]] },
    sb_imperial_aegis = { Name = "宿卫骨", Excluded = [],
        Description = "曾立于军团鹰旗与长官身侧的亲卫枯骨，结阵护卫时稳如山岳、无惧震荡。",
        Effects = [["ui/icons/melee_defense.png", "近战防御 +2"], ["ui/icons/special.png", "免疫击退与抓取，被击中头部时的额外暴击伤害降低 20%"]] },
    sb_rusted_caparison = { Name = "锈焊骨", Excluded = ["trait.pale_sb_cracked_shackle"],
        Description = "百年血锈早已把重甲内衬与枯骨死死焊成一体，重锤与穿刺皆难撼分毫。",
        Effects = [["ui/icons/armor_body.png", "受到的对护甲伤害 −8%，受到的穿甲直接伤害 −8%"]] },
    sb_barrow_frostbite = { Name = "霜冢魄", Excluded = [],
        Description = "北境古冢深处的严霜封住了它的痛觉与狂怒，每斩倒一敌便愈发不知疲惫。",
        Effects = [["ui/icons/health.png", "生命 +7"], ["ui/icons/regular_damage.png", "近战伤害 +5%"], ["ui/icons/fatigue.png", "击杀敌人时恢复 5 点疲劳"]] },
    sb_cursed_scripture = { Name = "刻骨咒", Excluded = [],
        Description = "颅骨与指节上密密麻麻刻满古祭司咒言，靠近它的活人无不心惊肉跳。",
        Effects = [["ui/icons/bravery.png", "决心 +7"], ["ui/icons/ranged_defense.png", "远程防御 +3"], ["ui/icons/special.png", "施加士气检定与相邻威胁时额外 −3 决心惩罚"]] },
    sb_crimson_aristocrat = { Name = "血胄", Excluded = [],
        Description = "即便沦为链下囚徒，这头暗夜捕食者见血封喉的优雅剑步仍未褪色半分。",
        Effects = [["ui/icons/initiative.png", "主动值 +6"], ["ui/icons/melee_defense.png", "近战防御 +2"], ["ui/icons/regular_damage.png", "攻击流血或带有临时伤的目标时，近战技能 +3、伤害 +6%"]] },
    sb_chain_backlash = { Name = "挣铁链", Excluded = ["trait.pale_sb_chain_resonator", "trait.pale_sleepless"],
        Description = "这具强敌的残魂仍在不甘地冲撞黄铜锁链，每次强行压制都要耗去额外气力。",
        Effects = [["ui/icons/fatigue.png", "疲劳值上限 " + ::MSU.Text.colorNegative("−6") + "，每回合疲劳恢复 " + ::MSU.Text.colorNegative("−1")]] },
    sb_cracked_shackle = { Name = "裂魂环", Excluded = ["trait.pale_dense_bone", "trait.pale_sb_rusted_caparison"],
        Description = "锁住脊骨的符环留有一道暗裂，受创时魂火便顺着裂口丝丝外泄。",
        Effects = [["ui/icons/health.png", "生命上限 " + ::MSU.Text.colorNegative("−6")], ["ui/icons/armor_body.png", "受到的所有伤害 " + ::MSU.Text.colorNegative("+5%")]] },
    old_saddle = { Name = "老鞍骨", Excluded = ["trait.pale_vertigo"],
        Description = "它落座时仍会伸手去摸半截缰绳。两腿早没了肉，夹住马腹的力道倒一点没少。",
        Effects = [["ui/icons/special.png", "骑乘时近战技能与远程技能各 +2，颠簸造成的命中惩罚减轻 2 个百分点"],
            ["ui/icons/regular_damage.png", "步行时对骑兵和飞行单位造成的伤害 +4%"]] },
    sky_watcher = { Name = "盯空眼", Excluded = ["trait.pale_dim_soulfire"],
        Description = "箭雨从城垛上落下那一刻，它记住了仰头看天。如今哪怕一片羽毛掠过头顶，它也会抬起武器。",
        Effects = [["ui/icons/ranged_skill.png", "攻击高空目标时命中 +4%、伤害 +5%"]] },
    vertigo = { Name = "恐高", Excluded = ["trait.pale_old_saddle"],
        Description = "每逢脚下失了实地，它眼窝里的魂火就开始打转。",
        Effects = [["ui/icons/initiative.png", ::MSU.Text.colorNegative("腾空时近战技能与远程技能各 −3，飞行坐骑滞空疲劳 +1")],
            ["ui/icons/ranged_skill.png", ::MSU.Text.colorNegative("步行攻击地势高于自己的目标时命中 −3%")]] },
    zombie_bulwark_mass = { Name = "压阵尸", Excluded = ["trait.pale_maggot_ridden"],
        Description = "铁钉穿过脚板，一直钉到了胫骨。只要它肯站住，迎头冲来的战马也很难撼动它。",
        Effects = [["ui/icons/special.png", "实体质量 +4"],
            ["ui/icons/armor_body.png", "受到的冲锋撞击伤害 −10%"]] },
    zombie_crooked_neck = { Name = "歪脖子", Excluded = ["trait.pale_loose_skull"],
        Description = "绞索扯断了它的脖颈。那颗脑袋从此斜垂在肩头，往往能躲过原本要砸碎颅骨的一击。",
        Effects = [["ui/icons/armor_head.png", "头部暴击的额外伤害 −20%，实体质量 +3"],
            ["ui/icons/initiative.png", ::MSU.Text.colorNegative("视野 −1、主动值 −4")]] },
    zombie_holy_dread = { Name = "畏圣火", Excluded = ["trait.pale_zombie_charred_crust"],
        Description = "行刑那天的圣歌与火刑柱上的沥青味，至今都还留在它腐烂的脑子里。",
        Effects = [["ui/icons/health.png", ::MSU.Text.colorNegative("受到火焰、圣教军或祝圣武器伤害时，所受伤害 +10%")]] },
    skel_pole_hand = { Name = "长杆手", Excluded = ["trait.pale_forgotten_drill"],
        Description = "它的指骨在长杆上磨出两道光滑的槽，恰好隔开一臂的距离。",
        Effects = [["ui/icons/melee_skill.png", "使用长柄武器或骑枪时近战技能 +2，对骑兵伤害 +5%"]] },
    skel_dune_marrow = { Name = "沙冢骨", Excluded = ["trait.pale_skel_heavy_frame"],
        Description = "它在沙下埋了百年，起身时骨缝里还簌簌落着细沙。",
        Effects = [["ui/icons/fatigue.png", "在沙地和崎岖地形上移动的疲劳消耗 −20%"],
            ["ui/icons/melee_skill.png", "近战攻击中毒目标时伤害 +5%"]] },
    skel_tight_rein = { Name = "死扯缰", Excluded = ["trait.pale_skel_duelist_wrist"],
        Description = "缰绳早已烂断，它的手指却还保持着收缰冲阵的姿势。",
        Effects = [["ui/icons/special.png", "实体质量 +3，骑乘冲锋撞击伤害 +5%"],
            ["ui/icons/initiative.png", ::MSU.Text.colorNegative("主动值 −5")]] },
    archer_wing_clipper = { Name = "剪翼手", Excluded = ["trait.pale_archer_damp_string"],
        Description = "它不盯着飞兽的头，只等翅膀舒展开的那一瞬。",
        Effects = [["ui/icons/ranged_skill.png", "对飞行单位或体型达到 7 的目标，远程技能 +3、远程伤害 +5%"]] },
    archer_heavy_draw = { Name = "重弦骨", Excluded = ["trait.pale_archer_swift_nock"],
        Description = "粗绳和兽筋把两截臂骨牢牢扎在一起。寻常人拉不开的弩，它能一口气上满。",
        Effects = [["ui/icons/ranged_skill.png", "使用弩或投掷武器时，穿甲伤害比例 +4%、对护甲伤害 +6%"],
            ["ui/icons/initiative.png", ::MSU.Text.colorNegative("主动值 −5")]] },
    archer_shaky_wrist = { Name = "手抖", Excluded = ["trait.pale_archer_swift_nock"],
        Description = "腕骨在关节里哐哐乱撞。每次停下脚步，都得等上一会儿才稳得住准头。",
        Effects = [["ui/icons/ranged_skill.png", ::MSU.Text.colorNegative("本回合移动后远程技能 −4，骑乘移动也计入")]] },
    ghost_mist_shield = { Name = "凝雾壳", Excluded = ["trait.pale_ghost_frayed"],
        Description = "箭头撞上雾壳时，白霜会沿着裂缝飞快凝结。",
        Effects = [["ui/icons/melee_defense.png", "物理护盾尚有层数时，近战防御 +2、主动值 +4"]] },
    ghost_phase_ride = { Name = "穿阵雾", Excluded = ["trait.pale_ghost_stagnant"],
        Description = "枪锋一动，雾便从枪刃两边散开，转眼间又在敌人背后合拢。",
        Effects = [["ui/icons/melee_defense.png", "脱离控制区遭到借机攻击时近战防御 +4"],
            ["ui/icons/special.png", "骑乘时灵体贯阵造成的魂伤 +5%"]] },
    ghost_sanctum_burn = { Name = "厌圣光", Excluded = ["trait.pale_ghost_condensed"],
        Description = "圣徽一闪，幽雾里就露出一张被烙铁烫伤的脸。",
        Effects = [["ui/icons/armor_body.png", ::MSU.Text.colorNegative("受到圣教军或祝圣武器伤害时，所受伤害 +10%")],
            ["ui/icons/melee_defense.png", ::MSU.Text.colorNegative("与圣教军相邻时近战防御 −2")]] },
    sb_legion_anti_cav = { Name = "拒骑阵", Excluded = [],
        Description = "冲来的蹄声唤醒了刻在脊骨里的号令。它沉下枪尾，等着撞击。",
        Effects = [["ui/icons/melee_defense.png", "持矛或长柄武器对抗骑兵或俯冲单位时近战防御 +3"],
            ["ui/icons/melee_skill.png", "持矛或长柄武器对骑兵造成的伤害 +6%"]] },
    sb_knight_old_steed = { Name = "马背魂", Excluded = [],
        Description = "它记得每一匹死在胯下的战马，也记得落马后该如何站稳。",
        Effects = [["ui/icons/special.png", "实体质量 +4，骑乘时冲锋撞击伤害 +6%"],
            ["ui/icons/armor_body.png", "步行时受到的冲锋撞击伤害 −10%"]] },
    sb_barrow_giant_bane = { Name = "斩大物", Excluded = [],
        Description = "那柄豁了口的兵刃总往巨兽的腿弯里招呼。",
        Effects = [["ui/icons/melee_skill.png", "攻击体型达到 7 的目标时，近战技能 +3、近战伤害 +6%"]] },
    sb_hex_blight_gaze = { Name = "毒咒眼", Excluded = [],
        Description = "患病的脉搏、犹疑的眼神，甚至盾牌后的一声喘息，都逃不过它的眼睛。",
        Effects = [["ui/icons/vision.png", "视野 +1"],
            ["ui/icons/special.png", "对有负面状态或士气低于稳定的目标造成的伤害 +5%"]] },
    sb_blood_night_wing = { Name = "猎夜翼", Excluded = ["trait.pale_ghost_sun_shy"],
        Description = "它披着一身旧礼服，听到翅膀拍打夜风的声音，便如同听见了开宴的钟声。",
        Effects = [["ui/icons/initiative.png", "夜战或骑乘飞行坐骑时，主动值 +6、近战技能 +2、近战伤害 +4%"]] },
    sb_soul_burn = { Name = "魂火蚀", Excluded = ["trait.pale_sb_chain_resonator"],
        Description = "每到交锋前，锁链的第一声震响都会扯出它魂火里最深的伤口。",
        Effects = [["ui/icons/initiative.png", ::MSU.Text.colorNegative("战斗首回合主动值 −6")],
            ["ui/icons/armor_body.png", ::MSU.Text.colorNegative("受到圣教军或祝圣武器伤害时，所受伤害 +8%")]] }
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

// 待选名单里已生成的亡灵：死灵精通后每个负面特质有 50% 概率被过滤移除（去完没有特质时补 1 个正面特质）
S.purgeNegativeUndeadTraits <- function( _bro )
{
    local flags = _bro.getFlags();
    if (flags.has("PaleTraitsPurified"))
        return;
    flags.set("PaleTraitsPurified", true);
    local skills = _bro.getSkills();
    local removed = false;
    foreach (trait in skills.query(::Const.SkillType.Trait))
        if (this.isNegativeUndeadTrait(trait.getID()) && ::Math.rand(1, 100) <= this.NecroMasteryNegFilterPct)
        {
            skills.removeByID(trait.getID());
            removed = true;
        }
    if (!removed)
        return;
    skills.collectGarbage();
    local left = 0;
    foreach (trait in this.pureTraits(_bro, false))
        if (!trait.isHidden())
            ++left;
    if (left == 0)
        this.addUndeadTraits(_bro, this.undeadPoolKey(_bro), 1, false, true);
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

// Origin-to-trait 5.0x strong binding map indexed 1-to-1 with S.UndeadLore.Origins[family] (25 origins per family).
S.OriginTraitBiasMult <- 5;
S.UndeadOriginTraitBias <- {
    zombie = [
        ["trait.pale_zombie_dead_weight", "trait.strong", "trait.pale_stiff_corpse", "trait.pale_zombie_crooked_neck"],
        ["trait.pale_deathgrip", "trait.tough", "trait.pale_zombie_seeping_ichor", "trait.pale_zombie_bulwark_mass"],
        ["trait.pale_deathgrip", "trait.pale_zombie_dead_weight", "trait.pale_broken_fingers"],
        ["trait.pale_salted", "trait.pale_toxic_flesh", "trait.pale_zombie_seeping_ichor", "trait.pale_vertigo"],
        ["trait.pale_toxic_flesh", "trait.pale_sleepless", "trait.pale_maggot_ridden"],
        ["trait.pale_deathgrip", "trait.pale_grudge", "trait.pale_stiff_corpse", "trait.pale_old_saddle"],
        ["trait.pale_grudge", "trait.pale_toxic_flesh", "trait.pale_putrid", "trait.pale_zombie_holy_dread"],
        ["trait.pale_salted", "trait.pale_zombie_iron_sinew", "trait.pale_zombie_seeping_ichor"],
        ["trait.pale_zombie_charred_crust", "trait.strong", "trait.pale_broken_fingers", "trait.pale_zombie_bulwark_mass"],
        ["trait.pale_sleepless", "trait.sure_footing", "trait.pale_dim_soulfire", "trait.pale_old_saddle"],
        ["trait.pale_grudge", "trait.pale_salted", "trait.pale_dim_soulfire", "trait.pale_zombie_crooked_neck"],
        ["trait.pale_embalmed", "trait.pale_zombie_iron_sinew", "trait.pale_maggot_ridden"],
        ["trait.pale_zombie_iron_sinew", "trait.strong", "trait.pale_zombie_seeping_ichor", "trait.pale_zombie_bulwark_mass"],
        ["trait.huge", "trait.pale_zombie_slaughter_instinct", "trait.pale_forgotten_drill"],
        ["trait.pale_zombie_charred_crust", "trait.pale_grudge", "trait.pale_putrid", "trait.pale_zombie_holy_dread"],
        ["trait.pale_salted", "trait.pale_zombie_iron_sinew", "trait.pale_zombie_leaden_gait"],
        ["trait.pale_zombie_charred_crust", "trait.pale_thick_hide", "trait.pale_putrid", "trait.pale_zombie_holy_dread"],
        ["trait.pale_zombie_dead_weight", "trait.strong", "trait.pale_zombie_seeping_ichor", "trait.pale_zombie_bulwark_mass"],
        ["trait.pale_zombie_slaughter_instinct", "trait.pale_toxic_flesh", "trait.pale_broken_fingers"],
        ["trait.pale_zombie_dead_weight", "trait.pale_deathgrip", "trait.pale_zombie_leaden_gait", "trait.pale_vertigo"],
        ["trait.pale_zombie_slaughter_instinct", "trait.pale_grudge", "trait.pale_stiff_corpse", "trait.pale_zombie_crooked_neck"],
        ["trait.pale_gnawing", "trait.pale_deathgrip", "trait.pale_zombie_leaden_gait"],
        ["trait.pale_embalmed", "trait.pale_zombie_charred_crust", "trait.pale_stiff_corpse"],
        ["trait.pale_zombie_iron_sinew", "trait.pale_embalmed", "trait.pale_zombie_seeping_ichor"],
        ["trait.pale_toxic_flesh", "trait.pale_sleepless", "trait.pale_maggot_ridden"]
    ],
    skeleton = [
        ["trait.pale_legion_discipline", "trait.pale_skel_shield_lock", "trait.pale_rusted_pins", "trait.pale_skel_pole_hand"],
        ["trait.pale_dense_bone", "trait.pale_grudge", "trait.pale_frail_bone"],
        ["trait.pale_refined_joints", "trait.quick", "trait.pale_frail_bone", "trait.pale_skel_dune_marrow"],
        ["trait.pale_skel_armor_breaker", "trait.pale_old_drill", "trait.pale_cracked_ribs"],
        ["trait.pale_skel_shield_lock", "trait.pale_sleepless", "trait.pale_rusted_pins", "trait.pale_skel_pole_hand"],
        ["trait.pale_old_drill", "trait.pale_grudge", "trait.pale_loose_skull", "trait.pale_old_saddle", "trait.pale_skel_tight_rein"],
        ["trait.pale_dense_bone", "trait.pale_sleepless", "trait.pale_brittle", "trait.pale_vertigo"],
        ["trait.pale_grudge", "trait.pale_legion_discipline", "trait.pale_forgotten_drill"],
        ["trait.sure_footing", "trait.pale_skel_frost_marrow", "trait.pale_rusted_pins"],
        ["trait.pale_dense_bone", "trait.pale_sleepless", "trait.pale_skel_heavy_frame", "trait.pale_skel_dune_marrow"],
        ["trait.pale_tall_frame", "trait.brute", "trait.pale_skel_warped_hip"],
        ["trait.pale_legion_discipline", "trait.pale_soulfire", "trait.tiny", "trait.pale_sky_watcher"],
        ["trait.pale_old_drill", "trait.pale_dense_bone", "trait.pale_cracked_ribs"],
        ["trait.pale_refined_joints", "trait.pale_skel_duelist_wrist", "trait.pale_frail_bone", "trait.pale_skel_pole_hand", "trait.pale_skel_tight_rein"],
        ["trait.pale_hollow_skull", "trait.pale_skel_frost_marrow", "trait.pale_frail_bone"],
        ["trait.pale_skel_shield_lock", "trait.pale_legion_discipline", "trait.pale_brittle", "trait.pale_skel_pole_hand", "trait.pale_skel_dune_marrow"],
        ["trait.pale_dense_bone", "trait.pale_skel_shield_lock", "trait.pale_skel_heavy_frame"],
        ["trait.pale_hollow_skull", "trait.pale_sleepless", "trait.pale_skel_warped_hip", "trait.pale_frail_bone", "trait.pale_old_saddle", "trait.pale_vertigo", "trait.pale_skel_tight_rein"],
        ["trait.pale_skel_armor_breaker", "trait.pale_tall_frame", "trait.pale_skel_heavy_frame"],
        ["trait.pale_skel_duelist_wrist", "trait.pale_soulfire", "trait.pale_skel_warped_hip", "trait.pale_sky_watcher"],
        ["trait.pale_skel_armor_breaker", "trait.pale_old_drill", "trait.pale_rusted_pins"],
        ["trait.pale_skel_frost_marrow", "trait.pale_sleepless", "trait.pale_frail_bone"],
        ["trait.pale_skel_duelist_wrist", "trait.pale_refined_joints", "trait.pale_cracked_ribs"],
        ["trait.pale_soulfire", "trait.pale_grudge", "trait.pale_cracked_ribs", "trait.pale_loose_skull"],
        ["trait.pale_skel_frost_marrow", "trait.pale_skel_shield_lock", "trait.pale_brittle"]
    ],
    archer = [
        ["trait.pale_archer_slit_aim", "trait.pale_old_drill", "trait.pale_rusted_pins"],
        ["trait.pale_archer_swift_nock", "trait.pale_archer_venom_bodkin", "trait.pale_frail_bone", "trait.pale_archer_wing_clipper"],
        ["trait.pale_archer_slit_aim", "trait.dexterous", "trait.pale_loose_skull", "trait.pale_vertigo", "trait.pale_archer_shaky_wrist"],
        ["trait.pale_archer_slit_aim", "trait.pale_dense_bone", "trait.pale_brittle", "trait.pale_archer_heavy_draw"],
        ["trait.pale_archer_venom_bodkin", "trait.quick", "trait.pale_cracked_ribs"],
        ["trait.pale_old_drill", "trait.pale_archer_slit_aim", "trait.pale_brittle"],
        ["trait.pale_archer_hollow_watch", "trait.pale_sleepless", "trait.pale_dim_soulfire", "trait.pale_sky_watcher", "trait.pale_archer_wing_clipper"],
        ["trait.pale_archer_hollow_watch", "trait.sure_footing", "trait.pale_archer_damp_string", "trait.pale_archer_heavy_draw"],
        ["trait.pale_dense_bone", "trait.pale_grudge", "trait.pale_skel_warped_hip", "trait.pale_archer_shaky_wrist"],
        ["trait.pale_archer_venom_bodkin", "trait.pale_hollow_skull", "trait.pale_loose_skull"],
        ["trait.quick", "trait.pale_archer_swift_nock", "trait.pale_cracked_ribs", "trait.pale_old_saddle", "trait.pale_vertigo"],
        ["trait.pale_archer_swift_nock", "trait.pale_soulfire", "trait.tiny"],
        ["trait.pale_archer_swift_nock", "trait.dexterous", "trait.pale_frail_bone"],
        ["trait.pale_archer_slit_aim", "trait.pale_grudge", "trait.pale_loose_skull", "trait.pale_old_saddle", "trait.pale_archer_wing_clipper"],
        ["trait.pale_old_drill", "trait.pale_sleepless", "trait.pale_forgotten_drill", "trait.pale_archer_heavy_draw"],
        ["trait.pale_archer_slit_aim", "trait.pale_old_drill", "trait.pale_archer_fractured_clavicle", "trait.pale_archer_heavy_draw"],
        ["trait.pale_archer_hollow_watch", "trait.pale_soulfire", "trait.pale_loose_skull", "trait.pale_sky_watcher", "trait.pale_archer_wing_clipper"],
        ["trait.pale_archer_venom_bodkin", "trait.pale_sleepless", "trait.pale_archer_damp_string"],
        ["trait.pale_archer_hollow_watch", "trait.pale_archer_slit_aim", "trait.pale_dim_soulfire", "trait.pale_sky_watcher"],
        ["trait.pale_archer_slit_aim", "trait.pale_refined_joints", "trait.pale_rusted_pins"],
        ["trait.pale_archer_swift_nock", "trait.pale_refined_joints", "trait.pale_frail_bone"],
        ["trait.pale_archer_hollow_watch", "trait.pale_archer_venom_bodkin", "trait.pale_archer_fractured_clavicle", "trait.pale_archer_damp_string"],
        ["trait.pale_archer_swift_nock", "trait.pale_archer_slit_aim", "trait.pale_brittle"],
        ["trait.pale_archer_swift_nock", "trait.quick", "trait.pale_skel_warped_hip", "trait.pale_old_saddle"],
        ["trait.pale_archer_swift_nock", "trait.pale_grudge", "trait.pale_archer_fractured_clavicle", "trait.pale_archer_shaky_wrist"]
    ],
    ghost = [
        ["trait.pale_ghost_ice_shroud", "trait.pale_sleepless", "trait.pale_ghost_stagnant", "trait.pale_ghost_mist_shield"],
        ["trait.pale_ghost_ethereal", "trait.pale_ghost_silent_glide", "trait.pale_ghost_frayed", "trait.pale_vertigo"],
        ["trait.pale_ghost_wailing", "trait.pale_ghost_dread_flute", "trait.pale_ghost_sun_shy", "trait.pale_ghost_sanctum_burn"],
        ["trait.pale_ghost_cold_edge", "trait.pale_ghost_shackle_breaker", "trait.pale_ghost_frayed", "trait.pale_old_saddle", "trait.pale_ghost_phase_ride"],
        ["trait.pale_ghost_condensed", "trait.pale_ghost_flaw_gaze", "trait.pale_ghost_stagnant"],
        ["trait.pale_ghost_cold_edge", "trait.pale_ghost_ethereal", "trait.pale_ghost_faint_echo", "trait.pale_ghost_sanctum_burn"],
        ["trait.pale_ghost_nightmist", "trait.pale_ghost_ice_shroud", "trait.pale_ghost_storm_rift"],
        ["trait.pale_ghost_wailing", "trait.pale_ghost_condensed", "trait.pale_ghost_sun_shy", "trait.pale_vertigo"],
        ["trait.pale_ghost_condensed", "trait.pale_sleepless", "trait.pale_ghost_beacon_mist", "trait.pale_ghost_sanctum_burn"],
        ["trait.pale_ghost_nightmist", "trait.pale_ghost_flaw_gaze", "trait.pale_ghost_stagnant"],
        ["trait.pale_ghost_silent_glide", "trait.pale_ghost_ice_shroud", "trait.pale_ghost_frayed", "trait.pale_old_saddle"],
        ["trait.pale_ghost_dread_flute", "trait.pale_ghost_silent_glide", "trait.pale_ghost_faint_echo", "trait.pale_sky_watcher"],
        ["trait.pale_ghost_flaw_gaze", "trait.pale_grudge", "trait.pale_ghost_sun_shy"],
        ["trait.pale_ghost_ethereal", "trait.pale_ghost_ice_shroud", "trait.pale_ghost_storm_rift", "trait.pale_sky_watcher", "trait.pale_ghost_phase_ride"],
        ["trait.pale_ghost_condensed", "trait.pale_sleepless", "trait.pale_ghost_stagnant", "trait.pale_ghost_mist_shield"],
        ["trait.pale_ghost_ice_shroud", "trait.pale_ghost_condensed", "trait.pale_ghost_stagnant", "trait.pale_ghost_mist_shield"],
        ["trait.pale_ghost_flaw_gaze", "trait.dexterous", "trait.pale_ghost_faint_echo"],
        ["trait.pale_ghost_shackle_breaker", "trait.pale_ghost_cold_edge", "trait.pale_ghost_beacon_mist"],
        ["trait.pale_ghost_nightmist", "trait.pale_sleepless", "trait.pale_ghost_beacon_mist", "trait.pale_sky_watcher"],
        ["trait.pale_ghost_dread_flute", "trait.pale_ghost_wailing", "trait.pale_ghost_frayed"],
        ["trait.pale_ghost_condensed", "trait.pale_ghost_ice_shroud", "trait.pale_ghost_stagnant", "trait.pale_ghost_mist_shield"],
        ["trait.pale_ghost_silent_glide", "trait.pale_ghost_flaw_gaze", "trait.pale_ghost_frayed"],
        ["trait.pale_ghost_ethereal", "trait.pale_soulfire", "trait.pale_ghost_storm_rift"],
        ["trait.pale_ghost_shackle_breaker", "trait.pale_ghost_wailing", "trait.pale_ghost_sun_shy", "trait.pale_ghost_phase_ride"],
        ["trait.pale_ghost_ice_shroud", "trait.pale_ghost_cold_edge", "trait.pale_ghost_sun_shy", "trait.pale_ghost_storm_rift"]
    ]
};

S.SoulboundTraitBiasMult <- 3;

S.originBiasTraitsFor <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return [];
    local flags = _bro.getFlags();
    if (flags.has("PaleSoulbound"))
    {
        local cls = flags.get("PaleSoulbound");
        return (typeof cls == "string" && cls in this.SoulboundSignatureTraits) ? this.SoulboundSignatureTraits[cls] : [];
    }
    if (flags.has("PaleFormerLiving") || !flags.has("PaleLoreOrigin"))
        return [];
    local family = this.undeadTitleFamily(_bro);
    if (!(family in this.UndeadOriginTraitBias))
        return [];
    local oIdx = flags.getAsInt("PaleLoreOrigin");
    local list = this.UndeadOriginTraitBias[family];
    return (oIdx >= 0 && oIdx < list.len()) ? list[oIdx] : [];
};

S.pickWeightedTrait <- function( _list )
{
    local total = 0;
    foreach (c in _list)
        total += c.Weight;
    if (total <= 0)
        return _list[_list.len() - 1];
    local roll = ::Math.rand(1, total);
    local acc = 0;
    foreach (c in _list)
    {
        acc += c.Weight;
        if (roll <= acc)
            return c;
    }
    return _list[_list.len() - 1];
};

S.addUndeadTraits <- function( _bro, _kindOrSkeleton, _count = null, _purify = true, _forceNoNeg = false )
{
    local family = typeof _kindOrSkeleton == "string" ? _kindOrSkeleton : this.undeadPoolKey(_bro);
    local pool = this.traitPoolForKind(family);
    local count = _count != null ? _count : ::Math.rand(1, 100) <= 40 ? 2 : 1;
    local purified = false;
    try { purified = !_forceNoNeg && _purify && this.undeadTraitsPurified(); } catch (e) { purified = false; }
    local biasIds = this.originBiasTraitsFor(_bro);
    local biasMult = family.find("sb_") == 0 ? this.SoulboundTraitBiasMult : this.OriginTraitBiasMult;
    local skills = _bro.getSkills();
    local existing = skills.query(::Const.SkillType.Trait);
    local candidates = [];
    foreach (script in pool)
    {
        local trait = null;
        try { trait = ::new("scripts/skills/traits/" + script); } catch (e) { trait = null; }
        if (trait == null || skills.hasSkill(trait.getID()) || (_forceNoNeg && this.isNegativeUndeadTrait(trait.getID())))
            continue;
        local fits = true;
        foreach (other in existing)
            if (this.traitExcludes(other, trait.getID()) || this.traitExcludes(trait, other.getID()))
            {
                fits = false;
                break;
            }
        if (fits)
            candidates.push({ Trait = trait, Weight = biasIds.find(trait.getID()) != null ? biasMult : 1 });
    }
    local added = [];
    local slots=this.EventGrowth.TraitCap-this.uevtPositiveTraitCount(_bro);
    while (slots>0 && added.len() < count && candidates.len() > 0)
    {
        local valid = [];
        foreach (c in candidates)
        {
            local fits = true;
            foreach (other in added)
                if (this.traitExcludes(other, c.Trait.getID()) || this.traitExcludes(c.Trait, other.getID()))
                {
                    fits = false;
                    break;
                }
            if (fits)
                valid.push(c);
        }
        if (valid.len() == 0)
            break;
        local picked = this.pickWeightedTrait(valid);
        // Necromancy Mastery filters out 50% of rolled negative traits by re-drawing from positive candidates.
        if (purified && this.isNegativeUndeadTrait(picked.Trait.getID()) && ::Math.rand(1, 100) <= this.NecroMasteryNegFilterPct)
        {
            local posValid = valid.filter(@(_, c) !S.isNegativeUndeadTrait(c.Trait.getID()));
            if (posValid.len() > 0)
                picked = this.pickWeightedTrait(posValid);
        }
        if (!this.isNegativeUndeadTrait(picked.Trait.getID())) --slots;
        skills.add(picked.Trait);
        added.push(picked.Trait);
        local idx = candidates.find(picked);
        if (idx != null)
            candidates.remove(idx);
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
    ["trait.athletic"] = { skeleton = ["健骨骨卒", "轻步骸兵"], archer = ["健骨弓手", "疾步弓骸"] },
    ["trait.pale_zombie_charred_crust"] = { zombie = ["焦痂重尸", "炭皮行尸"] },
    ["trait.pale_zombie_dead_weight"] = { zombie = ["沉肩力尸", "夯骨重尸"] },
    ["trait.pale_zombie_iron_sinew"] = { zombie = ["铜筋尸卫", "密缝死卒"] },
    ["trait.pale_zombie_slaughter_instinct"] = { zombie = ["屠案凶尸", "趁伤死卒"] },
    ["trait.pale_zombie_leaden_gait"] = { zombie = ["拖步慢尸", "滞脚腐卒"] },
    ["trait.pale_zombie_seeping_ichor"] = { zombie = ["渗脓烂尸", "溃缝腐卒"] },
    ["trait.pale_skel_shield_lock"] = { skeleton = ["扣盾骸卫", "铁臂阵骨"] },
    ["trait.pale_skel_armor_breaker"] = { skeleton = ["凿甲骨卒", "破铁枯兵"] },
    ["trait.pale_skel_frost_marrow"] = { skeleton = ["寒髓枯骨", "冰骨卫卒"] },
    ["trait.pale_skel_duelist_wrist"] = { skeleton = ["灵腕剑骨", "轻锋枯卒"] },
    ["trait.pale_skel_heavy_frame"] = { skeleton = ["沉骨滞卒", "铅踝骸兵"] },
    ["trait.pale_skel_warped_hip"] = { skeleton = ["错盆枯骨", "歪步骸卒"], archer = ["错盆弓骨", "歪胯箭骸"] },
    ["trait.pale_archer_slit_aim"] = { archer = ["穿缝死箭", "寻隙弓骸"] },
    ["trait.pale_archer_hollow_watch"] = { archer = ["远瞳弓哨", "空眶长箭"] },
    ["trait.pale_archer_swift_nock"] = { archer = ["熟弦快骨", "轻扣箭骸"] },
    ["trait.pale_archer_venom_bodkin"] = { archer = ["毒簇弓骸", "黑箭枯手"] },
    ["trait.pale_archer_damp_string"] = { archer = ["潮弦衰弓", "松劲箭骸"] },
    ["trait.pale_archer_fractured_clavicle"] = { archer = ["裂锁偏弓", "滞弦枯手"] },
    ["trait.pale_ghost_ice_shroud"] = { ghost = ["冻湖寒灵", "冰纱游魂"] },
    ["trait.pale_ghost_flaw_gaze"] = { ghost = ["窥隙怨灵", "趁虚幽影"] },
    ["trait.pale_ghost_dread_flute"] = { ghost = ["断笛哀灵", "乱神游魂"] },
    ["trait.pale_ghost_shackle_breaker"] = { ghost = ["断枷厉灵", "脱锁幽影"] },
    ["trait.pale_ghost_beacon_mist"] = { ghost = ["孤灯显魂", "露形幽灵"] },
    ["trait.pale_ghost_storm_rift"] = { ghost = ["雷痕散魂", "裂雾残灵"] },
    ["trait.pale_old_saddle"] = { zombie = ["压鞍老兵", "断缰老骑"], skeleton = ["压鞍老兵", "断缰老骑"], archer = ["压鞍老兵", "断缰老骑"], ghost = ["压鞍老兵", "断缰老骑"] },
    ["trait.pale_sky_watcher"] = { skeleton = ["仰望哨兵", "逐翼守卫"], archer = ["仰望哨兵", "逐翼守卫"], ghost = ["仰望哨兵", "逐翼守卫"] },
    ["trait.pale_vertigo"] = { zombie = ["畏崖怯卒", "低头守兵"], skeleton = ["畏崖怯卒", "低头守兵"], archer = ["畏崖怯卒", "低头守兵"], ghost = ["畏崖怯卒", "低头守兵"] },
    ["trait.pale_zombie_bulwark_mass"] = { zombie = ["拒马铁尸", "镇列尸墙"] },
    ["trait.pale_zombie_crooked_neck"] = { zombie = ["斜颈尸卫", "垂首绞徒"] },
    ["trait.pale_zombie_holy_dread"] = { zombie = ["惧火死徒", "灰烬囚尸"] },
    ["trait.pale_skel_pole_hand"] = { skeleton = ["拒马长骨", "挺枪骨卒"] },
    ["trait.pale_skel_dune_marrow"] = { skeleton = ["流沙枯骨", "荒冢戍卒"] },
    ["trait.pale_skel_tight_rein"] = { skeleton = ["勒缰骸骑", "铁辔骨卫"] },
    ["trait.pale_archer_wing_clipper"] = { archer = ["折翼死箭", "落鹰弓骸"] },
    ["trait.pale_archer_heavy_draw"] = { archer = ["绞弦弩骨", "穿板矛骸"] },
    ["trait.pale_archer_shaky_wrist"] = { archer = ["颤腕弓骨", "乱弦枯手"] },
    ["trait.pale_ghost_mist_shield"] = { ghost = ["霜壳雾卫", "凝雾游魂"] },
    ["trait.pale_ghost_phase_ride"] = { ghost = ["过隙幽骑", "穿阵雾影"] },
    ["trait.pale_ghost_sanctum_burn"] = { ghost = ["避光冤灵", "灼痕残雾"] },
    ["trait.pale_sb_legion_anti_cav"] = { zombie = ["拒骑戍卫", "军团枪墙"], skeleton = ["拒骑戍卫", "军团枪墙"], archer = ["拒骑戍卫", "军团枪墙"], ghost = ["拒骑戍卫", "军团枪墙"] },
    ["trait.pale_sb_knight_old_steed"] = { zombie = ["坠鞍铁卫", "旧誓骁骑"], skeleton = ["坠鞍铁卫", "旧誓骁骑"], archer = ["坠鞍铁卫", "旧誓骁骑"], ghost = ["坠鞍铁卫", "旧誓骁骑"] },
    ["trait.pale_sb_barrow_giant_bane"] = { zombie = ["斩兽冢卫", "断膝恶鬼"], skeleton = ["斩兽冢卫", "断膝恶鬼"], archer = ["斩兽冢卫", "断膝恶鬼"], ghost = ["斩兽冢卫", "断膝恶鬼"] },
    ["trait.pale_sb_hex_blight_gaze"] = { zombie = ["窥疮咒师", "灾眼禁师"], skeleton = ["窥疮咒师", "灾眼禁师"], archer = ["窥疮咒师", "灾眼禁师"], ghost = ["窥疮咒师", "灾眼禁师"] },
    ["trait.pale_sb_blood_night_wing"] = { zombie = ["黑翼夜侯", "夜猎血胄"], skeleton = ["黑翼夜侯", "夜猎血胄"], archer = ["黑翼夜侯", "夜猎血胄"], ghost = ["黑翼夜侯", "夜猎血胄"] },
    ["trait.pale_sb_soul_burn"] = { zombie = ["蚀魂锁徒", "残焰缚魂"], skeleton = ["蚀魂锁徒", "残焰缚魂"], archer = ["蚀魂锁徒", "残焰缚魂"], ghost = ["蚀魂锁徒", "残焰缚魂"] }
};

// Origin-matched titles indexed 1-to-1 with S.UndeadLore.Origins[family] (25 origins x 2 variants per family).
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
        ["反噬猎巫尸", "焚坟受咒尸"],
        ["盐棚车尸", "腌骨挽卒"],
        ["焦油守尸", "沥青炭卒"],
        ["冰港苦尸", "厚茧扛卒"],
        ["血案屠尸", "染疫宰卒"],
        ["凿岩囚尸", "断筋石卒"],
        ["绞台斩尸", "冷面刽卒"],
        ["铁夹猎尸", "咬腿荒卒"],
        ["酒糟醉尸", "酸醪僵卒"],
        ["收尸车奴", "板底烂尸"],
        ["试毒药尸", "黑齿草卒"]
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
        ["灰坑白骨", "疫城闷响骸"],
        ["盾阵教骨", "严操骸师"],
        ["青铜殉骨", "王陵沉骸"],
        ["阴渠守骨", "水栅蚀骸"],
        ["撞门锤骨", "宽肩攻骸"],
        ["翻车御骨", "铜箍车骸"],
        ["军锻匠骨", "寻铆锤骸"],
        ["冰岭冻骨", "寒腔哨骸"],
        ["决斗细骨", "孤锋剑骸"],
        ["祭坛残骨", "拼胸怨骸"],
        ["守碑静骨", "孤碣老骸"]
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
        ["无棺雇弩", "七年边战骸"],
        ["城垛重弩", "瞄缝死骸"],
        ["驯鹰空眶", "远漠猎骸"],
        ["泥毒箭骸", "泽雾枯射"],
        ["烽台独眶", "荒峰远弓"],
        ["抛射齐骸", "越盾箭骨"],
        ["制弓巧骸", "筋弦老骨"],
        ["护航裂弓", "商船枯射"],
        ["雪貂冷弓", "冻林静骸"],
        ["游弩斥骸", "退射轻骨"],
        ["断指箭童", "猎苑怨骸"]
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
        ["守冢忠魂", "塌祠孤灵"],
        ["冰湖溺灵", "黑冰寒魂"],
        ["荒宅冤魂", "冷目账灵"],
        ["灰坑戾魂", "焚骨恶灵"],
        ["灯塔孤魂", "明灭守灵"],
        ["焦土笛魂", "裂音哀灵"],
        ["盐矿晶灵", "深井冷魂"],
        ["长廊鸩魂", "轻幔冷灵"],
        ["雷橡焦魂", "惊电残灵"],
        ["铁狱斥魂", "脱链厉灵"],
        ["疫舟医魂", "孤帆冷灵"]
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
    local refine = 0;
    try { if (_bro.getFlags().has("PaleScourgeRefine")) refine = _bro.getFlags().getAsInt("PaleScourgeRefine"); } catch (e) { refine = 0; }
    if (refine >= 3) return 8;
    return 7;
};

S.syncUndeadBaseAP <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isSoulbound(_bro))
        return;
    local flags = _bro.getFlags();
    local targetAP = this.canonicalUndeadAP(_bro);
    local props = _bro.getBaseProperties();
    if (flags.has("PaleAPv3"))
    {
        if (targetAP >= 8 && props.ActionPoints < targetAP)
        {
            props.ActionPoints = targetAP;
            _bro.m.ActionPoints = targetAP;
            _bro.getSkills().update();
        }
        return;
    }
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

// Starter kits for directly-recruited Tier-2 permanent undead (verified against vanilla data_001.dat).
S.Tier2RecruitGear <- {
    grave_guard = ["weapons/ancient/ancient_sword", "shields/ancient/auxiliary_shield", "armor/ancient/ancient_ripped_cloth"],
    tomb_halberdier = ["weapons/ancient/bladed_pike", "armor/ancient/ancient_ripped_cloth"],
    bone_blade = ["weapons/ancient/falx", "armor/ancient/ancient_ripped_cloth"],
    crypt_longbow = ["weapons/hunting_bow", "ammo/quiver_of_arrows", "armor/ancient/ancient_ripped_cloth"],
    tomb_arbalest = ["weapons/heavy_crossbow", "ammo/quiver_of_bolts", "armor/ancient/ancient_ripped_cloth"],
    barrow_skirmisher = ["weapons/javelin", "armor/ancient/ancient_ripped_cloth"],
    bloated_corpse = ["weapons/butchers_cleaver", "shields/wooden_shield", "armor/leather_tunic"],
    fallen_hero = ["weapons/falchion", "shields/wooden_shield", "armor/padded_surcoat"],
    frenzied_corpse = ["weapons/hatchet", "armor/leather_tunic"]
};

S.tier2BranchesForKind <- function( _kindKey )
{
    if (_kindKey == "archer")
        return ("RangedTierChoices" in this && "archer" in this.RangedTierChoices)
            ? this.RangedTierChoices.archer
            : ["crypt_longbow", "tomb_arbalest", "barrow_skirmisher"];
    if (_kindKey == "zombie")
        return ("TierChoices" in this)
            ? this.TierChoices[0][0]
            : ["bloated_corpse", "fallen_hero", "frenzied_corpse"];
    return ("TierChoices" in this)
        ? this.TierChoices[1][0]
        : ["grave_guard", "tomb_halberdier", "bone_blade"];
};

// 生成一名常驻亡灵：属性按背景范围随机，抽天赋星和特质
// _purify = false：不受“死灵精通后无负面特质”影响（受缚亡灵）
// _tier2 = true：直接以中阶分支生成（双路线通用，不经由 tierPromote）
S.createUndead <- function( _kind, _roster = null, _purify = true, _tier2 = false, _branchKey = null )
{
    local kindKey = this.undeadKindOf(_kind);
    local kind = this.UndeadKinds[kindKey];
    local branchKey = null;
    local branch = null;
    local background = kind.Background;
    local gear = kind.Gear;
    if (_tier2 && kindKey != "ghost" && ("TierBranches" in this))
    {
        local choices = this.tier2BranchesForKind(kindKey);
        if (typeof _branchKey == "string" && choices.find(_branchKey) != null && _branchKey in this.TierBranches)
            branchKey = _branchKey;
        else if (choices.len() > 0)
            branchKey = choices[::Math.rand(0, choices.len() - 1)];
        if (branchKey != null && branchKey in this.TierBranches)
        {
            branch = this.TierBranches[branchKey];
            background = "pale_" + branchKey + "_background";
            if (branchKey in this.Tier2RecruitGear)
                gear = this.Tier2RecruitGear[branchKey];
        }
    }
    local bro = this.spawnBrother(background, gear, -1, false, _roster, true);
    local props = bro.getBaseProperties();
    if (branch != null)
    {
        local sp = this.TierStatSpread;
        props.Hitpoints = this.rollBranchStat(branch, "Hitpoints", 0, sp.Hitpoints, 10);
        props.MeleeSkill = this.rollBranchStat(branch, "MeleeSkill", 1, sp.MeleeSkill, 1);
        props.MeleeDefense = this.rollBranchStat(branch, "MeleeDefense", 2, sp.MeleeDefense, -10);
        props.RangedDefense = this.rollBranchStat(branch, "RangedDefense", 3, sp.RangedDefense, 0);
        props.Initiative = this.rollBranchStat(branch, "Initiative", 4, sp.Initiative, 1);
        props.ActionPoints = branch.Stats[5];
        bro.m.ActionPoints = props.ActionPoints;
        props.Bravery = this.rollStat("Bravery" in branch ? branch.Bravery : 90, sp.Bravery, 1);
        props.Stamina = this.rollTierStamina(branch);
        local rangedBase = "RangedSkill" in branch ? branch.RangedSkill : (branch.Skeleton ? 31 : 29);
        props.RangedSkill = this.rollStat(rangedBase, sp.RangedSkill, 1);
        bro.getFlags().set("PaleMiddleBranch", branchKey);
    }
    else
    {
        local baseAP = kind.Skeleton ? 9 : 7;
        props.ActionPoints = baseAP;
        bro.m.ActionPoints = baseAP;
    }
    bro.getFlags().set("PaleAPv3", 1);
    bro.getFlags().set("PaleUndeadKind", kindKey);
    bro.getFlags().set("PalePermanentUndead", true);
    bro.getFlags().set("undead", true);
    if ("ensureUndeadInjurySupport" in this)
        this.ensureUndeadInjurySupport(bro);
    try { bro.fillTalentValues(); } catch (e) { ::logError("[PaleSovereign] 常驻亡灵天赋: " + e); }
    this.addUndeadTraits(bro, kindKey, null, _purify);
    bro.m.Attributes = [];
    bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
    this.assignUndeadTitle(bro);
    if (branch != null)
    {
        if ("restoreTierSkills" in this)
            this.restoreTierSkills(bro);
        if ("rebuildUndeadDescription" in this)
            this.rebuildUndeadDescription(bro.getBackground());
    }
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
    if ("markFollowerHPApplied" in this)
        this.markFollowerHPApplied(bro);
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
    local bro = this.spawnBrother(kind.Background, kind.Gear, -1, false, null, true);
    local props = bro.getBaseProperties();
    props.Hitpoints = ::Math.rand(35, 45);
    props.Stamina = ::Math.rand(90, 100);
    props.Bravery = ::Math.rand(75, 85);
    props.Initiative = ::Math.rand(85, 95);
    props.MeleeSkill = ::Math.rand(45, 57);
    props.RangedSkill = 0;
    props.MeleeDefense = ::Math.rand(0, 10);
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
    if ("markFollowerHPApplied" in this)
        this.markFollowerHPApplied(bro);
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

// Reduce the in-combat embalming bonus separately from daily repair.
local bgpHeal = ::BGP.heal;
::BGP.heal = function( _a, _amount )
{
    try
    {
        if (_amount > 0 && _a.getSkills().hasSkill("trait.pale_embalmed"))
            _amount = ::Math.floor(_amount * 1.15);
    }
    catch (e)
    {
    }
    return bgpHeal(_a, _amount);
};

S.isUndeadCamp <- function( _location )
{
    local faction = ::World.FactionManager.getFaction(_location.getFaction());
    if (faction == null)
        return false;
    local ft = faction.getType();
    if (ft == ::Const.FactionType.Undead || ft == ::Const.FactionType.Zombies)
        return true;
    return ("RF_Draugr" in ::Const.FactionType) && ft == ::Const.FactionType.RF_Draugr;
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
    _screen.Text = "在 " + site.Name + " 征召一具亡灵，花费 " + this.recruitCost() + " 点防腐尸骸，每处限一次。"
        + (this.undeadTraitsPurified() ? "亡灵法术精通已生效：负面特质有 50% 概率被剔除。" : "等级最高的亡灵法师掌握亡灵法术精通后，负面特质有 50% 概率被剔除。");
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
    ["MeleeSkill", "近战"], ["RangedSkill", "远程"], ["MeleeDefense", "近战防御"], ["RangedDefense", "远程防御"]
];

S.recruitPoolSize <- function()
{
    return this.followerLevel("wight_captain") >= 2 ? 16 : 8;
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
    _town.getFlags().set("PaleRecruitPoolT2", false);
};

// 生成 1 名古冢出土九星（3×★★★，星位严格落于疲劳/近战攻击/近战防御/远程攻击/主动值）且带 2 个稀有正面专属特质（0 负面特质）的亡灵坯子
S.applyNineStarTombTalents <- function( _bro, _kind )
{
    local A = ::Const.Attributes;
    local count = ("COUNT" in A) ? A.COUNT : 8;
    local talents = [];
    talents.resize(count, 0);

    local pool = [];
    if (_kind == "archer")
    {
        talents[A.RangedSkill] = 3;
        pool = [A.Fatigue, A.Initiative, A.MeleeDefense];
        while (pool.len() > 2)
            pool.remove(::Math.rand(0, pool.len() - 1));
        foreach (attr in pool)
            talents[attr] = 3;
    }
    else
    {
        // Melee skeleton / zombie: prioritize MeleeSkill, MeleeDefense, Fatigue, Initiative (exact 3 x 3 = 9 stars)
        if (::Math.rand(1, 100) <= 75)
        {
            talents[A.MeleeSkill] = 3;
            talents[A.MeleeDefense] = 3;
            local third = ::Math.rand(0, 1) == 0 ? A.Fatigue : A.Initiative;
            talents[third] = 3;
        }
        else
        {
            local meleePool = [A.MeleeSkill, A.MeleeDefense, A.Fatigue, A.Initiative];
            meleePool.remove(::Math.rand(0, meleePool.len() - 1));
            foreach (attr in meleePool)
                talents[attr] = 3;
        }
    }
    _bro.m.Talents = talents;
    _bro.m.Attributes = [];
    _bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
};

S.stripAllNegativeUndeadTraits <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return;
    local skills = _bro.getSkills();
    local removed = false;
    foreach (trait in clone skills.query(::Const.SkillType.Trait))
    {
        if (trait != null && this.isNegativeUndeadTrait(trait.getID()))
        {
            skills.removeByID(trait.getID());
            removed = true;
        }
    }
    if (removed)
        skills.collectGarbage();
    _bro.getFlags().set("PaleTraitsPurified", true);
};

S.createNineStarTombUndead <- function( _roster )
{
    local kind = this.UndeadKindOrder[::Math.rand(0, this.UndeadKindOrder.len() - 1)];
    local bro = this.createUndead(kind, _roster, true, true);
    this.stripAllNegativeUndeadTraits(bro);
    // Ensure at least 2 positive origin-specific rare undead traits
    local posCount = 0;
    foreach (tr in this.pureTraits(bro, false))
        if (!this.isNegativeUndeadTrait(tr.getID()) && tr.getID().find("trait.pale_") == 0)
            ++posCount;
    local guard = 0;
    while (posCount < 2 && guard < 6)
    {
        ++guard;
        local picks = this.graftCandidates(bro);
        if (picks.len() == 0)
            break;
        bro.getSkills().add(picks[::Math.rand(0, picks.len() - 1)]);
        ++posCount;
    }
    this.applyNineStarTombTalents(bro, kind);
    bro.getFlags().set("PaleTombElite", true);
    this.assignUndeadTitle(bro);
    if ("rebuildUndeadDescription" in this)
        this.rebuildUndeadDescription(bro.getBackground());
    // createUndead already rolled pg_special_pale_horsemanship once; suppress a second roll while retaining any win.
    local tombFlags = bro.getFlags();
    tombFlags.set("PaleHorsemanshipSuppressRoll", true);
    try
    {
        local tree = bro.getBackground().createPerkTreeBlueprint();
        tree.setActor(bro);
        bro.m.PerkTree = tree;
        tree.build();
    }
    catch (e)
    {
        ::logError("[PaleSovereign] 古冢九星亡灵技能树: " + e);
    }
    tombFlags.remove("PaleHorsemanshipSuppressRoll");
    bro.getSkills().update();
    bro.setHitpointsPct(1.0);
    return bro;
};

S.spawnTombEliteRecruits <- function( _town, _count )
{
    if (_town == null || ::MSU.isNull(_town) || _count <= 0)
        return 0;
    local roster = this.recruitRoster(_town, true);
    local spawned = 0;
    for (local i = 0; i < _count; ++i)
    {
        try
        {
            if (this.createNineStarTombUndead(roster) != null)
                ++spawned;
        }
        catch (e)
        {
            ::logError("[PaleSovereign] 生成古冢九星亡灵失败: " + e);
        }
    }
    return spawned;
};

S.countTombEliteCandidates <- function( _town )
{
    if (_town == null || ::MSU.isNull(_town))
        return 0;
    local roster = this.recruitRoster(_town, false);
    if (roster == null)
        return 0;
    local n = 0;
    foreach (bro in roster.getAll())
        if (bro != null && bro.getFlags().get("PaleTombElite") == true)
            ++n;
    return n;
};

S.townRecruitTierLevel <- function( _town )
{
    if (_town == null || ::MSU.isNull(_town))
        return 1;
    if ("isCastle" in this && this.isCastle(_town))
        return ("effectiveCastleTier" in this) ? this.effectiveCastleTier(_town) : ("getLevel" in _town ? _town.getLevel() : 1);
    if ("conquestMode" in this && this.conquestSpec(_town).Undead && ("Conquest" in ::getroottable()))
        return ::Conquest.getGarrisonLevel(_town);
    return 1;
};

S.isTownTier2RecruitUnlocked <- function( _town )
{
    return this.townRecruitTierLevel(_town) >= 3;
};

// 到期刷新或古堡/亡者之城驻军升至 3 级跨档时刷新；侍卫长升到 2 级后，本期名单当场补足到 16 名；未领取的【古冢奇才】跨周期保留
S.recruitPool <- function( _town )
{
    local roster = this.recruitRoster(_town, true);
    local flags = _town.getFlags();
    local day = ::World.getTime().Days;
    local wantTier2 = this.isTownTier2RecruitUnlocked(_town);
    local wasTier2 = flags.get("PaleRecruitPoolT2") == true;
    local lastDay = flags.getAsInt("PaleRecruitDay");
    local expired = day >= lastDay + this.RecruitPoolDays;
    local tierChanged = (lastDay > -100) && (wantTier2 != wasTier2);
    if (expired || tierChanged)
    {
        foreach (bro in clone roster.getAll())
        {
            if (bro != null && bro.getFlags().get("PaleTombElite") == true)
                continue;
            roster.remove(bro);
        }
        flags.set("PaleRecruitDay", day);
        flags.set("PaleRecruitSize", 0);
        flags.set("PaleRecruitPoolT2", wantTier2);
        if (expired)
            flags.set("PaleRecruitBonusLv", 0);
    }
    local made = flags.getAsInt("PaleRecruitSize");
    local size = this.recruitPoolSize();
    for (local i = made; i < size; ++i)
    {
        // 新一期的前 3 名各是一种亡灵，其余随机
        local kind = i < this.UndeadKindOrder.len() ? this.UndeadKindOrder[i] : this.UndeadKindOrder[::Math.rand(0, this.UndeadKindOrder.len() - 1)];
        try { this.createUndead(kind, roster, true, wantTier2); } catch (e) { ::logError("[PaleSovereign] 待选亡灵: " + e); }
    }
    if (made < size)
    {
        flags.set("PaleRecruitSize", size);
        flags.set("PaleRecruitPoolT2", wantTier2);
    }
    local list = roster.getAll();
    if (this.undeadTraitsPurified())
        foreach (bro in list)
            this.purgeNegativeUndeadTraits(bro);
    local order = this.UndeadKindOrder;
    list.sort(function( _a, _b )
    {
        local ea = _a.getFlags().get("PaleTombElite") == true ? 0 : 1;
        local eb = _b.getFlags().get("PaleTombElite") == true ? 0 : 1;
        if (ea != eb)
            return ea <=> eb;
        local ka = order.find(S.undeadKindOf(_a.getFlags().get("PaleUndeadKind")));
        local kb = order.find(S.undeadKindOf(_b.getFlags().get("PaleUndeadKind")));
        return ka != kb ? ka <=> kb : _a.getID() <=> _b.getID();
    });
    return list;
};

S.recruitCandidateUnitLabel <- function( _bro )
{
    if (_bro != null && !::MSU.isNull(_bro) && ("getUndeadTier" in this) && this.getUndeadTier(_bro) >= 2)
    {
        local bg = _bro.getBackground();
        if (bg != null)
        {
            local name = "";
            try { name = bg.getNameOnly(); } catch (e) { name = ""; }
            if (name == null || name == "")
                try { name = bg.getName(); } catch (e) { name = ""; }
            if (name != null && name != "")
                return "中阶·" + name;
        }
    }
    return this.UndeadKinds[this.undeadKindOf(_bro.getFlags().get("PaleUndeadKind"))].Name;
};

S.recruitCandidateTierSkillText <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || !("getUndeadTier" in this) || this.getUndeadTier(_bro) < 2)
        return "";
    if (!("TierBranches" in this) || !("TierTalents" in this))
        return "";
    local bg = _bro.getBackground();
    if (bg == null || !("PaleBranch" in bg.m) || !(bg.m.PaleBranch in this.TierBranches))
        return "";
    local parts = [];
    foreach (skKey in this.TierBranches[bg.m.PaleBranch].Skills)
    {
        if (skKey in this.TierTalents)
        {
            local t = this.TierTalents[skKey];
            parts.push("【" + t.Name + "】" + t.Description);
        }
    }
    return this.joinRecruitText(parts);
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
    local unitLabel = this.recruitCandidateUnitLabel(_bro);
    local eliteTag = _bro.getFlags().get("PaleTombElite") == true ? "【古冢奇才·九星】" : "";
    local text = _index + ". " + eliteTag + _bro.getName() + "（" + unitLabel + "）";
    try
    {
        local p = _bro.getCurrentProperties();
        text += "\n生命 " + _bro.getHitpointsMax() + "　决心 " + p.getBravery() + "　疲劳值 " + _bro.getFatigueMax() + "　主动值 " + p.getInitiative()
            + "\n近战 " + p.getMeleeSkill() + "　远程 " + p.getRangedSkill() + "　近战防御 " + p.getMeleeDefense() + "　远程防御 " + p.getRangedDefense();
    }
    catch (e)
    {
    }
    local skillText = this.recruitCandidateTierSkillText(_bro);
    if (skillText != "")
        text += "\n专长：" + skillText;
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
    if ("syncScourgeUndeadEffects" in this)
        this.syncScourgeUndeadEffects(_bro);
    if ("syncFollowerBuffsOnBro" in this)
        this.syncFollowerBuffsOnBro(_bro, false);
    _bro.setHitpointsPct(1.0);
    ::World.Assets.updateFormation(true);
    return true;
};

// 亡者之城（_levels = 0）与古堡兵营（升级后 _levels = 2）共用的名单页
S.recruitPoolPanel <- function( _screen, _town, _price, _levels )
{
    local bonusLv = _town.getFlags().getAsInt("PaleRecruitBonusLv");
    local totalLevels = _levels + ::Math.max(0, bonusLv);
    local list = this.recruitPool(_town);
    local per = this.RecruitPerPage;
    local totalPages = ::Math.max(1, (list.len() + per - 1) / per);
    local page = ::Math.max(0, ::Math.min(this.RecruitPage, totalPages - 1));
    this.LastPageHint = totalPages > 1 ? ((page + 1) + " / " + totalPages) : "";
    local tierUnlocked = this.isTownTier2RecruitUnlocked(_town);
    local nextDay = _town.getFlags().getAsInt("PaleRecruitDay") + this.RecruitPoolDays;
    _screen.Text += "\n\n待选亡灵 " + list.len() + " 名，每名 " + _price + " 点防腐尸骸（现有 " + this.get("Reserve") + " 点）"
        + (totalLevels > 0 ? "，征召后起始等级 +" + totalLevels : "") + "。名单每 " + this.RecruitPoolDays + " 天刷新，还有 " + ::Math.max(1, nextDay - ::World.getTime().Days) + " 天。"
        + (tierUnlocked ? "（当前已达 3 级及以上，名册直接刷新中阶常驻亡灵）" : "（古堡或亡者之城驻军升至 3 级后，名册将直接刷新中阶常驻亡灵）")
        + (this.followerLevel("wight_captain") >= 2 ? "尸妖王侍卫长在场，名单扩充到 16 名。" : "");
    if (list.len() == 0)
    {
        _screen.Text += "\n\n本期名单已经征召完了。";
        return;
    }
    local canRecruit = this.canRecruitUndead(null, _price);
    if (!canRecruit)
    {
        local limit = this.permanentUndeadLimit();
        if (this.get("Reserve") < _price)
            _screen.Text += "\n\n防腐尸骸不足，无法征召。";
        else if (limit != null && this.undead().len() >= limit)
            _screen.Text += "\n\n常驻亡灵已达上限（" + limit + " 名），无法征召。";
        else
            _screen.Text += "\n\n战团已满，无法征召。";
    }
    local pageID = _screen.ID;
    for (local i = page * per; i < ::Math.min(list.len(), (page + 1) * per); ++i)
    {
        local bro = list[i];
        _screen.Text += "\n\n" + this.recruitCandidateText(bro, i + 1);
        if (!canRecruit)
            continue;
        local unitLabel = this.recruitCandidateUnitLabel(bro);
        local tag = bro.getFlags().get("PaleTombElite") == true ? "【古冢奇才】" : "";
        this.option(_screen, "征召 " + (i + 1) + " 号 · " + tag + unitLabel + "（" + _price + " 点尸骸）", function()
        {
            local name = bro.getName();
            return S.recruitCandidate(_town, bro, _price, totalLevels) ? name + " 从盐封棺中站起，加入了战团。" : "无法征召。";
        });
    }
    if (page > 0)
        this.option(_screen, "上一页", function() { S.RecruitPage = page - 1; return "@" + pageID; });
    if ((page + 1) * per < list.len())
        this.option(_screen, "下一页", function() { S.RecruitPage = page + 1; return "@" + pageID; });
};
