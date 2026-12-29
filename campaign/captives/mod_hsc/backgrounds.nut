// ---------------------------------------------------------------------------
//  小工具
// ---------------------------------------------------------------------------
::HumanSlaveCapture.safeHasSkill <- function( _actor, _id )
{
	if (_actor == null) return false;

	try
	{
		return _actor.getSkills().hasSkill(_id);
	}
	catch (e)
	{
		return false;
	}
};

::HumanSlaveCapture.getBrothersMax <- function()
{
	local max = 20;

	try
	{
		max = ::World.Assets.getBrothersMax();
	}
	catch (e)
	{
		max = 20;
	}

	if (max == null || max <= 0) max = 20;
	return max;
};

// 当前战团中的最高等级
::HumanSlaveCapture.getCompanyMaxLevel <- function()
{
	local maxLevel = 1;

	try
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			local l = bro.getLevel();

			if (l > maxLevel) maxLevel = l;
		}
	}
	catch (e)
	{
	}

	return maxLevel;
};

// 按“游戏天数 + 战团最高等级”掷出俘虏等级
::HumanSlaveCapture.rollCaptiveLevel <- function()
{
	local cfgMin = this.getCfg("MinLevel", this.Config.MinLevel);
	local cfgMax = this.getCfg("MaxLevel", this.Config.MaxLevel);

	if (cfgMax > this.Config.MaxLevel) cfgMax = this.Config.MaxLevel;
	if (cfgMax < 1) cfgMax = 1;
	if (cfgMin < 1) cfgMin = 1;
	if (cfgMin > cfgMax) cfgMin = cfgMax;

	local maxAllowed = this.getCompanyMaxLevel();

	if (maxAllowed > cfgMax) maxAllowed = cfgMax;
	if (maxAllowed < cfgMin) maxAllowed = cfgMin;
	if (maxAllowed < 1) maxAllowed = 1;

	local days = 0;

	try
	{
		days = ::World.getTime().Days;
	}
	catch (e)
	{
		days = 0;
	}

	local daysToPeak = this.Config.DaysToPeak;

	if (daysToPeak <= 0) daysToPeak = 100;

	local t = days * 1.0 / daysToPeak;

	if (t < 0.0) t = 0.0;
	if (t > 1.0) t = 1.0;

	local highMin = this.Config.HighLevelMin;
	local highMax = this.Config.HighLevelMax;

	if (highMax > maxAllowed) highMax = maxAllowed;

	// 高等级区间：概率随天数线性增长，到 DaysToPeak 天达到峰值
	if (maxAllowed >= highMin && highMax >= highMin)
	{
		local chance = (this.Config.HighLevelChanceAtPeak / 100.0) * t;

		if (::Math.rand(1, 10000) <= (chance * 10000).tointeger())
		{
			local picked = ::Math.rand(highMin, highMax);

			if (picked < cfgMin) picked = cfgMin;
			if (picked > cfgMax) picked = cfgMax;

			return picked;
		}
	}

	// 其余情况：1 ~ (HighLevelMin-1) 级，天数越早越偏向低等级
	local lowMax = highMin - 1;

	if (lowMax > maxAllowed) lowMax = maxAllowed;
	if (lowMax < 1) lowMax = 1;

	local weightBase = 0.55 + 0.35 * t;
	local weights = [];
	local total = 0.0;

	for (local l = 1; l <= lowMax; l++)
	{
		local w = ::Math.pow(weightBase, l - 1);
		weights.push(w);
		total += w;
	}

	local roll = (::Math.rand(1, 100000) / 100000.0) * total;

	for (local i = 0; i < weights.len(); i++)
	{
		roll -= weights[i];

		if (roll <= 0)
		{
			local picked = i + 1;

			if (picked < cfgMin) picked = cfgMin;
			if (picked > cfgMax) picked = cfgMax;

			return picked;
		}
	}

	local picked = lowMax;

	if (picked < cfgMin) picked = cfgMin;
	if (picked > cfgMax) picked = cfgMax;

	return picked;
};

// 出售价值：参考同背景雇佣费用，并按等级/冠军加成
::HumanSlaveCapture.computeCaptiveValue <- function( _bgName, _level, _champion )
{
	local costBase = 100;
	local bg = null;

	if (_bgName != null && _bgName != "")
	{
		try
		{
			bg = ::new("scripts/skills/backgrounds/" + _bgName);
		}
		catch (e)
		{
			bg = null;
		}
	}

	if (bg != null)
	{
		local hiring = 0;
		local daily = 0;

		try { hiring = bg.m.HiringCost; } catch (e) { hiring = 0; }
		try { daily = bg.m.DailyCost; } catch (e) { daily = 0; }

		if (hiring != null && hiring > 0) costBase = hiring;
		else if (daily != null && daily > 0) costBase = daily * 8;
	}

	local value = ::Math.round(costBase * (0.6 + 0.15 * _level));

	if (_champion) value = ::Math.round(value * 1.5);
	if (value < 25) value = 25;

	return value;
};

// 由背景技能的 ClassNameHash 反查脚本路径，返回相对于
// "scripts/skills/backgrounds/" 的文件名（例如 "raider_background"）。
::HumanSlaveCapture.getBackgroundPath <- function( _bg )
{
	if (_bg == null) return null;

	local path = null;

	try
	{
		local hash = _bg.ClassNameHash;
		if (hash != null) path = ::IO.scriptFilenameByHash(hash);
	}
	catch (e)
	{
		path = null;
	}

	if (path == null || path == "")
	{
		try
		{
			local cls = _bg.getclass();
			if (cls != null && cls.ClassNameHash != null) path = ::IO.scriptFilenameByHash(cls.ClassNameHash);
		}
		catch (e)
		{
			path = null;
		}
	}

	if (path != null && path != "")
	{
		if (path.len() > 5 && path.slice(path.len() - 5) == ".cnut") path = path.slice(0, path.len() - 5);
		else if (path.len() > 4 && path.slice(path.len() - 4) == ".nut") path = path.slice(0, path.len() - 4);

		local prefix = "scripts/skills/backgrounds/";
		if (path.find(prefix) == 0) return path.slice(prefix.len());
	}

	local className = null;

	try
	{
		className = _bg.ClassName;
	}
	catch (e)
	{
		className = null;
	}

	if (className != null && className != "") return this.findBackgroundName(className);
	return null;
};

// 在背景列表中查找与 ClassName 相符的条目（处理 hackflows/ 之类的子目录）
::HumanSlaveCapture.findBackgroundName <- function( _className )
{
	local lists = [];

	try { if (::Const.AllCharacterBackgrounds != null) lists.push(::Const.AllCharacterBackgrounds); } catch (e) {}
	try { if (::Const.CharacterBackgrounds != null) lists.push(::Const.CharacterBackgrounds); } catch (e) {}
	try { if (::Const.VanillaCharacterBackgrounds != null) lists.push(::Const.VanillaCharacterBackgrounds); } catch (e) {}

	foreach (list in lists)
	{
		foreach (name in list)
		{
			if (name == _className) return name;

			local slash = name.find("/");
			if (slash != null && name.slice(slash + 1) == _className) return name;
		}
	}

	return _className;
};

// 敌人没有玩家意义上的背景，按敌人单位类型推断最接近的背景
::HumanSlaveCapture.inferBackground <- function( _actor )
{
	local className = "";

	try
	{
		className = ("" + _actor.ClassName).tolower();
	}
	catch (e)
	{
		className = "";
	}

	if (className == "") return "sellsword_background";

	foreach (rule in this.BackgroundRules)
	{
		if (className.find(rule[0]) != null) return rule[1];
	}

	// 未知的人形敌人：给一个泛用战士背景，避免直接变成“奴隶”
	return "sellsword_background";
};

// 优先使用敌人自带的背景（某些 mod 会给敌人加背景），否则按单位类型推断
::HumanSlaveCapture.resolveBackground <- function( _actor )
{
    local scripts={rr_barbarian_ironbreaker="fh_ironbreaker_background",barbarian_firstborn="fh_firstborn_background",
        wildman_skald="wildman_skald_background",barbarian_wolf_marauder="barbarian_background",
        barbarian_frost_eagle_rider="barbarian_background",rr_barbarian_axe_hurler="barbarian_background"};
    if (_actor!=null && _actor.ClassName in scripts) return scripts[_actor.ClassName];
	local bg = null;

	try { bg = _actor.getBackground(); } catch (e) { bg = null; }

	if (bg != null)
	{
		local path = this.getBackgroundPath(bg);

		if (path != null && path != "") return path;
	}

	return this.inferBackground(_actor);
};


// ---------------------------------------------------------------------------
//  外貌
// ---------------------------------------------------------------------------
::HumanSlaveCapture.captureAppearance <- function( _actor )
{
	local ret = {};

	if (_actor == null) return ret;

	local names = ["body", "head", "hair", "beard", "beard_top", "tattoo_body", "tattoo_head"];

	foreach (n in names)
	{
		try
		{
			local sprite = _actor.getSprite(n);

			if (sprite == null) continue;

			local brush = sprite.getBrush();

			if (brush == null) continue;

			local brushName = brush.Name;

			if (brushName == null || brushName == "") continue;

			ret[n] <- brushName;
		}
		catch (e)
		{
		}
	}

	return ret;
};

::HumanSlaveCapture.applyAppearance <- function( _bro, _brushes )
{
	if (_bro == null || _brushes == null) return;

	foreach (n, brushName in _brushes)
	{
		if (n.find("_") == 0) continue;
		try
		{
			local sprite = _bro.getSprite(n);

			if (sprite == null) continue;

			sprite.setBrush(brushName);
			sprite.Visible = true;
		}
		catch (e)
		{
			this.log("Could not copy appearance sprite '" + n + "': " + e);
		}
	}
};
