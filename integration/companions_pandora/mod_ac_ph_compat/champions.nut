// 冠军加成数据：照抄潘多拉的嗜好 1.2.18 各野兽 makeMiniboss 的内容
// （mod_pandoras_hobby/hooks/entity/tactical/enemies/*.nut）。
// 只依赖 mod_hardened 的技能没有收录（本整合没有装 Hardened）。
//
// 存档按 ChampionOrder 的下标写入配件兄弟的特质表，只能在末尾追加，不能改顺序。

::AC_PH_Compat.ChampionOrder <- [
	"direwolf",
	"hyena",
	"spider_venom",
	"spider_brute",
	"spider_swift",
	"serpent",
	"ghoul",
	"alp",
	"unhold",
	"unhold_bog",
	"unhold_frost",
	"schrat",
	"lindwurm"
];

::AC_PH_Compat.Champions <- {
	direwolf = {
		Label = "恐狼",
		Stats = { Bravery = 20, MeleeDefense = 5, RangedDefense = 5 },
		Armor = 50,
		Perks = [],
		OverwhelmOrFearsome = true,
		Brushes = { body = "ph_bust_direwolf_champ", head = "ph_bust_direwolf_champ_head" }
	},
	hyena = {
		Label = "鬣狗",
		Stats = { Hitpoints = 30, Bravery = 20, DamageArmorMult = 0.3 },
		Perks = [],
		OverwhelmOrFearsome = true
	},
	spider_venom = {
		Label = "剧毒蛛魔",
		Stats = { Bravery = 20, MeleeSkill = 10, Hitpoints = 20, MeleeDefense = 10, RangedDefense = 10, DamageDirectAdd = 0.1 },
		Perks = ["scripts/skills/ph_champs/ph_champ_venom", "scripts/skills/perks/perk_fast_adaption"],
		Size = 0.75,
		SpiderVariant = 420
	},
	spider_brute = {
		Label = "巨颚蛛魔",
		Stats = { Bravery = 20, ActionPoints = -2, Hitpoints = 50, MeleeSkill = 15, MeleeDefense = -10, RangedDefense = -10, DamageRegularMin = 5, DamageRegularMax = 20, Reach = 1 },
		Perks = ["scripts/skills/perks/perk_fearsome", "scripts/skills/perks/perk_fast_adaption"],
		Size = 1.0,
		SpiderVariant = 421
	},
	spider_swift = {
		Label = "迅捷蛛魔",
		Stats = { Bravery = 20, ActionPoints = 1, Hitpoints = 10, Initiative = 110 },
		Perks = ["scripts/skills/effects/dodge_effect", "scripts/skills/perks/perk_nimble", "scripts/skills/perks/perk_fast_adaption"],
		Size = 0.65,
		SpiderVariant = 422
	},
	serpent = {
		Label = "毒蛇",
		Stats = { Hitpoints = 30, Initiative = 30, RangedDefense = 5 },
		Perks = ["scripts/skills/perks/perk_anticipation", "scripts/skills/perks/perk_rf_calculated_strikes"]
	},
	ghoul = {
		Label = "食尸鬼",
		Stats = {},
		Perks = [],
		GhoulBySize = true
	},
	alp = {
		Label = "梦魇",
		Stats = { Hitpoints = 30 },
		Perks = ["scripts/skills/perks/perk_coup_de_grace"]
	},
	unhold = {
		Label = "巨人",
		Stats = { Hitpoints = 200 },
		Perks = ["scripts/skills/perks/perk_lone_wolf"]
	},
	unhold_bog = {
		Label = "沼泽巨人",
		Stats = { Hitpoints = 100 },
		Perks = ["scripts/skills/perks/perk_lone_wolf", "scripts/skills/perks/perk_rf_feral_rage"]
	},
	unhold_frost = {
		Label = "冰霜巨人",
		Stats = { Hitpoints = 100 },
		Perks = ["scripts/skills/perks/perk_lone_wolf", "scripts/skills/perks/perk_rf_feral_rage", "scripts/skills/perks/perk_rf_bully"]
	},
	schrat = {
		Label = "树人",
		Stats = { Hitpoints = 200, Initiative = -20 },
		Perks = ["scripts/skills/perks/perk_rf_strength_in_numbers", "scripts/skills/perks/perk_rf_unstoppable"]
	},
	lindwurm = {
		Label = "林德龙",
		Stats = { Hitpoints = 100, Initiative = 20 },
		Perks = ["scripts/skills/perks/perk_anticipation", "scripts/skills/perks/perk_rf_calculated_strikes"]
	},
	bp_spider = {
		Label = "蛛后",
		Stats = { ActionPoints = 1, Hitpoints = 80, Bravery = 40, MeleeSkill = 15, MeleeDefense = 15, RangedDefense = 10, DamageDirectAdd = 0.1 },
		Perks = ["scripts/skills/perks/perk_nimble", "scripts/skills/perks/perk_fearsome", "scripts/skills/perks/perk_fast_adaption"],
		Size = 1.0,
		Brushes = { body = "bust_spider_body_05", head = "bust_spider_head_05", legs_back = "bust_spider_legs_back_05", legs_front = "bust_spider_legs_front_05", injury = "bust_spider_05_injured" },
		LiftOffset = -8.0
	},
	bp_ghoul = {
		Label = "食尸鬼领主",
		Stats = { Hitpoints = 90, Bravery = 40, MeleeSkill = 15, MeleeDefense = 10, DamageDirectAdd = 0.1 },
		Perks = ["scripts/skills/perks/perk_nimble", "scripts/skills/perks/perk_sundering_strikes", "scripts/skills/perks/perk_devastating_strikes", "scripts/skills/perks/perk_crippling_strikes", "scripts/skills/perks/perk_fearsome"],
		Brushes = { body = "bust_ghoul_body_05", head = "bust_ghoul_05_head_01", injury = "bust_ghoul_05_injured" }
	},
	bp_direwolf = {
		Label = "恐狼头领",
		Stats = { ActionPoints = 1, Hitpoints = 60, Stamina = 30, Bravery = 40, Initiative = 35, MeleeSkill = 15, MeleeDefense = 12, DamageDirectAdd = 0.1 },
		Perks = ["scripts/skills/perks/perk_colossus", "scripts/skills/perks/perk_nimble", "scripts/skills/perks/perk_fearsome", "scripts/skills/perks/perk_sundering_strikes", "scripts/skills/perks/perk_devastating_strikes"],
		Brushes = { body = "bust_direwolf_04", head = "bust_direwolf_04_head" }
	},
	bp_serpent = {
		Label = "大蛇首领",
		Stats = { ActionPoints = 1, Hitpoints = 60, Bravery = 40, Initiative = 35, MeleeSkill = 15, MeleeDefense = 15, RangedDefense = 10 },
		BoolStats = { IsAffectedByNight = false, IsImmuneToDisarm = true, IsImmuneToPoison = true },
		Perks = ["scripts/skills/perks/perk_nimble", "scripts/skills/perks/perk_fearsome", "scripts/skills/perks/perk_backstabber", "scripts/skills/perks/perk_crippling_strikes", "scripts/skills/perks/perk_relentless"],
		Brushes = { body = "bust_snake_04_head_01" }
	},
	bp_lindwurm = {
		Label = "林德蠕龙首领",
		Stats = { Hitpoints = 200, Bravery = 40, Initiative = 20, MeleeSkill = 15, MeleeDefense = 10, DamageDirectAdd = 0.1 },
		Perks = ["scripts/skills/perks/perk_battle_forged", "scripts/skills/perks/perk_sundering_strikes", "scripts/skills/perks/perk_devastating_strikes", "scripts/skills/perks/perk_fearsome", "scripts/skills/perks/perk_reach_advantage"],
		Brushes = { body = "bust_lindwurm_body_02", head = "bust_lindwurm_head_02" },
		TailBrush = "bust_lindwurm_tail_02"
	},
	wild_wyvern = {
		Label = "荒野双足飞龙",
		Stats = { Hitpoints = 90, Bravery = 20, MeleeSkill = 10, RangedSkill = 8, MeleeDefense = 6, RangedDefense = 5 },
		Armor = 30,
		Perks = []
	},
	wild_gryphon = {
		Label = "荒野狮鹫",
		Stats = { Hitpoints = 90, Bravery = 20, MeleeSkill = 10, MeleeDefense = 7, RangedDefense = 5, Initiative = 15 },
		Armor = 30,
		Perks = []
	},
	wild_giant_spider = {
        Label = "暗洞巨蛛",
        Stats = { Hitpoints = 40, Bravery = 20, MeleeSkill = 10, MeleeDefense = 8, RangedDefense = 6, Initiative = 20 },
        Armor = 15, Perks = []
    },
    wild_eagle = {
		Label = "荒野巨鹰",
		Stats = { Hitpoints = 40, Bravery = 20, MeleeSkill = 10, MeleeDefense = 8, RangedDefense = 6, Initiative = 20 },
		Armor = 15,
		Perks = []
	},
	frost_eagle = {
		Label = "荒野寒岭巨鹰",
		Stats = { Hitpoints = 45, Bravery = 20, MeleeSkill = 10, MeleeDefense = 8, RangedDefense = 6, Initiative = 20 },
		Armor = 20,
		Perks = []
	},
	bp_ash_vulture = {
		Label = "荒野腐鹫",
		Stats = { Hitpoints = 40, Bravery = 20, MeleeSkill = 10, RangedSkill = 8, MeleeDefense = 7, RangedDefense = 5 },
		Armor = 15,
		Perks = []
	},
	vampiric_bat = {
		Label = "吸血巨蝠",
		Stats = { Hitpoints = 30, Bravery = 20, MeleeSkill = 10, RangedSkill = 8, MeleeDefense = 8, RangedDefense = 8, Initiative = 20 },
		Armor = 10,
		Perks = []
	}
};

// Appended separately after ExtraQuirks in library.nut so existing SerializeQuirks indices 65..90 stay invariant.
::AC_PH_Compat.BPBossOrder <- [
	"bp_spider",
	"bp_ghoul",
	"bp_direwolf",
	"bp_serpent",
	"bp_lindwurm"
];

// Appended strictly after PermanentInjuries in library.nut so all existing SerializeQuirks indices 0..106 stay invariant.
::AC_PH_Compat.FlightChampionOrder <- [
	"wild_wyvern",
	"wild_gryphon",
	"wild_eagle",
	"frost_eagle",
	"bp_ash_vulture",
	"vampiric_bat",
    "wild_giant_spider"
];

::AC_PH_Compat.getChampionQuirkID <- function( _key )
{
	return "quirk.ac_ph_champion_" + _key;
}

::AC_PH_Compat.getChampionQuirkScript <- function( _key )
{
	return "scripts/companions/quirks/ac_ph_champion_" + _key;
}

// 被驯服的目标是冠军时，返回对应的冠军键；不是冠军或不支持的种类返回 null。
::AC_PH_Compat.getChampionKey <- function( _target )
{
	if (_target == null)
		return null;

	local isChampion = false;
	try { isChampion = _target.m.IsMiniboss == true; } catch (e) { isChampion = false; }
	if (!isChampion)
	{
		try { if ("isMiniboss" in _target && _target.isMiniboss()) isChampion = true; } catch (e0) {}
	}
	if (!isChampion)
	{
		try
		{
			local fl = _target.getFlags();
			if (fl != null && fl.has("PaleWasChampion") && fl.get("PaleWasChampion"))
				isChampion = true;
		}
		catch (e1) {}
	}

	if (!isChampion)
		return null;

	// Prefer Black Pyramid Day-200+ boss beast variants over generic Pandora champions when present.
	try
	{
		local flags = _target.getFlags();
		if (flags != null)
		{
			if (flags.has("isChampionSpider")) return "bp_spider";
			if (flags.has("isChampionGhoul")) return "bp_ghoul";
			if (flags.has("isChampionDirewolf")) return "bp_direwolf";
			if (flags.has("isChampionSerpent")) return "bp_serpent";
			if (flags.has("isChampionLindwurm")) return "bp_lindwurm";
		}
	}
	catch (e) {}

	local et = _target.getType();
	local ETC = ::Const.EntityType;

	if (("WildWyvern" in ETC) && et == ETC.WildWyvern) return "wild_wyvern";
	if (("WildGryphon" in ETC) && et == ETC.WildGryphon) return "wild_gryphon";
	if (("WildGiantSpider" in ETC) && et == ETC.WildGiantSpider) return "wild_giant_spider";
    if (("WildEagle" in ETC) && et == ETC.WildEagle) return "wild_eagle";
	if (("FrostEagle" in ETC) && et == ETC.FrostEagle) return "frost_eagle";
	if (("BPAshVulture" in ETC) && et == ETC.BPAshVulture) return "bp_ash_vulture";
	if (("VampiricBat" in ETC) && et == ETC.VampiricBat) return "vampiric_bat";

	if (et == ETC.Direwolf) return "direwolf";
	if (et == ETC.Hyena) return "hyena";
	if (et == ETC.Serpent) return "serpent";
	if (et == ETC.Ghoul) return "ghoul";
	if (et == ETC.Alp) return "alp";
	if (et == ETC.Schrat) return "schrat";
	if (et == ETC.Lindwurm) return "lindwurm";
	if (et == ETC.Unhold || et == ETC.BarbarianUnhold) return "unhold";
	if (et == ETC.UnholdBog) return "unhold_bog";
	if (et == ETC.UnholdFrost || et == ETC.BarbarianUnholdFrost) return "unhold_frost";

	if (et == ETC.Spider)
	{
		local variant = 420;
		try
		{
			if (_target.getFlags().has("ph_variant"))
				variant = _target.getFlags().get("ph_variant");
		}
		catch (e) {}

		if (variant == 421) return "spider_brute";
		if (variant == 422) return "spider_swift";
		return "spider_venom";
	}

	return null;
}

::AC_PH_Compat.addSkillOnce <- function( _skills, _script )
{
	local s = ::new(_script);

	if (!_skills.hasSkill(s.getID()))
		_skills.add(s);
}

// 在宠物实体放出时调用（由冠军特质的 onAdded 触发）。
// 配件兄弟的 applyCompanionScaling 先用宠物属性重设基础属性，再逐个添加特质，
// 所以这里改的是本次放出的基础属性，每次放出都会重新生成，不会累加。
::AC_PH_Compat.applyChampion <- function( _actor, _key )
{
	if (!(_key in ::AC_PH_Compat.Champions))
		return;

	local d = ::AC_PH_Compat.Champions[_key];
	local b = _actor.m.BaseProperties;

	foreach (stat, value in d.Stats)
	{
		try
		{
			if (stat=="Hitpoints" && ::Elemental.enabled())
            {
                if (_key=="unhold" || _key=="schrat") value=150;
                if (_key=="lindwurm") value=75;
            }
            b[stat] += value;
		}
		catch (e) { ::logWarning("mod_ac_ph_compat: 冠军属性 " + stat + " 无法设置: " + e); }
	}

	if ("BoolStats" in d)
	{
		foreach (stat, value in d.BoolStats)
		{
			try { b[stat] = value; } catch (e) {}
		}
	}

	if ("Armor" in d)
	{
		b.Armor[0] += d.Armor;
		b.Armor[1] += d.Armor;
		b.ArmorMax[0] += d.Armor;
		b.ArmorMax[1] += d.Armor;
	}

	// 当前生命跟着上限一起提高（此时宠物是满血状态，受伤比例由放出技能随后按上限折算）。
	_actor.m.Hitpoints = b.Hitpoints;

	local skills = _actor.getSkills();

	// Keep only innate racial champion abilities (e.g. Venom Spider's ph_champ_venom);
	// strip extra combat Perks / dodge_effect so tamed champions earn perks solely through leveling up.
	foreach (perk in d.Perks)
	{
		if (typeof perk == "string" && (perk.find("scripts/skills/perks/") == 0 || perk == "scripts/skills/effects/dodge_effect"))
			continue;
		try { ::AC_PH_Compat.addSkillOnce(skills, perk); }
		catch (e) { ::logWarning("mod_ac_ph_compat: 冠军技能 " + perk + " 添加失败: " + e); }
	}

	// 外观：冠军标记和潘多拉的冠军贴图。失败只影响外观。
	try
	{
		if (_actor.hasSprite("miniboss"))
			_actor.getSprite("miniboss").setBrush("bust_miniboss");
	}
	catch (e) {}

	if ("Brushes" in d)
	{
		foreach (sprite, brush in d.Brushes)
		{
			try
			{
				if (_actor.hasSprite(sprite))
					_actor.getSprite(sprite).setBrush(brush);
			}
			catch (e) {}
		}
	}

	if ("SpiderVariant" in d)
	{
		local v = d.SpiderVariant;
		foreach (sprite in ["legs_back", "body", "legs_front", "head"])
		{
			try
			{
				if (_actor.hasSprite(sprite))
					_actor.getSprite(sprite).setBrush("ph_bust_spider_" + sprite + "_" + v);
			}
			catch (e) {}
		}
	}

	if ("Size" in d)
	{
		try { _actor.setSize(d.Size); } catch (e) {}
	}

	if ("LiftOffset" in d)
	{
		try
		{
			local off = ::createVec(0, d.LiftOffset);
			foreach (s in ["body", "head", "injury", "legs_back", "legs_front"])
				if (_actor.hasSprite(s)) _actor.setSpriteOffset(s, off);
		}
		catch (e) {}
	}

	if ("TailBrush" in d)
	{
		try
		{
			if ("Tail" in _actor.m && _actor.m.Tail != null && !_actor.m.Tail.isNull() && _actor.m.Tail.hasSprite("body"))
				_actor.m.Tail.getSprite("body").setBrush(d.TailBrush);
		}
		catch (e) {}
	}

	try { _actor.getSkills().update(); } catch (e) {}
	try { _actor.m.Hitpoints = _actor.getHitpointsMax(); } catch (e) {}
	try { _actor.setDirty(true); } catch (e) {}
}
