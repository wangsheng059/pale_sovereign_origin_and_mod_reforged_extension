this.wolf_howling <- this.inherit("scripts/skills/skill", {
	m = {
		IsSpent = false
	},
	function create()
	{
		this.m.ID = "actives.wolf_howling";
		this.m.Name = "狼嚎";
		this.m.Description = "一声凄厉的狼嚎回荡四野，令闻者惊心动魄。夜幕之下更显骇人。";
		this.m.Icon = "skills/active_wolf_howling.png";
		this.m.IconDisabled = "skills/active_wolf_howling_sw.png";
		this.m.Overlay = "active_wolf_howling";
		this.m.SoundOnUse = [
			"sounds/combat/wolf_howling_01.wav"
		];
		this.m.Type = this.Const.SkillType.Active;
		this.m.Order = this.Const.SkillOrder.OffensiveTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = false;
		this.m.IsStacking = false;
		this.m.IsAttack = true;
		this.m.IsVisibleTileNeeded = false;
		this.m.ActionPointCost = 3;
		this.m.FatigueCost = 15;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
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
				text = "胁迫自身及驯狼使以外的所有单位心生恐惧，友军也会受到影响，但程度较轻"
			},
			{
				id = 5,
				type = "text",
				icon = "ui/icons/special.png",
				text = "唤醒所有陷入沉睡或受到魅惑的单位，距离越近越容易成功"
			},
			{
				id = 6,
				type = "text",
				icon = "ui/icons/morale.png",
				text = "自身及驯狼使的士气获得提升"
			}
		];

		if (this.getContainer().getActor().getItems().getItemAtBagSlot(0) != null)
		{
			ret.push({
				id = 4,
				type = "text",
				icon = "ui/tooltips/warning.png",
				text = "冰原狼的嘴里叼著东西"
			});
		}
		if (this.m.IsSpent)
		{
			ret.push({
				id = 7,
				type = "hint",
				icon = "ui/tooltips/warning.png",
				text = "嚎叫声正在战场上回荡"
			});
		}

		return ret;
	}

	function isUsable()
	{
		return this.skill.isUsable() && !this.m.IsSpent && this.getContainer().getActor().getItems().getItemAtBagSlot(0) == null;
	}

	function onTurnStart()
	{
		this.m.IsSpent = false;
	}

	function onUse( _user, _targetTile )
	{
		if (!_user.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer)
		{
			this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(_user) + " 使用狼嚎");
		}

		local tag = {
			User = _user
		};
		this.Time.scheduleEvent(this.TimeUnit.Virtual, 1000, this.onDelayedEffect, tag);
		this.m.IsSpent = true;
		return true;
	}

	function onDelayedEffect( _tag )
	{
		local user = _tag.User;
		if (user == null || !user.isAlive()) return;

		// self morale up
		local ms = user.getMoraleState();
		if (ms < this.Const.MoraleState.Confident)
		{
			user.setMoraleState(ms + 1);
		}

		local mytile = user.getTile();
		local actors = this.Tactical.Entities.getAllInstances();
		local isNight = !this.World.getTime().IsDaytime;

		// level check
		local doubleCheck = false;
		if (user.m.Item.m.Level == 2)
		{
			doubleCheck = true;
		}

		foreach (i in actors)
		{
			foreach (a in i)
			{
				if (a == null || !a.isAlive()) continue;
				if (a.getID() == user.getID()) continue;

				// distance factor
				local dist = a.getTile().getDistanceTo(mytile);
				local diffBase = this.Math.max(1, 10 - this.Math.pow(dist, this.Const.Morale.EnemyKilledDistancePow));

				// night bonus
				if (isNight) diffBase = diffBase * 2;

				// dispel check
				if (a.getSkills().hasSkill("effects.sleeping") || a.getSkills().hasSkill("effects.charmed"))
				{
					local dispelChance = this.Math.min(100, diffBase * 10);
					if (this.Math.rand(1, 100) <= dispelChance)
					{
						a.getSkills().removeByID("effects.sleeping");
						a.getSkills().removeByID("effects.charmed");
					}
				}

				local isWolfmaster = a.getSkills().hasSkill("trait.wolfmaster");

				if (isWolfmaster)
				{
					local ms2 = a.getMoraleState();
					if (ms2 < this.Const.MoraleState.Confident)
					{
						a.setMoraleState(ms2 + 1);
					}
					continue;
				}

				// morale checks
				if (a.getFaction() == user.getFaction() || a.isAlliedWith(user))
				{
					local allyDiff = this.Math.max(1, this.Math.floor(diffBase * 0.5));
					a.checkMorale(-1, allyDiff, this.Const.MoraleCheckType.MentalAttack);
				}
				else
				{
					a.checkMorale(-1, diffBase, this.Const.MoraleCheckType.MentalAttack);
					if (doubleCheck)
					{
						a.checkMorale(-1, diffBase, this.Const.MoraleCheckType.MentalAttack);
					}
				}
			}
		}
	}
});
