// A release filter, never a grant list. Only actions already present on this species survive.
// Match IDs to cover both vanilla skills and the companion-specific scripts that replace them.
local bySpecies = {}, controlled = {};
local function allow( names, actions )
{
    foreach (name in ::split(names, " "))
    {
        if (!(name in bySpecies)) bySpecies[name] <- {};
        foreach (action in ::split(actions, " "))
        {
            local id = action.find(".") == null ? "actives." + action : action;
            bySpecies[name][id] <- true;
            controlled[id] <- true;
        }
    }
}

allow("alp", "sleep alp_teleport nightmare");
allow("ghoul ghoul_medium ghoul_high nacho", "ghoul_claws gruesome_feast swallow_whole effects.gruesome_feast");
allow("hyena hyena_high hyena_frenzied", "hyena_bite");
allow("noodle lindwurm", "gorge");
allow("noodle_tail lindwurm_tail", "tail_slam tail_slam_big tail_slam_split tail_slam_zoc move_tail");
allow("schrat", "grow_shield uproot uproot_zoc");
allow("serpent snake", "serpent_bite serpent_hook");
allow("spider", "spider_bite web");
allow("wardog", "wardog_bite");
allow("warhound", "warhound_bite");
allow("direwolf direwolf_high direwolf_frenzied bp_direwolf_champion", "werewolf_bite");
allow("wolf warwolf goblin_wolfrider", "wolf_bite");
allow("rf_hollenhund", "rf_ethereal_bite effects.rf_ethereal_shroud");
allow("unhold unhold_armored unhold_bog unhold_frost unhold_frost_armored orc_bog_unhold", "sweep sweep_zoc fling_back unstoppable_charge");
allow("orc_bog_unhold", "bog_unhold_mire_slam");
// The hidden ZoC counter is the only generic Unhold attack these bodies need.
allow("wild_tundra_mammoth barbarian_tundra_mammoth", "sweep_zoc mammoth_wild_charge mammoth_wild_sweep mammoth_stomp");
allow("wild_rock_unhold orc_rock_unhold", "sweep_zoc rock_unhold_smash rock_unhold_shoulder_ram rock_unhold_quake");

allow("wild_giant_spider", "pale_giant_spider_bite pale_giant_spider_web");
allow("orc_shaman", "orc_shaman_ere_we_go orc_shaman_skull_crack orc_shaman_totem_gaze");
allow("orc_young orc_berserker orc_warrior orc_warlord", "charge orc_charge");
allow("orc_warlord", "orc_warcry warcry");
allow("orc_scar_snatcher", "orc_scar_pounce");
allow("orc_bone_flayer", "orc_flayer_rend");
allow("orc_ironscar_ravager", "orc_ironscar_slam");
allow("orc_feral_boar_reaver", "orc_reaver_hook_slash");
allow("orc_crimson_chanter", "orc_scar_bloodboil orc_scar_bone_shard");
allow("goblin_shaman", "root grant_night_vision insects goblin_grunt_roots");
allow("goblin_leader", "goblin_whip");
allow("wildman_skald", "fh_skald_song");
allow("barbarian_firstborn", "fh_ancestor_chop");
allow("barbarian_wolf_marauder", "fh_wolf_howl");
allow("barbarian_frost_eagle_rider", "fh_eagle_dive");
allow("skeleton_priest", "horror miasma");
allow("necromancer rf_draugr_shaman", "raise_undead possess_undead");
allow("ghost rf_banshee ghost_knight", "ghastly_touch horrific_scream ghost_phase");
allow("vampire rf_vampire_lord", "vampire_bite rf_vampire_bite vampire_teleport darkflight");
allow("rf_vampire_lord", "rf_sanguine_curse");
allow("rf_zombie_orc_young rf_zombie_orc_warrior rf_zombie_orc_berserker rf_zombie_orc_warlord", "rf_zombie_orc_bite");
allow("zombie zombie_knight zombie_nomad zombie_player zombie_treasure_hunter zombie_yeoman rf_zombie_hero", "zombie_bite");
allow("greater_flesh_golem", "corpse_hurl_skill flurry_skill greater_flesh_golem_attack spike_skill");
allow("lesser_flesh_golem lesser_flesh_golem_unarmed", "golem_bash golem_knock_out golem_lash golem_grapple lesser_flesh_golem_attack");

allow("wild_wyvern wild_wyvern_young", "pale_wyvern_bite pale_wyvern_spit pale_wyvern_tail_sting");
allow("wild_gryphon", "pale_gryphon_beak pale_gryphon_claw");
allow("wild_eagle", "pale_eagle_peck pale_eagle_scratch pale_eagle_mark");
allow("frost_eagle", "pale_frost_peck pale_eagle_scratch pale_eagle_mark");
allow("bp_ash_vulture", "pale_vulture_bite pale_vulture_ember pale_vulture_scavenge");
allow("vampiric_bat", "pale_bat_bite pale_bat_blood_shriek");
allow("rf_draugr_frost_raven", "pale_frost_peck pale_frost_raven_cry");
allow("pale_barrow_crows", "pale_crow_peck pale_barrow_crows_blind");
allow("bp_gargoyle", "pale_gargoyle_smash pale_gargoyle_petrify");
allow("bp_flamewing_wyvern_boss", "pale_flamewing_bite pale_flamewing_breath pale_flamewing_tail");
local flyers = "wild_wyvern wild_wyvern_young wild_gryphon wild_eagle frost_eagle bp_ash_vulture vampiric_bat rf_draugr_frost_raven bp_gargoyle bp_flamewing_wyvern_boss";
allow(flyers, "pale_beast_charge");
allow(flyers + " pale_barrow_crows", "pale_take_off pale_land pale_fly_over");
allow("wild_gryphon wild_wyvern bp_flamewing_wyvern_boss", "pale_wing_buffet_takeoff");

// Enemy leader actions are never inherited, even when they expose a weapon via getItem().
foreach (id in ["actives.pale_bat_tide","actives.fh_wyvern_howl","actives.direwolf_line_breaker",
    "actives.direwolf_warcry","effects.direwolf_resolve","effects.mummy_miasma_aura","racial.champion",
    "actives.pale_fh_khan_warcry","actives.fh_scar_roar","actives.fh_blood_roar","actives.fh_skull_crush"])
    controlled[id] <- true;

::AC_PH_Compat.petSpecies <- function(actor)
{
    local name = actor.ClassName;
    foreach (prefix in ["companions_bgp_pale_", "companions_pale_", "companions_", "bgp_pet_", "bgp_undead_"])
        if (name.find(prefix) == 0) return name.slice(prefix.len());
    return name;
};

// Champion lineage remains on the item for its appearance and mount history.
// Legacy living quirks still carry the original cosmetic variant.
// Do not touch real training, injuries, or the separate oath/devour progression.
::AC_PH_Compat.isBoundPetType <- function(kind)
{
    if (kind==null) return false;
    return ("FlightBoundPetTypes" in this && kind in this.FlightBoundPetTypes)
        || ("BGP" in ::getroottable() && "NecroPet" in ::BGP && ::BGP.NecroPet.isOwnType(kind));
};

::AC_PH_Compat.stripBoundChampion <- function(item)
{
    if (item==null || ::MSU.isNull(item) || !this.isBoundPetType(item.getType())) return;
    local q=item.m.Quirks;
    if (q==null) return;
    for (local i=q.len()-1; i>=0; --i)
        if (typeof q[i]=="string" && q[i].find("scripts/companions/quirks/ac_ph_champion_")==0)
        {
            if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Pets" in ::PaleSovereign.Mounts)
                ::PaleSovereign.Mounts.Pets.setPetMetaField(item,"ch","1");
            q.remove(i);
        }
};

::AC_PH_Compat.stripEnemySkills <- function(actor)
{
    local key=this.petSpecies(actor), skills=actor.getSkills();
    local native=key in bySpecies ? bySpecies[key] : {};
    // Player-earned quirks, permanent injuries, and equipment are restored by the caller afterwards.
    skills.removeByType(::Const.SkillType.Perk);
    foreach (s in clone skills.m.Skills)
    {
        if (s == null || s.isGarbage()) continue;
        local id=s.getID();
        if (id in native) continue;
        if (id in controlled) { skills.remove(s); continue; }
        if (s.isType(::Const.SkillType.Racial)) continue;
        local it=s.getItem();
        if (it!=null && !::MSU.isNull(it)) continue;
        if (id.find("actives.hand_to_hand")==0 || id.find("terrain.")==0) continue;
        if (["special.double_grip","special.mood_check","actives.wake_ally","actives.pale_pass_under","effects.pale_airborne",
             "effects.bgp_bound_restraint","effects.ac_tamed_restraint","effects.bgp_necro_minion",
             "effects.bgp_eternal_guard"].find(id)!=null) continue;
        skills.remove(s);
    }
    skills.update();
};

// Preserve the old numeric quirk indices for living champions' appearance.
// The single combat trait is rebuilt from lineage when the item is released.
::AC_PH_Compat.isCapturedChampion <- function(a)
{
    if (a==null || ::MSU.isNull(a)) return false;
    local flags=a.getFlags();
    if (a.m.IsMiniboss || a.getSkills().hasSkill("racial.champion") || a.getSkills().hasSkill("trait.hsc_tarnished_champion")
        || (flags.has("PaleWasChampion") && flags.get("PaleWasChampion"))) return true;
    foreach (k in ["isChampionDirewolf","isChampionSpider","isChampionGhoul","isChampionSerpent","isChampionLindwurm","isChampionMummy_confirmed"])
        if (flags.has(k) && flags.get(k)) return true;
    return false;
};

::AC_PH_Compat.hasTarnishedChampion <- function(item)
{
    if (item==null || ::MSU.isNull(item)) return false;
    if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Pets" in ::PaleSovereign.Mounts)
    {
        local s=::PaleSovereign;
        if (!s.Mounts.Pets.isChampionPet(item)) return false;
        local pid=0;
        try { pid=item.m.PaleID; } catch(notPale) {}
        return pid==null || pid==0 || !("petGet" in s) || s.petGet(item,"ChampionRacial")==0;
    }
    foreach (q in item.m.Quirks)
        if (typeof q=="string" && q.find("scripts/companions/quirks/ac_ph_champion_")==0) return true;
    return false;
};

::AC_PH_Compat.tarnishedSummary <- function(item)
{
    return "生命值上限、疲劳值上限、近战技能、远程技能、近战防御与远程防御各 +5%，每回合疲劳恢复 +2，穿甲伤害比例 +5 个百分点。"
        +(this.isBoundPetType(item.getType())?"亡灵免除决心惩罚。":"决心 −25%。")
        +"若该物种能转为坐骑，血脉与升阶资格仍按冠军计算。";
};

::AC_PH_Compat.syncTarnishedChampion <- function(a,item)
{
    if (a==null || ::MSU.isNull(a) || item==null || ::MSU.isNull(item)) return;
    local sc=a.getSkills(), id="trait.hsc_tarnished_champion";
    if (sc.hasSkill("racial.champion") || !this.hasTarnishedChampion(item))
    {
        if (sc.hasSkill(id)) sc.removeByID(id);
        return;
    }
    if (!sc.hasSkill(id))
    {
        local trait=::new("scripts/skills/traits/ac_tarnished_champion");
        trait.m.Bound=this.isBoundPetType(item.getType());
        sc.add(trait);
    }
};
