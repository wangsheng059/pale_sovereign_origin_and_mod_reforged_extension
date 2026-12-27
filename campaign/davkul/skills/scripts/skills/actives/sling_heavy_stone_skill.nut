this.sling_heavy_stone_skill <- this.inherit("scripts/skills/actives/sling_stone_skill", {
	m = {
		AdditionAccuracyBonus = -10,
		ArmorDmgMult = 2.0,
		DamageRegularMin = 20,
		DamageRegularMax = 20
	},
	function create()
	{
		this.sling_stone_skill.create()
		this.m.ID = "actives.sling_heavy_stone";
		this.m.Name = "投掷重石";
		this.m.Description = "用投石索将一块沉重的石头掷向目标，破坏其护甲并使其茫然。命中时会损伤盾牌。致命一击时有很高几率将敌人砸得粉碎。";
		this.m.Icon = "skills/sling_heavy_stone.png";
		this.m.IconDisabled = "skills/sling_heavy_stone_sw.png";
		this.m.Overlay = "active_12";
		this.m.ProjectileTimeScale = 1.5;
		this.m.DirectDamageMult = 0.5;
		this.m.ActionPointCost = 6;
		this.m.MaxRange = 5;
		this.m.ChanceSmash = 75;
	}

	function getTooltip()
	{
		local p = this.getContainer().buildPropertiesForUse(this, null);
		local f = this.m.ArmorDmgMult;
		local damage_regular_min = this.Math.floor(p.DamageRegularMin * p.DamageRegularMult * p.DamageTotalMult * (this.m.IsRanged ? p.RangedDamageMult : p.MeleeDamageMult) * p.DamageTooltipMinMult);
		local damage_regular_max = this.Math.floor(p.DamageRegularMax * p.DamageRegularMult * p.DamageTotalMult * (this.m.IsRanged ? p.RangedDamageMult : p.MeleeDamageMult) * p.DamageTooltipMaxMult);
		local damage_direct_min = this.Math.floor(damage_regular_min * this.Math.minf(1.0, p.DamageDirectMult * (this.m.DirectDamageMult + p.DamageDirectAdd)));
		local damage_direct_max = this.Math.floor(damage_regular_max * this.Math.minf(1.0, p.DamageDirectMult * (this.m.DirectDamageMult + p.DamageDirectAdd)));
		local damage_armor_min = this.Math.floor(p.DamageRegularMin * f * p.DamageArmorMult * p.DamageTotalMult * (this.m.IsRanged ? p.RangedDamageMult : p.MeleeDamageMult) * p.DamageTooltipMinMult);
		local damage_armor_max = this.Math.floor(p.DamageRegularMax * f * p.DamageArmorMult * p.DamageTotalMult * (this.m.IsRanged ? p.RangedDamageMult : p.MeleeDamageMult) * p.DamageTooltipMaxMult);
		local shieldDamage = this.getContainer().getActor().getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand).getShieldDamage()
		local ret = this.getDefaultUtilityTooltip();
		local accBonus = this.m.AdditionalAccuracy + this.m.AdditionAccuracyBonus
		ret.push({
			id = 4,
			type = "text",
			icon = "ui/icons/regular_damage.png",
			text = "造成[color=" + this.Const.UI.Color.DamageValue + "]" + damage_regular_min + "[/color] - [color=" + this.Const.UI.Color.DamageValue + "]" + damage_regular_max + "[/color]点生命值伤害，其中[color=" + this.Const.UI.Color.DamageValue + "]0[/color] - [color=" + this.Const.UI.Color.DamageValue + "]" + damage_direct_max + "[/color]点可无视护甲"
		});

		if (damage_armor_max > 0)
		{
			ret.push({
				id = 5,
				type = "text",
				icon = "ui/icons/armor_damage.png",
				text = "造成[color=" + this.Const.UI.Color.DamageValue + "]" + damage_armor_min + "[/color] - [color=" + this.Const.UI.Color.DamageValue + "]" + damage_armor_max + "[/color]点护甲伤害"
			});
		}
		ret.push(
			{
				id = 6,
				type = "text",
				icon = "ui/icons/vision.png",
				text = "射程为[color=" + this.Const.UI.Color.PositiveValue + "]" + this.getMaxRange() + "[/color]格（平地），向下坡射击时更远"
			}
		);

		if (accBonus == 0)
		{
			ret.push({
				id = 7,
				type = "text",
				icon = "ui/icons/hitchance.png",
				text = "命中率[color=" + this.Const.UI.Color.NegativeValue + "]" + (-5 + this.m.AdditionalHitChance) + "%[/color]/每格距离"
			});
		}
		else if (accBonus > 0)
		{
			ret.push({
				id = 7,
				type = "text",
				icon = "ui/icons/hitchance.png",
				text = "命中率[color=" + this.Const.UI.Color.PositiveValue + "]+" + accBonus + "%[/color]，每格距离额外[color=" + this.Const.UI.Color.NegativeValue + "]" + (-5 + this.m.AdditionalHitChance) + "%[/color]"
			});
		}
		else
		{
			ret.push({
				id = 7,
				type = "text",
				icon = "ui/icons/hitchance.png",
				text = "命中率[color=" + this.Const.UI.Color.NegativeValue + "]" + accBonus + "%[/color]，每格距离额外[color=" + this.Const.UI.Color.NegativeValue + "]" + (-5 + this.m.AdditionalHitChance) + "%[/color]"
			});
		}

		ret.push({
			id = 7,
			type = "text",
			icon = "ui/icons/special.png",
			text = "有[color=" + this.Const.UI.Color.PositiveValue + "]100%[/color]几率在命中时使目标茫然"
		});
		ret.push({
			id = 7,
			type = "text",
			icon = "ui/icons/shield_damage.png",
			text = "造成[color=" + this.Const.UI.Color.DamageValue + "]" + shieldDamage + "[/color]点盾牌伤害"
		});

		
		if (this.Tactical.isActive() && this.getContainer().getActor().getTile().hasZoneOfControlOtherThan(this.getContainer().getActor().getAlliedFactions()))
		{
			ret.push({
				id = 9,
				type = "text",
				icon = "ui/tooltips/warning.png",
				text = "[color=" + this.Const.UI.Color.NegativeValue + "]无法使用，因为该角色正处于近战之中[/color]"
			});
		}

		return ret;
	}


	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (_skill == this)
		{
			_properties.RangedSkill += this.m.AdditionalAccuracy + this.m.AdditionAccuracyBonus;
			_properties.HitChanceAdditionalWithEachTile += -5 + this.m.AdditionalHitChance;
			_properties.DamageArmorMult *= this.m.ArmorDmgMult;
			_properties.DamageRegularMin += this.m.DamageRegularMin;
			_properties.DamageRegularMax += this.m.DamageRegularMax;
		}
	}

	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (_skill == this && _targetEntity.isAlive() && !_targetEntity.isDying())
		{
			local targetTile = _targetEntity.getTile();
			local user = this.getContainer().getActor();

			_targetEntity.getSkills().add(this.new("scripts/skills/effects/dazed_effect"));

			if (!user.isHiddenToPlayer() && targetTile.IsVisibleForPlayer)
			{
				this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(user) + "的一击使" + this.Const.UI.getColorizedEntityName(_targetEntity) + "陷入茫然");
			}
		}
	}
	function onShieldHit( _info )
	{
		local shield = _info.Shield;
		local user = _info.User;
		local targetEntity = _info.TargetEntity;
		local damage = user.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand).getShieldDamage();

		if (_info.Skill.m.SoundOnHitShield.len() != 0)
		{
			this.Sound.play(_info.Skill.m.SoundOnHitShield[this.Math.rand(0, _info.Skill.m.SoundOnHitShield.len() - 1)], this.Const.Sound.Volume.Skill * this.m.SoundVolume, user.getPos());
		}

		shield.applyShieldDamage(damage, _info.Skill.m.SoundOnHitShield.len() == 0);

		if (shield.getCondition() == 0)
		{
			if (!user.isHiddenToPlayer())
			{
				this.Tactical.EventLog.logEx(this.Const.UI.getColorizedEntityName(user) + "摧毁了" + this.Const.UI.getColorizedEntityName(targetEntity) + "的盾牌");
			}
		}
		else
		{
			if (!user.isHiddenToPlayer())
			{
				this.Tactical.EventLog.logEx(this.Const.UI.getColorizedEntityName(user) + "击中了" + this.Const.UI.getColorizedEntityName(targetEntity) + "的盾牌，造成1点伤害");
			}

			if (!this.Tactical.getNavigator().isTravelling(targetEntity))
			{
				this.Tactical.getShaker().shake(targetEntity, user.getTile(), 2, this.Const.Combat.ShakeEffectSplitShieldColor, this.Const.Combat.ShakeEffectSplitShieldHighlight, this.Const.Combat.ShakeEffectSplitShieldFactor, 1.0, [
					"shield_icon"
				], 1.0);
			}
		}

		_info.TargetEntity.getItems().onShieldHit(_info.User, this);
	}
});

