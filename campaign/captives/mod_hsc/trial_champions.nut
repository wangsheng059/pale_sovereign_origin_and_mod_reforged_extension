// 冠军俘虏：11 级、无削弱属性、11 个特技、三个原版特性、冠军特质
::HumanSlaveCapture.applyTrialChampion <- function( _actor, _background )
{
	if (_actor == null) return;

	// 每名冠军只应用一次
	try
	{
		if (_actor.getFlags().has("HSC_TrialChampionApplied")) return;

		_actor.getFlags().set("HSC_TrialChampionApplied", true);
	}
	catch (e)
	{
	}

	local background = _background;

	local data = null;

	if (background != null && background != "")
	{
		try { data = this.Trial.ChampionData[background]; } catch (e) { data = null; }

		if (data == null)
		{
			data = this.buildChampionData(background);

			try { this.Trial.ChampionData[background] <- data; } catch (e) {}
		}
	}

	// 等级 11（敌方单位不一定有 m.Level 字段）
	try
	{
		if ("Level" in _actor.m) _actor.m.Level = 11;
		else _actor.m.Level <- 11;
	}
	catch (e)
	{
	}

	try
	{
		if ("XP" in _actor.m) _actor.m.XP = ::Const.LevelXP[10];
		else _actor.m.XP <- ::Const.LevelXP[10];
	}
	catch (e)
	{
	}

	local b = _actor.getBaseProperties();

	if (b != null && data != null && data.Stats != null)
	{
		local s = data.Stats;

		b.Hitpoints = s.Hitpoints;
		b.Stamina = s.Stamina;
		b.Bravery = s.Bravery;
		b.MeleeSkill = s.MeleeSkill;
		b.RangedSkill = s.RangedSkill;
		b.MeleeDefense = s.MeleeDefense;
		b.RangedDefense = s.RangedDefense;
		b.Initiative = s.Initiative;
	}

	// 11 个与背景相符的特技
	if (data != null)
	{
		foreach (perk in data.Perks)
		{
			if (perk == null || perk.Script == null) continue;
			if (this.safeHasSkill(_actor, perk.ID)) continue;

			try
			{
				_actor.getSkills().add(::new(perk.Script));
			}
			catch (e)
			{
				try
				{
					_actor.getSkills().add(::new("scripts/skills/perks/" + perk.Script));
				}
				catch (e2)
				{
					this.logError("Could not add trial perk '" + perk.ID + "': " + e);
				}
			}
		}
	}

	// 原版三特性：视死如归、无畏、嗜血
	local traits = [
		["trait.deathwish", "scripts/skills/traits/deathwish_trait"],
		["trait.fearless", "scripts/skills/traits/fearless_trait"],
		["trait.bloodthirsty", "scripts/skills/traits/bloodthirsty_trait"]
	];

	foreach (t in traits)
	{
		if (this.safeHasSkill(_actor, t[0])) continue;

		try
		{
			_actor.getSkills().add(::new(t[1]));
		}
		catch (e)
		{
			this.logError("Could not add trial trait '" + t[0] + "': " + e);
		}
	}

	// 冠军特质
	if (!this.safeHasSkill(_actor, "racial.champion"))
	{
		try
		{
			_actor.getSkills().add(::new("scripts/skills/racial/champion_racial"));
		}
		catch (e)
		{
			this.logError("Could not add champion racial: " + e);
		}
	}

	try { _actor.getSkills().update(); } catch (e) {}
	try { _actor.m.Hitpoints = _actor.getHitpointsMax(); } catch (e) {}
	try { _actor.m.ActionPoints = _actor.getActionPointsMax(); } catch (e) {}

	// 按原版“该类型敌方冠军”的头甲/身甲重新生成（含红甲概率）
	try { this.equipTrialChampionArmor(_actor); } catch (e) { this.logError("equipTrialChampionArmor failed: " + e); }

	// 最后再装备红武，避免被装备重掷覆盖
	try { this.equipTrialChampionWeapon(_actor, true); } catch (e) {}

	this.log("Trial champion prepared: " + _actor.getName() + " | background=" + (background == null ? "?" : background));
};

// 计算“无削弱 11 级”的属性成长：10 次升级，每次取该背景三项主属性的最大成长
::HumanSlaveCapture.getChampionGrowth <- function( _background )
{
	local growth = {
		Hitpoints = 0,
		Stamina = 0,
		Bravery = 0,
		MeleeSkill = 0,
		RangedSkill = 0,
		MeleeDefense = 0,
		RangedDefense = 0,
		Initiative = 0
	};

	local bg = _background == null ? "" : _background;

	local ranged = bg.find("ranged") != null
		|| bg.find("archer") != null
		|| bg.find("poacher") != null
		|| bg.find("hunter") != null
		|| bg.find("slinger") != null
		|| bg.find("marksman") != null
		|| bg.find("arbalester") != null
		|| bg.find("crossbow") != null
		|| bg.find("gunner") != null;

	local attrs = [];

	try
	{
		if (ranged)
		{
			attrs = [::Const.Attributes.RangedSkill, ::Const.Attributes.RangedDefense, ::Const.Attributes.Hitpoints];
		}
		else
		{
			attrs = [::Const.Attributes.MeleeSkill, ::Const.Attributes.MeleeDefense, ::Const.Attributes.Hitpoints];
		}
	}
	catch (e)
	{
		return growth;
	}

	for (local level = 0; level < 10; level++)
	{
		foreach (a in attrs)
		{
			local max = 1;

			try { max = ::Const.AttributesLevelUp[a].Max + 1; } catch (e) { max = 1; }

			if (a == ::Const.Attributes.Hitpoints) growth.Hitpoints += max;
			else if (a == ::Const.Attributes.Fatigue) growth.Stamina += max;
			else if (a == ::Const.Attributes.Bravery) growth.Bravery += max;
			else if (a == ::Const.Attributes.MeleeSkill) growth.MeleeSkill += max;
			else if (a == ::Const.Attributes.RangedSkill) growth.RangedSkill += max;
			else if (a == ::Const.Attributes.MeleeDefense) growth.MeleeDefense += max;
			else if (a == ::Const.Attributes.RangedDefense) growth.RangedDefense += max;
			else if (a == ::Const.Attributes.Initiative) growth.Initiative += max;
		}
	}

	return growth;
};

// 从背景的 DynamicPerks 树里挑 11 个特技（每层一个，再补足）
::HumanSlaveCapture.getChampionPerks <- function( _background )
{
	local ret = [];
	local roster = null;

	try { roster = ::World.getTemporaryRoster(); } catch (e) { roster = null; }

	if (roster == null) return ret;

	local bro = null;

	try
	{
		bro = roster.create("scripts/entity/tactical/player");
		bro.setStartValuesEx([_background], false);
	}
	catch (e)
	{
		this.logError("Could not create perk template for '" + _background + "': " + e);

		if (bro != null)
		{
			try { roster.remove(bro); } catch (err) {}
		}

		return ret;
	}

	try
	{
		local tree = bro.getPerkTree();
		local all = [];

		foreach (id, perk in tree.getPerks())
		{
			if (perk == null || perk.Script == null) continue;

			local tier = 0;

			try { tier = tree.getPerkTier(id); } catch (e) { tier = 0; }

			if (tier < 1 || tier > 7) continue;

			all.push({ ID = id, Tier = tier, Script = perk.Script });
		}

		local picked = [];
		local used = {};

		for (local tier = 1; tier <= 7; tier++)
		{
			local candidates = [];

			foreach (p in all)
			{
				if (p.Tier != tier) continue;
				if (p.ID in used) continue;

				candidates.push(p);
			}

			if (candidates.len() == 0) continue;

			local pickedPerk = candidates[::Math.rand(0, candidates.len() - 1)];

			picked.push(pickedPerk);
			used[pickedPerk.ID] <- true;
		}

		local rest = [];

		foreach (p in all)
		{
			if (!(p.ID in used)) rest.push(p);
		}

		while (picked.len() < 11 && rest.len() > 0)
		{
			local idx = ::Math.rand(0, rest.len() - 1);

			picked.push(rest[idx]);
			rest.remove(idx);
		}

		ret = picked;
	}
	catch (e)
	{
		this.logError("Could not collect trial perks for '" + _background + "': " + e);
	}

	try { roster.remove(bro); } catch (e) { try { roster.clear(); } catch (err) {} }

	return ret;
};

// 把俘虏背景映射到最接近的原版玩家背景（用于属性模板和特技树）
::HumanSlaveCapture.getVanillaBackgroundFor <- function( _background )
{
	local rules = [
		["slave_barbarian_background", "barbarian_background"],
		["barbarian_background", "barbarian_background"],
		["wildman_background", "wildman_background"],
		["kings_guard_background", "hedge_knight_background"],
		["knight_background", "hedge_knight_background"],
		["hedge_knight_background", "hedge_knight_background"],
		["noble_background", "adventurous_noble_background"],
		["noble_house_background", "adventurous_noble_background"],
		["adventurous_noble_background", "adventurous_noble_background"],
		["disowned_noble_background", "adventurous_noble_background"],
		["mercenary_background", "sellsword_background"],
		["sellsword_background", "sellsword_background"],
		["bounty_hunter_background", "sellsword_background"],
		["raider_background", "raider_background"],
		["bandit_background", "raider_background"],
		["nomad_background", "nomad_background"],
		["nomad_ranged_background", "nomad_ranged_background"],
		["poacher_background", "poacher_background"],
		["hunter_background", "hunter_background"],
		["militia_background", "militia_background"],
		["retired_soldier_background", "retired_soldier_background"],
		["swordmaster_background", "swordmaster_background"],
		["gladiator_background", "gladiator_background"],
		["cultist_background", "cultist_background"],
		["assassin_background", "assassin_background"],
		["assassin_southern_background", "assassin_southern_background"],
		["slave_background", "slave_background"],
		["daytaler_background", "daytaler_background"],
		["daytaler_southern_background", "daytaler_southern_background"],
		["farmhand_background", "farmhand_background"],
		["witchhunter_background", "witchhunter_background"],
		["paladin_background", "paladin_background"],
		["old_paladin_background", "old_paladin_background"],
		["crusader_background", "crusader_background"],
		["anatomist_background", "anatomist_background"],
		["beast_hunter_background", "beast_hunter_background"],
		["houndmaster_background", "houndmaster_background"],
		["lindwurm_slayer_background", "lindwurm_slayer_background"],
		["manhunter_background", "manhunter_background"],
		["squire_background", "squire_background"],
		["bastard_background", "bastard_background"],
		["deserter_background", "deserter_background"],
		["brawler_background", "brawler_background"],
		["caravan_hand_background", "caravan_hand_background"]
	];

	if (_background != null)
	{
		foreach (r in rules)
		{
			if (r[0] == _background) return r[1];
		}

		return _background;
	}

	return "sellsword_background";
};

::HumanSlaveCapture.createChampionTemplateBro <- function( _roster, _background )
{
	if (_roster == null || _background == null || _background == "") return null;

	local bro = null;

	try
	{
		bro = _roster.create("scripts/entity/tactical/player");
		bro.setStartValuesEx([_background], false);

		return bro;
	}
	catch (e)
	{
		this.logError("Could not create champion template for '" + _background + "': " + e);

		if (bro != null)
		{
			try { _roster.remove(bro); } catch (err) {}
		}

		return null;
	}
};

::HumanSlaveCapture.buildChampionData <- function( _background )
{
	local target = this.getVanillaBackgroundFor(_background);
	local result = {
		Stats = null,
		Perks = [],
		Background = target
	};

	local roster = null;

	try { roster = ::World.getTemporaryRoster(); } catch (e) { roster = null; }

	if (roster == null) return result;

	local bro = this.createChampionTemplateBro(roster, target);

	if (bro == null && target != "hedge_knight_background")
	{
		target = "hedge_knight_background";
		result.Background = target;
		bro = this.createChampionTemplateBro(roster, target);
	}

	if (bro == null && target != "sellsword_background")
	{
		target = "sellsword_background";
		result.Background = target;
		bro = this.createChampionTemplateBro(roster, target);
	}

	if (bro == null) return result;

	try
	{
		local b = bro.getBaseProperties();
		local g = this.getChampionGrowth(target);

		b.Hitpoints += g.Hitpoints;
		b.Stamina += g.Stamina;
		b.Bravery += g.Bravery;
		b.MeleeSkill += g.MeleeSkill;
		b.RangedSkill += g.RangedSkill;
		b.MeleeDefense += g.MeleeDefense;
		b.RangedDefense += g.RangedDefense;
		b.Initiative += g.Initiative;

		result.Stats = {
			Hitpoints = b.Hitpoints,
			Stamina = b.Stamina,
			Bravery = b.Bravery,
			MeleeSkill = b.MeleeSkill,
			RangedSkill = b.RangedSkill,
			MeleeDefense = b.MeleeDefense,
			RangedDefense = b.RangedDefense,
			Initiative = b.Initiative
		};
	}
	catch (e)
	{
		this.logError("Could not build champion stats for '" + target + "': " + e);
	}

	try { roster.remove(bro); } catch (e) { try { roster.clear(); } catch (err) {} }

	result.Perks = this.getChampionPerks(target);

	this.log("Champion template: " + _background + " -> " + target + " | stats=" + (result.Stats != null));

	return result;
};



// 在世界地图上预先算好某个背景的冠军数据（战斗中建临时角色不安全）
::HumanSlaveCapture.prebuildChampionData <- function( _background )
{
	if (_background == null || _background == "") return;

	local exists = false;

	try { exists = _background in this.Trial.ChampionData; } catch (e) { exists = false; }

	if (exists) return;

	try
	{
		this.Trial.ChampionData[_background] <- this.buildChampionData(_background);
	}
	catch (e)
	{
		this.logError("prebuild champion data for '" + _background + "' failed: " + e);
	}
};


// 按该类型敌方冠军的护甲池，直接装备红头甲 + 红身甲
::HumanSlaveCapture.equipTrialChampionArmor <- function( _actor )
{
	if (_actor == null) return;

	// 标记为原版 miniboss/冠军
	try
	{
		if ("IsMiniboss" in _actor.m) _actor.m.IsMiniboss = true;
		else _actor.m.IsMiniboss <- true;
	}
	catch (e)
	{
	}

	local background = "";

	try { background = _actor.getFlags().get("HSC_TrialChampionBg"); } catch (e) { background = ""; }

	if (background == null) background = "";

	local isBarbarian = background.find("barbarian") != null
		|| background.find("thrall") != null
		|| background.find("wildman") != null;

	local isSouthern = background.find("southern") != null
		|| background.find("nomad") != null
		|| background.find("assassin") != null
		|| background.find("desert") != null
		|| background.find("vizier") != null
		|| background.find("gladiator") != null;

	local armors = null;
	local helmets = null;

	try { armors = ::Const.Items.NamedArmors; } catch (e) { armors = null; }
	try { helmets = ::Const.Items.NamedHelmets; } catch (e) { helmets = null; }

	if (isBarbarian)
	{
		try
		{
			local list = ::Const.Items.NamedBarbarianArmors;

			if (list != null && list.len() > 0) armors = list;
		}
		catch (e)
		{
		}

		try
		{
			local list = ::Const.Items.NamedBarbarianHelmets;

			if (list != null && list.len() > 0) helmets = list;
		}
		catch (e)
		{
		}
	}
	else if (isSouthern)
	{
		try
		{
			local list = ::Const.Items.NamedSouthernArmors;

			if (list != null && list.len() > 0) armors = list;
		}
		catch (e)
		{
		}

		try
		{
			local list = ::Const.Items.NamedSouthernHelmets;

			if (list != null && list.len() > 0) helmets = list;
		}
		catch (e)
		{
		}
	}

	local bodyItem = this.equipRandomNamedFrom(_actor, armors, ::Const.ItemSlot.Body);
	local headItem = this.equipRandomNamedFrom(_actor, helmets, ::Const.ItemSlot.Head);

	// 护甲池不可用时，退回该敌方类型自己的冠军装备生成逻辑
	if (bodyItem == null || headItem == null)
	{
		try { _actor.assignRandomEquipment(); } catch (e) { this.logError("assignRandomEquipment failed: " + e); }
	}

	try { _actor.getSkills().update(); } catch (e) {}

	this.log("Trial champion armor: " + _actor.getName() + " | body=" + (bodyItem == null ? "?" : bodyItem.getName()) + " | head=" + (headItem == null ? "?" : headItem.getName()));
};

// 从红装列表中随机取一件装备到指定槽位
::HumanSlaveCapture.equipRandomNamedFrom <- function( _actor, _list, _slot )
{
	if (_actor == null || _list == null || _list.len() == 0) return null;

	local script = _list[::Math.rand(0, _list.len() - 1)];
	local item = null;

	try { item = ::new("scripts/items/" + script); } catch (e) { item = null; }

	if (item == null) return null;

	local items = _actor.getItems();

	if (items == null) return null;

	local old = null;

	try { old = items.getItemAtSlot(_slot); } catch (e) { old = null; }

	if (old != null)
	{
		try { items.unequip(old); } catch (e) {}
		try { items.removeFromBag(old); } catch (e) {}
	}

	try { items.equip(item); } catch (e) { return null; }

	return item;
};

// 给冠军敌人装备一把与其武器类型匹配的红武
::HumanSlaveCapture.equipTrialChampionWeapon <- function( _actor, _force = false )
{
	if (_actor == null) return;

	if (_force != true)
	{
		try
		{
			if (_actor.getFlags().has("HSC_TrialChampionWeapon")) return;
		}
		catch (e)
		{
		}
	}

	try
	{
		local items = _actor.getItems();

		if (items == null) return;

		local main = null;

		try { main = items.getItemAtSlot(::Const.ItemSlot.Mainhand); } catch (e) { main = null; }

		local types = [];

		if (main != null)
		{
			foreach (k, v in ::Const.Items.WeaponType)
			{
				if (typeof v != "integer") continue;

				try
				{
					if (main.isWeaponType(v)) types.push(v);
				}
				catch (e)
				{
				}
			}
		}

		local pool = [];

		try
		{
			foreach (script in ::Const.Items.NamedWeapons)
			{
				local candidate = null;

				try { candidate = ::new("scripts/items/" + script); } catch (e) { candidate = null; }

				if (candidate == null) continue;

				if (types.len() == 0)
				{
					pool.push(script);
					continue;
				}

				foreach (t in types)
				{
					local match = false;

					try { match = candidate.isWeaponType(t); } catch (e) { match = false; }

					if (match)
					{
						pool.push(script);
						break;
					}
				}
			}
		}
		catch (e)
		{
		}

		if (pool.len() == 0) return;

		local chosen = pool[::Math.rand(0, pool.len() - 1)];
		local weapon = ::new("scripts/items/" + chosen);

		if (weapon == null) return;

		if (main != null)
		{
			try { items.unequip(main); } catch (e) {}
		}

		local twoHanded = false;

		try { twoHanded = weapon.isItemType(::Const.Items.ItemType.TwoHanded); } catch (e) { twoHanded = false; }

		if (twoHanded)
		{
			local offhand = null;

			try { offhand = items.getItemAtSlot(::Const.ItemSlot.Offhand); } catch (e) { offhand = null; }

			if (offhand != null)
			{
				try { items.unequip(offhand); } catch (e) {}
			}
		}

		items.equip(weapon);

		try { _actor.getFlags().set("HSC_TrialChampionWeapon", true); } catch (e) {}
		try { _actor.getSkills().update(); } catch (e) {}

		this.log("Trial champion equipped: " + weapon.getName() + " (" + _actor.getName() + ")");
	}
	catch (e)
	{
		this.logError("equipTrialChampionWeapon failed: " + e);
	}
};
