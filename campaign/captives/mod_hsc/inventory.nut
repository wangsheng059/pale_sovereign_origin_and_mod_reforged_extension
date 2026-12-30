// ---------------------------------------------------------------------------
//  俘虏物品
// ---------------------------------------------------------------------------
::HumanSlaveCapture.countCaptives <- function()
{
	return this.getStashCaptives().len();
};

::HumanSlaveCapture.getChampionCaptives <- function()
{
	local ret = [];

	foreach (item in this.getStashCaptives())
	{
		try
		{
			if (item.m.HSC_Champion == true) ret.push(item);
		}
		catch (e)
		{
		}
	}

	return ret;
};

::HumanSlaveCapture.getNonChampionCaptives <- function()
{
	local ret = [];

	foreach (item in this.getStashCaptives())
	{
		local champion = false;

		try { champion = item.m.HSC_Champion == true; } catch (e) { champion = false; }

		if (!champion) ret.push(item);
	}

	return ret;
};

::HumanSlaveCapture.getCaptiveValue <- function( _item )
{
	local value = 0;

	try { value = _item.m.HSC_Value; } catch (e) { value = 0; }

	if (value == null) value = 0;

	return value;
};

::HumanSlaveCapture.removeCaptiveItem <- function( _item )
{
	if (_item == null) return false;

	try
	{
		local stash = ::World.Assets.getStash();

		if (stash == null) return false;

        if (_item.m.HSC_Used || stash.getItems().find(_item)==null) return false;
        _item.m.HSC_Used=true;
        stash.remove(_item);
        return stash.getItems().find(_item)==null;
	}
	catch (e)
	{
		this.logError("removeCaptiveItem failed: " + e);
		return false;
	}
};

// _championOnly：只处理冠军俘虏；_weakest：优先移除价值最低的
::HumanSlaveCapture.removeCaptives <- function( _count, _championOnly, _weakest )
{
	local pool = _championOnly == true ? this.getChampionCaptives() : this.getStashCaptives();

	local removed = [];

	if (pool.len() == 0) return removed;

	if (_weakest == true)
	{
		local scored = [];

		foreach (item in pool)
		{
			local value = 0;
			local level = 0;

			try { value = item.m.HSC_Value; } catch (e) { value = 0; }
			try { level = item.m.HSC_Level; } catch (e) { level = 0; }

			if (value == null) value = 0;
			if (level == null) level = 0;

			scored.push({
				Item = item,
				Score = value * 100 + level
			});
		}

		scored.sort(@(a, b) a.Score <=> b.Score);

		foreach (entry in scored)
		{
			if (removed.len() >= _count) break;

			if (this.removeCaptiveItem(entry.Item)) removed.push(entry.Item);
		}

		return removed;
	}

	while (removed.len() < _count && pool.len() > 0)
	{
		local idx = ::Math.rand(0, pool.len() - 1);
		local item = pool[idx];
		pool.remove(idx);

		if (this.removeCaptiveItem(item)) removed.push(item);
	}

	return removed;
};

::HumanSlaveCapture.removeAllCaptives <- function()
{
	local removed = [];

	foreach (item in this.getStashCaptives())
	{
		if (this.removeCaptiveItem(item)) removed.push(item);
	}

	return removed;
};

::HumanSlaveCapture.getCaptiveSummary <- function( _items )
{
	local text = "";

	if (_items == null) return text;

	foreach (item in _items)
	{
		if (item == null) continue;
		if (text != "") text += "、";
		text += item.getName();
	}

	return text;
};

// 英文名（用于物品名与摘要）
::HumanSlaveCapture.getCaptiveNameEN <- function( _item )
{
	if (_item == null) return "Captive";

	local background = "";
	local level = 1;
	local champion = false;

	try { background = _item.m.HSC_Background; } catch (e) { background = ""; }
	try { level = _item.m.HSC_Level; } catch (e) { level = 1; }
	try { champion = _item.m.HSC_Champion == true; } catch (e) { champion = false; }

	if (level == null) level = 1;

	return "Captive " + this.getBackgroundNameEN(background) + " (Level " + level + (champion ? ", Champion" : "") + ")";
};

::HumanSlaveCapture.getCaptiveSummaryEN <- function( _items )
{
	local text = "";

	if (_items == null) return text;

	foreach (item in _items)
	{
		if (item == null) continue;
		if (text != "") text += ", ";
		text += this.getCaptiveNameEN(item);
	}

	return text;
};


// ---------------------------------------------------------------------------
//  势力关系（城镇声望）
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getTown <- function()
{
	try
	{
		return ::World.State.getCurrentTown();
	}
	catch (e)
	{
		return null;
	}
};

::HumanSlaveCapture.changeTownRelation <- function( _delta, _reason )
{
	local town = this.getTown();

	if (town == null) return false;

	local reason = _reason == null ? this.L("奴隶买卖", "the slave trade") : _reason;

	try
	{
		local factionID = town.getFaction();
		local faction = ::World.FactionManager.getFaction(factionID);

		if (faction == null) return false;

		faction.addPlayerRelation(_delta, reason);
		this.log("Town relation " + _delta + " (" + reason + ")");
		return true;
	}
	catch (e)
	{
		this.logError("changeTownRelation failed: " + e);
		return false;
	}
};

::HumanSlaveCapture.changeAllTownRelations <- function( _delta, _reason )
{
	local reason = _reason == null ? this.L("奴隶买卖", "the slave trade") : _reason;

	try
	{
		local factions = [];

		try { factions = ::World.FactionManager.getFactionsOfType(::Const.FactionType.NobleHouse); } catch (e) { factions = []; }

		try
		{
			foreach (f in ::World.FactionManager.getFactionsOfType(::Const.FactionType.CityState))
			{
				factions.push(f);
			}
		}
		catch (e)
		{
		}

		foreach (f in factions)
		{
			if (f == null) continue;

			try { f.addPlayerRelation(_delta, reason); } catch (e) {}
		}
	}
	catch (e)
	{
		this.logError("changeAllTownRelations failed: " + e);
	}
};

// ---------------------------------------------------------------------------
//  时间 / 位置 / 捕获暂停
// ---------------------------------------------------------------------------
::HumanSlaveCapture.isNight <- function()
{
	try
	{
		return ::World.getTime().IsDaytime != true;
	}
	catch (e)
	{
		return false;
	}
};

::HumanSlaveCapture.isInTown <- function()
{
	return this.getTown() != null;
};

::HumanSlaveCapture.suspendCapture <- function( _days )
{
	local days = _days;

	if (days == null || days < 1) days = this.getCfg("CaptureSuspendDays", this.Config.CaptureSuspendDays);

	local until = 0;

	try
	{
		until = ::World.getTime().Days + days;
	}
	catch (e)
	{
		until = days;
	}

	try
	{
		::World.Flags.set("hsc.capture_suspended_until", until);
	}
	catch (e)
	{
		this.CaptureSuspendedUntil = until;
	}

	this.log("Capture suspended until day " + until);
};

::HumanSlaveCapture.isCaptureSuspended <- function()
{
	local until = 0;

	try
	{
		until = ::World.Flags.get("hsc.capture_suspended_until");
	}
	catch (e)
	{
		until = this.CaptureSuspendedUntil;
	}

	if (typeof until != "integer" || until <= 0) return false;

	local day = 0;

	try { day = ::World.getTime().Days; } catch (e) { day = 0; }

	return day < until;
};

// 事件总体上是否允许触发
::HumanSlaveCapture.canRunStoryEvents <- function()
{
	if (this.getCfg("EnableStoryEvents", this.Config.EnableStoryEvents) != true) return false;
	if (this.Trial != null && this.Trial.Active == true) return false;
	if (this.EventCombat != null && (this.EventCombat.Armed == true || this.EventCombat.Active == true)) return false;

	try
	{
		if (::Tactical != null && ::Tactical.isActive()) return false;
	}
	catch (e)
	{
	}

	return true;
};
