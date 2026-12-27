// ============================================================
// Black Pyramid: Smith — settings
// ============================================================

::BPSmith.Config <- {
	// ── Perk group ──
	// Chance (0..1) that a recruit gets the Smith perk group.
	GroupChance = 0.05,

	// Apprentice: XP multiplier.
	ApprenticeXPMult = 1.05,
	// Smith: extra XP on top of Apprentice (+5% more: 10% in total, added, not multiplied).
	SmithXPBonus = 0.05,

	// Backgrounds that ALWAYS get the Smith perk group (others: GroupChance).
	GuaranteedBackgrounds = [
		"background.apprentice"
	],

	// Level the smith must reach to work the anvil.
	SmithMinLevel = 11,

	// Permanent injuries that cripple the smith (the Smith perk goes dark).
	BlockingInjuries = [
		"injury.missing_hand",
		"injury.missing_finger",
		"injury.broken_elbow_joint",
		"injury.brain_damage"
	],

	// ── Forging bonus (regular ingots) ──
	// Cap of the roll at SmithMinLevel, +1% per BonusLevelStep levels above it (1 = every level).
	// Two independent rolls in [1..cap] %: the smaller goes to min damage,
	// the larger to max damage (same scheme as Legacy's "trusted weapon").
	BonusCapBase  = 5,
	BonusLevelStep = 1,

	// Ingots needed for one forging.
	IngotsPerForge = 4,

	// ── Ingot prices ──
	IngotValue     = 50,
	FineIngotValue = 100,

	// ── Schematic drops (out of 10000) ──
	// Same as a YELLOW (Rare) BP ring, from ANY enemy (v2: no weapon needed):
	//   regular enemy: blank 0.60% x Rare 23% = 0.138% -> 14 (about 1 in 714 kills);
	//   boss / champion (m.IsMiniboss): Rare ring 16.67% -> 1667 (about 1 in 6).
	SchematicMobP10K  = 14,
	SchematicBossP10K = 1667,

	// ── Which schematic an enemy drops ──
	// Not the enemy's own weapon, but a RANDOM forgeable weapon of the same
	// class and grip (one-handed / two-handed): a hatchet gives a schematic of
	// some one-handed axe, a two-handed mallet one of some two-handed hammer.
	// Class = the FIRST name of this list the weapon has (that is how hybrids
	// are sorted); the same rule sorts the forgeable weapons into classes.
	// Names are keys of ::Const.Items.WeaponType; unknown names are skipped.
	// The resulting classes are written to the log ("BP Smith: schematic class ...").
	SchematicClassOrder = [
		"Polearm", "Firearm", "Crossbow", "Bow", "Throwing", "Sling",
		"Dagger", "Spear", "Flail", "Hammer", "Mace", "Axe", "Cleaver", "Sword"
	],

	// Enemies that never drop schematics (actor flags): greenskins and the dead.
	SchematicExcludeActorFlags = [
		"undead",   // skeletons, zombies, vampires, ghosts, draugr
		"orc",
		"goblin"
	],

	// Weapons that never give a schematic, by ID prefix — a backup for
	// greenskin and ancient weapons in case their bearer has none of the flags above.
	SchematicExcludeWeaponPrefixes = [
		"weapon.orc_",
		"weapon.goblin_",
		"weapon.ancient_",
		"weapon.broken_ancient_"
	],

	// Single weapons that never give a schematic (banners, instruments).
	SchematicExcludeWeaponIDs = [
		"weapon.player_banner",
		"weapon.faction_banner",
		"weapon.lute",
		"weapon.barbarian_drum"
	],

	// Max length of a custom weapon name.
	MaxNameLength = 32,

	// Shops that offer the anvil (building IDs).
	AnvilBuildings = [
		"building.weaponsmith",
		"building.weaponsmith_oriental"
	],

	// ── The smith grows at the anvil ──
	// Chance (%) that the smith gains something from the work:
	GrowthChanceForge  = 30,   // regular weapon (metal ingots)
	GrowthChanceFamed  = 35,   // famed weapon (superior ingots)
	GrowthChanceTemper = 50,   // tempering
	// What he gains (weights out of their sum) and how much (min..max). No cap.
	Growth = [
		{ Stat = "Bravery",    Weight = 40, Min = 1, Max = 2 },
		{ Stat = "Stamina",    Weight = 40, Min = 1, Max = 2 },
		{ Stat = "MeleeSkill", Weight = 20, Min = 1, Max = 1 }
	],

	// ── Tempering (replaces BP's Weapon Enchant Potion) ──
	// Famed weapon on the top slot + these items in the ingot slots.
	// The effect is the potion's: one random stat, potion ranges.
	TemperBloodScript = "scripts/items/misc/lindwurm_blood_item",
	TemperBloodCount  = 2,
	TemperGoldScript  = "scripts/items/loot/gold_ingot_item",
	TemperGoldCount   = 1,

	// ── Casting a gold ingot ──
	// Gold items in the ingot slots, any mix. Each item has a weight; weight
	// CastWeightNeeded (or more — the excess is lost) makes one gold ingot.
	CastWeightNeeded = 4,
	GoldWeights = {
		"scripts/items/loot/jeweled_crown_item"        : 3,
		"scripts/items/loot/golden_chalice_item"       : 3,
		"scripts/items/loot/ancient_gold_coins_item"   : 2,
		"scripts/items/loot/glittering_rock_item"      : 1,
		"scripts/items/loot/deformed_valuables_item"   : 1,
		"scripts/items/loot/goblin_rank_insignia_item" : 1
	},

	// Taxidermist recipes switched off by this mod (the anvil does it now).
	// Old saves are safe: the game skips saved recipes it does not know.
	DisabledBlueprints = [
		"scripts/crafting/blueprints/gold_ingot1_blueprint",
		"scripts/crafting/blueprints/gold_ingot2_blueprint",
		"scripts/crafting/blueprints/gold_ingot3_blueprint",
		"scripts/crafting/blueprints/gold_ingot4_blueprint",
		"scripts/crafting/blueprints/gold_ingot5_blueprint",
		"scripts/crafting/blueprints/gold_ingot6_blueprint",
		"scripts/crafting/blueprints/enchant_potion_blueprint"
	],

	// ── Smelting ──
	// ANY regular weapon can be smelted into a Metal Ingot, any famed weapon into a
	// Superior Metal Ingot — except the weapons below (wood, cloth, instruments, banners).
	// IDs checked against the game's weapon scripts.
	SmeltExcludeIDs = [
		"weapon.player_banner",
		"weapon.faction_banner",
		"weapon.lute",
		"weapon.barbarian_drum",            // Drum
		"weapon.wooden_stick",
		"weapon.bludgeon",
		"weapon.claw_club",
		"weapon.orc_wooden_club",           // Tree Limb
		"weapon.wooden_flail",
		"weapon.reinforced_wooden_flail",
		"weapon.two_handed_wooden_flail",
		"weapon.two_handed_wooden_hammer",  // Two-Handed Mallet
		"weapon.rf_reinforced_wooden_poleflail",
		"weapon.pitchfork",
		"weapon.goblin_staff",              // Gnarly Staff
		"weapon.rf_draugr_shaman_staff",
		"weapon.staff_sling",
		"weapon.nomad_sling"
	],

	// ── Weapons that can be FORGED (and whose schematics drop) ──
	// IDs checked against the game's weapon scripts (vanilla + Reforged + BP).
	// A schematic drops only for a weapon that ALSO has a famed version
	// ("no famed" below = no schematics for it; harmless to keep in the list).
	ForgeableIDs = [
		// daggers
		"weapon.rondel_dagger"
		"weapon.qatal_dagger"
		"weapon.estoc"                    // famed version only in newer Reforged

		// sword
		"weapon.shamshir"
		"weapon.noble_sword"
		"weapon.fencing_sword"

		// 2H sword
		"weapon.warbrand"
		"weapon.longsword"
		"weapon.greatsword"
		"weapon.guts_sword"               // BP, no famed (старый класс, для совместимости сейвов)
		"weapon.rf_guts_sword"            // BP, no famed (новый rf-класс, выдаётся мобам)
		"weapon.exesword"                 // famed version only in newer Reforged

		// mace
		"weapon.heavy_southern_mace"      // no famed
		"weapon.winged_mace"              // was "weapon.mace"

		// 2H mace
		"weapon.polemace"
		"weapon.two_handed_flanged_mace"

		// spear
		"weapon.fighting_spear"           // was "weapon.spear"

		// axe
		"weapon.fighting_axe"             // was "weapon.axe"

		// 2H axe
		"weapon.bardiche"
		"weapon.greataxe"
		"weapon.longaxe"

		// flail
		"weapon.flail"
		"weapon.three_headed_flail"

		// 2H flail
		"weapon.two_handed_flail"

		// cleaver
		"weapon.military_cleaver"         // was "weapon.cleaver"
		"weapon.khopesh"

		// 2H cleaver
		"weapon.two_handed_scimitar"

		// hammer
		"weapon.warhammer"

		// 2H hammer
		"weapon.polehammer"
		"weapon.two_handed_hammer"

		// polearms
		"weapon.billhook"
		"weapon.pike"
		"weapon.swordlance"
		"weapon.poleaxe"                  // famed version only in newer Reforged

		// ranged
		"weapon.war_bow"                  // was "weapon.warbow"
		"weapon.heavy_crossbow"
		"weapon.handgonne"
		"weapon.javelin"
		"weapon.throwing_axe"

		// Reforged
		"weapon.rf_battle_axe"
		"weapon.rf_two_handed_falchion"   // no famed
		"weapon.rf_estoc"
		"weapon.rf_swordstaff"
		"weapon.rf_poleflail"
		"weapon.rf_greatsword"            // no famed
		"weapon.rf_halberd"
		"weapon.rf_kriegsmesser"
		// "weapon.rf_voulge"  // УБРАН из ковки: именная версия вульжа в Reforged сломана —
		//                      named_rf_voulge имеет ID weapon.named_rf_battle_axe и
		//                      NameList = CleaverNames, поэтому ковка «Алебарды» (вульжа)
		//                      давала именной «боевой топор»/тесак (Axe/Hammer). Вернуть,
		//                      если Reforged починит named_rf_voulge.
		"weapon.rf_poleaxe"
	]
};

// Fast lookup tables.
::BPSmith.Config.ForgeableSet <- {};
foreach (id in ::BPSmith.Config.ForgeableIDs) ::BPSmith.Config.ForgeableSet[id] <- true;
::BPSmith.Config.SchematicExcludeWeaponSet <- {};
foreach (id in ::BPSmith.Config.SchematicExcludeWeaponIDs) ::BPSmith.Config.SchematicExcludeWeaponSet[id] <- true;
::BPSmith.Config.SmeltExcludeSet <- {};
foreach (id in ::BPSmith.Config.SmeltExcludeIDs) ::BPSmith.Config.SmeltExcludeSet[id] <- true;
