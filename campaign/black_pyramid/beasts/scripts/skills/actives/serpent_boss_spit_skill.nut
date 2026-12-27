this.serpent_boss_spit_skill <- this.inherit("scripts/skills/skill", {
	m = {
		SpitsThisTurn = 0,
		MaxSpitsPerTurn = 2
	},
	function create()
	{
		this.m.ID = "actives.serpent_boss_spit";
		this.m.Name = "眼镜蛇突袭";
		this.m.Description = "大蛇发起的迅猛远程攻击。占据高处能带来优势。";
		this.m.KilledString = "被毒液喷死";
		// 6) иконка как у ванильного укуса змеи
		this.m.Icon = "skills/active_196.png";
		this.m.IconDisabled = "skills/active_196.png";
		this.m.Overlay = "active_196";
		this.m.SoundOnUse = [
			"sounds/enemies/dlc6/snake_attack_01.wav",
			"sounds/enemies/dlc6/snake_attack_02.wav",
			"sounds/enemies/dlc6/snake_attack_03.wav",
			"sounds/enemies/dlc6/snake_attack_04.wav"
		];
		this.m.SoundOnHit = [
			"sounds/enemies/dlc6/snake_attack_hit_01.wav",
			"sounds/enemies/dlc6/snake_attack_hit_02.wav",
			"sounds/enemies/dlc6/snake_attack_hit_03.wav",
			"sounds/enemies/dlc6/snake_attack_hit_04.wav"
		];
		this.m.SoundOnHitDelay = 0;
		this.m.Type = this.Const.SkillType.Active;
		this.m.Order = this.Const.SkillOrder.OffensiveTargeted;
		this.m.Delay = 600;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsStacking = false;
		this.m.IsAttack = true;
		this.m.IsRanged = true;
		this.m.IsIgnoredAsAOO = true;
		this.m.IsShowingProjectile = false;
		this.m.IsDoingForwardMove = false;
		this.m.InjuriesOnBody = this.Const.Injury.PiercingBody;
		this.m.InjuriesOnHead = this.Const.Injury.PiercingHead;
		this.m.ActionPointCost = 4;
		this.m.FatigueCost = 15;
		this.m.MinRange = 1;
		this.m.MaxRange = 2;
		this.m.MaxLevelDifference = 3;
		this.m.ChanceSmash = 0;
	}

	function onUpdate( _properties )
	{
		// 3) поднимаем DirectDamageMult до 0.4 — больше прямого урона
		this.m.DirectDamageMult = 0.4;
		_properties.DamageRegularMin += 30;
		_properties.DamageRegularMax += 50;
		_properties.DamageArmorMult *= 0.5;
		// 4) используем MeleeSkill как точность — у змеи RangedSkill = 0
		_properties.RangedSkill = _properties.MeleeSkill;
	}

	function isUsable()
	{
		if (this.m.SpitsThisTurn >= this.m.MaxSpitsPerTurn) return false;
		return this.skill.isUsable();
	}

	function onTurnStart()
	{
		this.m.SpitsThisTurn = 0;
	}

	function onVerifyTarget( _userTile, _targetTile )
	{
		return this.skill.onVerifyTarget(_userTile, _targetTile);
	}

	function onUse( _user, _targetTile )
	{
		this.m.SpitsThisTurn++;
		this.attackEntity(_user, _targetTile.getEntity());
		return true;
	}

	function onTargetHit( _user, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (!_targetEntity.isAlive() || _targetEntity.isDying())
		{
			return;
		}

		if (_damageInflictedHitpoints >= 5 && _targetEntity.getFlags().has("human"))
		{
			local poison = _targetEntity.getSkills().getSkillByID("effects.spider_poison");

			if (poison == null)
			{
				_targetEntity.getSkills().add(this.new("scripts/skills/effects/spider_poison_effect"));
			}
			else
			{
				poison.resetTime();
			}
		}
	}

});
