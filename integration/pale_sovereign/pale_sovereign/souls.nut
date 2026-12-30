local S = ::PaleSovereign;

S.Attributes <- ["Hitpoints", "Stamina", "Bravery", "Initiative", "MeleeSkill", "RangedSkill", "MeleeDefense", "RangedDefense"];
S.WeaponFields <- ["RegularDamage", "RegularDamageMax", "DirectDamageMult", "DirectDamageAdd", "ArmorDamageMult", "StaminaModifier", "ConditionMax", "ChanceToHitHead", "ShieldDamage", "FatigueOnSkillUse", "AdditionalAccuracy", "AmmoMax", "Variant"];
S.PetTag <- "\npale_id=";

// 吞魂特质。编号存进存档（Pet.<id>.Species.<n>），只能往后追加，不能改顺序。
// Scripts 按脚本文件名精确匹配（不含路径）；4 号只由“第三面残旗”授予。
S.Souls <- [
    null,
    { Name = "荣誉卫队之魂", Icon = "skills/pale_honor", Desc = "昔日古帝国仪仗队至死未散的列阵本能。获得盾牌专精效果：装备盾牌时近战防御与远程防御 +25%，盾牌承受破盾伤害减半，盾牌技能消耗降低。",
      Scripts = ["rf_skeleton_heavy_elite", "rf_skeleton_heavy_elite_bodyguard", "rf_skeleton_medium_elite", "rf_skeleton_medium_elite_polearm", "skeleton_heavy_bodyguard", "rf_skeleton_centurion", "rf_skeleton_decanus"] },
    { Name = "堕落英雄之魂", Icon = "skills/pale_fallen", Desc = "旧日悍将死后留下的蛮劲，挥起兵器又沉又狠。近战技能 +5，近战伤害 +10%。",
      Scripts = ["zombie_knight", "zombie_knight_bodyguard", "rf_zombie_hero", "rf_zombie_hero_bodyguard", "zombie_betrayer", "zombie_boss", "rf_draugr_hero", "rf_draugr_huskarl", "rf_draugr_huskarl_bodyguard", "rr_skeleton_berserker", "uc_grave_revenant"] },
    { Name = "血族之魂", Icon = "skills/pale_vampire", Desc = "暗夜猎手对鲜血的渴求渗进枯骨，见血就能续命。攻击造成生命伤害时，恢复所造成生命伤害 25% 的生命值。",
      Scripts = ["vampire", "vampire_low", "rf_vampire_lord", "black_pyramid_mummy"] },
    { Name = "护驾遗志", Icon = "skills/pale_soul_guard", Desc = "哪怕身躯化作枯骨，它依然记得自己曾立在君王身前。每场战斗首次在导师身旁遭受敌方攻击时，生命值与护甲伤害减半。",
      Scripts = [] },
    { Name = "军团统帅之魂", Icon = "skills/pale_soul_legate", Desc = "旧帝国军团长临阵的章法还在骨头里，进退都稳。近战技能 +5，近战防御 +5，决心 +10。",
      Scripts = ["rf_skeleton_legatus", "skeleton_boss"] },
    { Name = "古帝祭司之魂", Icon = "skills/pale_soul_priest", Desc = "古帝祭司与巫妖的失明禁咒仍烙在骨铭之中，落刃处总裹着阴寒咒雾。决心 +15；攻击命中后，目标陷入致盲（近战技能、远程技能 −15，持续到它的下一回合结束）。",
      Scripts = ["skeleton_priest", "skeleton_lich", "rf_draugr_shaman"] },
    { Name = "督军之魂", Icon = "skills/pale_soul_warlord", Desc = "绿皮督军砍翻敌阵后的狂躁战意未曾消散，每斩一人便迫不及待扑向下一个猎物。击杀敌人后，立刻恢复 3 点行动点数。",
      Scripts = ["orc_warlord", "orc_berserker", "rf_zombie_orc_warlord", "rf_zombie_orc_berserker", "orc_ironscar_ravager", "orc_bone_flayer", "orc_scar_snatcher", "orc_feral_boar_reaver", "orc_crimson_chanter"] },
    { Name = "天选者之魂", Icon = "skills/pale_soul_chosen", Desc = "北地天选战士越是重伤越是凶狠，枯骨开裂之时反而杀性大炽。生命值低于 50% 时，近战伤害 +25%。",
      Scripts = ["barbarian_chosen", "barbarian_champion"] },
    { Name = "古龙之魂", Icon = "skills/pale_soul_lindwurm", Desc = "林德蠕龙沉重如山的庞然筋骨烙进了这具躯壳，任凭冲撞也难以撼动分毫。生命值 +30，免疫击退与抓取。",
      Scripts = ["lindwurm", "wild_wyvern", "bp_flamewing_wyvern_boss"] },
    { Name = "巨魔之魂", Icon = "skills/pale_soul_unhold", Desc = "巨魔狂野不绝的再生本能附着于骨肉之间，崩裂的残躯总在悄然愈合。每回合开始时恢复 10% 最大生命值。",
      Scripts = ["unhold", "unhold_frost", "unhold_bog", "unhold_armored", "unhold_frost_armored", "wild_rock_unhold", "orc_rock_unhold", "orc_bog_unhold"] },
    { Name = "古树之魂", Icon = "skills/pale_soul_schrat", Desc = "古树人盘根错节的木质铁皮覆上骨铠，寻常矢石难伤其根本。受到的远程伤害 −25%，生命值 +15。",
      Scripts = ["schrat"] },
    { Name = "梦魇之魂", Icon = "skills/pale_soul_alp", Desc = "梦魇与女巫游走于虚实之间的诡影绕身不散，让敌人的兵刃与箭矢屡屡落空。近战防御、远程防御 +7。",
      Scripts = ["alp", "hexe"] },
    { Name = "噬尸鬼之魂", Icon = "skills/pale_soul_ghoul", Desc = "噬尸鬼啖肉吞髓的贪婪本性寄生在魂火深处，每吞一具倒下的躯体便愈发饱满。击杀敌人后，恢复 20% 最大生命值。",
      Scripts = ["ghoul_high"] },
    { Name = "剑圣之魂", Icon = "skills/pale_soul_swordmaster", Desc = "一代剑术宗师千锤百炼的步法与出剑节奏刻进了骨节，举刃便抢占先机。近战技能 +7，主动值 +10。",
      Scripts = ["swordmaster", "rf_fencer", "gladiator", "executioner", "desert_devil", "assassin", "desert_stalker", "rr_bandit_blademaster", "rr_bandit_blade_dancer", "rr_bandit_duelist", "rr_nomad_dervish", "rr_nomad_desert_hawk", "rr_nomad_sand_stalker"] },
    { Name = "骑士之魂", Icon = "skills/pale_soul_knight", Desc = "重甲骑士顶着刀林箭雨冲阵的沉稳定力犹存，面对近身搏杀从容不迫。近战防御 +5，受到的近战伤害 −10%。",
      Scripts = ["knight", "hedge_knight", "rf_knight_anointed", "rf_marshal", "rf_bandit_baron"] },
    { Name = "狼王之魂", Icon = "skills/pale_soul_wolf", Desc = "狂暴兽王扑杀猎物时的凌厉迅捷融入了肢节，动若奔雷。主动值 +20，近战技能 +3。",
      Scripts = ["direwolf_high", "black_pyramid_direwolf_champion", "rf_hollenhund", "hyena_high"] },
    { Name = "上古神兽之魂", Icon = "skills/pale_soul_ancient", Desc = "上古巨兽的筋骨残意护住这具身躯，刀剑术法都难伤其根本。受到的所有伤害 −15%。",
      Scripts = ["trickster_god", "kraken"] },
    { Name = "圣殿骑士之魂", Icon = "skills/pale_soul_crusader_paladin", Desc = "圣殿骑士临死未折的守护圣印被黄铜锁链硬生生拽进了白骨胸腔。每回合首次遭受攻击时受到的总伤害 −15%，对护甲伤害 +10%。",
      Scripts = ["pale_crusader_paladin", "pale_crusader_paladin_exemplar", "pale_crusader_oathbringer", "pale_crusader_boss_grandmaster"] },
    { Name = "圣职裁决之魂", Icon = "skills/pale_soul_crusader_cleric", Desc = "往昔诵唱净世圣典的喉舌如今只能吐出冰冷死寂的回响。决心 +20；周围 3 格内的友方亡灵近战技能 +5、受到的总伤害 −5%。",
      Scripts = ["pale_crusader_priest", "pale_crusader_high_priest", "pale_crusader_boss_cardinal"] },
    { Name = "猎巫冠军之魂", Icon = "skills/pale_soul_crusader_hunter", Desc = "专司猎杀异端的鹰眼与冷血准星被永远钉进了空洞眼眶。远程技能 +10，穿甲伤害比例 +10%，攻击处于负面状态的敌人时伤害 +15%。",
      Scripts = ["pale_crusader_witch_hunter_champion", "pale_crusader_boss_chief_witch_hunter"] },
    { Name = "达库尔大祭司之魂", Icon = "skills/pale_soul_davkul_priest", Desc = "献祭万灵侍奉黑暗古神的狂热残魂，如今反沦为不朽勇士的食粮。决心 +20；本场每击杀 1 名敌人伤害 +8%（最多 4 层）；攻击造成生命伤害时，目标进行一次 −10 的士气检定。",
      Scripts = ["mod_cultist_high_priest", "mod_cultist_prophet"] },
    { Name = "哀伤之母之魂", Icon = "skills/pale_soul_banshee", Desc = "凄厉不散的怨灵尖啸锁进了这具枯骨，凡近其身者皆心神动摇。主动值 +15，决心 +15；周围 3 格内敌人决心 −10；攻击造成生命伤害或遭受近战命中时，使目标进行一次 −10 的士气检定。",
      Scripts = ["rf_banshee"] },
    { Name = "虚手暗僧之魂", Icon = "skills/pale_soul_dark_prior", Desc = "虚手教团苦修的沉静气劲与冷酷裁决融入骨髓。决心 +15，近战防御 +5；每回合开始恢复 5% 最大生命值；攻击士气低于稳定或生命值低于 50% 的敌人时，造成的伤害 +15%。",
      Scripts = ["rr_dark_prior", "rr_hand_of_mercy"] },
    { Name = "北境破铁者之魂", Icon = "skills/pale_soul_ironbreaker", Desc = "极北破铁者迎着刀锋硬扛重甲、专劈铁皮的蛮横气魄刻入骸骨。生命值 +20，疲劳值上限 +10；战斗前 2 回合受到的总伤害 −15%；近战命中时额外摧毁目标命中部位 10% 当前护甲耐久（上限 30 点）。",
      Scripts = ["rr_barbarian_ironbreaker", "barbarian_firstborn"] },
    { Name = "古墓处决者之魂", Icon = "skills/pale_soul_tomb_executioner", Desc = "焦黑古墓中执掌斩首与焦骨重刃的死灵杀意寄宿其间。爆头概率 +15%，爆头伤害 +20%；攻击生命值低于 50% 的敌人时，穿甲伤害比例 +10%、造成的伤害 +15%。",
      Scripts = ["rr_skeleton_chief", "rr_skeleton_executioner", "rr_skeleton_ancient"] },
    { Name = "飞龙骑手之魂", Icon = "skills/pale_soul_wyvern_rider", Desc = "绿皮飞龙骑手挟毒俯冲、重刃破甲的凶戾本能烙进白骨。最大生命值 +15，对护甲伤害 +15%，穿甲伤害比例 +8%；近战攻击造成生命伤害时，使目标染上 2 回合【双足飞龙剧毒】（每回合 10 点毒素伤害，主动值 −10）。",
      Scripts = ["orc_wyvern_rider", "orc_sky_raider"] },
    { Name = "狮鹫之魂", Icon = "skills/pale_soul_gryphon", Desc = "荒野狮鹫自云端扑击残血猎物时的王者威压融入骸骨。近战技能 +5，主动值 +12，决心 +10；攻击生命值低于 50% 的敌人时，造成的伤害 +15%；近战攻击造成生命伤害时，使目标进行一次 −10 的士气检定。",
      Scripts = ["wild_gryphon"] },
    { Name = "兽人萨满之魂", Icon = "skills/pale_soul_orc_shaman", Desc = "兽人部落萨满擂骨狂嗥的图腾巫火被锁入胸腔，化作催动亡者的阴寒战吼。决心 +15，每回合疲劳值恢复 +3；周围 3 格内的友方亡灵造成的伤害 +8%；攻击命中后，目标陷入【图腾咒蚀】（近战防御、远程防御 −8，造成的伤害 −10%，持续到它的下一回合结束）。",
      Scripts = ["orc_shaman"] },
    { Name = "猎空蝠骑之魂", Icon = "skills/pale_soul_sky_hunter", Desc = "暗洞猎空蝠骑在幽夜高空追网猎杀的狡诈凶性刻入枯骨。不受夜间视野与命中惩罚影响，视野 +1，远程防御 +6，造成临时伤所需的伤害阈值 −25%；攻击处于腾空、被网住或定身、或已带有临时伤的敌人时，命中率 +10、造成的伤害 +15%。",
      Scripts = ["goblin_sky_hunter"] },
    { Name = "巨鹰之魂", Icon = "skills/pale_soul_eagle", Desc = "荒野巨鹰盘旋高天、俯冲撕扯猎物防线的锐利本能凝入躯壳。视野 +2，主动值 +15，近战防御 +5；处于更高地势或攻击腾空目标时，造成的伤害 +10%；攻击命中后，目标陷入【鹰爪失衡】（近战技能 −10，远程防御 −10，主动值 −15，持续到它的下一回合结束）。",
      Scripts = ["wild_eagle", "frost_eagle", "southern_eagle_archer"] },
    { Name = "地精王庭之魂", Icon = "skills/pale_soul_goblin_court", Desc = "主动值 +12，近战防御、远程防御各 +5。森林与沼泽额外移动消耗减半。攻击已经中毒的目标时伤害 +12%。命中单个敌人后有 40% 概率施加 2 回合王庭麻痹毒，使行动点数 −1、主动值 −10，对亡灵和毒免疫者无效。",
      Scripts = ["goblin_king_boss", "goblin_marshal_boss", "wild_giant_spider"] },
    { Name = "暗洞大萨满之魂", Icon = "skills/pale_soul_arch_shaman", Desc = "免受夜间视野与命中惩罚，决心 +15，远程防御 +6。每场战斗首次命中敌人或被近战命中时，令对方及相邻的非亡灵敌人受虫群缠扰 1 回合。攻击处于负面状态的敌人时，穿甲伤害比例 +10%。",
      Scripts = ["goblin_arch_shaman_boss"] },
    { Name = "皇家狮鹫骑手之魂", Icon = "skills/pale_soul_royal_gryphon", Desc = "最大生命值 +20，疲劳值上限 +10。骑乘时冲撞伤害 +15%，坐骑承受伤害 −10%。步战时受到的近战伤害 −10%，对护甲伤害 +10%。每次直接击杀使坐骑恢复 10 点疲劳值，步战时改为自身恢复。",
      Scripts = ["noble_citadel_marshal_boss", "noble_gryphon_knight"] },
    { Name = "皇家飞马骑手之魂", Icon = "skills/pale_soul_royal_pegasus", Desc = "主动值 +15，近战技能、近战防御各 +5。每主动前进 2 格，本回合下次攻击伤害 +10%（至多 +20%），骑手该次攻击疲劳值 −20%。对踉跄或士气低于稳定的敌人命中 +8。",
      Scripts = ["noble_aerie_commander_boss", "noble_pegasus_knight"] },
    { Name = "沙海鎏金之魂", Icon = "skills/pale_soul_southern_gold", Desc = "主动值 +15，远程技能 +8，近战防御 +5。在沙地和崎岖地形无额外移动消耗。攻击受巨鹰标记、中毒、燃烧或鹰爪失衡的敌人时伤害 +15%。每战首次直接击杀恢复 2 点行动点数。",
      Scripts = ["southern_vizier_general_boss", "southern_golden_eagle_captain_boss"] },
    { Name="猛犸王之魂", Icon="skills/pale_soul_mammoth_king", Desc="最大生命值 +25，疲劳值上限 +15，实体质量 +40。免疫中小型和大型击退。直接击退或冲撞命中追加 15% 冰霜穿透伤害并施加一回合寒霜失衡。", Scripts=["barbarian_khan_boss"] },
    { Name="绿皮大酋长之魂", Icon="skills/pale_soul_orc_chief", Desc="最大生命值 +20，疲劳值上限 +15，护甲伤害 +15%。攻击破甲或流血目标时伤害 +15%，技能疲劳降低 15%。", Scripts=["orc_bloodfang_boss","orc_mirefang_boss","orc_skullsplitter_boss"] },
    { Name="征服者之魂", Icon="skills/pale_soul_conqueror", Desc="决心 +20，物理抗性 +10%。命中时追加 12% 死灵穿透伤害。每战首次生命降至 35% 以下时，对两格内敌人造成 20–30 点死灵伤害和致盲。", Scripts=[] }
];

S.scriptBase <- function( _script )
{
    if (_script == null)
        return "";
    local cut = 0;
    local at = _script.find("/");
    while (at != null)
    {
        cut = at + 1;
        at = _script.find("/", cut);
    }
    return _script.slice(cut);
};

S.isAscended <- function()
{
    return this.get("Ascended") == 1;
};

S.devourCap <- function( _pet )
{
    return 3 + (this.isAscended() && this.oath() == this.Oath.Champion ? 1 : 0);
};

S.markThreshold <- function()
{
    return (this.isAscended() && this.oath() == this.Oath.Champion ? 50 : 25) + (this.followerLevel("wight_captain") >= 3 ? 5 : 0);
};

S.isCoffin <- function( _item )
{
    if (!::BGP.NecroPet.isOwnItem(_item))
        return false;
    return ::BGP.NecroPet.TypeDefs[_item.getType()].Category == "undead";
};

S.petID <- function( _item )
{
    if (_item.m.PaleID == 0)
    {
        _item.m.PaleID = this.get("NextPetID") + 1;
        this.set("NextPetID", _item.m.PaleID);
    }
    return _item.m.PaleID;
};

S.petKey <- function( _id, _key )
{
    return "Pet." + _id + "." + _key;
};

S.petGet <- function( _item, _key )
{
    return this.get(this.petKey(_item.m.PaleID, _key));
};

S.petSet <- function( _item, _key, _value )
{
    this.set(this.petKey(this.petID(_item), _key), _value);
};

S.mainPet <- function()
{
    local chief = this.chief();
    if (chief == null)
        return null;
    local item = chief.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
    return this.isCoffin(item) ? item : null;
};

S.reservePet <- function()
{
    local id = this.get("ReservePetID");
    if (id == 0)
        return null;
    foreach (item in ::World.Assets.getStash().getItems())
        if (this.isCoffin(item) && item.m.PaleID == id)
            return item;
    return null;
};

S.isDeployed <- function( _pet, _actor = null )
{
    if (_pet == null)
        return false;
    local entity = _pet.m.Entity;
    return entity != null && !::MSU.isNull(entity) && entity.isAlive() && !entity.isDying() && entity.isPlacedOnMap()
        && (_actor == null || entity.getID() == _actor.getID());
};

S.makeGuard <- function( _starting )
{
    // 开局与新唤的荒坟守卫统一采用古代辅兵（skeleton_light）模板与基础属性
    local type = ::BGP.NecroPet.getTypeForScript("scripts/entity/tactical/enemies/skeleton_light", true);
    local pet = ::new(this.ItemDir + "accessory/wardog_item");
    pet.setType(type);
    pet.m.Name = _starting ? "残破的荒坟守卫" : "荒坟守卫";
    try
    {
        local aux = ::Const.Tactical.Actor.SkeletonLight;
        local a = pet.m.Attributes;
        a.Hitpoints = aux.Hitpoints;
        a.Stamina = 100;
        a.Bravery = aux.Bravery;
        a.Initiative = aux.Initiative;
        a.MeleeSkill = aux.MeleeSkill;
        a.RangedSkill = aux.RangedSkill;
        a.MeleeDefense = aux.MeleeDefense;
        a.RangedDefense = aux.RangedDefense;
    }
    catch (e)
    {
    }
    pet.m.BGP_Gear = _starting
        ? "S:scripts/items/weapons/ancient/ancient_spear;S:scripts/items/shields/ancient/auxiliary_shield;S:scripts/items/armor/ancient/ancient_ripped_cloth;S:scripts/items/helmets/ancient/ancient_household_helmet"
        : "S:scripts/items/weapons/militia_spear;S:scripts/items/shields/wooden_shield";
    if (_starting)
        pet.m.Wounds = 25;
    this.petID(pet);
    this.petSet(pet, "AuxBase", 1);
    if (_starting)
        this.set("StarterID", pet.m.PaleID);
    pet.updateCompanion();
    return pet;
};

S.isElite <- function( _actor )
{
    local script = ::IO.scriptFilenameByHash(_actor.ClassNameHash);
    if (script == null || !this.isTameEliteScript(script))
        return false;
    return _actor.getFlags().has("undead");
};

S.isTameEliteScript <- function( _script )
{
    return _script.find("skeleton_heavy_elite") != null || _script.find("skeleton_medium_elite") != null
        || _script.find("zombie_hero") != null || _script.find("zombie_knight") != null
        || _script.find("vampire") != null || _script.find("black_pyramid_mummy") != null
        || _script.find("bp_mummy_champion") != null;
};

S.soulSpecies <- function( _script )
{
    if (_script == null)
        return 0;
    local fileName = this.scriptBase(_script);
    foreach (i, soul in this.Souls)
        if (soul != null && soul.Scripts.find(fileName) != null)
            return i;
    // 其他模组的同类精锐
    if (fileName.find("vampire") != null)
        return 3;
    if (fileName.find("zombie_hero") != null || fileName.find("zombie_knight") != null)
        return 2;
    if (fileName.find("skeleton_heavy_elite") != null || fileName.find("skeleton_medium_elite") != null)
        return 1;
    return 0;
};

S.canMarkWithoutLowHP <- function( _actor )
{
    if (_actor == null)
        return false;
    local maxHp = _actor.getHitpointsMax();
    return maxHp > 0 && maxHp * this.markThreshold() < 100;
};

S.chainClass <- function(a)
{
    if (a==null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap()) return null;
    local chief=this.chief(), flags=a.getFlags(), route=this.oath();
    if (chief==null || a.isAlliedWith(chief) || a.isPlayerControlled() || this.Mounts.isArenaMode()) return null;
    if ("FH" in this && "inContest" in this.FH && this.FH.inContest()) return null;
    foreach(k in ["FH_PatrolBoss","FH_NoSoul","FH_NoCredit","FH_DuelMirror","FH_Defector","FH_Summoned","FH_StoryCopy",
        "PaleTemporary","PaleSoulConsumed","PaleRaised","PaleSummoned","PaleFormationSummon","PaleAggressiveSummon","bgp_necro_minion"])
        if (flags.has(k) && flags.get(k)!=false) return null;
    if (route==this.Oath.Champion) return this.soulSpeciesOfActor(a)>0 ? "champion" : null;
    if (route!=this.Oath.Scourge || !flags.has("undead") || ::AC.Claims.protectedTarget(a) || flags.has("PaleNoResurrection")) return null;
    return this.soulClassOfScript(::IO.scriptFilenameByHash(a.ClassNameHash));
};

S.canMarkEnemy <- function( _actor )
{
    return this.chainClass(_actor)!=null && (this.canMarkWithoutLowHP(_actor)
        || _actor.getHitpoints()*100 <= _actor.getHitpointsMax()*this.markThreshold());
};

S.canMarkSoul <- function()
{
    if (this.Battle==null || this.Battle.Mark!=null || this.Battle.SoulUsed || this.Mounts.isArenaMode()) return false;
    return this.oath()==this.Oath.Scourge || (this.oath()==this.Oath.Champion && this.mainPet()!=null && this.get("PendingSoul")==0);
};

S.markSoul <- function( _target )
{
    if (!this.canMarkSoul() || !this.canMarkEnemy(_target)) return false;
    local scourge=this.oath()==this.Oath.Scourge;
    local kind=scourge?0:this.soulSpeciesOfActor(_target);
    local recruit=scourge?this.snapshotSoulbound(_target,this.chainClass(_target)):null;
    local weapon = _target.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    local named = null;
    local restricted=false;
    if (weapon!=null) try { restricted=weapon.m.NoSoulInheritClone==true; } catch (e) {}
    if (weapon != null && !restricted && weapon.isItemType(::Const.Items.ItemType.Named | ::Const.Items.ItemType.Weapon)
        && weapon.isItemType(::Const.Items.ItemType.Named))
    {
        named = { Script = ::IO.scriptFilenameByHash(weapon.ClassNameHash), Name = weapon.getName(), Fields = {} };
        foreach (key in this.WeaponFields)
        {
            try
            {
                local val = weapon.m[key];
                if (val != null)
                    named.Fields[key] <- val;
            }
            catch (e) {}
        }
    }
    this.Battle.Mark = {
        Target = _target.getID(), Name = _target.getName(), Species = kind,
        PetID = scourge ? 0 : this.petID(this.mainPet()), Named = scourge ? null : named,
        Recruit = recruit, Captured = false,
        Champion = _target.getSkills().hasSkill("racial.champion") || _target.getFlags().get("PaleLegendaryChampion") == true
    };
    this.Battle.SoulUsed = true;
    _target.getFlags().set("FH_SoulMark",true);
    _target.getSkills().add(::new("scripts/skills/effects/pale_bound_soul_effect"));
    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_target) + "已被黄铜缚魂锁链牢牢锚定。");
    return true;
};

S.saveSoul <- function( _mark )
{
    this.set("PendingSoul", _mark.PetID);
    this.set("SoulNotice",1);
    this.set("SoulName", _mark.Name);
    this.set("SoulSpecies", _mark.Species);
    this.set("SoulChampion", _mark.Champion ? 1 : 0);
    this.set("Soul.Weapon", _mark.Named == null ? "" : _mark.Named.Script);
    if (_mark.Named != null)
    {
        this.set("Soul.WeaponName", _mark.Named.Name);
        foreach (key in this.WeaponFields)
        {
            this.set("Soul.WeaponSet." + key, key in _mark.Named.Fields ? 1 : 0);
            if (key in _mark.Named.Fields)
                this.set("Soul.Weapon." + key, _mark.Named.Fields[key]);
        }
    }
};

S.canUseSoul <- function()
{
    local pet = this.mainPet();
    return pet != null && this.get("PendingSoul") > 0 && pet.m.PaleID == this.get("PendingSoul") && this.countItems("misc.pale_chain") > 0;
};

S.canDevour <- function( _pet )
{
    local species = this.get("SoulSpecies");
    return species > 0 && species < this.Souls.len() && this.petGet(_pet, "Devours") < this.devourCap(_pet)
        && this.petGet(_pet, "Species." + species) == 0;
};

// 1.7.5 承誓能继承的内容：冠军加成（冠军还没有时）和具名武器；都没有时不显示承誓选项，也不消耗锁链
S.inheritParts <- function( _pet )
{
    local parts = [];
    if (this.get("SoulChampion") != 0 && this.petGet(_pet, "ChampionRacial") == 0)
        parts.push("冠军加成");
    local script = ::World.Flags.get("Pale.Soul.Weapon");
    if (typeof script == "string" && script.len() > 0)
    {
        local text = "名器【" + ::World.Flags.get("Pale.Soul.WeaponName") + "】";
        local old = ::World.Flags.get("Pale." + this.petKey(_pet.m.PaleID, "WeaponName"));
        if (typeof old == "string" && old.len() > 0)
            text += "（替换现有的【" + old + "】）";
        parts.push(text);
    }
    return parts;
};

S.resolveSoul <- function( _choice )
{
    if (!this.canUseSoul())
        return false;
    if (_choice == "inherit" && this.inheritParts(this.mainPet()).len() == 0)
        return false;
    local pet = this.mainPet();
    if (_choice == "soul" && !this.canDevour(pet))
        return false;
    if (_choice == "body")
    {
        local gain = this.isAscended() && this.oath() == this.Oath.Champion ? 2 : 1;
        this.raiseRandomAttributes(pet.m.Attributes, 4, gain);
    }
    else if (_choice == "soul")
    {
        local species = this.get("SoulSpecies");
        this.petSet(pet, "Species." + species, 1);
        this.petSet(pet, "Devours", this.petGet(pet, "Devours") + 1);
    }
    else if (_choice == "inherit")
    {
        this.petSet(pet, "Inherited", 1);
        if (this.get("SoulChampion") != 0)
            this.petSet(pet, "ChampionRacial", 1);
        local script = ::World.Flags.get("Pale.Soul.Weapon");
        if (typeof script == "string" && script.len() > 0)
        {
            this.petSet(pet, "Weapon", script);
            this.petSet(pet, "WeaponName", ::World.Flags.get("Pale.Soul.WeaponName"));
            foreach (key in this.WeaponFields)
            {
                this.petSet(pet, "WeaponSet." + key, this.get("Soul.WeaponSet." + key));
                if (this.get("Soul.WeaponSet." + key) != 0)
                    this.petSet(pet, "Weapon." + key, ::World.Flags.get("Pale.Soul.Weapon." + key));
            }
        }
    }
    else
    {
        return false;
    }
    this.removeMaterial("chain");
    this.set("SoulInfusions", this.get("SoulInfusions") + 1);
    this.set("PendingSoul", 0);
    pet.updateCompanion();
    return true;
};

S.applyPetProgress <- function( _pet, _entity )
{
    if (_pet.m.PaleID == 0)
        return;
    local id = _pet.m.PaleID;
    local flags = ::World.Flags;
    local prefix = "Pale." + this.petKey(id, "");
    local weaponPath = flags.get(prefix + "Weapon");
    if (typeof weaponPath == "string" && weaponPath.len() > 0)
    {
        local weapon = ::new(weaponPath);
        weapon.m.PaleReplica <- true;
        // Re-apply desecrated state for fused Crusader weapons so undead Champions can equip them and gain the +20% vs Crusader bonus.
        if (("desecrateCrusaderItem" in this)
            && (flags.getAsInt(prefix + "WeaponDesecrated") != 0 || ("isConsecratedItem" in this && this.isConsecratedItem(weapon))))
            this.desecrateCrusaderItem(weapon);
        // Restore visual variant and refresh icons/sprites before applying saved stats.
        if (flags.getAsInt(prefix + "WeaponSet.Variant") != 0)
        {
            weapon.m.Variant = flags.getAsInt(prefix + "Weapon.Variant");
            try { weapon.updateVariant(); } catch (e) {}
        }
        weapon.m.Name = flags.get(prefix + "WeaponName");
        foreach (key in this.WeaponFields)
        {
            if (key == "Variant")
                continue;
            if (flags.getAsInt(prefix + "WeaponSet." + key) == 0)
            {
                // Stabilize legacy saves where DirectDamageAdd was not stored yet so randomizeValues() does not fluctuate across battles.
                if (key == "DirectDamageAdd")
                {
                    local baseAdd = null;
                    try
                    {
                        if (weapon.m.NISDirectDamageAddOrig != null)
                            baseAdd = weapon.m.NISDirectDamageAddOrig;
                    }
                    catch (e) {}
                    if (baseAdd == null)
                    {
                        try
                        {
                            local bs = weapon.m.BaseItemScript;
                            if (bs != null && bs != "")
                                baseAdd = ::new(bs).m.DirectDamageAdd;
                        }
                        catch (e) {}
                    }
                    try { weapon.m.DirectDamageAdd = baseAdd != null ? baseAdd : 0.0; } catch (e) {}
                }
                continue;
            }
            local datum = null;
            if (key == "DirectDamageMult" || key == "DirectDamageAdd" || key == "ArmorDamageMult" || key == "ConditionMax")
                datum = flags.getAsFloat(prefix + "Weapon." + key);
            else
                datum = flags.getAsInt(prefix + "Weapon." + key);
            weapon.m[key] = datum;
        }
        weapon.setCondition(weapon.getConditionMax());
        try
        {
            if (weapon.m.AmmoMax > 0)
                weapon.m.Ammo = weapon.m.AmmoMax;
        }
        catch (e) {}
        weapon.m.IsDroppedAsLoot = false;
        local items = _entity.getItems();
        local old = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local shield = items.getItemAtSlot(::Const.ItemSlot.Offhand);
        local is2H = weapon.isItemType(::Const.Items.ItemType.TwoHanded);
        local M = ("Mounts" in this) ? this.Mounts : null;
        local oldIsLance = (old != null && M != null && ("isLance" in M) && M.isLance(old));
        local newIsLance = (M != null && ("isLance" in M) && M.isLance(weapon));
        if (old != null)
            items.unequip(old);
        if (shield != null && is2H)
            items.unequip(shield);
        items.equip(weapon);
        // Preserve a coffin-granted Lance in Bag when a 1H non-lance Named Weapon overlays Mainhand
        // (mounts_coffins.nut swaps Lance back to Mainhand whenever the Lich King deploys mounted).
        if (oldIsLance && !is2H && !newIsLance)
        {
            if (!items.hasEmptySlot(::Const.ItemSlot.Bag))
            {
                local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
                foreach (bit in bag)
                {
                    if (bit != null && bit != -1 && bit.isItemType(::Const.Items.ItemType.MeleeWeapon) && !bit.isItemType(::Const.Items.ItemType.Named))
                    {
                        items.removeFromBag(bit);
                        break;
                    }
                }
            }
            if (items.hasEmptySlot(::Const.ItemSlot.Bag))
            {
                old.m.IsDroppedAsLoot = false;
                items.addToBag(old);
            }
        }
    }

    local skills = _entity.getSkills();
    local maxBefore = _entity.getHitpointsMax();
    if (this.petGet(_pet, "ChampionRacial") != 0 && skills.hasSkill("trait.hsc_tarnished_champion"))
        skills.removeByID("trait.hsc_tarnished_champion");
    if (this.petGet(_pet, "ChampionRacial") != 0 && !skills.hasSkill("racial.champion"))
    {
        local champ = ::new(this.SkillDir + "racial/champion_racial");
        champ.m.IsPaleOathChampion = true;
        skills.add(champ);
    }
    for (local species = 1; species < this.Souls.len(); ++species)
    {
        if (this.petGet(_pet, "Species." + species) == 0)
            continue;
        local trait = ::new(this.SkillDir + "effects/pale_pet_trait");
        trait.configure(species);
        skills.add(trait);
    }
    if (this.petGet(_pet, "Mastery") != 0)
    {
        local weapon = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        local mastery = weapon == null ? null : ::BGP.NecroPet.getMasteryFor(weapon);
        if (mastery != null)
        {
            local skill = ::new(mastery);
            if (!skills.hasSkill(skill.getID()))
                skills.add(skill);
        }
    }
    skills.update();
    local gain = _entity.getHitpointsMax() - maxBefore;
    if (gain > 0)
        _entity.setHitpoints(::Math.min(_entity.getHitpointsMax(), _entity.getHitpoints() + gain));
};

// 古代魂玉的冠军用途
// 1.6.32 尸妖王的基础属性改为固定值；守卫起步是死灵宠物的通用基础值（necro_ac_library.nut），
// 晋升时补上两者之差，之前的成长与淬骨保留
S.GuardBaseStats <- { Hitpoints = 60, Bravery = 50, Initiative = 80, MeleeSkill = 55, MeleeDefense = 5 };
S.LichStats <- { Hitpoints = 150, Bravery = 150, Initiative = 150, MeleeSkill = 80, MeleeDefense = 20 };
// 1.6.31 及以前的晋升加成，旧存档补差时扣掉
S.OldLichBonus <- { Hitpoints = 15, Bravery = 10, Initiative = 0, MeleeSkill = 5, MeleeDefense = 5 };

S.getGuardStartStats <- function( _pet )
{
    if (_pet != null && this.petGet(_pet, "AuxBase") != 0)
    {
        try
        {
            local aux = ::Const.Tactical.Actor.SkeletonLight;
            return {
                Hitpoints = aux.Hitpoints,
                Bravery = aux.Bravery,
                Initiative = aux.Initiative,
                MeleeSkill = aux.MeleeSkill,
                MeleeDefense = aux.MeleeDefense,
                RangedDefense = aux.RangedDefense
            };
        }
        catch (e)
        {
        }
    }
    return this.GuardBaseStats;
};

// Replace a coffin pet's recorded Mainhand weapon in BGP_Gear; optionally demote its previous 1H melee weapon to Bag.
S.setCoffinWeapons <- function( _pet, _mainhandScript, _demoteOldToBag = false, _fallbackBagScript = null )
{
    if (_pet == null || typeof _mainhandScript != "string" || _mainhandScript == "")
        return false;
    local raw = null;
    try { raw = _pet.m.BGP_Gear; } catch (e) { raw = null; }

    local otherEquipped = [];
    local bagScripts = [];
    local oldMainhand = null;
    if (typeof raw == "string" && raw != "")
    {
        foreach (entry in ::split(raw, ";"))
        {
            if (entry.len() < 3)
                continue;
            local kind = entry.slice(0, 2);
            local script = entry.slice(2);
            if (kind == "B:")
            {
                if (bagScripts.find(script) == null)
                    bagScripts.push(script);
                continue;
            }
            if (kind != "S:")
                continue;
            local isMain = false;
            local it = null;
            try { it = ::new(script); } catch (eNew) { it = null; }
            if (it != null)
            {
                try { isMain = it.getSlotType() == ::Const.ItemSlot.Mainhand; } catch (eSt) { isMain = false; }
            }
            else if (script.find("scripts/items/weapons/") == 0)
            {
                isMain = true;
            }
            if (isMain)
            {
                if (oldMainhand == null)
                    oldMainhand = script;
            }
            else
            {
                otherEquipped.push(entry);
            }
        }
    }

    // 没有装备记录的守卫原本在放出时随机配装；这里一写记录就不再随机，所以补上尸妖王的标准盾甲，免得只剩一把武器
    if (oldMainhand == null && otherEquipped.len() == 0 && bagScripts.len() == 0)
        otherEquipped = ["S:scripts/items/shields/ancient/coffin_shield", "S:scripts/items/armor/ancient/ancient_double_layer_mail", "S:scripts/items/helmets/ancient/ancient_legionary_helmet"];

    if (_demoteOldToBag)
    {
        local bagCandidate = null;
        if (oldMainhand != null && oldMainhand != _mainhandScript)
        {
            local okBackup = true;
            local oldIt = null;
            try { oldIt = ::new(oldMainhand); } catch (eOld) { oldIt = null; }
            if (oldIt != null)
            {
                try
                {
                    local isMelee = oldIt.isItemType(::Const.Items.ItemType.MeleeWeapon);
                    local is2H = oldIt.isItemType(::Const.Items.ItemType.TwoHanded);
                    local isLance = ("Mounts" in this) && ("isLance" in this.Mounts) && this.Mounts.isLance(oldIt);
                    okBackup = isMelee && !is2H && !isLance;
                }
                catch (eChk) { okBackup = true; }
            }
            else if (oldMainhand.find("pale_") != null && oldMainhand.find("_lance") != null)
            {
                okBackup = false;
            }
            if (okBackup)
                bagCandidate = oldMainhand;
        }
        if (bagCandidate == null && typeof _fallbackBagScript == "string" && _fallbackBagScript != "" && _fallbackBagScript != _mainhandScript)
            bagCandidate = _fallbackBagScript;
        if (bagCandidate != null && bagScripts.find(bagCandidate) == null)
            bagScripts.push(bagCandidate);
    }

    // Never keep duplicate copies of the newly equipped Mainhand script inside Bag.
    local parts = ["S:" + _mainhandScript];
    foreach (e in otherEquipped)
        parts.push(e);
    foreach (bs in bagScripts)
        if (bs != _mainhandScript)
            parts.push("B:" + bs);

    local out = "";
    foreach (i, p in parts)
        out += (i == 0 ? "" : ";") + p;
    try { _pet.m.BGP_Gear = out; }
    catch (eSet) { _pet.m.BGP_Gear <- out; }
    return true;
};

S.promoteGuard <- function( _pet )
{
    local startStats = this.getGuardStartStats(_pet);
    local isAux = this.petGet(_pet, "AuxBase") != 0;
    this.petSet(_pet, "Promoted", 1);
    this.petSet(_pet, "LichV2", 1);
    this.petSet(_pet, "LichV3", 1);
    local medType = ::BGP.NecroPet.getTypeForScript("scripts/entity/tactical/enemies/skeleton_medium", true);
    if (medType != null && _pet.getType() != medType)
    {
        local savedAttrs = clone _pet.m.Attributes;
        local savedName = _pet.m.Name;
        local savedLevel = _pet.m.Level;
        local savedXP = _pet.m.XP;
        local savedWounds = _pet.m.Wounds;
        local savedQuirks = clone _pet.m.Quirks;
        local savedGear = _pet.m.BGP_Gear;
        _pet.setType(medType);
        _pet.m.Attributes = savedAttrs;
        _pet.m.Name = savedName;
        _pet.m.Level = savedLevel;
        _pet.m.XP = savedXP;
        _pet.m.Wounds = savedWounds;
        _pet.m.Quirks = savedQuirks;
        _pet.m.BGP_Gear = savedGear;
    }
    // Both Champion and Scourge routes automatically upgrade Barrow Guard's weapon to a T3 1H spear (Fighting Spear) on promotion.
    if (isAux && (_pet.m.BGP_Gear == null || _pet.m.BGP_Gear.find("ancient_ripped_cloth") != null || _pet.m.BGP_Gear.find("wooden_shield") != null))
    {
        _pet.m.BGP_Gear = "S:scripts/items/weapons/fighting_spear;S:scripts/items/shields/ancient/coffin_shield;S:scripts/items/armor/ancient/ancient_double_layer_mail;S:scripts/items/helmets/ancient/ancient_legionary_helmet";
    }
    else
    {
        this.setCoffinWeapons(_pet, "scripts/items/weapons/fighting_spear", false, null);
    }
    _pet.m.Name = "尸妖王";
    foreach (key, value in this.LichStats)
        _pet.m.Attributes[key] += value - startStats[key];
    if (isAux && "RangedDefense" in startStats && _pet.m.Attributes.RangedDefense < 5)
        _pet.m.Attributes.RangedDefense += 5 - startStats.RangedDefense;
    _pet.updateCompanion();
};

// 旧存档里已晋升的尸妖王补到新属性，只执行一次（含 LichV3 基础近战防御 30 -> 20 与玉髓重铸 V2 迁移）
S.upgradeLich <- function( _pet )
{
    if (_pet == null || _pet.m.PaleID == 0)
        return;
    if ("migrateBreakthrough" in this)
        this.migrateBreakthrough(_pet);
    if (this.petGet(_pet, "Promoted") == 0)
        return;
    local changed = false;
    if (this.petGet(_pet, "LichV2") == 0)
    {
        this.petSet(_pet, "LichV2", 1);
        this.petSet(_pet, "LichV3", 1);
        foreach (key, value in this.LichStats)
            _pet.m.Attributes[key] += value - this.GuardBaseStats[key] - this.OldLichBonus[key];
        changed = true;
    }
    else if (this.petGet(_pet, "LichV3") == 0)
    {
        this.petSet(_pet, "LichV3", 1);
        _pet.m.Attributes.MeleeDefense -= 10;
        changed = true;
    }
    if (changed)
        _pet.updateCompanion();
};

S.isLich <- function( _pet )
{
    return _pet != null && _pet.m.PaleID != 0 && this.petGet(_pet, "Promoted") != 0;
};

S.AttributeNames <- { Hitpoints = "生命值", Stamina = "疲劳值上限", Bravery = "决心", Initiative = "主动值",
    MeleeSkill = "近战技能", RangedSkill = "远程技能", MeleeDefense = "近战防御", RangedDefense = "远程防御" };

// 从 8 项属性里随机抽 _count 项各加 _gain，返回抽中的属性名（中文，顿号分隔）
S.raiseRandomAttributes <- function( _target, _count, _gain )
{
    local keys = clone this.Attributes;
    local names = [];
    for (local i = 0; i < _count && keys.len() > 0; ++i)
    {
        local key = keys.remove(::Math.rand(0, keys.len() - 1));
        _target[key] += _gain;
        names.push(this.AttributeNames[key]);
    }
    local text = "";
    foreach (i, name in names)
        text += (i == 0 ? "" : "、") + name;
    return text;
};

// Rebalance Pale Sovereign oath-inherited champion_racial for our main pet only (enemy wild champions remain Reforged vanilla).
// Base HP mult 1.35 -> 1.15, base Def mult 1.25 -> 1.15, preserving Reforged two-tier squared scaling (1.15 vs 1.15 * 1.15 = 1.3225).
S.Mod.hook("scripts/skills/racial/champion_racial", function(q)
{
    q.m.IsPaleOathChampion <- false;

    q.isPaleHighDef <- function()
    {
        local b = this.getContainer().getActor().getBaseProperties();
        return b.MeleeDefense >= 20 || b.RangedDefense >= 20 || (b.MeleeDefense >= 15 && b.RangedDefense >= 15);
    };

    if ("getDefenseMultiplier" in q)
    {
        q.getDefenseMultiplier = @(__original) function()
        {
            if (!this.m.IsPaleOathChampion)
                return __original();
            return this.isPaleHighDef() ? (1.15 * 1.15) : 1.15;
        };
    }
    else
    {
        q.getDefenseMultiplier <- function()
        {
            if (!this.m.IsPaleOathChampion)
                return this.isPaleHighDef() ? (1.25 * 1.25) : 1.25;
            return this.isPaleHighDef() ? (1.15 * 1.15) : 1.15;
        };
    }

    if ("getHitpointMult" in q)
    {
        q.getHitpointMult = @(__original) function()
        {
            if (!this.m.IsPaleOathChampion)
                return __original();
            return this.isPaleHighDef() ? 1.15 : (1.15 * 1.15);
        };
    }
    else
    {
        q.getHitpointMult <- function()
        {
            if (!this.m.IsPaleOathChampion)
                return this.isPaleHighDef() ? 1.35 : (1.35 * 1.35);
            return this.isPaleHighDef() ? 1.15 : (1.15 * 1.15);
        };
    }

    q.onUpdate = @(__original) function( _properties )
    {
        if (!this.m.IsPaleOathChampion)
            return __original(_properties);
        local hpBefore = _properties.HitpointsMult;
        local mdBefore = _properties.MeleeDefenseMult;
        local rdBefore = _properties.RangedDefenseMult;
        __original(_properties);
        local defMult = this.getDefenseMultiplier();
        local hpMult = this.getHitpointMult();
        _properties.HitpointsMult = hpBefore * hpMult;
        _properties.MeleeDefenseMult = mdBefore * defMult;
        _properties.RangedDefenseMult = rdBefore * defMult;
    };

    if ("getTooltip" in q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (!this.m.IsPaleOathChampion)
                return ret;
            // Avoid 32-bit SQFloat Math.floor((1.15 - 1.0) * 100) == 14 truncation in Reforged tooltip rows 13..15.
            local defPct = ::Math.round((this.getDefenseMultiplier() - 1.0) * 100);
            local hpPct = ::Math.round((this.getHitpointMult() - 1.0) * 100);
            local hasRf = ("Reforged" in ::getroottable()) && ("MSU" in ::getroottable());
            foreach (row in ret)
            {
                if (!("id" in row))
                    continue;
                if (row.id == 13)
                    row.text = hasRf ? ::Reforged.Mod.Tooltips.parseString(::MSU.Text.colorPositive("[近战防御|Concept.MeleeDefense]提高" + defPct + "%")) : ("近战防御提高" + defPct + "%");
                else if (row.id == 14)
                    row.text = hasRf ? ::Reforged.Mod.Tooltips.parseString(::MSU.Text.colorPositive("[远程防御|Concept.RangeDefense]提高" + defPct + "%")) : ("远程防御提高" + defPct + "%");
                else if (row.id == 15)
                    row.text = hasRf ? ::Reforged.Mod.Tooltips.parseString(::MSU.Text.colorPositive("[生命值|Concept.Hitpoints]上限提高" + hpPct + "%")) : ("生命值上限提高" + hpPct + "%");
            }
            return ret;
        };
    }
});
