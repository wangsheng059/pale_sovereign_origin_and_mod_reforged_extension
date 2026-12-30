// One release boundary for living pets, raised beasts and equipment-bearing coffins.
// Match native actions by script: several vanilla skills do not share a file stem with their ID.
local native = {};
foreach (key in [
    "alp_teleport_skill","fling_back_skill","ghoul_claws","gorge_skill","grow_shield_skill",
    "gruesome_feast","hyena_bite_skill","move_tail_skill","serpent_bite_skill","serpent_hook_skill",
    "sleep_skill","spider_bite_skill","sweep_skill","sweep_zoc_skill","tail_slam_big_skill",
    "tail_slam_skill","tail_slam_split_skill","tail_slam_zoc_skill","unstoppable_charge_skill",
    "uproot_skill","uproot_zoc_skill","wardog_bite","warhound_bite","web_skill","werewolf_bite",
    "wolf_bite","rf_ethereal_bite_skill","direwolf_line_breaker","direwolf_warcry",
    "orc_shaman_ere_we_go","orc_shaman_skull_crack","orc_shaman_totem_gaze",
    "raise_undead","possess_undead","ghastly_touch","horrific_scream","ghost_phase_skill",
    "vampire_bite","vampire_teleport","goblin_grunt_roots_skill","orc_warcry","orc_charge",
    "pale_barrow_crows_blind","pale_bat_bite","pale_bat_blood_shriek","pale_bat_tide","pale_beast_charge",
    "pale_crow_peck","pale_eagle_mark","pale_eagle_peck","pale_eagle_scratch","pale_flamewing_bite",
    "pale_flamewing_breath","pale_flamewing_tail","pale_fly_over",
    "pale_frost_peck","pale_frost_raven_cry","pale_gargoyle_petrify","pale_gargoyle_smash",
    "pale_giant_spider_bite","pale_giant_spider_web","pale_gryphon_beak","pale_gryphon_claw",
    "pale_land","pale_pass_under","pale_take_off","pale_vulture_bite","pale_vulture_ember",
    "pale_vulture_scavenge","pale_wing_buffet_takeoff","pale_wyvern_bite","pale_wyvern_spit",
    "pale_wyvern_tail_sting",
    "mammoth_wild_charge","mammoth_wild_sweep","mammoth_stomp","rock_unhold_smash","rock_unhold_shoulder_ram",
    "rock_unhold_quake","bog_unhold_mire_slam","fh_skald_song","fh_ancestor_chop","fh_wolf_howl","fh_eagle_dive",
    "fh_wyvern_howl",
    "orc_scar_pounce","orc_flayer_rend","orc_ironscar_slam","orc_reaver_hook_slash","orc_scar_bloodboil","orc_scar_bone_shard"
]) native["scripts/skills/actives/"+key] <- true;
foreach (key in ["gruesome_feast_effect","rf_ethereal_shroud_effect","mummy_miasma_aura_skill","direwolf_resolve_effect"])
    native["scripts/skills/effects/"+key] <- true;

::AC_PH_Compat.stripEnemySkills <- function(actor)
{
    local skills=actor.getSkills();
    skills.removeByType(::Const.SkillType.Perk);
    foreach (s in clone skills.m.Skills)
    {
        if (s == null || s.isGarbage()) continue;
        local id=s.getID();
        if (s.isType(::Const.SkillType.Racial) || s.getItem()!=null) continue;
        if (id.find("actives.hand_to_hand")==0 || id.find("terrain.")==0) continue;
        if (["special.double_grip","special.mood_check","actives.wake_ally","effects.pale_airborne",
             "effects.bgp_bound_restraint","effects.ac_tamed_restraint","effects.bgp_necro_minion",
             "effects.bgp_eternal_guard"].find(id)!=null) continue;
        if (::IO.scriptFilenameByHash(s.ClassNameHash) in native) continue;
        skills.remove(s);
    }
    skills.update();
};
