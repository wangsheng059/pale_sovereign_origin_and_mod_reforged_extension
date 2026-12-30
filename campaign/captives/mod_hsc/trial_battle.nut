// 战斗开始前/后的统一处理：所有敌人士气自信，冠军拿红武
::HumanSlaveCapture.setupTrialBattle <- function( _postDeployment )
{
	if (this.Trial == null || this.Trial.Active != true) return;

	local entities = [];

	try { entities = ::Tactical.Entities.getAllHostilesAsArray(); } catch (e) { entities = []; }

	foreach (actor in entities)
	{
		if (actor == null) continue;

		try { actor.setMoraleState(::Const.MoraleState.Confident); } catch (e) {}

		local isTrialChampion = false;

		try { isTrialChampion = actor.getFlags().has("HSC_TrialChampion"); } catch (e) { isTrialChampion = false; }

		// 兜底：如果生成器没有调用 Callback，用名字匹配冠军定义
		if (!isTrialChampion)
		{
			local actorName = "";

			try { actorName = actor.getName(); } catch (e) { actorName = ""; }

			if (actorName.find("死斗冠军") != null || actorName.find("Trial Champion") != null)
			{
				foreach (def in this.Trial.EnemyDefs)
				{
					if (def == null || def.Champion != true) continue;

					local label = "";

					try { label = def.Item.m.HSC_BackgroundName; } catch (e) { label = ""; }
					if (label == "" || actorName.find(label) == null) continue;

					local background = "";

					try { background = def.Item.m.HSC_Background; } catch (e) { background = ""; }

					try
					{
						actor.getFlags().set("HSC_TrialChampion", true);
						actor.getFlags().set("HSC_TrialChampionBg", background);
					}
					catch (e)
					{
					}

					isTrialChampion = true;
					break;
				}
			}
		}

		if (isTrialChampion)
		{
			// 部署完成后才赋予 11 级属性/特技，避免被角色的 onInit 覆盖
			if (_postDeployment == true)
			{
				local background = "";

				try { background = actor.getFlags().get("HSC_TrialChampionBg"); } catch (e) { background = ""; }

				try { this.applyTrialChampion(actor, background); } catch (e) { this.logError("applyTrialChampion failed: " + e); }
			}

			try { this.equipTrialChampionWeapon(actor); } catch (e) {}
		}
		else if (this.safeHasSkill(actor, "racial.champion"))
		{
			try { this.equipTrialChampionWeapon(actor); } catch (e) {}
		}
	}

	// 部署完成后检查人数，不足 8 人则补足
	if (_postDeployment == true)
	{
		try { this.padTrialEnemies(); } catch (e) { this.logError("padTrialEnemies failed: " + e); }

		// 战斗真正开始后再移除参战俘虏，避免启动失败时损失物品
		if (this.Trial.ItemsRemoved != true)
		{
			local stash = null;

			try { stash = ::World.Assets.getStash(); } catch (e) { stash = null; }

			if (stash != null)
			{
				foreach (item in this.Trial.Items)
				{
					if (item == null) continue;

					try { stash.remove(item); } catch (e) {}
				}
			}

			this.Trial.ItemsRemoved = true;
		}
	}
};

// 若生成/部署时少人，直接在战场上补足到 8 名
::HumanSlaveCapture.padTrialEnemies <- function()
{
	if (this.Trial == null || this.Trial.Active != true) return;
	if (this.Trial.PadAttempts >= 3) return;

	local tacticalActive = false;

	try { tacticalActive = ::Tactical.isActive(); } catch (e) { tacticalActive = false; }

	if (!tacticalActive) return;

	this.Trial.PadAttempts++;

	local expected = this.Trial.EnemyDefs == null ? 0 : this.Trial.EnemyDefs.len();

	if (expected <= 0) return;

	local hostiles = [];

	try { hostiles = ::Tactical.Entities.getAllHostilesAsArray(); } catch (e) { hostiles = []; }

	local current = hostiles.len();

	if (current >= expected) return;

	local missing = expected - current;

	// 优先补未生成的定义；如果生成器没有回调，则按顺序补最后几个
	local queue = [];
	local anyFlag = false;

	foreach (def in this.Trial.EnemyDefs)
	{
		if (def != null && def.Spawned == true) anyFlag = true;
	}

	if (anyFlag)
	{
		foreach (def in this.Trial.EnemyDefs)
		{
			if (def != null && def.Spawned != true) queue.push(def);
		}
	}
	else
	{
		for (local i = expected - missing; i < expected; i++)
		{
			if (i >= 0) queue.push(this.Trial.EnemyDefs[i]);
		}
	}

	// 冠军优先，保证所有冠军都上场
	queue.sort(@(a, b) (b.Champion == true ? 1 : 0) - (a.Champion == true ? 1 : 0));

	local size = null;

	try { size = ::Tactical.getMapSize(); } catch (e) { size = null; }

	if (size == null) return;

	local enemySide = [];
	local anyTile = [];

	for (local x = 0; x < size.X; x++)
	{
		for (local y = 0; y < size.Y; y++)
		{
			local tile = null;

			try { tile = ::Tactical.getTileSquare(x, y); } catch (e) { tile = null; }

			if (tile == null) continue;
			if (!tile.IsEmpty) continue;
			if (tile.IsOccupiedByActor) continue;

			anyTile.push(tile);

			if (x >= size.X / 2) enemySide.push(tile);
		}
	}

	if (enemySide.len() > 0) anyTile = enemySide;

	local spawned = 0;

	foreach (def in queue)
	{
		if (spawned >= missing) break;
		if (def == null || def.Script == null || def.Script == "") continue;
		if (anyTile.len() == 0) break;

		local idx = ::Math.rand(0, anyTile.len() - 1);
		local tile = anyTile[idx];
		anyTile.remove(idx);

		local actor = null;

		try { actor = ::Tactical.spawnEntity(def.Script, tile.Coords); } catch (e) { actor = null; }

		if (actor == null) continue;

		try { actor.setFaction(::Const.Faction.Enemy); } catch (e) {}

		this.configureTrialEnemy(actor, def);

		spawned++;
	}

	this.log("Trial enemies padded: " + spawned + " (had " + current + ", expected " + expected + ").");

	// 如果第一次补足没成功（例如部署还没结束），稍后重试
	if (spawned < missing && this.Trial.PadAttempts < 3)
	{
		try
		{
			::Time.scheduleEvent(::TimeUnit.Real, 500, function ()
			{
				::HumanSlaveCapture.padTrialEnemies();
			});
		}
		catch (e)
		{
		}
	}
};

// 开始试炼：记录参战兄弟、加伤害统计、移除参战俘虏
::HumanSlaveCapture.beginTrial <- function( _participants, _items, _defs )
{
	this.Trial.Active = true;
	this.Trial.Participants = _participants;
	this.Trial.Items = _items;
	this.Trial.EnemyDefs = (_defs == null ? [] : _defs);
	this.Trial.ChampionData = {};
	this.Trial.Spawned = 0;
	this.Trial.Padded = false;
	this.Trial.PadAttempts = 0;

	// 提前为每个冠军背景准备好 11 级成长与特技（世界地图上做，避免战斗中建临时角色）
	foreach (def in this.Trial.EnemyDefs)
	{
		if (def == null || def.Champion != true) continue;

		local background = null;

		try { background = def.Item.m.HSC_Background; } catch (e) { background = null; }

		if (background == null) continue;

		local exists = false;

		try { exists = background in this.Trial.ChampionData; } catch (e) { exists = false; }

		if (exists) continue;

		try
		{
			this.Trial.ChampionData[background] <- this.buildChampionData(background);
		}
		catch (e)
		{
			this.logError("Could not prebuild champion data for '" + background + "': " + e);
		}
	}

	foreach (bro in _participants)
	{
		if (bro == null) continue;
		if (this.safeHasSkill(bro, "effects.hsc_trial_tracker")) continue;

		try
		{
			bro.getSkills().add(::new("scripts/skills/effects/hsc_trial_tracker_effect"));
		}
		catch (e)
		{
			this.logError("Could not add the trial tracker: " + e);
		}
	}

	local stash = null;

	try { stash = ::World.Assets.getStash(); } catch (e) { stash = null; }

	// 参战俘虏在战斗真正开始（部署完成）后再移除，避免战斗启动失败时白白损失
	this.Trial.ItemsRemoved = false;

	this.log("Trial started: " + _participants.len() + " brothers, " + _items.len() + " captives, " + this.Trial.EnemyDefs.len() + " enemies.");
};

// 试炼启动失败：只清理状态，不删除俘虏物品
::HumanSlaveCapture.abortTrial <- function()
{
    this.finishFoot();
	if (this.Trial == null) return;

	foreach (bro in this.Trial.Participants)
	{
		if (bro == null) continue;

		try { bro.getSkills().removeByID("effects.hsc_trial_tracker"); } catch (e) {}
	}

	this.Trial.Active = false;
	this.Trial.Participants = [];
	this.Trial.Items = [];
	this.Trial.EnemyDefs = [];
	this.Trial.ChampionData = {};
	this.Trial.Spawned = 0;
	this.Trial.PadAttempts = 0;
	this.Trial.Padded = false;
	this.Trial.ItemsRemoved = false;
	if ("FrontPaid" in this.Trial) this.Trial.FrontPaid = false;
	if ("FrontKills" in this.Trial) this.Trial.FrontKills = 0;
};

// 结束试炼：结算伤害最高者，清理状态
::HumanSlaveCapture.finishTrial <- function( _victory )
{
    if (this.Trial==null || !this.Trial.Active) return null;
    this.trialRecovery(_victory);
	if (this.Trial == null) return null;

	local winner = null;
	local best = -1.0;

	foreach (bro in this.Trial.Participants)
	{
		if (bro == null) continue;

		local damage = 0;
		local armorDamage = 0;
		local tracker = null;

		try { tracker = bro.getSkills().getSkillByID("effects.hsc_trial_tracker"); } catch (e) { tracker = null; }

		if (tracker != null)
		{
			damage = tracker.m.Damage;
			armorDamage = tracker.m.ArmorDamage;
		}

		local alive = true;

		try { alive = bro.isAlive(); } catch (e) { alive = true; }

		local score = damage + armorDamage * 0.5;

		if (alive && score > best)
		{
			best = score;
			winner = bro;
		}

		try { bro.getSkills().removeByID("effects.hsc_trial_tracker"); } catch (e) {}
	}

	if (_victory && winner != null)
	{
		try
		{
			if (!this.safeHasSkill(winner, "racial.champion"))
			{
				winner.getSkills().add(::new("scripts/skills/racial/champion_racial"));
				try { winner.getSkills().update(); } catch (e) {}
			}

			this.Trial.LastWinner = winner;

			this.log("Trial winner: " + winner.getName() + " (damage " + best + ")");
		}
		catch (e)
		{
			this.logError("Could not grant the trial blessing: " + e);
		}
	}

	// 无论胜负，参战俘虏都必须消失
	if (this.Trial.ItemsRemoved != true)
	{
		local stash = null;

		try { stash = ::World.Assets.getStash(); } catch (e) { stash = null; }

		if (stash != null)
		{
			foreach (item in this.Trial.Items)
			{
				if (item == null) continue;

				try { stash.remove(item); } catch (e) {}
			}
		}

		this.Trial.ItemsRemoved = true;
	}

	this.Trial.Active = false;
	this.Trial.Participants = [];
	this.Trial.Items = [];
	this.Trial.EnemyDefs = [];
	this.Trial.ChampionData = {};
	this.Trial.Spawned = 0;
	this.Trial.PadAttempts = 0;
	this.Trial.Padded = false;
	this.Trial.ItemsRemoved = false;
	if ("FrontPaid" in this.Trial) this.Trial.FrontPaid = false;
	if ("FrontKills" in this.Trial) this.Trial.FrontKills = 0;

	return winner;
};
