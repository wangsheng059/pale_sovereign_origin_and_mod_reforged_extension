this.perk_bgp_sword_saint <- ::inherit("scripts/skills/skill", {
	m = {
		LowMoraleDamageMult = 1.12,
		FearRadius = 2,
		FearDifficulty = -6
	},
	function create()
	{
		this.m.ID = "perk.bgp_sword_saint";
		this.m.Name = ::BGP.PerkNames.SwordSaint;
		this.m.Description = ::BGP.PerkDescriptions.SwordSaint;
		this.m.Icon = "ui/perks/perk_bgp_sword_saint.png";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
	}

	function isWieldingSword()
	{
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (actor == null || ::MSU.isNull(actor) || ::MSU.isEqual(actor, ::MSU.getDummyPlayer()))
			return false;
		local w = actor.getMainhandItem();
		if (w == null)
			return false;
		try { return w.isWeaponType(::Const.Items.WeaponType.Sword); } catch (eW) { return false; }
	}

	function isHidden()
	{
		return !this.isWieldingSword();
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		if (this.isWieldingSword())
		{
			ret.push({ id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "剑类近战攻击忽略 50% 盾牌近战防御和 25% 盾墙额外防御" });
			ret.push({ id = 11, type = "text", icon = "ui/icons/regular_damage.png", text = "对动摇及以下士气目标造成的总伤害 " + ::MSU.Text.colorPositive("+12%") });
		}
		return ret;
	}

	// 盾牌提供的近战防御：无视；盾墙额外的那份按一半算（即再补回一半）
	function getShieldCompensation( _target )
	{
		try
		{
			local shield = _target.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
			if (shield == null || !shield.isItemType(::Const.Items.ItemType.Shield))
				return 0;

			local def = shield.getMeleeDefense();
			if (def <= 0)
				return 0;

			local ret = ::Math.floor(def * 0.5);
			if (_target.getSkills().hasSkill("effects.shieldwall"))
				ret += ::Math.floor(def * 0.25);
			return ret;
		}
		catch (e)
		{
			return 0;
		}
	}

	function isLowMorale( _target )
	{
		try
		{
			local state = _target.getMoraleState();
			return state != ::Const.MoraleState.Ignore && state <= ::Const.MoraleState.Wavering;
		}
		catch (e)
		{
			return false;
		}
	}

	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (_targetEntity == null || _skill == null || !_skill.isAttack())
			return;

		if (!_skill.isRanged() && ::BGP.isSwordSkill(_skill))
			_properties.MeleeSkill += this.getShieldCompensation(_targetEntity);

		if (this.isLowMorale(_targetEntity))
			_properties.DamageTotalMult *= this.m.LowMoraleDamageMult;
	}

	function onTargetKilled( _targetEntity, _skill )
	{
		if (_targetEntity == null || _targetEntity.isAlliedWith(this.getContainer().getActor()))
			return;
		this.spreadFear();
	}

	function spreadFear()
	{
		local actor = this.getContainer().getActor();
		if (!::BGP.isValid(actor))
			return;

		foreach (a in ::BGP.getAllActors())
		{
			if (!::BGP.isValid(a) || a.isAlliedWith(actor))
				continue;
			if (::BGP.distance(a, actor) > this.m.FearRadius)
				continue;
			try
			{
				if (a.getMoraleState() == ::Const.MoraleState.Ignore || a.getMoraleState() == ::Const.MoraleState.Fleeing)
					continue;
				a.checkMorale(-1, this.m.FearDifficulty);
			}
			catch (e)
			{
			}
		}
	}

});
