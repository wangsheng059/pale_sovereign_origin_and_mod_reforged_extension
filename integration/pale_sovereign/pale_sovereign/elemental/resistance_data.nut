// V4.6 sections 5.2.1 and 5.2.6-8. Columns already include innate magic resistance.
local E = ::Elemental;
E.Innate <- {};
E.MountRows <- {};
foreach (id in ["militia", "militia_ranged", "militia_veteran", "militia_captain", "peasant", "caravan_hand", "caravan_guard", "citizen", "indebted"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["noble_footman", "noble_greatsword", "noble_billman", "noble_arbalester", "noble_standard_bearer", "noble_sergeant", "knight", "noble_knight", "noble_man_at_arms", "rf_footman_heavy", "rf_arbalester_heavy", "rf_billman_heavy", "rf_man_at_arms", "rf_fencer", "rf_squire", "rf_herald", "rf_heralds_bodyguard"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["rf_marshal"]) E.Innate[id] <- [0, 5, 0, 0, 0, 0, 0, 10];
foreach (id in ["rf_knight_anointed"]) E.Innate[id] <- [0, 10, 0, 0, 0, 0, 25, 20];
foreach (id in ["bounty_hunter", "mercenary", "swordmaster", "hedge_knight", "master_archer", "gladiator", "bounty_hunter_ranged", "mercenary_ranged"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["bandit_thug", "bandit_poacher", "bandit_marksman", "bandit_raider", "bandit_leader", "bandit_marauder", "rf_bandit_pillager", "rf_bandit_marauder", "rf_bandit_vandal", "rf_bandit_outlaw", "rf_bandit_highwayman", "rf_bandit_sharpshooter", "rf_bandit_baron", "rf_bandit_pillager_tough", "rf_bandit_marauder_tough", "rf_bandit_raider_tough", "rf_bandit_thug_tough"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["conscript", "southern_conscript", "gunner", "southern_gunner", "officer", "southern_officer", "engineer", "southern_engineer", "assassin", "nomad_cutthroat", "nomad_outlaw", "nomad_slinger", "nomad_archer", "nomad_leader", "desert_devil", "desert_stalker", "executioner", "blade_dancer", "conscript_polearm"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["wildman", "barbarian_thrall", "barbarian_marauder", "barbarian_drummer", "barbarian_beastmaster"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["barbarian_champion"]) E.Innate[id] <- [0, 0, 0, 15, 0, 0, 0, 0];
foreach (id in ["barbarian_chosen"]) E.Innate[id] <- [5, 5, 0, 25, 0, 0, 0, 5];
foreach (id in ["barbarian_madman", "barbarian_berserker"]) E.Innate[id] <- [0, 10, 0, 35, 0, 0, 0, 5];
foreach (id in ["cultist"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -10, 0];
foreach (id in ["oathbringer", "oathkeeper"]) E.Innate[id] <- [0, 5, 0, 0, 0, 0, 20, 15];
foreach (id in ["necromancer"]) E.Innate[id] <- [0, 15, 0, 5, 0, 0, -15, 35];
foreach (id in ["orc_young", "orc_berserker", "orc_warrior"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["orc_warlord"]) E.Innate[id] <- [5, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["goblin_ambusher", "goblin_fighter", "goblin_leader", "goblin_wolfrider"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["goblin_shaman"]) E.Innate[id] <- [0, 20, 5, 5, 25, 0, 0, 10];
foreach (id in ["donkey", "wolf", "wardog", "armored_wardog", "direwolf", "direwolf_high", "warhound", "hyena", "hyena_high", "ghoul", "ghoul_medium", "ghoul_high"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["spider_eggs", "spider_egg"]) E.Innate[id] <- [0, 0, -15, 0, 0, 0, 0, 0];
foreach (id in ["serpent"]) E.Innate[id] <- [0, 0, 0, -15, 0, 0, 0, 0];
foreach (id in ["unhold"]) E.Innate[id] <- [0, 0, -15, 0, 0, 0, 0, 0];
foreach (id in ["unhold_armored"]) E.Innate[id] <- [10, 0, -15, 0, 0, 0, 0, 0];
foreach (id in ["lindwurm", "lindwurm_tail"]) E.Innate[id] <- [10, 5, 0, -25, 0, 50, 0, 0];
foreach (id in ["schrat"]) E.Innate[id] <- [10, 5, -35, 0, 0, 0, 0, 0];
foreach (id in ["schrat_small", "rf_schrat_small_from_shield"]) E.Innate[id] <- [0, 0, -35, 0, 0, 0, 0, 0];
foreach (id in ["alp"]) E.Innate[id] <- [0, 35, 0, 0, 0, 0, -20, 35];
foreach (id in ["hexen"]) E.Innate[id] <- [0, 35, 0, 0, 0, 0, -20, 30];
foreach (id in ["sand_golem", "sand_golem_low", "ifrit", "ifrit_low"]) E.Innate[id] <- [0, 0, 35, -15, 0, 0, 0, 0];
foreach (id in ["kraken"]) E.Innate[id] <- [20, 25, 5, 10, -20, 25, 0, 10];
foreach (id in ["kraken_tentacle"]) E.Innate[id] <- [0, 0, 0, 0, -20, 0, 0, 0];
foreach (id in ["ijirok"]) E.Innate[id] <- [20, 35, -25, 60, 0, 0, 0, 25];
foreach (id in ["zombie", "zombie_yeoman", "zombie_nomad", "zombie_player", "zombie_treasure_hunter", "rf_zombie_orc_young", "rf_zombie_orc_berserker", "rf_zombie_orc_warrior", "rf_zombie_orc_young_bodyguard", "rf_zombie_orc_warrior_bodyguard"]) E.Innate[id] <- [0, 0, -25, 0, 0, 0, -25, 0];
foreach (id in ["zombie_knight", "zombie_betrayer", "rf_zombie_hero", "rf_zombie_orc_warlord", "rf_zombie_hero_bodyguard"]) E.Innate[id] <- [5, 5, -25, 5, 0, 0, -25, 20];
foreach (id in ["skeleton_light", "skeleton_medium", "skeleton_medium_polearm"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -25, 0];
foreach (id in ["rf_skeleton_medium_elite", "rf_skeleton_medium_elite_polearm"]) E.Innate[id] <- [0, 5, 0, 5, 0, 0, -25, 15];
foreach (id in ["skeleton_heavy", "skeleton_heavy_polearm", "rf_skeleton_heavy_elite", "rf_skeleton_heavy_elite_bodyguard"]) E.Innate[id] <- [5, 5, 0, 5, 0, 0, -25, 15];
foreach (id in ["rf_skeleton_decanus", "rf_skeleton_centurion"]) E.Innate[id] <- [5, 10, 0, 10, 0, 0, -25, 20];
foreach (id in ["rf_skeleton_legatus", "rf_skeleton_commander"]) E.Innate[id] <- [10, 15, 0, 15, 0, 0, -25, 35];
foreach (id in ["skeleton_priest"]) E.Innate[id] <- [0, 25, 0, 15, 0, 0, -30, 45];
foreach (id in ["skeleton_boss"]) E.Innate[id] <- [10, 20, 0, 15, 0, 0, -30, 40];
foreach (id in ["vampire"]) E.Innate[id] <- [5, 15, -20, 5, 0, 0, -30, 30];
foreach (id in ["rf_vampire_lord"]) E.Innate[id] <- [10, 25, -20, 10, 0, 0, -30, 45];
foreach (id in ["rf_draugr_thrall", "rf_draugr_warrior", "rf_draugr_thrall_bodyguard", "rf_draugr_warrior_bodyguard"]) E.Innate[id] <- [0, 0, -20, 0, 0, 0, -25, 0];
foreach (id in ["rf_draugr_huskarl", "rf_draugr_huskarl_bodyguard"]) E.Innate[id] <- [5, 5, -20, 25, 0, 0, -25, 10];
foreach (id in ["rf_draugr_hero"]) E.Innate[id] <- [10, 15, -20, 35, 0, 0, -25, 20];
foreach (id in ["rf_draugr_shaman"]) E.Innate[id] <- [0, 25, -20, 40, 0, 0, -30, 25];
foreach (id in ["ghost"]) E.Innate[id] <- [50, 0, 0, 0, 0, 0, -30, 0];
foreach (id in ["ghost_knight"]) E.Innate[id] <- [50, 10, 0, 10, 0, 0, -30, 20];
foreach (id in ["rf_hollenhund"]) E.Innate[id] <- [50, 0, 0, 0, 0, 0, -30, 15];
foreach (id in ["rf_banshee"]) E.Innate[id] <- [50, 15, 0, 10, 0, 0, -30, 30];
foreach (id in ["lich", "lorekeeper"]) E.Innate[id] <- [15, 35, 0, 20, 10, 0, -30, 55];
foreach (id in ["skeleton_flying_skull", "flying_skull"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -25, 0];
foreach (id in ["lesser_flesh_golem", "lesser_flesh_golem_unarmed"]) E.Innate[id] <- [0, 0, -20, 0, 0, 0, -15, 0];
foreach (id in ["greater_flesh_golem"]) E.Innate[id] <- [10, 0, -20, 0, 0, 0, -20, 15];
foreach (id in ["cultist_acolyte", "cultist_priest"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -15, 0];
foreach (id in ["cultist_prophet", "cultist_boss"]) E.Innate[id] <- [5, 25, 0, 10, 0, 0, -25, 40];
foreach (id in ["caravan_cart", "greenskin_catapult", "mortar", "lich_mirror_image", "phylactery", "flesh_cradle"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["unhold_bog"]) E.Innate[id] <- [0, 0, -20, 0, 0, 25, 0, 0];
foreach (id in ["unhold_frost", "unhold_frost_armored"]) E.Innate[id] <- [10, 0, -25, 45, 0, 0, 0, 0];
foreach (id in ["sand_golem_medium", "ifrit_medium"]) E.Innate[id] <- [10, 0, 50, -20, 0, -10, 0, 0];
foreach (id in ["sand_golem_high", "ifrit_high"]) E.Innate[id] <- [20, 0, 60, -25, 0, -15, 0, 0];
foreach (id in ["vampire_low"]) E.Innate[id] <- [0, 0, -20, 0, 0, 0, -30, 0];
foreach (id in ["zombie_boss"]) E.Innate[id] <- [5, 5, -25, 5, 0, 0, -25, 20];
foreach (id in ["wild_wyvern_young"]) E.Innate[id] <- [10, 10, 0, -20, 0, 40, 0, 0];
foreach (id in ["wild_wyvern"]) E.Innate[id] <- [15, 15, 0, -25, 0, 50, 0, 0];
foreach (id in ["bp_flamewing_wyvern_boss"]) E.Innate[id] <- [20, 20, 0, -35, 0, 15, 0, 0];
foreach (id in ["wild_gryphon"]) E.Innate[id] <- [10, 10, 0, 0, 35, 0, 0, 0];
foreach (id in ["wild_eagle"]) E.Innate[id] <- [0, 5, 0, 0, -15, 0, 0, 0];
foreach (id in ["frost_eagle"]) E.Innate[id] <- [0, 10, -20, 50, -15, 0, 0, 0];
foreach (id in ["bp_ash_vulture"]) E.Innate[id] <- [0, 5, 40, -15, 0, 0, 0, 0];
foreach (id in ["vampiric_bat", "fh_temporary_bat"]) E.Innate[id] <- [0, 0, -15, 0, 0, 0, -15, 20];
foreach (id in ["rf_draugr_frost_raven"]) E.Innate[id] <- [0, 5, -25, 50, 0, 0, -25, 20];
foreach (id in ["pale_barrow_crows"]) E.Innate[id] <- [0, 0, -30, 0, 0, 0, -25, 10];
foreach (id in ["bp_gargoyle"]) E.Innate[id] <- [25, 10, 35, 0, -25, -25, 0, 0];
foreach (id in ["wild_giant_spider"]) E.Innate[id] <- [10, 5, -25, 0, 0, 50, 0, 0];
foreach (id in ["noble_pegasus_scout", "noble_pegasus_knight", "noble_gryphon_knight"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["southern_eagle_archer"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["goblin_bat_rider", "goblin_sky_hunter", "goblin_infantry_sapper"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["orc_sky_raider", "orc_wyvern_rider"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["orc_shaman"]) E.Innate[id] <- [0, 15, 0, 0, 35, 0, 0, 20];
foreach (id in ["noble_citadel_marshal_boss"]) E.Innate[id] <- [10, 10, 0, 0, 0, 0, 0, 10];
foreach (id in ["noble_aerie_commander_boss"]) E.Innate[id] <- [5, 10, 0, 0, 15, 0, 0, 0];
foreach (id in ["southern_vizier_general_boss"]) E.Innate[id] <- [5, 15, 20, 0, 0, 0, 0, 5];
foreach (id in ["southern_golden_eagle_captain_boss"]) E.Innate[id] <- [5, 10, 25, 0, 0, 0, 0, 0];
foreach (id in ["goblin_king_boss"]) E.Innate[id] <- [5, 15, 0, 0, 0, 30, 0, 10];
foreach (id in ["goblin_arch_shaman_boss"]) E.Innate[id] <- [0, 25, 0, 0, 25, 0, -10, 35];
foreach (id in ["goblin_marshal_boss"]) E.Innate[id] <- [5, 5, 0, 0, 0, 0, 0, 0];
foreach (id in ["pale_crusader_monk", "pale_siege_monk", "pale_witch_hunter", "pale_siege_rf_man_at_arms"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["pale_crusader_oathbringer", "pale_crusader_battle_monk"]) E.Innate[id] <- [0, 5, 0, 0, 0, 0, 20, 15];
foreach (id in ["pale_crusader_witch_hunter", "pale_crusader_witch_hunter_champion"]) E.Innate[id] <- [0, 10, 0, 0, 0, 0, 10, 25];
foreach (id in ["pale_crusader_paladin"]) E.Innate[id] <- [5, 10, 0, 0, 0, 0, 25, 20];
foreach (id in ["pale_crusader_paladin_exemplar"]) E.Innate[id] <- [10, 20, 0, 0, 0, 0, 35, 25];
foreach (id in ["pale_crusader_priest"]) E.Innate[id] <- [0, 15, 0, 0, 0, 0, 35, 20];
foreach (id in ["pale_crusader_high_priest"]) E.Innate[id] <- [0, 25, 0, 0, 0, 0, 45, 30];
foreach (id in ["pale_crusader_boss_grandmaster"]) E.Innate[id] <- [15, 35, 0, 0, 0, 0, 50, 35];
foreach (id in ["pale_crusader_boss_cardinal"]) E.Innate[id] <- [0, 35, 0, 0, 0, 0, 60, 40];
foreach (id in ["pale_crusader_boss_chief_witch_hunter"]) E.Innate[id] <- [5, 20, 0, 0, 0, 0, 25, 35];
foreach (id in ["wild_tundra_mammoth", "barbarian_tundra_mammoth"]) E.Innate[id] <- [20, 10, -25, 40, 10, 10, 10, 10];
foreach (id in ["barbarian_skald", "wildman_skald"]) E.Innate[id] <- [0, 10, 0, 25, 0, 0, 0, 5];
foreach (id in ["barbarian_wolf_marauder", "rr_barbarian_axe_hurler"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["rr_barbarian_ironbreaker", "barbarian_firstborn", "barbarian_frost_eagle_rider"]) E.Innate[id] <- [0, 0, 0, 15, 0, 0, 0, 0];
foreach (id in ["barbarian_khan_boss"]) E.Innate[id] <- [15, 25, -20, 40, 25, 25, 25, 25];
foreach (id in ["orc_scar_snatcher"]) E.Innate[id] <- [15, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["orc_bone_flayer", "orc_feral_boar_reaver"]) E.Innate[id] <- [18, 5, 5, 5, 5, 5, 5, 5];
foreach (id in ["orc_ironscar_ravager"]) E.Innate[id] <- [25, 5, -15, 0, 0, 0, 0, -15];
foreach (id in ["orc_crimson_chanter"]) E.Innate[id] <- [15, 20, 20, 20, 20, 20, 20, 20];
foreach (id in ["orc_bloodfang_boss"]) E.Innate[id] <- [20, 15, 15, 15, 15, 15, 15, 15];
foreach (id in ["orc_mirefang_boss"]) E.Innate[id] <- [15, 25, 25, 25, 25, 0, 25, 25];
foreach (id in ["orc_skullsplitter_boss"]) E.Innate[id] <- [25, 10, 10, 10, 10, 10, 10, 10];
foreach (id in ["wild_rock_unhold", "orc_rock_unhold"]) E.Innate[id] <- [25, 15, 40, 15, -25, -25, 15, 15];
foreach (id in ["orc_bog_unhold"]) E.Innate[id] <- [10, 0, -25, 0, 0, 40, 0, 0];
foreach (id in ["fh_ascended_emperor"]) E.Innate[id] <- [30, 25, -15, 50, 15, 10, -30, 60];
foreach (id in ["pale_necromancer"]) E.Innate[id] <- [0, 15, 0, 5, 0, 0, 0, 35];
foreach (id in ["pale_skeleton", "pale_skeleton_archer"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -25, 0];
foreach (id in ["pale_tomb_halberdier", "pale_bone_blade", "pale_crypt_longbow", "pale_tomb_arbalest", "pale_barrow_skirmisher"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -25, 10];
foreach (id in ["pale_grave_guard", "pale_nether_bombardier"]) E.Innate[id] <- [10, 15, 0, 10, 0, 0, -25, 25];
foreach (id in ["pale_tomb_blademaster", "pale_death_omen", "pale_arrow_rain_weaver"]) E.Innate[id] <- [5, 10, 0, 10, 0, 0, -25, 20];
foreach (id in ["pale_skeleton_king"]) E.Innate[id] <- [20, 20, 0, 15, 0, 0, -25, 35];
foreach (id in ["pale_necropolis_knight", "pale_barrow_knight"]) E.Innate[id] <- [15, 15, 0, 15, 0, 0, -25, 30];
foreach (id in ["pale_zombie"]) E.Innate[id] <- [0, 0, -25, 0, 0, 0, -25, 0];
foreach (id in ["pale_frenzied_corpse"]) E.Innate[id] <- [0, 0, -25, 0, 0, 0, -25, 10];
foreach (id in ["pale_bloated_corpse"]) E.Innate[id] <- [12, 5, -25, 0, 0, 0, -25, 10];
foreach (id in ["pale_fallen_hero"]) E.Innate[id] <- [12, 10, -25, 5, 0, 0, -25, 20];
foreach (id in ["pale_dread_corpse_lord"]) E.Innate[id] <- [20, 15, -25, 10, 0, 0, -25, 30];
foreach (id in ["pale_corpse_colossus"]) E.Innate[id] <- [25, 10, -25, 0, 0, 0, -25, 20];
foreach (id in ["pale_carnage_fiend"]) E.Innate[id] <- [10, 5, -25, 0, 0, 0, -25, 15];
foreach (id in ["pale_headless_rider"]) E.Innate[id] <- [15, 20, -25, 15, 0, 0, -25, 30];
foreach (id in ["pale_ghost"]) E.Innate[id] <- [50, 0, 0, 0, 0, 0, -30, 0];
foreach (id in ["pale_wailing_wraith", "pale_soul_reaver"]) E.Innate[id] <- [50, 5, 0, 10, 0, 0, -30, 15];
foreach (id in ["pale_frost_shade"]) E.Innate[id] <- [50, 5, 0, 40, 0, 0, -30, 15];
foreach (id in ["pale_mourning_banshee", "pale_nether_reaper", "pale_void_walker", "pale_spectral_knight"]) E.Innate[id] <- [50, 10, 0, 15, 0, 0, -30, 25];
foreach (id in ["pale_sb_legion"]) E.Innate[id] <- [15, 15, 0, 15, 0, 0, -25, 35];
foreach (id in ["pale_sb_knight"]) E.Innate[id] <- [15, 10, -25, 5, 0, 0, -25, 25];
foreach (id in ["pale_sb_barrow"]) E.Innate[id] <- [15, 15, -20, 40, 0, 0, -25, 25];
foreach (id in ["pale_sb_hex"]) E.Innate[id] <- [5, 25, 0, 15, 0, 0, -30, 45];
foreach (id in ["pale_sb_blood"]) E.Innate[id] <- [10, 25, -20, 10, 0, 0, -30, 45];
foreach (id in ["spider"]) E.Innate[id] <- [0, 0, -15, 0, 0, 0, 0, 0];
foreach (id in ["nightmare"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["black_pyramid_mummy", "bp_mummy_champion"]) E.Innate[id] <- [20, 20, -35, 20, 0, 15, -35, 55];
foreach (id in ["bp_lindwurm_champion"]) E.Innate[id] <- [15, 10, 10, -25, 0, 60, 0, 0];
foreach (id in ["bp_ghoul_champion"]) E.Innate[id] <- [10, 5, -20, 0, 0, 20, -15, 15];
foreach (id in ["bp_spider_champion"]) E.Innate[id] <- [5, 10, -25, 0, 0, 45, 0, 0];
foreach (id in ["black_pyramid_direwolf_champion", "bp_direwolf_champion"]) E.Innate[id] <- [5, 5, -10, 25, 0, 0, 0, 0];
foreach (id in ["bp_serpent_champion"]) E.Innate[id] <- [5, 10, 20, -25, 0, 35, 0, 0];
foreach (id in ["rr_skeleton_ancient"]) E.Innate[id] <- [0, 0, 25, 0, 0, 0, -25, 0];
foreach (id in ["rr_skeleton_archer"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -25, 0];
foreach (id in ["rr_skeleton_warrior", "rr_skeleton_skullwarrior"]) E.Innate[id] <- [5, 5, 35, 0, 0, 0, -25, 15];
foreach (id in ["rr_skeleton_berserker"]) E.Innate[id] <- [5, 5, 40, -10, 0, 0, -25, 15];
foreach (id in ["rr_skeleton_executioner"]) E.Innate[id] <- [10, 10, 45, 0, 0, 0, -25, 25];
foreach (id in ["rr_skeleton_ash", "rr_charred_skeleton"]) E.Innate[id] <- [10, 15, 60, -20, 0, 0, -30, 25];
foreach (id in ["rr_skeleton_chief"]) E.Innate[id] <- [15, 20, 50, 10, 0, 0, -30, 40];
foreach (id in ["mod_cultist_acolyte", "mod_cultist_hunter", "mod_cultist_mancatcher"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -10, 0];
foreach (id in ["mod_cultist_fanatic"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -15, 0];
foreach (id in ["mod_cultist_defiler"]) E.Innate[id] <- [5, 5, 0, 0, 0, 0, -20, 15];
foreach (id in ["mod_cultist_fanatic_enlightened"]) E.Innate[id] <- [5, 15, 0, 0, 0, 0, -20, 25];
foreach (id in ["mod_cultist_preacher"]) E.Innate[id] <- [0, 15, 0, 0, 0, 0, -20, 25];
foreach (id in ["mod_cultist_herald"]) E.Innate[id] <- [5, 20, 0, 0, 0, 0, -25, 30];
foreach (id in ["mod_cultist_priest"]) E.Innate[id] <- [0, 25, 0, 0, 0, 0, -25, 35];
foreach (id in ["mod_cultist_high_priest"]) E.Innate[id] <- [5, 30, 0, 0, 0, 0, -30, 45];
foreach (id in ["mod_cultist_prophet"]) E.Innate[id] <- [10, 35, 0, 0, 0, 0, -35, 55];
foreach (id in ["mod_cultist_sacrifice"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["uc_skeleton"]) E.Innate[id] <- [5, 10, 0, 15, 0, 0, -25, 30];
foreach (id in ["uc_mummy"]) E.Innate[id] <- [10, 15, -25, 15, 0, 0, -30, 40];
foreach (id in ["uc_vampire"]) E.Innate[id] <- [5, 20, -20, 10, 0, 0, -30, 40];
foreach (id in ["uc_grave_revenant"]) E.Innate[id] <- [0, 0, -25, 0, 0, 0, -25, 0];
foreach (id in ["rr_bandit_deserter", "rr_bandit_skirmisher", "rr_bandit_crossbowman", "rr_bandit_stalker", "rr_bandit_veteran", "rr_bandit_captain", "rr_bandit_blademaster", "rr_bandit_duelist", "rr_bandit_berserker", "rr_bandit_blade_dancer"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["rr_nomad_dervish"]) E.Innate[id] <- [0, 10, 0, 0, 0, 0, 0, 0];
foreach (id in ["rr_nomad_desert_hawk"]) E.Innate[id] <- [0, 0, 15, 0, 0, 0, 0, 0];
foreach (id in ["rr_nomad_sand_stalker"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["rr_hollow_pilgrim", "rr_hollow_penitent"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, -10, 0];
foreach (id in ["rr_dark_acolyte"]) E.Innate[id] <- [0, 10, 0, 0, 0, 0, -15, 20];
foreach (id in ["rr_dark_prior"]) E.Innate[id] <- [10, 25, 0, 0, 0, 0, -25, 35];
foreach (id in ["rr_hand_of_mercy"]) E.Innate[id] <- [0, 15, 0, 0, 0, 0, 0, 20];
foreach (id in ["ph_dreadwolf"]) E.Innate[id] <- [5, 0, 0, 15, 0, 0, 0, 0];
foreach (id in ["direwolf_pet", "ac_direwolf", "goblin_bat_tamer", "goblin_beast_scout", "goblin_poisoner"]) E.Innate[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["wyvern_young"]) E.MountRows[id] <- [0, 0, 0, -20, 0, 40, 0, 0];
foreach (id in ["wyvern_tamed"]) E.MountRows[id] <- [0, 0, 0, -25, 0, 50, 0, 0];
foreach (id in ["undead_wyvern_young"]) E.MountRows[id] <- [0, 0, -50, -20, 0, 40, -25, 20];
foreach (id in ["undead_wyvern", "nether_bone_wyvern"]) E.MountRows[id] <- [0, 0, -50, -25, 0, 50, -25, 25];
foreach (id in ["bone_dragon"]) E.MountRows[id] <- [0, 10, -50, 20, 0, 0, -25, 50];
foreach (id in ["tamed_gryphon", "royal_gryphon"]) E.MountRows[id] <- [0, 0, 0, 0, 35, 0, 0, 0];
foreach (id in ["sanctum_gryphon"]) E.MountRows[id] <- [0, 0, 0, 0, 35, 0, 35, 15];
foreach (id in ["undead_gryphon", "dread_gryphon"]) E.MountRows[id] <- [0, 0, -50, 0, 35, 0, -25, 25];
foreach (id in ["desert_eagle", "tamed_eagle", "golden_eagle"]) E.MountRows[id] <- [0, 0, 0, 0, -15, 0, 0, 0];
foreach (id in ["frost_eagle_mount"]) E.MountRows[id] <- [0, 0, -20, 50, -15, 0, 0, 0];
foreach (id in ["cave_bat", "sky_hunter_bat", "pegasus", "royal_pegasus"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["carrion_vulture"]) E.MountRows[id] <- [0, 0, 20, 0, 0, 0, 0, 0];
foreach (id in ["ash_vulture"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 0, -25, 20];
foreach (id in ["vampiric_bat_mount", "undead_pegasus", "bone_pegasus", "undead_eagle", "bone_eagle"]) E.MountRows[id] <- [0, 0, -50, 0, 0, 0, -25, 20];
foreach (id in ["sanctum_pegasus", "sanctum_warhorse", "unicorn"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 0, 35, 15];
foreach (id in ["nag", "warhorse", "knight_warhorse", "camel", "war_camel", "war_boar", "ironmane_boar"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["dire_mount_wolf", "tamed_direwolf", "frenzied_direwolf", "tamed_hyena", "frenzied_hyena", "serpent_mount"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 0, 0, 0];
foreach (id in ["spider", "venomfang_spider", "giant_spider"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 25, 0, 0];
foreach (id in ["rotten_spider", "undead_spider", "undead_giant_spider"]) E.MountRows[id] <- [0, 0, -50, 0, 0, 25, -25, 20];
foreach (id in ["hellfire_destrier", "nightmare", "hellhound"]) E.MountRows[id] <- [0, 0, 0, 0, 0, 0, -25, 30];
foreach (id in ["bone_nag", "bone_warhorse", "rotten_warhorse", "bone_camel", "bone_war_camel", "rotten_boar", "ironmane_rotten_boar"]) E.MountRows[id] <- [0, 0, -50, 0, 0, 0, -25, 20];
foreach (id in ["rotten_wolf", "undead_direwolf", "frenzied_hellwolf", "hellwolf_king", "rotten_hyena", "frenzied_rotten_hyena", "necroserpent", "gilded_necroserpent"]) E.MountRows[id] <- [0, 0, -50, 0, 0, 0, -25, 20];
foreach (id in ["tundra_mammoth", "war_mammoth"]) E.MountRows[id] <- [0, 0, -25, 40, 0, 0, 0, 0];
foreach (id in ["undead_mammoth", "dread_war_mammoth"]) E.MountRows[id] <- [0, 0, -50, 40, 0, 0, -25, 0];
E.Immunity <- {
    bp_flamewing_wyvern_boss = 2,
    orc_mirefang_boss = 5,
    pale_ghost = 2,
    pale_wailing_wraith = 2,
    pale_soul_reaver = 2,
    pale_frost_shade = 2,
    pale_mourning_banshee = 2,
    pale_nether_reaper = 2,
    pale_void_walker = 2,
    pale_spectral_knight = 2
};
// Explicit script inheritance, independent of mount family, display name and current equipment.
E.Riders <- {
    pale_mounted_assassin_serpent_mount = "assassin",
    pale_mounted_bandit_leader_nag = "bandit_leader",
    pale_mounted_bandit_leader_warhorse = "bandit_leader",
    pale_mounted_bandit_marksman_nag = "bandit_marksman",
    pale_mounted_bandit_marksman_warhorse = "bandit_marksman",
    pale_mounted_bandit_raider_nag = "bandit_raider",
    pale_mounted_bandit_raider_warhorse = "bandit_raider",
    pale_mounted_bounty_hunter_knight_warhorse = "bounty_hunter",
    pale_mounted_bounty_hunter_ranged_golden_eagle = "bounty_hunter_ranged",
    pale_mounted_bounty_hunter_ranged_knight_warhorse = "bounty_hunter_ranged",
    pale_mounted_bounty_hunter_ranged_tamed_eagle = "bounty_hunter_ranged",
    pale_mounted_bounty_hunter_ranged_warhorse = "bounty_hunter_ranged",
    pale_mounted_bounty_hunter_warhorse = "bounty_hunter",
    pale_mounted_conscript_camel = "conscript",
    pale_mounted_conscript_nag = "conscript",
    pale_mounted_conscript_polearm_camel = "conscript_polearm",
    pale_mounted_conscript_polearm_nag = "conscript_polearm",
    pale_mounted_conscript_polearm_war_camel = "conscript_polearm",
    pale_mounted_conscript_polearm_warhorse = "conscript_polearm",
    pale_mounted_conscript_war_camel = "conscript",
    pale_mounted_conscript_warhorse = "conscript",
    pale_mounted_desert_devil_camel = "desert_devil",
    pale_mounted_desert_devil_frenzied_hyena = "desert_devil",
    pale_mounted_desert_devil_nag = "desert_devil",
    pale_mounted_desert_devil_serpent_mount = "desert_devil",
    pale_mounted_desert_devil_tamed_hyena = "desert_devil",
    pale_mounted_desert_devil_war_camel = "desert_devil",
    pale_mounted_desert_devil_warhorse = "desert_devil",
    pale_mounted_desert_stalker_camel = "desert_stalker",
    pale_mounted_desert_stalker_desert_eagle = "desert_stalker",
    pale_mounted_desert_stalker_golden_eagle = "desert_stalker",
    pale_mounted_desert_stalker_nag = "desert_stalker",
    pale_mounted_desert_stalker_war_camel = "desert_stalker",
    pale_mounted_desert_stalker_warhorse = "desert_stalker",
    pale_mounted_executioner_serpent_mount = "executioner",
    pale_mounted_executioner_war_camel = "executioner",
    pale_mounted_gladiator_camel = "gladiator",
    pale_mounted_gladiator_frenzied_hyena = "gladiator",
    pale_mounted_gladiator_nag = "gladiator",
    pale_mounted_gladiator_serpent_mount = "gladiator",
    pale_mounted_gladiator_tamed_hyena = "gladiator",
    pale_mounted_gladiator_war_camel = "gladiator",
    pale_mounted_gladiator_warhorse = "gladiator",
    pale_mounted_goblin_ambusher_dire_mount_wolf = "goblin_ambusher",
    pale_mounted_goblin_ambusher_spider = "goblin_ambusher",
    pale_mounted_goblin_ambusher_tamed_direwolf = "goblin_ambusher",
    pale_mounted_goblin_ambusher_venomfang_spider = "goblin_ambusher",
    pale_mounted_goblin_fighter_dire_mount_wolf = "goblin_fighter",
    pale_mounted_goblin_fighter_spider = "goblin_fighter",
    pale_mounted_goblin_fighter_tamed_direwolf = "goblin_fighter",
    pale_mounted_goblin_fighter_venomfang_spider = "goblin_fighter",
    pale_mounted_goblin_shaman_cave_bat = "goblin_shaman",
    pale_mounted_goblin_shaman_dire_mount_wolf = "goblin_shaman",
    pale_mounted_goblin_shaman_sky_hunter_bat = "goblin_shaman",
    pale_mounted_goblin_shaman_spider = "goblin_shaman",
    pale_mounted_goblin_shaman_tamed_direwolf = "goblin_shaman",
    pale_mounted_goblin_shaman_venomfang_spider = "goblin_shaman",
    pale_mounted_hedge_knight_knight_warhorse = "hedge_knight",
    pale_mounted_hedge_knight_warhorse = "hedge_knight",
    pale_mounted_knight_knight_warhorse = "knight",
    pale_mounted_knight_royal_gryphon = "knight",
    pale_mounted_knight_tamed_gryphon = "knight",
    pale_mounted_master_archer_golden_eagle = "master_archer",
    pale_mounted_master_archer_knight_warhorse = "master_archer",
    pale_mounted_master_archer_tamed_eagle = "master_archer",
    pale_mounted_master_archer_warhorse = "master_archer",
    pale_mounted_mercenary_nag = "mercenary",
    pale_mounted_mercenary_ranged_nag = "mercenary_ranged",
    pale_mounted_mercenary_ranged_warhorse = "mercenary_ranged",
    pale_mounted_mercenary_warhorse = "mercenary",
    pale_mounted_nomad_archer_camel = "nomad_archer",
    pale_mounted_nomad_archer_desert_eagle = "nomad_archer",
    pale_mounted_nomad_archer_golden_eagle = "nomad_archer",
    pale_mounted_nomad_archer_nag = "nomad_archer",
    pale_mounted_nomad_archer_war_camel = "nomad_archer",
    pale_mounted_nomad_archer_warhorse = "nomad_archer",
    pale_mounted_nomad_leader_camel = "nomad_leader",
    pale_mounted_nomad_leader_nag = "nomad_leader",
    pale_mounted_nomad_leader_serpent_mount = "nomad_leader",
    pale_mounted_nomad_leader_war_camel = "nomad_leader",
    pale_mounted_nomad_leader_warhorse = "nomad_leader",
    pale_mounted_nomad_outlaw_camel = "nomad_outlaw",
    pale_mounted_nomad_outlaw_frenzied_hyena = "nomad_outlaw",
    pale_mounted_nomad_outlaw_nag = "nomad_outlaw",
    pale_mounted_nomad_outlaw_tamed_hyena = "nomad_outlaw",
    pale_mounted_nomad_outlaw_war_camel = "nomad_outlaw",
    pale_mounted_nomad_outlaw_warhorse = "nomad_outlaw",
    pale_mounted_officer_war_camel = "officer",
    pale_mounted_officer_warhorse = "officer",
    pale_mounted_orc_warlord_ironmane_boar = "orc_warlord",
    pale_mounted_orc_warrior_ironmane_boar = "orc_warrior",
    pale_mounted_orc_warrior_war_boar = "orc_warrior",
    pale_mounted_pale_crusader_oathbringer_knight_warhorse = "pale_crusader_oathbringer",
    pale_mounted_pale_crusader_oathbringer_sanctum_pegasus = "pale_crusader_oathbringer",
    pale_mounted_pale_crusader_oathbringer_warhorse = "pale_crusader_oathbringer",
    pale_mounted_pale_crusader_paladin_exemplar_sanctum_pegasus = "pale_crusader_paladin_exemplar",
    pale_mounted_pale_crusader_paladin_exemplar_sanctum_warhorse = "pale_crusader_paladin_exemplar",
    pale_mounted_pale_crusader_paladin_sanctum_pegasus = "pale_crusader_paladin",
    pale_mounted_pale_crusader_paladin_sanctum_warhorse = "pale_crusader_paladin",
    pale_mounted_rf_bandit_baron_nag = "rf_bandit_baron",
    pale_mounted_rf_bandit_baron_warhorse = "rf_bandit_baron",
    pale_mounted_rf_bandit_highwayman_nag = "rf_bandit_highwayman",
    pale_mounted_rf_bandit_highwayman_warhorse = "rf_bandit_highwayman",
    pale_mounted_rf_bandit_marauder_nag = "rf_bandit_marauder",
    pale_mounted_rf_bandit_marauder_tough_nag = "rf_bandit_marauder_tough",
    pale_mounted_rf_bandit_marauder_tough_warhorse = "rf_bandit_marauder_tough",
    pale_mounted_rf_bandit_marauder_warhorse = "rf_bandit_marauder",
    pale_mounted_rf_bandit_outlaw_nag = "rf_bandit_outlaw",
    pale_mounted_rf_bandit_outlaw_warhorse = "rf_bandit_outlaw",
    pale_mounted_rf_bandit_pillager_nag = "rf_bandit_pillager",
    pale_mounted_rf_bandit_pillager_warhorse = "rf_bandit_pillager",
    pale_mounted_rf_bandit_raider_tough_nag = "rf_bandit_raider_tough",
    pale_mounted_rf_bandit_raider_tough_warhorse = "rf_bandit_raider_tough",
    pale_mounted_rf_bandit_sharpshooter_nag = "rf_bandit_sharpshooter",
    pale_mounted_rf_bandit_sharpshooter_warhorse = "rf_bandit_sharpshooter",
    pale_mounted_rf_draugr_hero_bone_eagle = "rf_draugr_hero",
    pale_mounted_rf_draugr_hero_dread_gryphon = "rf_draugr_hero",
    pale_mounted_rf_draugr_hero_frenzied_hellwolf = "rf_draugr_hero",
    pale_mounted_rf_draugr_hero_hellhound = "rf_draugr_hero",
    pale_mounted_rf_draugr_hero_hellwolf_king = "rf_draugr_hero",
    pale_mounted_rf_draugr_hero_undead_gryphon = "rf_draugr_hero",
    pale_mounted_rf_draugr_huskarl_bone_eagle = "rf_draugr_huskarl",
    pale_mounted_rf_draugr_huskarl_hellhound = "rf_draugr_huskarl",
    pale_mounted_rf_draugr_huskarl_undead_direwolf = "rf_draugr_huskarl",
    pale_mounted_rf_draugr_huskarl_undead_gryphon = "rf_draugr_huskarl",
    pale_mounted_rf_draugr_shaman_bone_eagle = "rf_draugr_shaman",
    pale_mounted_rf_draugr_shaman_undead_eagle = "rf_draugr_shaman",
    pale_mounted_rf_draugr_warrior_rotten_wolf = "rf_draugr_warrior",
    pale_mounted_rf_draugr_warrior_undead_direwolf = "rf_draugr_warrior",
    pale_mounted_rf_fencer_nag = "rf_fencer",
    pale_mounted_rf_fencer_pegasus = "rf_fencer",
    pale_mounted_rf_fencer_warhorse = "rf_fencer",
    pale_mounted_rf_knight_anointed_knight_warhorse = "rf_knight_anointed",
    pale_mounted_rf_knight_anointed_royal_gryphon = "rf_knight_anointed",
    pale_mounted_rf_knight_anointed_tamed_gryphon = "rf_knight_anointed",
    pale_mounted_rf_man_at_arms_nag = "rf_man_at_arms",
    pale_mounted_rf_man_at_arms_warhorse = "rf_man_at_arms",
    pale_mounted_rf_marshal_knight_warhorse = "rf_marshal",
    pale_mounted_rf_marshal_royal_pegasus = "rf_marshal",
    pale_mounted_rf_marshal_tamed_gryphon = "rf_marshal",
    pale_mounted_rf_marshal_warhorse = "rf_marshal",
    pale_mounted_rf_skeleton_centurion_bone_pegasus = "rf_skeleton_centurion",
    pale_mounted_rf_skeleton_centurion_bone_warhorse = "rf_skeleton_centurion",
    pale_mounted_rf_skeleton_centurion_gilded_necroserpent = "rf_skeleton_centurion",
    pale_mounted_rf_skeleton_centurion_hellfire_destrier = "rf_skeleton_centurion",
    pale_mounted_rf_skeleton_centurion_necroserpent = "rf_skeleton_centurion",
    pale_mounted_rf_skeleton_centurion_undead_pegasus = "rf_skeleton_centurion",
    pale_mounted_rf_skeleton_decanus_bone_nag = "rf_skeleton_decanus",
    pale_mounted_rf_skeleton_decanus_bone_warhorse = "rf_skeleton_decanus",
    pale_mounted_rf_skeleton_heavy_elite_gilded_necroserpent = "rf_skeleton_heavy_elite",
    pale_mounted_rf_skeleton_heavy_elite_necroserpent = "rf_skeleton_heavy_elite",
    pale_mounted_rf_skeleton_legatus_bone_pegasus = "rf_skeleton_legatus",
    pale_mounted_rf_skeleton_legatus_dread_gryphon = "rf_skeleton_legatus",
    pale_mounted_rf_skeleton_legatus_gilded_necroserpent = "rf_skeleton_legatus",
    pale_mounted_rf_skeleton_legatus_hellfire_destrier = "rf_skeleton_legatus",
    pale_mounted_rf_skeleton_legatus_nightmare = "rf_skeleton_legatus",
    pale_mounted_rf_skeleton_legatus_undead_gryphon = "rf_skeleton_legatus",
    pale_mounted_rf_skeleton_medium_elite_bone_nag = "rf_skeleton_medium_elite",
    pale_mounted_rf_skeleton_medium_elite_bone_warhorse = "rf_skeleton_medium_elite",
    pale_mounted_rf_squire_knight_warhorse = "rf_squire",
    pale_mounted_rf_squire_pegasus = "rf_squire",
    pale_mounted_rf_squire_royal_pegasus = "rf_squire",
    pale_mounted_rf_squire_warhorse = "rf_squire",
    pale_mounted_rf_zombie_hero_hellfire_destrier = "rf_zombie_hero",
    pale_mounted_rf_zombie_hero_rotten_warhorse = "rf_zombie_hero",
    pale_mounted_rf_zombie_hero_undead_wyvern = "rf_zombie_hero",
    pale_mounted_rf_zombie_orc_warlord_ironmane_rotten_boar = "rf_zombie_orc_warlord",
    pale_mounted_rf_zombie_orc_warrior_rotten_boar = "rf_zombie_orc_warrior",
    pale_mounted_rr_bandit_blademaster_warhorse = "rr_bandit_blademaster",
    pale_mounted_rr_bandit_captain_nag = "rr_bandit_captain",
    pale_mounted_rr_bandit_captain_warhorse = "rr_bandit_captain",
    pale_mounted_rr_bandit_deserter_nag = "rr_bandit_deserter",
    pale_mounted_rr_bandit_deserter_warhorse = "rr_bandit_deserter",
    pale_mounted_rr_bandit_skirmisher_nag = "rr_bandit_skirmisher",
    pale_mounted_rr_bandit_skirmisher_warhorse = "rr_bandit_skirmisher",
    pale_mounted_rr_bandit_veteran_nag = "rr_bandit_veteran",
    pale_mounted_rr_bandit_veteran_warhorse = "rr_bandit_veteran",
    pale_mounted_rr_nomad_dervish_frenzied_hyena = "rr_nomad_dervish",
    pale_mounted_rr_nomad_dervish_nag = "rr_nomad_dervish",
    pale_mounted_rr_nomad_dervish_tamed_hyena = "rr_nomad_dervish",
    pale_mounted_rr_nomad_dervish_warhorse = "rr_nomad_dervish",
    pale_mounted_rr_nomad_desert_hawk_camel = "rr_nomad_desert_hawk",
    pale_mounted_rr_nomad_desert_hawk_desert_eagle = "rr_nomad_desert_hawk",
    pale_mounted_rr_nomad_desert_hawk_golden_eagle = "rr_nomad_desert_hawk",
    pale_mounted_rr_nomad_desert_hawk_nag = "rr_nomad_desert_hawk",
    pale_mounted_rr_nomad_desert_hawk_war_camel = "rr_nomad_desert_hawk",
    pale_mounted_rr_nomad_desert_hawk_warhorse = "rr_nomad_desert_hawk",
    pale_mounted_rr_nomad_sand_stalker_carrion_vulture = "rr_nomad_sand_stalker",
    pale_mounted_rr_nomad_sand_stalker_desert_eagle = "rr_nomad_sand_stalker",
    pale_mounted_rr_nomad_sand_stalker_golden_eagle = "rr_nomad_sand_stalker",
    pale_mounted_rr_nomad_sand_stalker_serpent_mount = "rr_nomad_sand_stalker",
    pale_mounted_rr_skeleton_archer_ash_vulture = "rr_skeleton_archer",
    pale_mounted_rr_skeleton_archer_bone_eagle = "rr_skeleton_archer",
    pale_mounted_rr_skeleton_archer_undead_eagle = "rr_skeleton_archer",
    pale_mounted_rr_skeleton_ash_ash_vulture = "rr_skeleton_ash",
    pale_mounted_rr_skeleton_ash_bone_camel = "rr_skeleton_ash",
    pale_mounted_rr_skeleton_ash_bone_nag = "rr_skeleton_ash",
    pale_mounted_rr_skeleton_ash_bone_war_camel = "rr_skeleton_ash",
    pale_mounted_rr_skeleton_ash_bone_warhorse = "rr_skeleton_ash",
    pale_mounted_rr_skeleton_chief_bone_pegasus = "rr_skeleton_chief",
    pale_mounted_rr_skeleton_chief_bone_warhorse = "rr_skeleton_chief",
    pale_mounted_rr_skeleton_chief_frenzied_hellwolf = "rr_skeleton_chief",
    pale_mounted_rr_skeleton_chief_hellfire_destrier = "rr_skeleton_chief",
    pale_mounted_rr_skeleton_chief_undead_direwolf = "rr_skeleton_chief",
    pale_mounted_rr_skeleton_chief_undead_wyvern = "rr_skeleton_chief",
    pale_mounted_rr_skeleton_executioner_bone_pegasus = "rr_skeleton_executioner",
    pale_mounted_rr_skeleton_executioner_bone_warhorse = "rr_skeleton_executioner",
    pale_mounted_rr_skeleton_executioner_frenzied_hellwolf = "rr_skeleton_executioner",
    pale_mounted_rr_skeleton_executioner_hellfire_destrier = "rr_skeleton_executioner",
    pale_mounted_rr_skeleton_executioner_undead_direwolf = "rr_skeleton_executioner",
    pale_mounted_rr_skeleton_executioner_undead_wyvern = "rr_skeleton_executioner",
    pale_mounted_rr_skeleton_skullwarrior_gilded_necroserpent = "rr_skeleton_skullwarrior",
    pale_mounted_rr_skeleton_skullwarrior_necroserpent = "rr_skeleton_skullwarrior",
    pale_mounted_rr_skeleton_warrior_bone_nag = "rr_skeleton_warrior",
    pale_mounted_rr_skeleton_warrior_bone_warhorse = "rr_skeleton_warrior",
    pale_mounted_southern_eagle_archer_desert_eagle = "southern_eagle_archer",
    pale_mounted_southern_eagle_archer_golden_eagle = "southern_eagle_archer",
    pale_mounted_zombie_knight_hellfire_destrier = "zombie_knight",
    pale_mounted_zombie_knight_rotten_warhorse = "zombie_knight",
    pale_mounted_zombie_nomad_bone_camel = "zombie_nomad",
    pale_mounted_zombie_nomad_bone_war_camel = "zombie_nomad",
    pale_mounted_zombie_yeoman_bone_nag = "zombie_yeoman",
    pale_mounted_zombie_yeoman_bone_warhorse = "zombie_yeoman"
};
