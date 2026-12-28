local gt = this.getroottable();
if (!("Companions" in gt.Const))
{
	gt.Const.Companions <- {};
}
// Diagnostic switch for tame targeting. Flip to true and the skill logs which gate
// rejected a target (see companions_tame.acReject). Off for normal play.
gt.Const.Companions.DebugTame <- false;
// 驯兽成功率倍数（只作用于驯服野兽技能）。实际数值以模组设置“驯服成功率倍数”为准，这里是读不到设置时的备用值。
gt.Const.Companions.TameChanceMult <- 15.0;
gt.Const.Companions.TameChance <- {
	Default = 30.00,
	Beastmaster = 60.00
};
gt.Const.Companions.TameList <- [
	"Wardog",
	"Armored Wardog",
	"mod_AC_WardogArmorHeavy",
	"Warhound",
	"Armored Warhound",
	"mod_AC_WarhoundArmorHeavy",
	"Wolf",
	"Direwolf",
	"Frenzied Direwolf",
	"Hyena",
	"Frenzied Hyena",
	"Webknecht",
	"Serpent",
	"Nachzehrer",
	"Alp",
	"Unhold",
	"Armored Unhold",
	"Schrat",
	"Lindwurm",
	"mod_AC_TomeReanimation"
];
gt.Const.Companions.TypeList <- {
	Wardog = 0,
	WardogArmor = 1,
	WardogArmorHeavy = 2,
	Warhound = 3,
	WarhoundArmor = 4,
	WarhoundArmorHeavy = 5,
	Warwolf = 6,
	Direwolf = 7,
	DirewolfFrenzied = 8,
	Hyena = 9,
	HyenaFrenzied = 10,
	Spider = 11,
	Snake = 12,
	Nacho = 13,
	Alp = 14,
	Unhold = 15,
	UnholdArmor = 16,
	Schrat = 17,
	Noodle = 18,
	TomeReanimation = 19
};
gt.Const.Companions.Library <- [
	{
		ID = "accessory.wardog",
		Type = this.Const.Companions.TypeList.Wardog,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "战犬项圈",
		Description = "一条为战争而生，强壮而忠诚的战犬。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的战犬已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/dog_01_0" + variant + "_70x70.png"; },
		IconUnleashed = "tools/dog_01_leash_70x70.png",
		Value = 200,
		PartyStrength = 11,
		MaxPerCompany = 12,
		Variant = function() { return this.Math.rand(1, 4); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 50, Stamina = 130, Bravery = 40, Initiative = 130, MeleeSkill = 50, RangedSkill = 0, MeleeDefense = 20, RangedDefense = 25 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_wardog",
		ArmorScript = null,
		UnleashSounds = ["sounds/combat/unleash_wardog_01.wav", "sounds/combat/unleash_wardog_02.wav", "sounds/combat/unleash_wardog_03.wav", "sounds/combat/unleash_wardog_04.wav"],
		InventorySounds = ["sounds/inventory/wardog_inventory_01.wav", "sounds/inventory/wardog_inventory_02.wav", "sounds/inventory/wardog_inventory_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/wardog_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wardog_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/wardog_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wardog_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83"	}
	},
	{
		ID = "accessory.armored_wardog",
		Type = this.Const.Companions.TypeList.WardogArmor,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "战犬项圈",
		Description = "一条为战争而生，强壮而忠诚的战犬。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。穿有一件防护割伤的皮革护甲。",
		DescriptionUnleashed = "一条项圈，它拴着的战犬已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/dog_01_0" + variant + "_armor_01_70x70.png"; },
		IconUnleashed = "tools/dog_01_leash_70x70.png",
		Value = 400,
		PartyStrength = 11,
		MaxPerCompany = 12,
		Variant = function() { return this.Math.rand(1, 4); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 50, Stamina = 130, Bravery = 40, Initiative = 130, MeleeSkill = 50, RangedSkill = 0, MeleeDefense = 20, RangedDefense = 25 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_wardog",
		ArmorScript = "scripts/items/armor/special/wardog_armor",
		UnleashSounds = ["sounds/combat/unleash_wardog_01.wav", "sounds/combat/unleash_wardog_02.wav", "sounds/combat/unleash_wardog_03.wav", "sounds/combat/unleash_wardog_04.wav"],
		InventorySounds = ["sounds/inventory/wardog_inventory_01.wav", "sounds/inventory/wardog_inventory_02.wav", "sounds/inventory/wardog_inventory_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/wardog_light_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wardog_light_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/wardog_light_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wardog_light_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83"	}
	},
	{
		ID = "accessory.heavily_armored_wardog",
		Type = this.Const.Companions.TypeList.WardogArmorHeavy,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "战犬项圈",
		Description = "一条为战争而生，强壮而忠诚的战犬。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。穿有一件重型兽皮护甲。",
		DescriptionUnleashed = "一条项圈，它拴着的战犬已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/dog_01_0" + variant + "_armor_02_70x70.png"; },
		IconUnleashed = "tools/dog_01_leash_70x70.png",
		Value = 600,
		PartyStrength = 11,
		MaxPerCompany = 12,
		Variant = function() { return this.Math.rand(1, 4); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 50, Stamina = 130, Bravery = 40, Initiative = 130, MeleeSkill = 50, RangedSkill = 0, MeleeDefense = 20, RangedDefense = 25 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_wardog",
		ArmorScript = "scripts/items/armor/special/wardog_heavy_armor",
		UnleashSounds = ["sounds/combat/unleash_wardog_01.wav", "sounds/combat/unleash_wardog_02.wav", "sounds/combat/unleash_wardog_03.wav", "sounds/combat/unleash_wardog_04.wav"],
		InventorySounds = ["sounds/inventory/wardog_inventory_01.wav", "sounds/inventory/wardog_inventory_02.wav", "sounds/inventory/wardog_inventory_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/wardog_heavy_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wardog_heavy_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/wardog_heavy_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wardog_heavy_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83"	}
	},
	{
		ID = "accessory.warhound",
		Type = this.Const.Companions.TypeList.Warhound,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "战獒项圈",
		Description = "一条为战争而生，强壮而忠诚的战獒。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的战獒已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/hound_0" + variant + "_70x70.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 250,
		PartyStrength = 12,
		MaxPerCompany = 12,
		Variant = function() { return this.Math.rand(1, 2); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 70, Stamina = 140, Bravery = 50, Initiative = 110, MeleeSkill = 55, RangedSkill = 0, MeleeDefense = 20, RangedDefense = 20 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_warhound",
		ArmorScript = null,
		UnleashSounds = ["sounds/combat/unleash_wardog_01.wav", "sounds/combat/unleash_wardog_02.wav", "sounds/combat/unleash_wardog_03.wav", "sounds/combat/unleash_wardog_04.wav"],
		InventorySounds = ["sounds/inventory/wardog_inventory_01.wav", "sounds/inventory/wardog_inventory_02.wav", "sounds/inventory/wardog_inventory_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/warhound_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/warhound_0" + variant + "_sw_ac.png"; },
					Overlay = "active_165",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/warhound_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/warhound_0" + variant + "_sw_ac.png"; },
					Overlay = "active_165"	}
	},
	{
		ID = "accessory.armored_warhound",
		Type = this.Const.Companions.TypeList.WarhoundArmor,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "战獒项圈",
		Description = "一条为战争而生，强壮而忠诚的北方战獒。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。穿有一件防护割伤的皮革护甲。",
		DescriptionUnleashed = "一条项圈，它拴着的战獒已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/hound_0" + variant + "_armor_01_70x70.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 450,
		PartyStrength = 12,
		MaxPerCompany = 12,
		Variant = function() { return this.Math.rand(1, 2); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 70, Stamina = 140, Bravery = 50, Initiative = 110, MeleeSkill = 55, RangedSkill = 0, MeleeDefense = 20, RangedDefense = 20 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_warhound",
		ArmorScript = "scripts/items/armor/special/wardog_armor",
		UnleashSounds = ["sounds/combat/unleash_wardog_01.wav", "sounds/combat/unleash_wardog_02.wav", "sounds/combat/unleash_wardog_03.wav", "sounds/combat/unleash_wardog_04.wav"],
		InventorySounds = ["sounds/inventory/wardog_inventory_01.wav", "sounds/inventory/wardog_inventory_02.wav", "sounds/inventory/wardog_inventory_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/warhound_light_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/warhound_light_0" + variant + "_sw_ac.png"; },
					Overlay = "active_165",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/warhound_light_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/warhound_light_0" + variant + "_sw_ac.png"; },
					Overlay = "active_165"	}
	},
	{
		ID = "accessory.heavily_armored_warhound",
		Type = this.Const.Companions.TypeList.WarhoundArmorHeavy,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "战獒项圈",
		Description = "一条为战争而生，强壮而忠诚的北方战獒。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。穿有一件重型兽皮护甲。",
		DescriptionUnleashed = "一条项圈，它拴着的战獒已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/hound_0" + variant + "_armor_02_70x70.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 750,
		PartyStrength = 12,
		MaxPerCompany = 12,
		Variant = function() { return this.Math.rand(1, 2); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 70, Stamina = 140, Bravery = 50, Initiative = 110, MeleeSkill = 55, RangedSkill = 0, MeleeDefense = 20, RangedDefense = 20 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_warhound",
		ArmorScript = "scripts/items/armor/special/wardog_heavy_armor",
		UnleashSounds = ["sounds/combat/unleash_wardog_01.wav", "sounds/combat/unleash_wardog_02.wav", "sounds/combat/unleash_wardog_03.wav", "sounds/combat/unleash_wardog_04.wav"],
		InventorySounds = ["sounds/inventory/wardog_inventory_01.wav", "sounds/inventory/wardog_inventory_02.wav", "sounds/inventory/wardog_inventory_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/warhound_heavy_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/warhound_heavy_0" + variant + "_sw_ac.png"; },
					Overlay = "active_165",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/warhound_heavy_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/warhound_heavy_0" + variant + "_sw_ac.png"; },
					Overlay = "active_165"	}
	},
	{
		ID = "accessory.warwolf",
		Type = this.Const.Companions.TypeList.Warwolf,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "狼项圈",
		Description = "一条被驯化为忠诚战友的强壮野狼。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的狼已被放到了战场上。",
		IconLeashed = function(variant) { if (variant == 1)	{ return "tools/wolf_01_70x70.png"; } else { return "tools/wolf_02_70x70.png"; } },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 800,
		PartyStrength = 13,
		MaxPerCompany = 6,
		Variant = function() { return this.Math.rand(1, 2); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow"],
		BasicAttributes = { Hitpoints = 90, Stamina = 150, Bravery = 60, Initiative = 135, MeleeSkill = 65, RangedSkill = 0, MeleeDefense = 25, RangedDefense = 25 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_warwolf",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/wolf_idle_00.wav", "sounds/enemies/wolf_idle_01.wav", "sounds/enemies/wolf_idle_02.wav", "sounds/enemies/wolf_idle_03.wav", "sounds/enemies/wolf_idle_04.wav", "sounds/enemies/wolf_idle_06.wav", "sounds/enemies/wolf_idle_07.wav", "sounds/enemies/wolf_idle_08.wav", "sounds/enemies/wolf_idle_09.wav"],
		InventorySounds = ["sounds/enemies/wolf_idle_08.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/wolf_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wolf_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/wolf_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/wolf_0" + variant + "_sw_ac.png"; },
					Overlay = "active_83"	}
	},
	{
		ID = "accessory.direwolf",
		Type = this.Const.Companions.TypeList.Direwolf,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "恐狼项圈",
		Description = "一头恐狼，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的恐狼已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/direwolf_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 1000,
		PartyStrength = 18,
		MaxPerCompany = 4,
		Variant = function() { return this.Math.rand(1, 3); },
		BasicQuirks = ["scripts/skills/perks/perk_coup_de_grace", "scripts/skills/perks/perk_berserk", "scripts/skills/perks/perk_pathfinder"],
		BasicAttributes = { Hitpoints = 130, Stamina = 180, Bravery = 50, Initiative = 150, MeleeSkill = 60, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 10 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_direwolf",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/werewolf_idle_01.wav", "sounds/enemies/werewolf_idle_02.wav", "sounds/enemies/werewolf_idle_03.wav", "sounds/enemies/werewolf_idle_05.wav", "sounds/enemies/werewolf_idle_06.wav", "sounds/enemies/werewolf_idle_07.wav", "sounds/enemies/werewolf_idle_08.wav"],
		InventorySounds = ["sounds/enemies/werewolf_idle_11.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/direwolf_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/direwolf_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/direwolf_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/direwolf_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.direwolf_frenzied",
		Type = this.Const.Companions.TypeList.DirewolfFrenzied,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "恐狼项圈",
		Description = "一头狂暴的恐狼，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的恐狼已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/direwolf_frenzy_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 1500,
		PartyStrength = 27,
		MaxPerCompany = 2,
		Variant = function() { return this.Math.rand(1, 3); },
		BasicQuirks = ["scripts/skills/perks/perk_coup_de_grace", "scripts/skills/perks/perk_berserk", "scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_overwhelm", "scripts/skills/perks/perk_relentless"],
		BasicAttributes = { Hitpoints = 150, Stamina = 180, Bravery = 70, Initiative = 150, MeleeSkill = 65, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 10 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_direwolf_frenzied",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/werewolf_idle_01.wav", "sounds/enemies/werewolf_idle_02.wav", "sounds/enemies/werewolf_idle_03.wav", "sounds/enemies/werewolf_idle_05.wav", "sounds/enemies/werewolf_idle_06.wav", "sounds/enemies/werewolf_idle_07.wav", "sounds/enemies/werewolf_idle_08.wav"],
		InventorySounds = ["sounds/enemies/werewolf_idle_11.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/direwolf_frenzy_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/direwolf_frenzy_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/direwolf_frenzy_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/direwolf_frenzy_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.hyena",
		Type = this.Const.Companions.TypeList.Hyena,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "鬣狗项圈",
		Description = "一头鬣狗，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的鬣狗已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/hyena_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 1050,
		PartyStrength = 18,
		MaxPerCompany = 4,
		Variant = function() { return this.Math.rand(1, 3); },
		BasicQuirks = ["scripts/skills/perks/perk_coup_de_grace", "scripts/skills/perks/perk_backstabber", "scripts/skills/perks/perk_pathfinder"],
		BasicAttributes = { Hitpoints = 120, Stamina = 180, Bravery = 50, Initiative = 90, MeleeSkill = 60, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 10 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_hyena",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/dlc6/hyena_idle_02.wav", "sounds/enemies/dlc6/hyena_idle_05.wav", "sounds/enemies/dlc6/hyena_idle_07.wav", "sounds/enemies/dlc6/hyena_idle_09.wav", "sounds/enemies/dlc6/hyena_idle_11.wav"],
		InventorySounds = ["sounds/enemies/dlc6/hyena_idle_21.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/hyena_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/hyena_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/hyena_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/hyena_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.hyena_frenzied",
		Type = this.Const.Companions.TypeList.HyenaFrenzied,
		Name = function() { return this.Const.Companions.CanineNames[this.Math.rand(0, this.Const.Companions.CanineNames.len() - 1)]; },
		NameUnleashed = "鬣狗项圈",
		Description = "一头狂暴的鬣狗，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的鬣狗已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/hyena_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 1550,
		PartyStrength = 27,
		MaxPerCompany = 2,
		Variant = function() { return this.Math.rand(4, 6); },
		BasicQuirks = ["scripts/skills/perks/perk_coup_de_grace", "scripts/skills/perks/perk_backstabber", "scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_overwhelm", "scripts/skills/perks/perk_relentless"],
		BasicAttributes = { Hitpoints = 140, Stamina = 180, Bravery = 70, Initiative = 130, MeleeSkill = 65, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 10 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_hyena_frenzied",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/dlc6/hyena_idle_02.wav", "sounds/enemies/dlc6/hyena_idle_05.wav", "sounds/enemies/dlc6/hyena_idle_07.wav", "sounds/enemies/dlc6/hyena_idle_09.wav", "sounds/enemies/dlc6/hyena_idle_11.wav"],
		InventorySounds = ["sounds/enemies/dlc6/hyena_idle_21.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/hyena_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/hyena_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/hyena_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/hyena_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.spider",
		Type = this.Const.Companions.TypeList.Spider,
		Name = function() { return this.Const.Companions.SlitherachnoNames[this.Math.rand(0, this.Const.Companions.SlitherachnoNames.len() - 1)]; },
		NameUnleashed = "蛛魔项圈",
		Description = "一只蛛魔，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的蛛魔已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/spider_01_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 700,
		PartyStrength = 13,
		MaxPerCompany = 6,
		Variant = function() { return this.Math.rand(1, 4); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_backstabber", "scripts/skills/perks/perk_fast_adaption", "scripts/skills/perks/perk_footwork"],
		BasicAttributes = { Hitpoints = 60, Stamina = 130, Bravery = 45, Initiative = 150, MeleeSkill = 60, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 20 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_spider",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/dlc2/giant_spider_idle_04.wav", "sounds/enemies/dlc2/giant_spider_idle_10.wav", "sounds/enemies/dlc2/giant_spider_idle_11.wav", "sounds/enemies/dlc2/giant_spider_idle_12.wav", "sounds/enemies/dlc2/giant_spider_idle_14.wav", "sounds/enemies/dlc2/giant_spider_idle_15.wav"],
		InventorySounds = ["sounds/enemies/dlc2/giant_spider_idle_11.wav", "sounds/enemies/dlc2/giant_spider_idle_12.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/spider_01_ac.png"; },
					IconDisabled = function(variant) { return "skills/spider_01_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/spider_01_ac.png"; },
					IconDisabled = function(variant) { return "skills/spider_01_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.snake",
		Type = this.Const.Companions.TypeList.Snake,
		Name = function() { return this.Const.Companions.SlitherachnoNames[this.Math.rand(0, this.Const.Companions.SlitherachnoNames.len() - 1)]; },
		NameUnleashed = "大蛇项圈",
		Description = "一条大蛇，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的大蛇已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/snake_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 900,
		PartyStrength = 18,
		MaxPerCompany = 4,
		Variant = function() { return this.Math.rand(1, 4); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_backstabber", "scripts/skills/perks/perk_relentless"],
		BasicAttributes = { Hitpoints = 130, Stamina = 110, Bravery = 100, Initiative = 50, MeleeSkill = 65, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 25 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_snake",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/dlc6/snake_idle_04.wav", "sounds/enemies/dlc6/snake_idle_05.wav"],
		InventorySounds = ["sounds/enemies/dlc6/snake_idle_04.wav", "sounds/enemies/dlc6/snake_idle_05.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/snake_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/snake_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/snake_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/snake_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.nacho",
		Type = this.Const.Companions.TypeList.Nacho,
		Name = function() { return this.Const.Companions.GutturalNames[this.Math.rand(0, this.Const.Companions.GutturalNames.len() - 1)]; },
		NameUnleashed = "食尸鬼项圈",
		Description = "一只食尸鬼，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的食尸鬼已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/nacho_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 950,
		PartyStrength = 27,
		MaxPerCompany = 4,
		Variant = function() { return this.Math.rand(1, 3); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder"],
		BasicAttributes = { Hitpoints = 80, Stamina = 130, Bravery = 50, Initiative = 125, MeleeSkill = 60, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 15 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_nacho",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/ghoul_idle_02.wav", "sounds/enemies/ghoul_idle_04.wav", "sounds/enemies/ghoul_idle_07.wav", "sounds/enemies/ghoul_idle_10.wav", "sounds/enemies/ghoul_idle_11.wav", "sounds/enemies/ghoul_idle_16.wav", "sounds/enemies/ghoul_idle_18.wav", "sounds/enemies/ghoul_idle_19.wav", "sounds/enemies/ghoul_idle_20.wav", "sounds/enemies/ghoul_idle_21.wav", "sounds/enemies/ghoul_idle_22.wav", "sounds/enemies/ghoul_idle_26.wav"],
		InventorySounds = ["sounds/enemies/ghoul_idle_02.wav", "sounds/enemies/ghoul_idle_04.wav", "sounds/enemies/ghoul_idle_07.wav", "sounds/enemies/ghoul_idle_10.wav", "sounds/enemies/ghoul_idle_11.wav", "sounds/enemies/ghoul_idle_16.wav", "sounds/enemies/ghoul_idle_18.wav", "sounds/enemies/ghoul_idle_19.wav", "sounds/enemies/ghoul_idle_20.wav", "sounds/enemies/ghoul_idle_21.wav", "sounds/enemies/ghoul_idle_22.wav", "sounds/enemies/ghoul_idle_26.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/nacho_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/nacho_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/nacho_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/nacho_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.alp",
		Type = this.Const.Companions.TypeList.Alp,
		Name = function() { return this.Const.Companions.SpookNames[this.Math.rand(0, this.Const.Companions.SpookNames.len() - 1)]; },
		NameUnleashed = "梦魇项圈",
		Description = "一只梦魇，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的梦魇已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/alp_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 2000,
		PartyStrength = 37,
		MaxPerCompany = 2,
		Variant = function() { return this.Math.rand(1, 3); },
		BasicQuirks = ["scripts/skills/perks/perk_underdog"],
		BasicAttributes = { Hitpoints = 100, Stamina = 100, Bravery = 100, Initiative = 60, MeleeSkill = 0, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 10 },
		PreferredAttribute = this.Const.Attributes.Hitpoints,
		Script = "scripts/companions/types/companions_alp",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/dlc2/alp_hurt_01.wav", "sounds/enemies/dlc2/alp_hurt_02.wav"],
		InventorySounds = ["sounds/enemies/dlc2/alp_hurt_01.wav", "sounds/enemies/dlc2/alp_hurt_02.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/alp_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/alp_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/alp_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/alp_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.unhold",
		Type = this.Const.Companions.TypeList.Unhold,
		Name = function() { return this.Const.Companions.GutturalNames[this.Math.rand(0, this.Const.Companions.GutturalNames.len() - 1)]; },
		NameUnleashed = "巨魔项圈",
		Description = "一头巨魔，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的巨魔已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/unhold_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 2500,
		PartyStrength = 46,
		MaxPerCompany = 1,
		Variant = function() { return this.Math.rand(1, 5); },
		BasicQuirks = ["scripts/skills/perks/perk_crippling_strikes", "scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow", "scripts/skills/perks/perk_battering_ram", "scripts/skills/perks/perk_stalwart", "scripts/skills/perks/perk_hold_out"],
		BasicAttributes = { Hitpoints = 500, Stamina = 400, Bravery = 130, Initiative = 75, MeleeSkill = 70, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 0 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_unhold",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/unhold_confused_01.wav", "sounds/enemies/unhold_confused_02.wav", "sounds/enemies/unhold_confused_03.wav", "sounds/enemies/unhold_confused_04.wav"],
		InventorySounds = ["sounds/enemies/unhold_confused_01.wav", "sounds/enemies/unhold_confused_02.wav", "sounds/enemies/unhold_confused_03.wav", "sounds/enemies/unhold_confused_04.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/unhold_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/unhold_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/unhold_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/unhold_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.armored_unhold",
		Type = this.Const.Companions.TypeList.UnholdArmor,
		Name = function() { return this.Const.Companions.GutturalNames[this.Math.rand(0, this.Const.Companions.GutturalNames.len() - 1)]; },
		NameUnleashed = "巨魔项圈",
		Description = "一头巨魔，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的巨魔已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/unhold_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 2500,
		PartyStrength = 46,
		MaxPerCompany = 1,
		Variant = function() { return this.Math.rand(1, 5); },
		BasicQuirks = ["scripts/skills/perks/perk_crippling_strikes", "scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_steel_brow", "scripts/skills/perks/perk_battering_ram", "scripts/skills/perks/perk_stalwart", "scripts/skills/perks/perk_hold_out"],
		BasicAttributes = { Hitpoints = 500, Stamina = 400, Bravery = 130, Initiative = 75, MeleeSkill = 70, RangedSkill = 0, MeleeDefense = 10, RangedDefense = 0 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_unhold",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/unhold_confused_01.wav", "sounds/enemies/unhold_confused_02.wav", "sounds/enemies/unhold_confused_03.wav", "sounds/enemies/unhold_confused_04.wav"],
		InventorySounds = ["sounds/enemies/unhold_confused_01.wav", "sounds/enemies/unhold_confused_02.wav", "sounds/enemies/unhold_confused_03.wav", "sounds/enemies/unhold_confused_04.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/unhold_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/unhold_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/unhold_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/unhold_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.schrat",
		Type = this.Const.Companions.TypeList.Schrat,
		Name = function() { return this.Const.Companions.TreefolkNames[this.Math.rand(0, this.Const.Companions.TreefolkNames.len() - 1)]; },
		NameUnleashed = "树人项圈",
		Description = "一棵树人，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的树人已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/schrat_0" + variant + "_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 3500,
		PartyStrength = 55,
		MaxPerCompany = 1,
		Variant = function() { return this.Math.rand(1, 2); },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_crippling_strikes", "scripts/skills/perks/perk_steel_brow", "scripts/skills/perks/perk_hold_out"],
		BasicAttributes = { Hitpoints = 600, Stamina = 400, Bravery = 200, Initiative = 60, MeleeSkill = 70, RangedSkill = 0, MeleeDefense = -5, RangedDefense = -5 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_schrat",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/dlc2/schrat_hurt_shield_up_01.wav", "sounds/enemies/dlc2/schrat_hurt_shield_up_02.wav", "sounds/enemies/dlc2/schrat_hurt_shield_up_03.wav"],
		InventorySounds = ["sounds/enemies/dlc2/schrat_hurt_shield_up_01.wav", "sounds/enemies/dlc2/schrat_hurt_shield_up_02.wav", "sounds/enemies/dlc2/schrat_hurt_shield_up_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/schrat_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/schrat_0" + variant + "_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/schrat_0" + variant + "_ac.png"; },
					IconDisabled = function(variant) { return "skills/schrat_0" + variant + "_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.noodle",
		Type = this.Const.Companions.TypeList.Noodle,
		Name = function() { return this.Const.Companions.SlitherachnoNames[this.Math.rand(0, this.Const.Companions.SlitherachnoNames.len() - 1)]; },
		NameUnleashed = "林德蠕龙项圈",
		Description = "一头林德蠕龙，被驯化为忠诚战友。可在战斗中释放，用以侦查、追踪或猎杀逃跑的敌人。",
		DescriptionUnleashed = "一条项圈，它拴着的林德蠕龙已被放到了战场上。",
		IconLeashed = function(variant) { return "tools/noodle_01_ac.png"; },
		IconUnleashed = "tools/hound_01_leash_70x70.png",
		Value = 5000,
		PartyStrength = 74,
		MaxPerCompany = 1,
		Variant = function() { return 1; },
		BasicQuirks = ["scripts/skills/perks/perk_pathfinder", "scripts/skills/perks/perk_hold_out", "scripts/skills/perks/perk_reach_advantage", "scripts/skills/perks/perk_fearsome", "scripts/skills/perks/perk_underdog"],
		BasicAttributes = { Hitpoints = 1100, Stamina = 400, Bravery = 180, Initiative = 80, MeleeSkill = 75, RangedSkill = 0, MeleeDefense = 10, RangedDefense = -10 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = "scripts/companions/types/companions_noodle",
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/lindwurm_hurt_01.wav", "sounds/enemies/lindwurm_hurt_02.wav", "sounds/enemies/lindwurm_hurt_03.wav", "sounds/enemies/lindwurm_hurt_04.wav"],
		InventorySounds = ["sounds/enemies/lindwurm_hurt_01.wav", "sounds/enemies/lindwurm_hurt_02.wav", "sounds/enemies/lindwurm_hurt_03.wav", "sounds/enemies/lindwurm_hurt_04.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_unleash",
					Icon = function(variant) { return "skills/noodle_01_ac.png"; },
					IconDisabled = function(variant) { return "skills/noodle_01_sw_ac.png"; },
					Overlay = "",
					onActorDied = true	},
		Leash = {	Script = "scripts/companions/onequip/companions_leash",
					Icon = function(variant) { return "skills/noodle_01_ac.png"; },
					IconDisabled = function(variant) { return "skills/noodle_01_sw_ac.png"; },
					Overlay = ""	}
	},
	{
		ID = "accessory.tome_reanimation",
		Type = this.Const.Companions.TypeList.TomeReanimation,
		Name = function() { return "复活法典"; },
		NameUnleashed = "复活法典",
		Description = "一本神秘的典籍，详细记载了复活亡者的精妙法门。",
		DescriptionUnleashed = "一本神秘的典籍，详细记载了复活亡者的精妙法门。",
		IconLeashed = function(variant) { return "tools/tome_01_ac.png"; },
		IconUnleashed = "tools/tome_01_ac.png",
		Value = 3000,
		PartyStrength = 37,
		MaxPerCompany = 1,
		Variant = function() { return 1; },
		BasicQuirks = [],
		BasicAttributes = { Hitpoints = 0, Stamina = 0, Bravery = 0, Initiative = 0, MeleeSkill = 0, RangedSkill = 0, MeleeDefense = 0, RangedDefense = 0 },
		PreferredAttribute = this.Const.Attributes.MeleeSkill,
		Script = null,
		ArmorScript = null,
		UnleashSounds = ["sounds/enemies/necromancer_01.wav", "sounds/enemies/necromancer_02.wav", "sounds/enemies/necromancer_03.wav"],
		InventorySounds = ["sounds/combat/armor_leather_impact_03.wav"],
		Unleash = {	Script = "scripts/companions/onequip/companions_raise",
					Icon = function(variant) { return "skills/tome_01_ac.png"; },
					IconDisabled = function(variant) { return "skills/tome_01_sw_ac.png"; },
					Overlay = "",
					onActorDied = false	},
		Leash = {	Script = "scripts/companions/onequip/companions_blank",
					Icon = function(variant) { return "skills/tome_01_ac.png"; },
					IconDisabled = function(variant) { return "skills/tome_01_sw_ac.png"; },
					Overlay = ""	}
	}
];

// D9: Library is indexed by TypeList value. Assert positional agreement at load.
foreach (i, entry in gt.Const.Companions.Library)
{
	if (entry.Type != i)
	{
		throw "mod_AC: Companions.Library[" + i + "].Type is " + entry.Type + " (expected " + i + ")";
	}
}

// D5/D9: tame by Const.EntityType (+ frenzied class), not display names.
gt.Const.Companions.resolveTameType <- function( _entity, _tamer = null )
{
	if (_entity == null || !_entity.isAlive())
		return null;

	// No non-actor guard here on purpose. `this` is the Const table, so isKindOf
	// is not reachable, and the ("getType" in _entity) form does not work -- BB's
	// table inheritance hides inherited members from `in`. Both callers live in
	// companions_tame.nut behind onVerifyTarget's isKindOf(target, "actor")
	// check, so anything arriving here is already an actor.
	local et = _entity.getType();
	local ETC = this.Const.EntityType;
	local TL = this.Const.Companions.TypeList;

	if (et == ETC.Direwolf)
	{
		// direwolf_high gets both perks in onInit; base direwolf does not.
		local skills = _entity.getSkills();
		if (skills != null && skills.hasSkill("perk.overwhelm") && skills.hasSkill("perk.relentless"))
			return TL.DirewolfFrenzied;
		return TL.Direwolf;
	}

	if (et == ETC.Hyena)
	{
		// Ask vanilla's own accessor (hyena.nut isHigh()) rather than testing
		// ("IsHigh" in _entity.m). hyena_high declares its own empty m and only
		// assigns IsHigh in create(), so the `in` form is not reliable here --
		// the same trap that made D20 reject every target. Method calls resolve
		// through the chain; `in` does not.
		if (_entity.isHigh())
			return TL.HyenaFrenzied;
		return TL.Hyena;
	}

	if (et == ETC.Wardog)
		return TL.Wardog;

	if (et == ETC.Warhound)
		return TL.Warhound;

	if (et == ETC.Wolf)
	{
		if (::Hooks.hasMod("mod_reforged"))
			return null;
		return TL.Warwolf;
	}

	if (et == ETC.Spider)
		return TL.Spider;

	if (et == ETC.Serpent)
		return TL.Snake;

	if (et == ETC.Ghoul)
		return TL.Nacho;

	if (et == ETC.Alp)
		return TL.Alp;

	if (et == ETC.Schrat)
		return TL.Schrat;

	if (et == ETC.Lindwurm)
	{
		// Tail is rejected by the tame skill via isKindOf; body maps to Noodle.
		return TL.Noodle;
	}

	if (et == ETC.Unhold || et == ETC.UnholdFrost || et == ETC.UnholdBog)
		return TL.Unhold;

	if (et == ETC.BarbarianUnhold || et == ETC.BarbarianUnholdFrost)
		return TL.UnholdArmor;

	return null;
};
