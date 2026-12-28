// ---------------------------------------------------------------------------
//  日志
// ---------------------------------------------------------------------------
::HumanSlaveCapture.log <- function( _text )
{
	if (this.Config.Debug)
	{
		::logInfo("[HSC] " + _text);
	}
};

::HumanSlaveCapture.logError <- function( _text )
{
	::logError("[HSC] " + _text);
};


// ---------------------------------------------------------------------------
//  可配置项：优先读取 MSU 模组设置，没有 MSU 时回退到 Config
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getCfg <- function( _id, _default )
{
	if (this.MSUMod != null)
	{
		try
		{
			local setting = this.MSUMod.ModSettings.getSetting(_id);

			if (setting != null) return setting.getValue();
		}
		catch (e)
		{
		}
	}

	return _default;
};

// ---------------------------------------------------------------------------
//  语言层：中文 / English 运行时切换
//  L(中文, English) 每次调用都读取当前设置，所以切换后立即生效。
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getLanguage <- function()
{
	local lang = "中文";

	try
	{
		lang = ::HumanSlaveCapture.getCfg("Language", ::HumanSlaveCapture.Config.Language);
	}
	catch (e)
	{
		lang = ::HumanSlaveCapture.Config.Language;
	}

	if (lang == null || lang == "") lang = "中文";

	return lang;
};

::HumanSlaveCapture.isEnglish <- function()
{
	if (("" + ::HumanSlaveCapture.getLanguage()).tolower().find("en") != null) return true;

	// 兼容老版 MSU 的布尔开关
	try
	{
		if (::HumanSlaveCapture.getCfg("UseEnglish", false) == true) return true;
	}
	catch (e)
	{
	}

	return false;
};

// 中文 / English 二选一
// 注意：内部必须显式写 ::HumanSlaveCapture，否则被 `local L = ::HumanSlaveCapture.L`
// 这类别名调用时，this 不会指向本表。
::HumanSlaveCapture.L <- function( _zh, _en )
{
	if (_en == null || _en == "") return _zh;

	return ::HumanSlaveCapture.isEnglish() ? _en : _zh;
};

// 背景脚本名 -> 英文展示名（"raider_background" -> "Raider"）
::HumanSlaveCapture.getBackgroundNameEN <- function( _background )
{
	if (_background == null || _background == "") return "Slave";

	local id = "" + _background;

	local overrides = {
		["slave_background"] = "Slave",
		["slave_barbarian_background"] = "Barbarian Slave",
		["slave_southern_background"] = "Southern Slave",
		["daytaler_southern_background"] = "Southern Daytaler",
		["nomad_ranged_background"] = "Nomad Archer",
		["hedge_knight_background"] = "Hedge Knight",
		["kings_guard_background"] = "Kings Guard",
		["swordmaster_background"] = "Swordmaster",
		["retired_soldier_background"] = "Retired Soldier",
		["adventurous_noble_background"] = "Adventurous Noble",
		["disowned_noble_background"] = "Disowned Noble",
		["sellsword_background"] = "Sellsword",
		["barbarian_background"] = "Barbarian",
		["wildman_background"] = "Wildman",
		["poacher_background"] = "Poacher",
		["raider_background"] = "Raider",
		["militia_background"] = "Militia",
		["nomad_background"] = "Nomad",
		["cultist_background"] = "Cultist",
		["gladiator_background"] = "Gladiator",
		["assassin_background"] = "Assassin",
		["assassin_southern_background"] = "Southern Assassin",
		["executioner_background"] = "Executioner",
		["executioner_southern_background"] = "Southern Executioner",
		["witchhunter_background"] = "Witch Hunter",
		["beast_hunter_background"] = "Beast Hunter",
		["houndmaster_background"] = "Houndmaster",
		["lindwurm_slayer_background"] = "Lindwurm Slayer",
		["manhunter_background"] = "Manhunter",
		["caravan_hand_background"] = "Caravan Hand",
		["daytaler_background"] = "Daytaler",
		["farmhand_background"] = "Farmhand",
		["monk_background"] = "Monk",
		["historian_background"] = "Historian",
		["paladin_background"] = "Paladin",
		["old_paladin_background"] = "Oathsworn",
		["crusader_background"] = "Crusader",
		["anatomist_background"] = "Anatomist",
		["squire_background"] = "Squire",
		["bastard_background"] = "Bastard",
		["deserter_background"] = "Deserter",
		["brawler_background"] = "Brawler",
		["flagellant_background"] = "Flagellant",
		["minstrel_background"] = "Minstrel",
		["mason_background"] = "Mason",
		["beggar_background"] = "Beggar",
		["vagabond_background"] = "Vagabond",
		["thief_background"] = "Thief",
		["graverobber_background"] = "Graverobber",
		["shepherd_background"] = "Shepherd",
		["miner_background"] = "Miner",
		["lumberjack_background"] = "Lumberjack",
		["tailor_background"] = "Tailor",
		["butcher_background"] = "Butcher",
		["apprentice_background"] = "Apprentice",
		["hunter_background"] = "Hunter"
	};

	try
	{
		if (id in overrides) return overrides[id];
	}
	catch (e)
	{
	}

	// 兜底：去掉 _background，下划线转空格，首字母大写
	if (id.len() > 11) id = id.slice(0, id.len() - 11);

	local parts = id.split("_");
	local ret = "";

	foreach (p in parts)
	{
		if (p == null || p == "") continue;
		if (ret != "") ret += " ";
		ret += p.slice(0, 1).toupper() + p.slice(1);
	}

	if (ret == "") ret = "Slave";

	return ret;
};

// 直接设定语言（没有 MSU 时可用控制台：::HumanSlaveCapture.setLanguage("English")）
::HumanSlaveCapture.setLanguage <- function( _lang )
{
	local lang = _lang;

	if (lang == null || ("" + lang).tolower().find("en") != null) lang = "English";
	else lang = "中文";

	this.Config.Language = lang;

	if (this.MSUMod != null)
	{
		try
		{
			local setting = this.MSUMod.ModSettings.getSetting("Language");

			if (setting != null) setting.set(lang);
		}
		catch (e)
		{
		}
	}

	this.applyLanguage();

	return lang;
};

// 按当前语言刷新 MSU 设置页上的名称与说明
// （MSU 每次打开设置界面都会重新拉取 getUIData，所以改完下次打开就是新语言）
::HumanSlaveCapture.refreshMSUSettings <- function()
{
	if (this.MSUSettings == null) return;

	foreach (m in this.MSUSettings)
	{
		local setting = m.Setting;

		if (setting == null) continue;

		try { setting.Name = this.L(m.ZH, m.EN); } catch (e) {}
		try { setting.setDescription(this.L(m.DZH, m.DEN)); } catch (e) {}
	}

	try
	{
		if (this.MSUSettingPage != null) this.MSUSettingPage.Name = this.L("奴隶捕获设置", "Slave Capture Settings");
	}
	catch (e)
	{
	}
};

// 切换语言后刷新持久对象（仓库物品名、兄弟身上的状态/特质）
::HumanSlaveCapture.applyLanguage <- function()
{
	try
	{
		foreach (item in this.getStashCaptives())
		{
			try { item.HSC_refresh(); } catch (e) {}
		}
	}
	catch (e)
	{
		this.logError("applyLanguage: stash refresh failed: " + e);
	}

	try
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (bro == null) continue;

			try { bro.getSkills().update(); } catch (e) {}
		}
	}
	catch (e)
	{
		this.logError("applyLanguage: skill refresh failed: " + e);
	}

	try
	{
		::Tactical.EventLog.log(this.L("语言已切换为中文。", "Language switched to English."));
	}
	catch (e)
	{
	}

	this.refreshMSUSettings();

	this.log("Language = " + this.getLanguage());
};


::HumanSlaveCapture.registerMSU <- function()
{
	if (!("MSU" in getroottable())) return;
	if (::MSU == null) return;

	try
	{
		local mod = ::MSU.Class.Mod(this.ID, this.Version, this.DisplayName);
		local page = mod.ModSettings.addPage(this.L("奴隶捕获设置", "Slave Capture Settings"));

		// 语言下拉单独建，保证后面所有文本都按当前语言生成
		local langSetting = null;

		try
		{
			langSetting = page.addEnumSetting("Language", this.Config.Language, ["中文", "English"],
				this.L("语言", "Language"),
				this.L("切换本模组的文本语言。切换后立即生效，不需要重开游戏。", "Switches the text language of this mod. Applies immediately, no restart needed."));
		}
		catch (e)
		{
			langSetting = null;
		}

		// 老版 MSU 没有 EnumSetting：退回一个布尔开关
		if (langSetting == null)
		{
			langSetting = page.addBooleanSetting("UseEnglish", false,
				this.L("英文文本", "English text"),
				this.L("开启后本模组全部文本使用英文。", "Use English for every text in this mod."));

			this.Config.Language = "中文";
		}

		langSetting.addAfterChangeCallback(function( _oldValue )
		{
			try
			{
				try
				{
					local boolSetting = ::HumanSlaveCapture.MSUMod.ModSettings.getSetting("UseEnglish");

					if (boolSetting != null)
					{
						::HumanSlaveCapture.Config.Language = boolSetting.getValue() == true ? "English" : "中文";
					}
				}
				catch (e)
				{
				}

				::HumanSlaveCapture.applyLanguage();
			}
			catch (e)
			{
				::logError("[HSC] applyLanguage failed: " + e);
			}
		});

		// 其余设置项：名称与说明都按当前语言生成，切语言后再刷新一次
		local defs = [
			{ Kind = "range", ID = "MinLevel", Value = this.Config.MinLevel, Min = 1, Max = 9, Step = 1,
			  ZH = "俘虏初始等级下限", EN = "Minimum starting level",
			  DZH = "俘虏初始等级的最小值（1~9）。", DEN = "Lowest starting level of a captive (1-9)." },
			{ Kind = "range", ID = "MaxLevel", Value = this.Config.MaxLevel, Min = 1, Max = 9, Step = 1,
			  ZH = "俘虏初始等级上限", EN = "Maximum starting level",
			  DZH = "俘虏初始等级的最大值（1~9），实际等级仍不会高于战团最高等级。", DEN = "Highest starting level (1-9); still capped by the highest level in the company." },
			{ Kind = "range", ID = "MinExtraPerkPoints", Value = this.Config.MinExtraPerkPoints, Min = 0, Max = 5, Step = 1,
			  ZH = "额外特技点下限", EN = "Minimum extra perk points",
			  DZH = "在等级之外额外获得的特技点下限。", DEN = "Minimum bonus perk points on top of level." },
			{ Kind = "range", ID = "MaxExtraPerkPoints", Value = this.Config.MaxExtraPerkPoints, Min = 0, Max = 5, Step = 1,
			  ZH = "额外特技点上限", EN = "Maximum extra perk points",
			  DZH = "在等级之外额外获得的特技点上限。", DEN = "Maximum bonus perk points on top of level." },
			{ Kind = "range", ID = "CaptureChance", Value = this.Config.CaptureChance, Min = 0, Max = 100, Step = 1,
			  ZH = "普通击杀捕获概率（%）", EN = "Capture chance (%)",
			  DZH = "击杀未被网住的人类敌人时的捕获概率。", DEN = "Chance to capture a human enemy that was not netted." },
			{ Kind = "range", ID = "NetCaptureChance", Value = this.Config.NetCaptureChance, Min = 0, Max = 100, Step = 1,
			  ZH = "网中击杀捕获概率（%）", EN = "Netted capture chance (%)",
			  DZH = "击杀被网住的人类敌人时的捕获概率。", DEN = "Chance to capture a human enemy that was netted." },
			{ Kind = "bool", ID = "EnableTempInjuries", Value = true,
			  ZH = "生成临时伤", EN = "Temporary injuries",
			  DZH = "招募俘虏时是否随机给予 2~8 个临时伤。", DEN = "Whether recruits start with 2-8 random temporary injuries." },
			{ Kind = "bool", ID = "EnablePermInjuries", Value = true,
			  ZH = "生成永久伤", EN = "Permanent injuries",
			  DZH = "招募俘虏时是否可能给予永久伤（40% 一个、10% 两个，第一个必为脑损伤）。", DEN = "Whether recruits may get permanent injuries (40% one, 10% two; the first is always Brain Damage)." },
			{ Kind = "bool", ID = "StripRecruitEquipment", Value = this.Config.StripRecruitEquipment,
			  ZH = "招募时不带装备", EN = "No starting gear",
			  DZH = "开启后，俘虏加入战团时不带任何武器、盾牌、护甲与头盔。", DEN = "When on, a recruited captive joins with no weapon, shield, armor or helmet." },
			{ Kind = "range", ID = "FearChance", Value = this.Config.FearChance, Min = 0, Max = 100, Step = 1,
			  ZH = "害怕状态概率（%）", EN = "Afraid chance (%)",
			  DZH = "招募俘虏时获得原版“害怕”状态的概率。", DEN = "Chance for a recruit to start Afraid." },
			{ Kind = "range", ID = "AttributeVariance", Value = this.Config.AttributeVariance, Min = 0, Max = 30, Step = 1,
			  ZH = "初始属性浮动范围", EN = "Attribute variance",
			  DZH = "每项初始属性在背景基础值上随机浮动的范围（±）。", DEN = "Random spread (±) applied to each starting attribute." },
			{ Kind = "bool", ID = "EnableStoryEvents", Value = this.Config.EnableStoryEvents,
			  ZH = "启用新增剧情事件", EN = "Story events",
			  DZH = "是否启用 9 个奴隶相关剧情事件（含审讯俘虏）。", DEN = "Enable the 9 slave-related story events, including the interrogation." },
			{ Kind = "range", ID = "FleshTearerChance", Value = this.Config.FleshTearerChance, Min = 0, Max = 100, Step = 1,
			  ZH = "撕肉者触发概率（%）", EN = "Flesh Tearer chance (%)",
			  DZH = "「撕肉者」每回合结束对相邻所有目标发动攻击的概率。", DEN = "Chance for Flesh Tearer to swing at all adjacent targets at turn end." },
			{ Kind = "range", ID = "CaptureSuspendDays", Value = this.Config.CaptureSuspendDays, Min = 0, Max = 90, Step = 1,
			  ZH = "承诺收手的天数", EN = "Capture suspension (days)",
			  DZH = "「贵族的目光 / 承诺收手」暂停捕获的天数。", DEN = "Days of forced capture suspension after promising the nobles to stop." }
		];

		local meta = [];

		foreach (d in defs)
		{
			local setting = null;

			try
			{
				if (d.Kind == "range")
				{
					setting = page.addRangeSetting(d.ID, d.Value, d.Min, d.Max, d.Step, this.L(d.ZH, d.EN), this.L(d.DZH, d.DEN));
				}
				else
				{
					setting = page.addBooleanSetting(d.ID, d.Value, this.L(d.ZH, d.EN), this.L(d.DZH, d.DEN));
				}
			}
			catch (e)
			{
				this.logError("registerMSU: could not add setting '" + d.ID + "': " + e);
			}

			if (setting == null) continue;

			meta.push({
				Setting = setting,
				ZH = d.ZH,
				EN = d.EN,
				DZH = d.DZH,
				DEN = d.DEN
			});
		}

		this.MSUSettings = meta;
		this.MSUSettingPage = page;
		this.MSUSettingLang = langSetting;

		this.MSUMod = mod;

		// 此时 MSU 已经恢复了持久化的语言值，按它刷新一遍设置项文字
		this.refreshMSUSettings();

		this.log("MSU mod settings registered.");
	}
	catch (e)
	{
		this.logError("注册 MSU 模组设置失败：" + e);
	}
};
