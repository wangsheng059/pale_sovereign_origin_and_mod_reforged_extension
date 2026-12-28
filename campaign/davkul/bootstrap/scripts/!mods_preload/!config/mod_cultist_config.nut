// mod_cultist_config.nut
//
// Auto-loaded at preload time (this folder is !mods_preload/!config/).
//
// Adds:
//   * ::Const.FactionType.Cultists / ::Const.Faction.Cultists
//   * ::Const.FactionBase entry for the cultist bust
//   * ::Const.Music.CultistTracks
//   * ::Const.FactionTrait extensions (settlement / nobleHouse actions)
//   * ::Const.CultistTraits
//   * ::Const.Items.NamedCultistWeapons / NamedCultistHelmets
//   * EntityType.Cultist_* entries + Const.World.Spawn.Troops entries +
//     Const.Tactical.Actor stats for each cultist unit
//   * Const.AI.Behavior.ID entries for the priest/sacrifice behaviours
//   * Const.Items.ItemType.Cultist flag
//
// All `<-` registrations are now guarded with `in` checks so this file is
// safe to load multiple times across reloads / hot patches.

local gt = this.getroottable();

::Const.CultistConfig <- {
	MaxLairsInDevelopment = 3,
	SacrificeForLvl2 = 15,				// How many sacrifices before upgrade to lvl2
	SacrificeForLvl3 = 30,
	MaxSacrifices = 30,
	LairResourcesPerSacrifice = 10,
	MaxLairResources = 300,
	MinLairResources = 100,
	LairNames = [
		["邪教徒窝点"],
		["邪教徒巢穴"],
		["邪教徒秘所"],
	],
	MaxRitualSites = 2,
	DelayBetweenRaids = 4,
	EnlightenedFanaticMaxDay = 200.0,
	EnlightenedFanaticMaxOdds = 40,
	EnlightenedFanaticMinOdds = 10,

	// ---- Spawn frequency tuning (RF/HD compat version) -----------------
	// Original mod was extremely aggressive with cultist presence:
	//   raiders fired every 1 day, roamers every 2 days, contracts every 7.
	// That caused complaints about cultists dominating both the world map
	// and the noble contract board. These values roughly halve activity.
	RoamerSpawnCooldownDays = 4,		// was hardcoded 2
	RaiderSpawnCooldownDays = 3,		// was hardcoded 1
	ContractCooldownDays = 14,			// was hardcoded 7 (matches vanilla brigand contracts)
};

// ---- Faction type / faction index --------------------------------------
// Guarded so reloads don't double-increment COUNT.
if (!("Cultists" in ::Const.FactionType))
{
	::Const.FactionType.Cultists <- ::Const.FactionType.COUNT;
	::Const.FactionType.COUNT++;
}
if (!("Cultists" in ::Const.Faction))
{
	::Const.Faction.Cultists <- ::Const.Faction.COUNT;
	::Const.Faction.COUNT++;
}
if (::Const.FactionBase.find("bust_base_mod_cultist") == null)
{
	::Const.FactionBase.push("bust_base_mod_cultist");
}

local _davkulTracks = [
	"music/davkul_battle_01.ogg",
	"music/davkul_battle_02.ogg"
];
if (!("CultistTracks" in ::Const.Music))
{
	::Const.Music.CultistTracks <- _davkulTracks;
}
else
{
	::Const.Music.CultistTracks = _davkulTracks;
}
if (!("CultistBossTracks" in ::Const.Music))
{
	::Const.Music.CultistBossTracks <- [
		"music/davkul_legendary_boss.ogg"
	];
}

// ---- FactionTrait actions ----------------------------------------------
// Don't re-append on reload.
local _settlementActions = ::Const.FactionTrait.Actions[::Const.FactionTrait.Settlement];
if (_settlementActions.find("scripts/factions/actions/drive_away_cultists_action") == null)
{
	_settlementActions.push("scripts/factions/actions/drive_away_cultists_action");
}
local _nobleActions = ::Const.FactionTrait.Actions[::Const.FactionTrait.NobleHouse];
if (_nobleActions.find("scripts/factions/actions/free_cultist_prisoner_action") == null)
{
	_nobleActions.push("scripts/factions/actions/free_cultist_prisoner_action");
}

if (!("CultistTraits" in ::Const))
{
	::Const.CultistTraits <- [
		"scripts/factions/actions/spawn_cultist_roamers_action",
		"scripts/factions/actions/spawn_cultist_camp_action",
		"scripts/factions/actions/spawn_cultist_legendary_camp_action",
		"scripts/factions/actions/spawn_cultist_ritual_site_action",
		"scripts/factions/actions/spawn_cultist_raiders_action"
	];
}

if (!("NamedCultistWeapons" in ::Const.Items))
{
	::Const.Items.NamedCultistWeapons <- [
		"weapons/named/cultist_named_billhook",
		"weapons/named/cultist_named_crowbeak",
		"weapons/named/cultist_named_scythe"
	];
}

// ---- Helpers to extend AI / Entity / Item enums idempotently ----------
local function addAIBehaviour(_id, _name, _order, _score = null)
{
	if (_id in ::Const.AI.Behavior.ID) return;	// already present
	::Const.AI.Behavior.ID[_id] <- ::Const.AI.Behavior.ID.COUNT;
	::Const.AI.Behavior.ID.COUNT++;
	::Const.AI.Behavior.Name.push(_name);
	::Const.AI.Behavior.Order[_id] <- _order;
	if (_score != null)
	{
		::Const.AI.Behavior.Score[_id] <- _score;
	}
}
local function addEntityType(_id, _name, _namePlural, _icon)
{
	if (_id in ::Const.EntityType) return;
	if (!("EntityTypeMax" in ::Const))
	{
		local max = 0;
		foreach (key, value in ::Const.EntityType)
		{
			if (typeof value == "integer" && value > max) max = value;
		}
		::Const.EntityTypeMax <- max;
	}
	::Const.EntityType[_id] <- ++::Const.EntityTypeMax;
	::Const.Strings.EntityName.push(_name);
	::Const.Strings.EntityNamePlural.push(_namePlural);
	::Const.EntityIcon.push(_icon);
}
local function addItemType(_id)
{
	if (_id in ::Const.Items.ItemType)
	{
		return;
	}
	local highest = -1;
	foreach (key, value in ::Const.Items.ItemType)
	{
		if (value > highest) highest = value;
	}
	::Const.Items.ItemType[_id] <- highest * 2;
	::Const.Items.ItemFilter.All = ::Const.Items.ItemFilter.All | ::Const.Items.ItemType[_id];
}

addItemType("Cultist");

addAIBehaviour("ModDavkulPriestSupport", "ModDavkul.Priest Move into Support Range", 51, 100);
addAIBehaviour("ModDavkulPriestDarkChant", "ModDavkul.Priest Dark Chant", 50, 150);
addAIBehaviour("ModDavkulPriestSacrifice", "ModDavkul.Priest Sacrifice Ally", 100);
addAIBehaviour("ModDavkulHighPriestReinforcements", "ModDavkul.HighPriest Summon Reinforcements", 50, 100);
addAIBehaviour("ModDavkulSacrificeStick", "ModDavkul.Sacrifice Stick to Priest", 100);
addAIBehaviour("ModDavkulHeavySling", "ModDavkul.Hunter Heavy Sling", 21);
addAIBehaviour("ModDavkulMancatcherCatch", "ModDavkul.Mancatcher Catch", 21);
addAIBehaviour("ModDavkulMancatcherRattle", "ModDavkul.Mancatcher Rattle", 21);

addEntityType("Cultist_Sacrifice", "达库尔的祭品", "达库尔的祭品", "cultist_orientation");
addEntityType("Cultist_Acolyte", "达库尔侍祭", "达库尔侍祭", "acolyte_orientation");
addEntityType("Cultist_Fanatic", "达库尔盲信者", "达库尔盲信者", "fanatic_orientation");
addEntityType("Cultist_Fanatic_Enlightened", "达库尔开悟盲信者", "达库尔开悟盲信者", "fanatic_orientation");
addEntityType("Cultist_Hunter", "达库尔猎手", "达库尔猎手", "hunter_orientation");
addEntityType("Cultist_Defiler", "达库尔亵渎者", "达库尔亵渎者", "defiler_orientation");
addEntityType("Cultist_Mancatcher", "达库尔捕人者", "达库尔捕人者", "mancatcher_orientation");
addEntityType("Cultist_Preacher", "达库尔传道者", "达库尔传道者", "prophet_orientation");
addEntityType("Cultist_Herald", "达库尔先驱", "达库尔先驱", "prophet_orientation");
addEntityType("Cultist_Prophet", "达库尔先知", "达库尔先知", "prophet_orientation");
addEntityType("Cultist_High_Priest", "达库尔大祭司", "达库尔大祭司", "prophet_orientation");

if (!("NamedCultistHelmets" in ::Const.Items))
{
	::Const.Items.NamedCultistHelmets <- ["helmets/named/cultist_flesh_defiler_named"];
}

if (!("DefilerNames" in ::Const.Strings))
{
	::Const.Strings.DefilerNames <- ["戈拉斯", "哈格罗斯", "斯卡尔", "沃加罗斯", "德拉卡", "克鲁尔", "哈格尼尔", "莫格法", "蒙古因", "沙卡尔", "霍尔戈斯", "弗洛格林", "普米尔", "雷尔索斯"];
	::Const.Strings.DefilerTitles <- ["毁灭者", "焦黑者", "不洁者", "千口者", "不败者", "染血者", "达库尔之拳", "不屈者", "令人畏惧者", "灰烬者", "风暴", "无面者"];
}

// ---- Troop spawn templates --------------------------------------------
// `<-` is idempotent in squirrel slot-creation: re-assigning the slot just
// overwrites it. We still guard for clarity.
if (!("Cultist_Sacrifice" in ::Const.World.Spawn.Troops))
{
	::Const.World.Spawn.Troops.Cultist_Sacrifice <- {
		ID = ::Const.EntityType.Cultist_Sacrifice,
		Variant = 0,
		Strength = 1,
		Cost = 1,
		Row = 2,
		Script = "scripts/entity/tactical/cultist/mod_cultist_sacrifice",
		TitleList = null
	};

	::Const.World.Spawn.Troops.Cultist_Acolyte <- {
		ID = ::Const.EntityType.Cultist_Acolyte,
		Variant = 0,
		Strength = 10,
		Cost = 10,
		Row = 0,
		Script = "scripts/entity/tactical/cultist/mod_cultist_acolyte",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Fanatic <- {
		ID = ::Const.EntityType.Cultist_Fanatic,
		Variant = 0,
		Strength = 20,
		Cost = 20,
		Row = 0,
		Script = "scripts/entity/tactical/cultist/mod_cultist_fanatic",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Fanatic_Enlightened <- {
		ID = ::Const.EntityType.Cultist_Fanatic_Enlightened,
		Variant = 0,
		Strength = 25,
		Cost = 25,
		Row = 0,
		Script = "scripts/entity/tactical/cultist/mod_cultist_fanatic_enlightened",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Hunter <- {
		ID = ::Const.EntityType.Cultist_Hunter,
		Variant = 0,
		Strength = 20,
		Cost = 25,
		Row = 2,
		Script = "scripts/entity/tactical/cultist/mod_cultist_hunter",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Defiler <- {
		ID = ::Const.EntityType.Cultist_Defiler,
		Variant = 3,
		Strength = 40,
		Cost = 40,
		Row = 1,
		Script = "scripts/entity/tactical/cultist/mod_cultist_defiler",
		NameList = ::Const.Strings.DefilerNames,
		TitleList = ::Const.Strings.DefilerTitles
	};
	::Const.World.Spawn.Troops.Cultist_Mancatcher <- {
		ID = ::Const.EntityType.Cultist_Mancatcher,
		Variant = 0,
		Strength = 20,
		Cost = 25,
		Row = 1,
		Script = "scripts/entity/tactical/cultist/mod_cultist_mancatcher",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Preacher <- {
		ID = ::Const.EntityType.Cultist_Preacher,
		Variant = 0,
		Strength = 30,
		Cost = 30,
		Row = 2,
		Script = "scripts/entity/tactical/cultist/mod_cultist_preacher",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Herald <- {
		ID = ::Const.EntityType.Cultist_Herald,
		Variant = 0,
		Strength = 30,
		Cost = 30,
		Row = 2,
		Script = "scripts/entity/tactical/cultist/mod_cultist_herald",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_Prophet <- {
		ID = ::Const.EntityType.Cultist_Prophet,
		Variant = 0,
		Strength = 30,
		Cost = 30,
		Row = 2,
		Script = "scripts/entity/tactical/cultist/mod_cultist_prophet",
		TitleList = null
	};
	::Const.World.Spawn.Troops.Cultist_High_Priest <- {
		ID = ::Const.EntityType.Cultist_High_Priest,
		Variant = 0,
		Strength = 50,
		Cost = 50,
		Row = 3,
		Script = "scripts/entity/tactical/cultist/mod_cultist_high_priest",
		TitleList = null
	};
}

// ---- Tactical.Actor stats ---------------------------------------------
if (!("Cultist_Sacrifice" in ::Const.Tactical.Actor))
{
	::Const.Tactical.Actor.Cultist_Sacrifice <- {
		XP = 100,
		ActionPoints = 12,
		Hitpoints = 50,
		Bravery = 45,
		Stamina = 100,
		MeleeSkill = 0,
		RangedSkill = 0,
		MeleeDefense = 0,
		RangedDefense = 0,
		Initiative = 110,
		FatigueEffectMult = 1.0,
		MoraleEffectMult = 0.0,
		Armor = [0, 0],
		FatigueRecoveryRate = 15
	};

	::Const.Tactical.Actor.Cultist_Acolyte <- {
		XP = 150, ActionPoints = 9, Hitpoints = 70, Bravery = 55, Stamina = 100,
		MeleeSkill = 60, RangedSkill = 0, MeleeDefense = 5, RangedDefense = 5,
		Initiative = 95, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 15
	};
	::Const.Tactical.Actor.Cultist_Fanatic <- {
		XP = 200, ActionPoints = 9, Hitpoints = 70, Bravery = 65, Stamina = 100,
		MeleeSkill = 65, RangedSkill = 0, MeleeDefense = 5, RangedDefense = 5,
		Initiative = 100, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 15
	};
	::Const.Tactical.Actor.Cultist_Hunter <- {
		XP = 200, ActionPoints = 9, Hitpoints = 70, Bravery = 65, Stamina = 100,
		MeleeSkill = 40, RangedSkill = 70, MeleeDefense = 0, RangedDefense = 10,
		Initiative = 100, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 15
	};
	::Const.Tactical.Actor.Cultist_Defiler <- {
		XP = 400, ActionPoints = 9, Hitpoints = 80, Bravery = 80, Stamina = 130,
		MeleeSkill = 85, RangedSkill = 0, MeleeDefense = 18, RangedDefense = 0,
		Initiative = 90, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 20
	};
	::Const.Tactical.Actor.Cultist_Mancatcher <- {
		XP = 400, ActionPoints = 9, Hitpoints = 55, Bravery = 60, Stamina = 130,
		MeleeSkill = 70, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 5,
		Initiative = 110, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 20
	};
	::Const.Tactical.Actor.Cultist_Preacher <- {
		XP = 200, ActionPoints = 9, Hitpoints = 70, Bravery = 80, Stamina = 100,
		MeleeSkill = 60, RangedSkill = 15, MeleeDefense = 15, RangedDefense = 15,
		Initiative = 100, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 25
	};
	::Const.Tactical.Actor.Cultist_Herald <- {
		XP = 250, ActionPoints = 9, Hitpoints = 75, Bravery = 100, Stamina = 100,
		MeleeSkill = 70, RangedSkill = 20, MeleeDefense = 20, RangedDefense = 20,
		Initiative = 100, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 25
	};
	::Const.Tactical.Actor.Cultist_Prophet <- {
		XP = 300, ActionPoints = 9, Hitpoints = 80, Bravery = 120, Stamina = 100,
		MeleeSkill = 80, RangedSkill = 25, MeleeDefense = 25, RangedDefense = 25,
		Initiative = 100, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 25
	};
	::Const.Tactical.Actor.Cultist_High_Priest <- {
		XP = 600, ActionPoints = 9, Hitpoints = 90, Bravery = 120, Stamina = 450,
		MeleeSkill = 90, RangedSkill = 40, MeleeDefense = 40, RangedDefense = 40,
		Initiative = 125, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0,
		Armor = [0, 0], FatigueRecoveryRate = 25
	};
}
