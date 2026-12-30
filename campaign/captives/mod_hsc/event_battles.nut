// ---------------------------------------------------------------------------
//  战团战力（用于事件的动态敌兵数量）
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getCompanyStrength <- function()
{
	local strength = 0;

	try
	{
		strength = ::World.State.getPlayer().getStrength();
	}
	catch (e)
	{
		strength = 0;
	}

	if (strength == null || strength <= 0)
	{
		strength = this.getAliveBrothers().len() * 60;
	}

	return strength;
};

// ---------------------------------------------------------------------------
//  事件战斗：实体生成
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getTroopClone <- function( _keys )
{
	if (_keys == null) return null;

	foreach (k in _keys)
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

	return null;
};

// 由兵种模板直接生成一名敌方单位（用于贵族骑士、旧主私兵等）
::HumanSlaveCapture.createEliteEnemy <- function( _keys, _index, _champion, _background, _label, _defs )
{
	local unit = this.getTroopClone(_keys);

	if (unit == null)
	{
		local fallbackID = 0;

		try { fallbackID = ::Const.EntityType.BanditRaider; } catch (e) { fallbackID = 0; }

		unit = {
			ID = fallbackID,
			Variant = 0,
			Row = 0,
			Script = "scripts/entity/tactical/enemies/bandit_raider",
			Faction = ::Const.Faction.Enemy
		};

		this.logError("No troop template for [" + _keys + "], using bandit_raider fallback.");
	}

	local script = "";

	try { script = unit.Script; } catch (e) { script = ""; }

	local def = {
		Index = _index,
		Champion = _champion == true,
		Script = script,
		Background = _background,
		Spawned = false
	};

	if (_defs != null) _defs.push(def);

	unit.Variant <- 0;
	unit.Faction <- ::Const.Faction.Enemy;

	if (!("Row" in unit)) unit.Row <- 0;

	local label = _label == null ? this.L("敌人", "Enemy") : _label;

	unit.Name <- (def.Champion ? this.L("冠军·", "Champion ") : "") + label;

	unit.Callback <- function( _entity, _tag )
	{
		::HumanSlaveCapture.configureEventEnemy(_entity, def);
	};

	try { unit.HSC_Def <- def; } catch (e) {}

	return unit;
};

::HumanSlaveCapture.configureEventEnemy <- function( _actor, _def )
{
	if (_actor == null || _def == null) return;

	if (this.EventCombat.NoCapture) _actor.getFlags().set("FH_NoCapture",true);
    try { _actor.setMoraleState(::Const.MoraleState.Confident); } catch (e) {}

	if (_def.Champion != true) return;

	try
	{
		_actor.getFlags().set("HSC_TrialChampion", true);
		_actor.getFlags().set("HSC_TrialChampionBg", _def.Background);
	}
	catch (e)
	{
	}
};

// 事件战斗：玩家参战者身上挂一个“战斗开始后强化敌人”的探针
::HumanSlaveCapture.attachEventCombatProbe <- function( _brothers )
{
	if (_brothers == null) return;

	foreach (bro in _brothers)
	{
		if (bro == null) continue;

		this.addSkill(bro, "effects.hsc_event_combat", "scripts/skills/effects/hsc_event_combat_effect");
	}
};

// 由探针在战斗开始后调用：给带标记的敌方冠军补上强化
::HumanSlaveCapture.onEventCombatStarted <- function()
{
	if (this.EventCombat == null) return;

	if (this.EventCombat.Armed != true) return;

	this.EventCombat.Armed = false;
	this.EventCombat.Active = true;

	local hostiles = [];

	try { hostiles = ::Tactical.Entities.getAllHostilesAsArray(); } catch (e) { hostiles = []; }

	foreach (actor in hostiles)
	{
		if (actor == null) continue;

		local isChampion = false;

		try { isChampion = actor.getFlags().has("HSC_TrialChampion"); } catch (e) { isChampion = false; }

		if (!isChampion) continue;

		local background = "";

		try { background = actor.getFlags().get("HSC_TrialChampionBg"); } catch (e) { background = ""; }

		if (background == null || background == "") background = "hedge_knight_background";

		try { this.applyTrialChampion(actor, background); } catch (e) { this.logError("event champion failed: " + e); }

		try { this.setupEventCombatProbe(actor); } catch (e) {}
	}

	this.log("Event combat started, champions prepared.");
};

// 事件里的冠军如果只是普通冠军（没有背景数据），至少给一把红武
::HumanSlaveCapture.setupEventCombatProbe <- function( _actor )
{
	if (_actor == null) return;

	if (this.safeHasSkill(_actor, "racial.champion"))
	{
		try { this.equipTrialChampionWeapon(_actor); } catch (e) {}
	}
};

// 启动一场事件战斗
::HumanSlaveCapture.startEventCombat <- function( _cfg )
{
	if (_cfg == null) return false;

	try
	{
		local music = this.pick(_cfg, "Music", null);
		local combatID = this.pick(_cfg, "CombatID", "hsc_event_combat");
		local entities = this.pick(_cfg, "Entities", []);
		local prohibitLoot = this.pick(_cfg, "ProhibitLoot", false) == true;
		local prohibitFlee = this.pick(_cfg, "ProhibitFlee", false) == true;
		local noCapture = this.pick(_cfg, "NoCapture", false) == true;

		local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
		properties.CombatID = combatID;
        if (combatID=="hsc_snow_wager")
        {
            properties.FH_FootDuel <- true;
            properties.IsArenaMode=true;
            prohibitLoot=true;
        }
		properties.Entities = entities;
		properties.Parties = [];
		properties.IsLootingProhibited = prohibitLoot;
		properties.IsFleeingProhibited = prohibitFlee;

		if (music != null) properties.Music = music;

		local players = this.pick(_cfg, "Players", null);

		if (players != null && players.len() > 0)
		{
			properties.IsUsingSetPlayers = true;

			foreach (bro in players)
			{
				if (bro != null) properties.Players.push(bro);
			}

			this.attachEventCombatProbe(players);
		}
		else
		{
			this.attachEventCombatProbe(this.getAliveBrothers());
		}

		// 先把冠军数据算好，避免战斗中出现“建临时角色”的危险操作
		local defs = this.pick(_cfg, "Defs", []);

		foreach (def in defs)
		{
			if (def == null) continue;
			if (def.Champion != true) continue;

			local background = "";

			try { background = def.Background; } catch (e) { background = ""; }

			this.prebuildChampionData(background);
		}

		this.EventCombat.Armed = true;
		this.EventCombat.Active = false;
		this.EventCombat.NoCapture = noCapture;
		this.EventCombat.CombatID = properties.CombatID;

		this.log("Event combat starting: " + properties.CombatID + " | entities=" + properties.Entities.len() + " | noCapture=" + this.EventCombat.NoCapture);

		if (!this.World.State.startScriptedCombat(properties,false,false,false))
        {
            this.EventCombat.Armed=false;this.EventCombat.Active=false;this.EventCombat.NoCapture=false;
            return false;
        }

		return true;
	}
	catch (e)
	{
		this.logError("startEventCombat failed: " + e);
		this.EventCombat.Armed = false;
		this.EventCombat.Active = false;
		this.EventCombat.NoCapture = false;
		return false;
	}
};

// 事件战斗失败后的通用惩罚：损失金钱与兄弟
// 返回 { Money = 失去的克朗, Brother = 失去的兄弟（可能为 null） }
::HumanSlaveCapture.applyDefeatPenalty <- function()
{
	local result = {
		Money = 0,
		Brother = null
	};

	try
	{
		local money = this.getMoney();
		local cost = ::Math.round(money * 0.15) + 200;

		if (cost > money) cost = money;
		if (cost < 0) cost = 0;

		if (cost > 0)
		{
			this.payMoney(cost);
			result.Money = cost;
		}
	}
	catch (e)
	{
	}

	local victims = [];

	foreach (bro in this.getAliveBrothers())
	{
		try
		{
			if (this.safeHasSkill(bro, "racial.champion")) continue;
		}
		catch (e)
		{
		}

		victims.push(bro);
	}

	if (victims.len() > 0 && ::Math.rand(1, 100) <= 40)
	{
		local victim = victims[::Math.rand(0, victims.len() - 1)];

		try
		{
			::World.getPlayerRoster().remove(victim);
			result.Brother = victim;
			this.log("Defeat penalty: " + victim.getName() + " is gone.");
		}
		catch (e)
		{
			this.logError("Defeat penalty could not remove a brother: " + e);
		}
	}

	return result;
};
