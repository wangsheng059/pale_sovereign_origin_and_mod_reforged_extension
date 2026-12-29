this.unleash_direwolf <- this.inherit("scripts/skills/skill", {
	m = {
		Item = null,
		Sounds0 = [
			"sounds/enemies/wolf_death_00.wav",
			"sounds/enemies/wolf_death_01.wav",
			"sounds/enemies/wolf_death_02.wav",
			"sounds/enemies/wolf_death_03.wav",
			"sounds/enemies/wolf_death_04.wav",
			"sounds/enemies/wolf_death_05.wav"
		],
		Sounds1 = [
			"sounds/enemies/wolf_flee_00.wav",
			"sounds/enemies/wolf_flee_01.wav",
			"sounds/enemies/wolf_flee_02.wav"
		],
		Sounds2 = [
			"sounds/enemies/wolf_hurt_00.wav",
			"sounds/enemies/wolf_hurt_01.wav",
			"sounds/enemies/wolf_hurt_02.wav",
			"sounds/enemies/wolf_hurt_03.wav"
		],
		Sounds3 = [
			"sounds/enemies/wolf_idle_00.wav",
			"sounds/enemies/wolf_idle_01.wav",
			"sounds/enemies/wolf_idle_02.wav",
			"sounds/enemies/wolf_idle_03.wav",
			"sounds/enemies/wolf_idle_04.wav",
			"sounds/enemies/wolf_idle_06.wav",
			"sounds/enemies/wolf_idle_07.wav",
			"sounds/enemies/wolf_idle_08.wav",
			"sounds/enemies/wolf_idle_09.wav"
		]
	},
	function setItem( _i )
	{
		this.m.Item = this.WeakTableRef(_i);
	}

	function create()
	{
		this.m.ID = "actives.unleash_direwolf";
		this.m.Name = "释放冰原狼";
		this.m.Description = "释放你的冰原狼让它投入战斗，伴随一阵充满威胁的低吼。需要一个相邻的空旷地格。";
		this.m.Icon = "skills/active_unleash_direwolf.png";
		this.m.IconDisabled = "skills/active_unleash_direwolf_sw.png";
		this.m.Overlay = "active_unleash_direwolf";
		this.m.SoundOnUse = [
			"sounds/enemies/wolf_idle_00.wav",
			"sounds/enemies/wolf_idle_01.wav",
			"sounds/enemies/wolf_idle_02.wav",
			"sounds/enemies/wolf_idle_03.wav",
			"sounds/enemies/wolf_idle_04.wav",
			"sounds/enemies/wolf_idle_06.wav",
			"sounds/enemies/wolf_idle_07.wav",
			"sounds/enemies/wolf_idle_08.wav",
			"sounds/enemies/wolf_idle_09.wav"
		];
		this.m.SoundVolume = 1.5;
		this.m.Type = this.Const.SkillType.Active;
		this.m.Order = this.Const.SkillOrder.NonTargeted + 5;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsTargetingActor = false;
		this.m.ActionPointCost = 3;
		this.m.FatigueCost = 15;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
	}

	function addResources()
	{
		this.skill.addResources();

		foreach( r in this.m.Sounds0 )
		{
			this.Tactical.addResource(r);
		}

		foreach( r in this.m.Sounds1 )
		{
			this.Tactical.addResource(r);
		}

		foreach( r in this.m.Sounds2 )
		{
			this.Tactical.addResource(r);
		}

		foreach( r in this.m.Sounds3 )
		{
			this.Tactical.addResource(r);
		}
	}

	function getTooltip()
	{
		local ret = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 3,
				type = "text",
				text = this.getCostString()
			},
			{
				id = 4,
				type = "text",
				icon = "ui/icons/special.png",
				text = "胁迫驯狼使及冰原狼以外的所有单位心生恐惧，友军也会受到影响，但程度较轻"
			}
		];
		return ret;
	}

	function isUsable()
    {
        if ("NorthMod" in ::getroottable() && "inFoot" in ::NorthMod && ::NorthMod.inFoot(this.getContainer().getActor())) return false;
		if (this.m.Item.isUnleashed() || !this.skill.isUsable())
		{
			return false;
		}

		return true;
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		local actor = this.getContainer().getActor();
		return this.skill.onVerifyTarget(_originTile, _targetTile) && _targetTile.IsEmpty;
	}

	function onUpdate( _properties )
	{
		this.m.IsHidden = this.m.Item.isUnleashed();
	}

	function onUse( _user, _targetTile )
	{
		local entity = this.Tactical.spawnEntity(this.m.Item.getScript(), _targetTile.Coords.X, _targetTile.Coords.Y);
		entity.setFaction(this.Const.Faction.Player);
		entity.setAIAgent(this.new("scripts/ai/tactical/player_agent"));
		entity.getAIAgent().setActor(entity);
		entity.setItem(this.m.Item);
		try { entity.ensureSkills(); } catch (e) { this.logInfo("[NEX] 冰原狼技能初始化失败：" + e); }
		entity.setName(this.m.Item.getName());
		entity.m.Skills.add(this.new("scripts/skills/actives/wolfpack_tactics"));
		this.m.Item.setEntity(entity);

		if (this.getContainer().hasSkill("background.houndmaster"))
		{
			entity.setMoraleState(this.Const.MoraleState.Confident);
		}

		if (!this.World.getTime().IsDaytime)
		{
			entity.getSkills().add(this.new("scripts/skills/special/night_effect"));
		}

		this.m.IsHidden = true;

		// Use wolf tile
		local tag = {
			User = _user,
			SourceTile = entity.getTile(),
			Spawned = entity
		};
		this.Time.scheduleEvent(this.TimeUnit.Virtual, 1000, this.onDelayedEffect, tag);

		// Update user state
		local actor = this.getContainer().getActor();
		actor.getSkills().update();
		return true;
	}

	function onDelayedEffect( _tag )
	{
		local center = _tag.SourceTile;
		local actors = this.Tactical.Entities.getAllInstances();

		foreach (i in actors)
		{
			foreach (a in i)
			{
				if (a == null || !a.isAlive()) continue;
				if (a.getID() == _tag.User.getID()) continue; // skip user
				if (_tag.Spawned != null && a.getID() == _tag.Spawned.getID()) continue; // skip wolf

				// Near-strong diff
				local dist = a.getTile().getDistanceTo(center);
				local baseDiff = this.Math.max(1, 10 - this.Math.pow(dist, this.Const.Morale.EnemyKilledDistancePow));

				// Allies: half
				if (a.getFaction() == _tag.User.getFaction() || a.isAlliedWith(_tag.User))
				{
					local allyDiff = this.Math.max(1, this.Math.floor(baseDiff * 0.5));
					a.checkMorale(-1, allyDiff, this.Const.MoraleCheckType.MentalAttack);
				}
				else
				{
					// Enemies: full
					a.checkMorale(-1, baseDiff, this.Const.MoraleCheckType.MentalAttack);
				}
			}
		}
	}

});
