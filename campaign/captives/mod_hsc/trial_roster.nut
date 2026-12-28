// ---------------------------------------------------------------------------
//  八重试炼
// ---------------------------------------------------------------------------
// 仓库里的所有“被俘的奴隶”物品
::HumanSlaveCapture.getStashCaptives <- function()
{
	local ret = [];

	try
	{
		local stash = ::World.Assets.getStash();

		if (stash == null) return ret;

		foreach (item in stash.getItems())
		{
			if (item == null) continue;

			try
			{
				if (item.getID() == "misc.hsc_captive" && !item.m.HSC_Used) ret.push(item);
			}
			catch (e)
			{
			}
		}
	}
	catch (e)
	{
		this.logError("getStashCaptives failed: " + e);
	}

	return ret;
};

// 选出参加试炼的俘虏：所有冠军优先，其余按价值/等级排序
::HumanSlaveCapture.getTrialCaptives <- function( _count )
{
	local champions = [];
	local others = [];

	foreach (item in this.getStashCaptives())
	{
		local isChampion = false;

		try { isChampion = item.m.HSC_Champion == true; } catch (e) {}

		if (isChampion) champions.push(item);
		else others.push(item);
	}

	champions.sort(@(a, b) (b.m.HSC_Value * 100 + b.m.HSC_Level) <=> (a.m.HSC_Value * 100 + a.m.HSC_Level));
	others.sort(@(a, b) (b.m.HSC_Value * 100 + b.m.HSC_Level) <=> (a.m.HSC_Value * 100 + a.m.HSC_Level));

	local ret = [];

	foreach (item in champions)
	{
		if (ret.len() >= _count) break;
		ret.push(item);
	}

	foreach (item in others)
	{
		if (ret.len() >= _count) break;
		ret.push(item);
	}

	return ret;
};

// 试炼可选兄弟：等级最高、没有冠军特质、活着的
::HumanSlaveCapture.getEligibleBrosForTrial <- function()
{
	local all = [];

	try
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (bro == null) continue;

			local alive = true;

			try { alive = bro.isAlive(); } catch (e) { alive = true; }

			if (!alive) continue;
			if (this.safeHasSkill(bro, "racial.champion")) continue;

			all.push(bro);
		}
	}
	catch (e)
	{
	}

	all.sort(@(a, b) b.getLevel() <=> a.getLevel());

	local ret = [];

	for (local i = 0; i < all.len() && i < this.Config.TrialMaxSelectable; i++)
	{
		ret.push(all[i]);
	}

	return ret;
};

// 是否满足八重试炼的触发条件
::HumanSlaveCapture.canTriggerTrial <- function()
{
	if (this.Trial == null || this.Trial.Active == true) return false;

	local captives = this.getStashCaptives();

	if (captives.len() < this.Config.TrialCaptiveCount) return false;

	local hasChampion = false;

	foreach (item in captives)
	{
		try
		{
			if (item.m.HSC_Champion == true)
			{
				hasChampion = true;
				break;
			}
		}
		catch (e)
		{
		}
	}

	if (!hasChampion) return false;

	return this.getEligibleBrosForTrial().len() >= 1;
};

// 是否是“战斗背景”（用于拒绝试炼时的士气惩罚）
::HumanSlaveCapture.isCombatBackground <- function( _bro )
{
	if (_bro == null) return false;

	try
	{
		local bg = _bro.getBackground();

		if (bg == null) return false;

		return bg.m.IsCombatBackground == true;
	}
	catch (e)
	{
		return false;
	}
};

// 背景 -> 敌兵模板
::HumanSlaveCapture.getTrialTroop <- function( _background )
{
	local rules = [
		["raider_background", ["BanditRaider"]],
		["poacher_background", ["BanditMarksman", "BanditPoacher"]],
		["nomad_background", ["NomadCutthroat", "NomadOutlaw"]],
		["nomad_ranged_background", ["NomadArcher", "NomadSlinger"]],
		["militia_background", ["Militia"]],
		["retired_soldier_background", ["MilitiaVeteran", "Militia"]],
		["sellsword_background", ["Mercenary"]],
		["barbarian_background", ["BarbarianMarauder"]],
		["slave_background", ["Slave"]],
		["slave_barbarian_background", ["BarbarianThrall", "SlaveNorthern"]],
		["slave_southern_background", ["Slave"]],
		["cultist_background", ["Cultist"]],
		["gladiator_background", ["Gladiator"]],
		["executioner_background", ["Executioner"]],
		["executioner_southern_background", ["Executioner"]],
		["assassin_background", ["Assassin"]],
		["assassin_southern_background", ["Assassin"]],
		["hedge_knight_background", ["HedgeKnight"]],
		["swordmaster_background", ["Swordmaster"]],
		["kings_guard_background", ["Knight"]],
		["adventurous_noble_background", ["Noble"]],
		["disowned_noble_background", ["Noble"]],
		["bastard_background", ["Militia"]],
		["squire_background", ["Militia"]],
		["daytaler_background", ["Peasant"]],
		["daytaler_southern_background", ["PeasantSouthern", "Peasant"]],
		["farmhand_background", ["Peasant"]],
		["hunter_background", ["BanditPoacher", "MasterArcher"]],
		["houndmaster_background", ["BanditRaider"]],
		["beast_hunter_background", ["Militia"]],
		["witchhunter_background", ["Militia"]],
		["crusader_background", ["Knight"]],
		["paladin_background", ["Knight"]],
		["old_paladin_background", ["Knight"]],
		["anatomist_background", ["Militia"]],
		["brawler_background", ["BanditThug", "BanditRaider"]],
		["deserter_background", ["Militia"]],
		["manhunter_background", ["BanditRaider"]],
		["lindwurm_slayer_background", ["HedgeKnight"]],
		["caravan_hand_background", ["CaravanHand"]]
	];

	local keys = null;

	if (_background != null)
	{
		foreach (r in rules)
		{
			if (r[0] == _background)
			{
				keys = r[1];
				break;
			}
		}
	}

	if (keys == null) keys = [];

	local defaults = ["BanditRaider", "Mercenary", "Militia"];

	foreach (list in [keys, defaults])
	{
		foreach (k in list)
		{
			try
			{
				local troop = ::Const.World.Spawn.Troops[k];

				if (troop != null) return clone troop;
			}
			catch (e)
			{
			}
		}
	}

	return null;
};

// 由俘虏物品生成一名试炼敌人
// _namePrefix：冠军名字前缀，默认「恐虐试炼冠军·」（事件 3 用「叛乱奴隶·」）
::HumanSlaveCapture.createTrialEnemy <- function( _item, _index, _defs, _namePrefix = null )
{
	local background = null;
	local champion = false;
	local label = this.L("俘虏", "Captive");

	try { background = _item.m.HSC_Background; } catch (e) {}
	try { champion = _item.m.HSC_Champion == true; } catch (e) {}
	try { label = _item.m.HSC_BackgroundName; } catch (e) {}

	if (label == null || label == "") label = this.L("俘虏", "Captive");

	// 英文模式下用英文背景名
	if (this.isEnglish()) label = this.getBackgroundNameEN(background);

	local unit = this.getTrialTroop(background);

	// 兜底：无论背景是什么，都必须生成一名敌人，保证 8 人齐全
	if (unit == null)
	{
		local fallbackID = 0;

		try { fallbackID = ::Const.EntityType.BanditRaider; } catch (e) { fallbackID = 0; }

		unit = {
			ID = fallbackID,
			Variant = 0,
			Row = 0,
			Script = "scripts/entity/tactical/humans/bandit_raider",
			Faction = ::Const.Faction.Enemy
		};

		this.logError("No troop template for background '" + background + "', using bandit_raider fallback.");
	}

	local script = "";

	try { script = unit.Script; } catch (e) { script = ""; }

	local def = {
		Item = _item,
		Index = _index,
		Champion = champion,
		Script = script,
		Spawned = false
	};

	if (_defs != null) _defs.push(def);

	this.log("Trial enemy #" + _index + ": bg=" + background + " champion=" + champion + " script=" + script);

	// 全部以普通单位生成；冠军的 11 级属性/特技/特性由本 mod 手动赋予，
	// 既避免原版冠军变体的属性削弱，也避免生成时被跳过。
	unit.Variant <- 0;
	unit.Faction <- ::Const.Faction.Enemy;

	local prefix = _namePrefix;

	if (prefix == null) prefix = champion ? this.L("恐虐试炼冠军·", "Trial Champion ") : "";

	unit.Name <- (champion ? prefix : "") + label;

	// 原版部署代码会读取 Row，缺失时会直接抛异常导致战斗无法开始
	if (!("Row" in unit)) unit.Row <- 0;

	unit.Callback <- function( _entity, _tag )
	{
		// 生成阶段只标记；属性/特技等部署完成后统一赋予，避免被 onInit 覆盖
		::HumanSlaveCapture.configureTrialEnemy(_entity, def, false);
	};

	if (_defs != null) unit.HSC_Def <- def;

	return unit;
};


// ---------------------------------------------------------------------------
//  试炼敌人的统一配置（生成时 & 补足时都会调用）
// ---------------------------------------------------------------------------
::HumanSlaveCapture.configureTrialEnemy <- function( _actor, _def, _applyNow = true )
{
	if (_actor == null || _def == null) return;

	if (_def.Spawned != true)
	{
		_def.Spawned = true;
		this.Trial.Spawned = this.Trial.Spawned + 1;
	}

	local background = "";

	try { background = _def.Item.m.HSC_Background; } catch (e) { background = ""; }

	if (_def.Champion == true)
	{
		try
		{
			_actor.getFlags().set("HSC_TrialChampion", true);
			_actor.getFlags().set("HSC_TrialChampionBg", background);
		}
		catch (e)
		{
		}
	}

	try { _actor.setMoraleState(::Const.MoraleState.Confident); } catch (e) {}

	if (_def.Champion != true) return;

	if (_applyNow == true)
	{
		try { this.applyTrialChampion(_actor, background); } catch (e) { this.logError("applyTrialChampion failed: " + e); }
		try { this.equipTrialChampionWeapon(_actor); } catch (e) {}
	}
};
