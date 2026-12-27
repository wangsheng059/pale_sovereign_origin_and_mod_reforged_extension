// =============================================================================
//  Register the brigand entities with Reforged.Entities API.
//  ВНИМАНИЕ: числовые EntityType ID раздаются ДИНАМИЧЕСКИ во время загрузки
//  (зависят от набора и порядка модов). Фиксированных номеров нет. Связь
//  «скрипт <-> архетип» держится строковым ключом (RR_BanditBerserker и т.п.),
//  а НЕ числом. На старые сейвы это не переносится — стабилен только ключ.
// =============================================================================

// Живой максимум ID на текущий момент (учитывает HD_*-сущности Hardened,
// которые добавлены через push мимо внутреннего счётчика Reforged).
local liveMaxEntityID = function() {
	local m = 0;
	foreach (k, v in ::Const.EntityType)
		if (typeof v == "integer" && v > m) m = v;
	return m;
};
// Обёртка: всегда регистрируем по СВЕЖЕМУ свободному ID (_atID = max+1).
// При _atID == max+1 сдвиговые циклы внутри Reforged.addEntity вхолостую
// (нет ID >= max+1), а EntityName.insert(max+1, ...) эквивалентен append.
// Это исключает коллизию ID с временными HD_*-бандитами Hardened.
local addEntity = function( _key, _name, _namePlural, _icon, _faction, _troopDef, _actorDef ) {
	::Reforged.Entities.addEntity(
		_key, _name, _namePlural, _icon, _faction, _troopDef, _actorDef,
		liveMaxEntityID() + 1
	);
};

// -- 1) VETERAN -----------------------------------------------------------------
addEntity(
	"RR_BanditVeteran",
	"强盗老兵",
	"强盗老兵",
	"rf_bandit_marauder_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 45,
		Cost     = 45,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_veteran",
		NameList = ::Const.Strings.RR_VeteranTitles,
		TitleList = null,
	},
	{
		XP             = 450,
		ActionPoints   = 9,
		Hitpoints      = 115,
		Bravery        = 90,
		Stamina        = 135,
		MeleeSkill     = 90,
		RangedSkill    = 50,
		MeleeDefense   = 20,
		RangedDefense  = 10,
		Initiative     = 105,
		Morale         = 2,
	}
);

// -- 2) DESERTER ----------------------------------------------------------------
addEntity(
	"RR_BanditDeserter",
	"强盗逃兵",
	"强盗逃兵",
	"rf_bandit_marauder_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 50,
		Cost     = 50,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_deserter",
		NameList = ::Const.Strings.RR_DeserterTitles,
		TitleList = null,
	},
	{
		XP             = 500,
		ActionPoints   = 9,
		Hitpoints      = 130,
		Bravery        = 100,
		Stamina        = 125,
		MeleeSkill     = 85,
		RangedSkill    = 50,
		MeleeDefense   = 30,
		RangedDefense  = 15,
		Initiative     = 90,
		Morale         = 3,
	}
);

// -- 3) CROSSBOWMAN -------------------------------------------------------------
addEntity(
	"RR_BanditCrossbowman",
	"强盗弩手",
	"强盗弩手",
	"rf_bandit_marksman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 40,
		Cost     = 40,
		Row      = 1,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_crossbowman",
		NameList = ::Const.Strings.RR_CrossbowmanTitles,
		TitleList = null,
	},
	{
		XP             = 420,
		ActionPoints   = 9,
		Hitpoints      = 75,
		Bravery        = 70,
		Stamina        = 115,
		MeleeSkill     = 55,
		RangedSkill    = 95,
		MeleeDefense   = 10,
		RangedDefense  = 20,
		Initiative     = 95,
		Vision         = 9,
		Morale         = 1,
	}
);

// -- 4) STALKER -----------------------------------------------------------------
addEntity(
	"RR_BanditStalker",
	"强盗潜行者",
	"强盗潜行者",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 42,
		Cost     = 42,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_stalker",
		NameList = ::Const.Strings.RR_StalkerTitles,
		TitleList = null,
	},
	{
		XP             = 400,
		ActionPoints   = 9,
		Hitpoints      = 80,
		Bravery        = 70,
		Stamina        = 145,
		MeleeSkill     = 95,
		RangedSkill    = 65,
		MeleeDefense   = 30,
		RangedDefense  = 10,
		Initiative     = 165,
		Morale         = 1,
	}
);

// -- 5) CAPTAIN -----------------------------------------------------------------
addEntity(
	"RR_BanditCaptain",
	"强盗队长",
	"强盗队长",
	"rf_bandit_vandal_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 55,
		Cost     = 55,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_captain",
		NameList = ::Const.Strings.RR_CaptainTitles,
		TitleList = null,
	},
	{
		XP             = 600,
		ActionPoints   = 9,
		Hitpoints      = 110,
		Bravery        = 120,
		Stamina        = 130,
		MeleeSkill     = 85,
		RangedSkill    = 55,
		MeleeDefense   = 25,
		RangedDefense  = 15,
		Initiative     = 110,
		Morale         = 3,
	}
);

// -- 6) DUELIST -----------------------------------------------------------------
addEntity(
	"RR_BanditDuelist",
	"强盗决斗者",
	"强盗决斗者",
	"rf_bandit_marauder_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 45,
		Cost     = 45,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_duelist",
		NameList = ::Const.Strings.RR_DuelistTitles,
		TitleList = null,
	},
	{
		XP             = 460,
		ActionPoints   = 9,
		Hitpoints      = 95,
		Bravery        = 85,
		Stamina        = 115,
		MeleeSkill     = 88,
		RangedSkill    = 50,
		MeleeDefense   = 22,
		RangedDefense  = 10,
		Initiative     = 115,
		Morale         = 2,
	}
);

// -- 7) BLADE DANCER ------------------------------------------------------------
addEntity(
	"RR_BanditBladeDancer",
	"强盗刀锋舞者",
	"强盗刀锋舞者",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 42,
		Cost     = 42,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_blade_dancer",
		NameList = ::Const.Strings.RR_BladeDancerTitles,
		TitleList = null,
	},
	{
		XP             = 430,
		ActionPoints   = 9,
		Hitpoints      = 85,
		Bravery        = 75,
		Stamina        = 130,
		MeleeSkill     = 90,
		RangedSkill    = 55,
		MeleeDefense   = 28,
		RangedDefense  = 10,
		Initiative     = 140,
		Morale         = 1,
	}
);

// -- 8) BLADEMASTER -------------------------------------------------------------
addEntity(
	"RR_BanditBlademaster",
	"强盗剑术大师",
	"强盗剑术大师",
	"rf_bandit_vandal_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 55,
		Cost     = 55,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_blademaster",
		NameList = ::Const.Strings.RR_BlademasterTitles,
		TitleList = null,
	},
	{
		XP             = 580,
		ActionPoints   = 9,
		Hitpoints      = 105,
		Bravery        = 95,
		Stamina        = 110,
		MeleeSkill     = 92,
		RangedSkill    = 50,
		MeleeDefense   = 30,
		RangedDefense  = 12,
		Initiative     = 108,
		Morale         = 3,
	}
);

// -- 9) SKIRMISHER --------------------------------------------------------------
addEntity(
	"RR_BanditSkirmisher",
	"强盗散兵",
	"强盗散兵",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 40,
		Cost     = 40,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_skirmisher",
		NameList = ::Const.Strings.RR_SkirmisherTitles,
		TitleList = null,
	},
	{
		XP             = 400,
		ActionPoints   = 9,
		Hitpoints      = 85,
		Bravery        = 72,
		Stamina        = 125,
		MeleeSkill     = 75,
		RangedSkill    = 78,
		MeleeDefense   = 18,
		RangedDefense  = 15,
		Initiative     = 120,
		Morale         = 1,
	}
);

// -- 10) IRONBREAKER ------------------------------------------------------------
addEntity(
	"RR_BanditBerserker",
	"强盗破铁者",
	"强盗破铁者",
	"rf_bandit_marauder_orientation",
	::Const.FactionType.Bandits,
	{
		Variant  = 0,
		Strength = 52,
		Cost     = 52,
		Row      = 0,
		Script   = "scripts/entity/tactical/enemies/rr_bandit_berserker",
		NameList = ::Const.Strings.RR_IronbreakerTitles,
		TitleList = null,
	},
	{
		XP             = 520,
		ActionPoints   = 9,
		Hitpoints      = 110,
		Bravery        = 75,
		Stamina        = 140,
		MeleeSkill     = 85,
		RangedSkill    = 40,
		MeleeDefense   = 12,
		RangedDefense  = 5,
		Initiative     = 105,
		Morale         = 2,
	}
);

// Register with Reforged Dynamic Spawns — binds Troop key → Unit.RR.* wrapper.
if ("Spawns" in ::Reforged && "Units" in ::Reforged.Spawns)
{
	::Reforged.Spawns.Units["Unit.RR.BanditVeteran"]     <- { ID = "Unit.RR.BanditVeteran",     Troop = "RR_BanditVeteran",     Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.BanditDeserter"]    <- { ID = "Unit.RR.BanditDeserter",    Troop = "RR_BanditDeserter",    Figure = "figure_bandit_03" };
	::Reforged.Spawns.Units["Unit.RR.BanditCrossbowman"] <- { ID = "Unit.RR.BanditCrossbowman", Troop = "RR_BanditCrossbowman", Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.BanditStalker"]     <- { ID = "Unit.RR.BanditStalker",     Troop = "RR_BanditStalker",     Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.BanditCaptain"]     <- { ID = "Unit.RR.BanditCaptain",     Troop = "RR_BanditCaptain",     Figure = "figure_bandit_04" };
	::Reforged.Spawns.Units["Unit.RR.BanditDuelist"]     <- { ID = "Unit.RR.BanditDuelist",     Troop = "RR_BanditDuelist",     Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.BanditBladeDancer"] <- { ID = "Unit.RR.BanditBladeDancer", Troop = "RR_BanditBladeDancer", Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.BanditBlademaster"] <- { ID = "Unit.RR.BanditBlademaster", Troop = "RR_BanditBlademaster", Figure = "figure_bandit_04" };
	::Reforged.Spawns.Units["Unit.RR.BanditSkirmisher"]  <- { ID = "Unit.RR.BanditSkirmisher",  Troop = "RR_BanditSkirmisher",  Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.BanditBerserker"]   <- { ID = "Unit.RR.BanditBerserker",   Troop = "RR_BanditBerserker",   Figure = "figure_bandit_02" };
}

// =============================================================================
//  NOMAD ENTITIES (3)
// =============================================================================
addEntity(
	"RR_NomadDesertHawk",
	"沙漠苍鹰",
	"沙漠苍鹰",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.OrientalBandits,
	{ Variant=0, Strength=40, Cost=40, Row=1,
	  Script="scripts/entity/tactical/enemies/rr_nomad_desert_hawk",
	  NameList=::Const.Strings.RR_DesertHawkTitles, TitleList=null },
	{ XP=400, ActionPoints=9, Hitpoints=80, Bravery=75, Stamina=125,
	  MeleeSkill=72, RangedSkill=82, MeleeDefense=25, RangedDefense=18,
	  Initiative=138, Morale=1 }
);
addEntity(
	"RR_NomadDervish",
	"游牧苦修旋舞者",
	"游牧苦修旋舞者",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.OrientalBandits,
	{ Variant=0, Strength=43, Cost=43, Row=0,
	  Script="scripts/entity/tactical/enemies/rr_nomad_dervish",
	  NameList=::Const.Strings.RR_DervishTitles, TitleList=null },
	{ XP=440, ActionPoints=9, Hitpoints=85, Bravery=80, Stamina=130,
	  MeleeSkill=88, RangedSkill=50, MeleeDefense=30, RangedDefense=12,
	  Initiative=155, Morale=2 }
);
addEntity(
	"RR_NomadSandStalker",
	"沙地潜行者",
	"沙地潜行者",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.OrientalBandits,
	{ Variant=0, Strength=38, Cost=38, Row=0,
	  Script="scripts/entity/tactical/enemies/rr_nomad_sand_stalker",
	  NameList=::Const.Strings.RR_SandStalkerTitles, TitleList=null },
	{ XP=390, ActionPoints=9, Hitpoints=78, Bravery=68, Stamina=138,
	  MeleeSkill=90, RangedSkill=55, MeleeDefense=32, RangedDefense=14,
	  Initiative=162, Morale=1 }
);

// =============================================================================
//  BARBARIAN ENTITIES (2)
// =============================================================================
addEntity(
	"RR_BarbarianIronbreaker",
	"北地破铁者",
	"北地破铁者",
	"rf_bandit_marauder_orientation",
	::Const.FactionType.Barbarians,
	{ Variant=0, Strength=50, Cost=50, Row=0,
	  Script="scripts/entity/tactical/enemies/rr_barbarian_ironbreaker",
	  NameList=::Const.Strings.RR_NorthIronbreakerTitles, TitleList=null },
	{ XP=500, ActionPoints=9, Hitpoints=120, Bravery=90, Stamina=148,
	  MeleeSkill=82, RangedSkill=40, MeleeDefense=15, RangedDefense=5,
	  Initiative=98, Morale=3 }
);
addEntity(
	"RR_BarbarianAxeHurler",
	"掷斧手",
	"掷斧手",
	"rf_bandit_marauder_orientation",
	::Const.FactionType.Barbarians,
	{ Variant=0, Strength=46, Cost=46, Row=0,
	  Script="scripts/entity/tactical/enemies/rr_barbarian_axe_hurler",
	  NameList=::Const.Strings.RR_AxeHurlerTitles, TitleList=null },
	{ XP=460, ActionPoints=9, Hitpoints=95, Bravery=72, Stamina=142,
	  MeleeSkill=80, RangedSkill=85, MeleeDefense=14, RangedDefense=12,
	  Initiative=128, Morale=2 }
);

if ("Spawns" in ::Reforged && "Units" in ::Reforged.Spawns)
{
	::Reforged.Spawns.Units["Unit.RR.NomadDesertHawk"]      <- { ID="Unit.RR.NomadDesertHawk",      Troop="RR_NomadDesertHawk",      Figure="figure_nomad_01" };
	::Reforged.Spawns.Units["Unit.RR.NomadDervish"]         <- { ID="Unit.RR.NomadDervish",         Troop="RR_NomadDervish",         Figure="figure_nomad_01" };
	::Reforged.Spawns.Units["Unit.RR.NomadSandStalker"]     <- { ID="Unit.RR.NomadSandStalker",     Troop="RR_NomadSandStalker",     Figure="figure_nomad_01" };
	::Reforged.Spawns.Units["Unit.RR.BarbarianIronbreaker"] <- { ID="Unit.RR.BarbarianIronbreaker", Troop="RR_BarbarianIronbreaker", Figure="figure_barbarian_01" };
	::Reforged.Spawns.Units["Unit.RR.BarbarianAxeHurler"]   <- { ID="Unit.RR.BarbarianAxeHurler",   Troop="RR_BarbarianAxeHurler",   Figure="figure_barbarian_01" };
}


// =============================================================================
//  CULT OF THE HOLLOW HAND — 5 enemy types.
//
//  All five fight unarmed (Hand-to-Hand auto-active with no mainhand weapon).
//  AI: rr_monk_agent (prefers low-HP targets via TargetPriorityHitpointsMult,
//  armor-poor targets via reduced TargetPriorityArmorMult, slightly more
//  defensive than standard bandit). Hand of Mercy uses rr_monk_healer_agent
//  which adds the ai_rr_use_laying_on_hands behavior on top.
//
//  v1.6 — five archetypes:
//    Hollow Pilgrim  — 100 HP, fodder, only Monastery Training, HardMax 4
//    Dark Acolyte    — 120 HP, glass-cannon DPS (Qi w/o Spiritual Armor)
//    Hand of Mercy   — 130 HP, healer (low Stamina to keep Qi modest,
//                      Resolve 140 → 28 HP heal per cast). HardMax 2.
//    Hollow Penitent — 125 HP, balanced full-branch monk
//    Dark Prior      — 140 HP, tank without burst (SA + Doctrine). HardMax 1.
//
//  Stamina caps:
//    Pilgrim/Hand    ≤ 115 (no/low Qi)
//    Acolyte/Penitent ≤ 140 (Qi DPS — within design 120-150 band)
//    Prior            148 (no Qi — Stamina is pure defense margin)
// =============================================================================

addEntity(
	"RR_HollowPilgrim",
	"空心之手朝圣者",
	"空心之手朝圣者",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant   = 0,
		Strength  = 38,
		Cost      = 38,
		Row       = 0,
		Script    = "scripts/entity/tactical/enemies/rr_hollow_pilgrim",
		NameList  = ::Const.Strings.RR_HollowPilgrimTitles,
		TitleList = null,
	},
	{
		XP            = 370,
		ActionPoints  = 9,
		Hitpoints     = 100,
		Bravery       = 75,
		Stamina       = 110,
		MeleeSkill    = 70,
		RangedSkill   = 35,
		MeleeDefense  = 18,
		RangedDefense = 12,
		Initiative    = 105,
		Morale        = 1,
	}
);

addEntity(
	"RR_DarkAcolyte",
	"黑暗侍僧",
	"黑暗侍僧",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant   = 0,
		Strength  = 44,
		Cost      = 44,
		Row       = 0,
		Script    = "scripts/entity/tactical/enemies/rr_dark_acolyte",
		NameList  = ::Const.Strings.RR_MonkChampionNames,
		TitleList = null,
	},
	{
		XP            = 480,
		ActionPoints  = 9,
		Hitpoints     = 120,
		Bravery       = 85,
		Stamina       = 135,
		MeleeSkill    = 80,
		RangedSkill   = 40,
		MeleeDefense  = 25,
		RangedDefense = 15,
		Initiative    = 132,
		Morale        = 2,
	}
);

addEntity(
	"RR_HandOfMercy",
	"慈悲之手",
	"慈悲之手",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant   = 0,
		Strength  = 50,
		Cost      = 50,
		Row       = 0,
		Script    = "scripts/entity/tactical/enemies/rr_hand_of_mercy",
		NameList  = ::Const.Strings.RR_MonkChampionNames,
		TitleList = null,
	},
	{
		XP            = 520,
		ActionPoints  = 9,
		Hitpoints     = 130,
		Bravery       = 140,    // Drives 28 HP heal (20% of Resolve)
		Stamina       = 115,    // Low: NOT a Qi DPS, just enough for heal cycles
		MeleeSkill    = 70,
		RangedSkill   = 40,
		MeleeDefense  = 28,
		RangedDefense = 22,
		Initiative    = 115,
		Morale        = 3,
	}
);

addEntity(
	"RR_HollowPenitent",
	"空心之手忏悔者",
	"空心之手忏悔者",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant   = 0,
		Strength  = 50,
		Cost      = 50,
		Row       = 0,
		Script    = "scripts/entity/tactical/enemies/rr_hollow_penitent",
		NameList  = ::Const.Strings.RR_HollowPenitentTitles,
		TitleList = null,
	},
	{
		XP            = 560,
		ActionPoints  = 9,
		Hitpoints     = 125,
		Bravery       = 95,
		Stamina       = 140,    // Capped (was 152); keeps Qi burst in design band
		MeleeSkill    = 88,
		RangedSkill   = 40,
		MeleeDefense  = 30,
		RangedDefense = 18,
		Initiative    = 145,
		Morale        = 2,
	}
);

addEntity(
	"RR_DarkPrior",
	"黑暗修士长",
	"黑暗修士长",
	"rf_bandit_highwayman_orientation",
	::Const.FactionType.Bandits,
	{
		Variant   = 0,
		Strength  = 55,
		Cost      = 55,
		Row       = 0,
		Script    = "scripts/entity/tactical/enemies/rr_dark_prior",
		NameList  = ::Const.Strings.RR_MonkChampionNames,
		TitleList = null,
	},
	{
		XP            = 640,
		ActionPoints  = 9,
		Hitpoints     = 140,
		Bravery       = 108,
		Stamina       = 148,
		MeleeSkill    = 84,
		RangedSkill   = 40,
		MeleeDefense  = 28,
		RangedDefense = 20,
		Initiative    = 122,
		Morale        = 3,
	}
);

if ("Spawns" in ::Reforged && "Units" in ::Reforged.Spawns)
{
	::Reforged.Spawns.Units["Unit.RR.HollowPilgrim"]  <- { ID = "Unit.RR.HollowPilgrim",  Troop = "RR_HollowPilgrim",  Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.DarkAcolyte"]    <- { ID = "Unit.RR.DarkAcolyte",    Troop = "RR_DarkAcolyte",    Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.HandOfMercy"]    <- { ID = "Unit.RR.HandOfMercy",    Troop = "RR_HandOfMercy",    Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.HollowPenitent"] <- { ID = "Unit.RR.HollowPenitent", Troop = "RR_HollowPenitent", Figure = "figure_bandit_02" };
	::Reforged.Spawns.Units["Unit.RR.DarkPrior"]      <- { ID = "Unit.RR.DarkPrior",      Troop = "RR_DarkPrior",      Figure = "figure_bandit_02" };
}

// =============================================================================
//  ФИКС: vanilla Const.CharacterProperties.setValues() безусловно читает поля
//  Armor / FatigueEffectMult / MoraleEffectMult / FatigueRecoveryRate. Актор-
//  таблицы выше их не задавали, из-за чего onInit падал с "the index 'Armor'
//  does not exist" (scripts/config/character.nut:1243). Дозаполняем дефолтами
//  все RR_*-акторы, не трогая уже заданные значения. Reforged в своих актор-
//  дефах указывает ровно эти поля — здесь тот же контракт, но без правки
//  каждого блока по отдельности.
// =============================================================================
foreach (key, actor in ::Const.Tactical.Actor)
{
	if (typeof key != "string" || key.len() < 3 || key.slice(0, 3) != "RR_")
		continue;

	if (!("Armor" in actor))               actor.Armor <- [0, 0];
	if (!("FatigueEffectMult" in actor))   actor.FatigueEffectMult <- 1.0;
	if (!("MoraleEffectMult" in actor))    actor.MoraleEffectMult <- 1.0;
	if (!("FatigueRecoveryRate" in actor)) actor.FatigueRecoveryRate <- 15;
}
