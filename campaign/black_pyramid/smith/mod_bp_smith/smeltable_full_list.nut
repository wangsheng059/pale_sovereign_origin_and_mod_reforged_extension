// ============================================================
// Black Pyramid: Smith — the original list of 140 weapons (REFERENCE ONLY, not loaded)
//
// Taken from Legacy's weapon_kills table. Some IDs there are guesses and match no
// weapon in the game (e.g. "weapon.warbow" — the real one is "weapon.war_bow";
// "weapon.short_sword"), so smelting no longer uses a list: any regular weapon
// can be smelted except SmeltExcludeIDs in config.nut.
// ============================================================

::BPSmith.SmeltableIDsFull <- [
	// DAGGERS (1H)
	"weapon.knife"
	"weapon.dagger"
	"weapon.goblin_notched_blade"  // Notched Blade
	"weapon.rondel_dagger"
	"weapon.qatal_dagger"
	"weapon.estoc"
	"weapon.broken_ancient_sword"
	"weapon.short_sword"  // Shortsword
	"weapon.saif"
	"weapon.falchion"
	"weapon.cruel_falchion"  // Goblin
	"weapon.ancient_sword"
	"weapon.scimitar"
	"weapon.sword"  // Arming Sword
	"weapon.shamshir"
	"weapon.noble_sword"
	"weapon.fencing_sword"
	"weapon.rhomphaia"
	"weapon.warbrand"
	"weapon.longsword"
	"weapon.greatsword"
	"weapon.guts_sword"
	"weapon.rf_guts_sword"
	"weapon.exesword"
	"weapon.hatchet"
	"weapon.hand_axe"
	"weapon.axe"  // Fighting Axe
	"weapon.barbarian_axe"  // Barbarian 1H Axe (~ Fighting Axe)
	"weapon.orc_axe"
	"weapon.military_pick"  // high armor pen
	"weapon.woodcutters_axe"  // Woodcutter's Axe
	"weapon.bardiche"
	"weapon.greataxe"
	"weapon.longaxe"
	"weapon.heavy_rusty_axe"  // Rusty Greataxe (WotN)
	"weapon.orc_axe_2h"  // Man Splitter
	"weapon.barbarian_axe_2h"  // Barbarian 2H Axe (WotN)
	"weapon.peasantshovel"  // Lumberjack's Axe / Shovel
	"weapon.militia_cleaver"  // Militia Cleaver
	"weapon.scramasax"  // Scramasax
	"weapon.cleaver"  // Military Cleaver
	"weapon.khopesh"
	"weapon.orc_cleaver"
	"weapon.battle_whip"
	"weapon.crypt_cleaver"
	"weapon.rusty_warblade"
	"weapon.two_handed_scimitar"
	"weapon.flail"
	"weapon.three_headed_flail"
	"weapon.two_handed_flail"
	"weapon.orc_flail_2h"  // Berserk Chain
	"weapon.pickaxe"  // Pickaxe
	"weapon.warhammer"
	"weapon.polehammer"
	"weapon.two_handed_hammer"
	"weapon.two_handed_skull_hammer"  // Barbarian (WotN)
	"weapon.wooden_stick"
	"weapon.bludgeon"
	"weapon.barbarian_mace"  // Claw Club (WotN)
	"weapon.nomad_mace"
	"weapon.goblin_staff"  // Gnarly Staff
	"weapon.orc_wooden_club"  // Tree Limb
	"weapon.morning_star"
	"weapon.light_southern_mace"
	"weapon.orc_mace"  // Cudgel
	"weapon.heavy_southern_mace"
	"weapon.mace"  // Winged Mace
	"weapon.goedendag"
	"weapon.two_handed_spiked_mace"
	"weapon.two_handed_mace"
	"weapon.polemace"
	"weapon.two_handed_flanged_mace"
	"weapon.militia_spear"  // Militia Spear
	"weapon.ancient_spear"
	"weapon.goblin_skewer"
	"weapon.boar_spear"
	"weapon.fire_lance"
	"weapon.spear"  // Fighting Spear
	"weapon.warfork"
	"weapon.spetum"
	// POLEARMS
	"weapon.pitchfork"  // Pitchfork
	"weapon.billhook"
	"weapon.bladed_pike"
	"weapon.jagged_pike"
	"weapon.pike"
	"weapon.swordlance"
	"weapon.warscythe"
	"weapon.peasantscythe"  // Peasant Scythe
	"weapon.goblin_pike"  // Goblin Pike
	"weapon.poleaxe"
	"weapon.short_bow"  // Short Bow
	"weapon.hunting_bow"  // Hunting Bow
	"weapon.goblin_bow"  // Goblin Light Bow
	"weapon.goblin_heavy_bow"  // Goblin Heavy Bow
	"weapon.composite_bow"  // Composite Bow
	"weapon.warbow"
	"weapon.light_crossbow"  // Light Crossbow
	"weapon.crossbow"  // Heavy Crossbow
	"weapon.goblin_crossbow"  // Goblin Crossbow
	"weapon.heavy_crossbow"  // Heavy Siege Crossbow (BD)
	"weapon.handgonne"
	"weapon.javelin"  // Javelins
	"weapon.throwing_axe"
	"weapon.sling"  // Sling (BD)
	"weapon.throwing_spear"  // Throwing Spears (BD)
	"weapon.heavy_javelin"  // Heavy Javelins / дротики варваров
	"weapon.heavy_throwing_axe"  // Heavy Throwing Axes / метательные топорики варваров
	"weapon.orc_javelin"  // Orc Javelins
	"weapon.nomad_sling"  // Nomad Sling (BD)
	"weapon.staff_sling"  // Staff Sling (BD)
	// SPECIAL / MISC
	"weapon.lute"
	"weapon.rf_battle_axe"  // Battle Axe (1H)
	"weapon.rf_two_handed_falchion"  // Two-Handed Falchion
	"weapon.rf_estoc"  // Estoc (2H)
	"weapon.rf_swordstaff"  // Swordstaff
	"weapon.rf_poleflail"  // Poleflail
	"weapon.rf_greatsword"  // Greatsword
	"weapon.rf_halberd"  // Halberd
	"weapon.rf_kriegsmesser"  // Kriegsmesser
	"weapon.rf_voulge"  // Voulge
	"weapon.rf_poleaxe"  // Poleaxe
	"weapon.rf_great_khopesh"  // Great Khopesh
	"weapon.rf_orc_mace_2h"  // Skull Crusher (орк)
	"weapon.rf_reinforced_wooden_poleflail"  // Reinforced Wooden Poleflail
	"weapon.rf_draugr_axe"  // Barrowkin Axe
	"weapon.rf_draugr_cleaver"  // Barrowkin Cleaver
	"weapon.rf_draugr_sword"  // Ancestral Sword
	"weapon.rf_draugr_shaman_staff"  // Barrow Seer's Staff
	"weapon.rf_draugr_battle_axe"  // Barrowkin Battle Axe
	"weapon.rf_draugr_voulge"  // Barrowkin Long Blade
	"weapon.rf_draugr_greataxe"  // Barrowkin Greataxe
	// DAVKUL RISING (RF HD)
	"weapon.cultist_crowbeak"  // Cultist Crowbeak
	"weapon.cultist_mancatcher"  // Cultist Mancatcher
	"weapon.cultist_scythe"  // Cultist Scythe
	"weapon.cultist_billhook"  // Cultist Billhook
	"weapon.heavy_staff_sling"  // Heavy Staff Sling
	"weapon.goblin_falchion"  // RF
	"weapon.goblin_spiked_balls"  // HD (goblin flail balls)
	"weapon.orc_metal_club"  // HD
	"weapon.thorned_whip"  // HD (barbarian)
	"weapon.two_handed_wooden_flail"  // HD
	];
