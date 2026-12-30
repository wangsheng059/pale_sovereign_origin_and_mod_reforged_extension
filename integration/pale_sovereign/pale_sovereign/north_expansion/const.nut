::NorthMod.Const <- {};
::NorthMod.Const.BarbarianNames <- [];
::NorthMod.Const.BarbarianNames.extend(this.Const.Strings.BarbarianNames);
::NorthMod.Const.BarbarianTitles <- [];
::NorthMod.Const.BarbarianTitles.extend(this.Const.Strings.BarbarianTitles);

::NorthMod.Const.BarbarianNames.extend([
	"阿尔弗伦",	// Alfrun
	"安斯加尔",	// Ansgar
	"阿斯克尔",	// Askel
	"贝尔西",	// Bersi
	"比尔耶尔",	// Birger
	"博多尔夫",	// Bodolf
	"布雷德",	// Brede
	"达革",		// Dagr
	"德伦格",	// Dreng
	"埃温德",	// Eyvind
	"加尔迪",	// Gardi
	"盖罗尔夫",	// Geirolf
	"戈姆",		// Gorm
	"古德蒙德",	// Gudmund
	"古恩比约恩",	// Gunnbjorn
	"古恩诺尔夫",	// Gunnolf
	"哈夫纳尔",	// Hafnar
	"霍尔夫",	// Hrolf
	"约尔盖尔",	// Jolgeir
	"约伦德",	// Jorund
	"约斯泰因",	// Jostein
	"马格诺尔",	// Magnor
	"莫多尔夫",	// Modolf
	"莫德",		// Mord
	"尼亚尔",	// Njall
	"罗阿尔",	// Roar
	"鲁内",		// Rune
	"鲁里克",	// Rurik
	"西格比约恩",	// Sigbjorn
	"斯滕",		// Sten
	"斯卡德",	// Skarde
	"托克",		// Toke
	"特吕格韦",	// Trygve
	"维盖尔"		// Vegeir
]);

::NorthMod.Const.BarbarianTitles.extend([
	"熊",		// The Bear
	"狼",		// The Wolf
	"熊爪",		// The Bearclaw
	"巨人之子",	// Giantborn
	"碎骨者",	// Bonesmasher
	"碎颅者",	// Skullsmasher
	"霜之子",	// Frostborn
	"寒血",		// Iceblood
	"铁酋",		// Ironhead
	"雷酋",		// Thunderhead
	"裂颅者",	// Skullsplitter
	"冰须"		// Icebeard
]);

::NorthMod.Const.ChosenTitles <- [
	"祖灵之选",	// Chosen of the Ancestors
	"弑神者",	// Godslayer
	"血誓者",	// Bloodsworn
	"破阵者",	// Linebreaker
	"霜原之主",	// Lord of the Frostfields
	"雷怒之子",	// Son of Thunder
	"狼神眷者",	// Favoured of the Wolf-God
	"熊皮狂战",	// Bearsark
	"白骨王冠",	// Bonecrown
	"断链者",	// Chainbreaker
	"不落之旗",	// The Unfallen Banner
	"九界行者",	// Walker of the Nine Worlds
	"亡者之惧",	// Dread of the Dead
	"战嚎者"	// Warhowler
];

::NorthMod.Const.DuelChampions <- [];
::NorthMod.Const.DuelChampions.push({
	Level = 1,
	ID = this.Const.EntityType.BarbarianThrall,
	Script = "scripts/entity/tactical/humans/barbarian_thrall",
	Variant = 0,
	Chance = 60,
	MaxBroLevel = 4,
	Image = "skills/fh_chains.png"
});

::NorthMod.Const.DuelChampions.push({
	Level = 2,
	ID = this.Const.EntityType.BarbarianMarauder,
	Script = "scripts/entity/tactical/humans/barbarian_marauder",
	Variant = 0,
	Chance = 30,
	MaxBroLevel = 7,
	Image = "skills/fh_chop.png"
});

::NorthMod.Const.DuelChampions.push({
	Level = 3,
	ID = this.Const.EntityType.BarbarianChampion,
	Script = "scripts/entity/tactical/humans/barbarian_champion",
	Variant = 0,
	Chance = 30,
	MaxBroLevel = 11,
	Image = "skills/fh_ancestor.png"
});

::NorthMod.Const.DuelChampions.push({
	Level = 4,
	ID = this.Const.EntityType.BarbarianChampion,
	Script = "scripts/entity/tactical/humans/barbarian_champion",
	Variant = 1,
	Chance = 20,
	MaxBroLevel = 100,
	Image = "skills/fh_warcry.png"
});

::NorthMod.Const.Skills <- [];
::NorthMod.Const.Skills.push({
	icon = "ui/icons/melee_skill.png",
	name = "近战技能",
	property = "MeleeSkill",
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/melee_defense.png",
	name = "近战防御",
	property = "MeleeDefense",
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/ranged_skill.png",
	name = "远程技能",
	property = "RangedSkill"
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/ranged_defense.png",
	name = "远程防御",
	property = "RangedDefense"
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/health.png",
	name = "生命值",
	property = "Hitpoints"
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/fatigue.png",
	name = "疲劳值上限",
	property = "Stamina"
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/bravery.png",
	name = "决心",
	property = "Bravery"
});
::NorthMod.Const.Skills.push({
	icon = "ui/icons/initiative.png",
	name = "主动值",
	property = "Initiative"
});
