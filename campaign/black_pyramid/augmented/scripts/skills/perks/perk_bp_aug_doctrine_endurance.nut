this.perk_bp_aug_doctrine_endurance <- this.inherit("scripts/skills/skill", {
	m = {
		BonusCap = 90
	},
	function create()
	{
		this.m.ID = "perk.bp_aug.doctrine_endurance";
		this.m.Name = "坚忍教义";
		this.m.Description = "信念是抵御痛苦的良药。额外获得相当于当前决心[color=" + ::Const.UI.Color.PositiveValue
			+ "]12%[/color]的减伤，同时降低生命值与护甲所受伤害。\n\n并且免疫击晕。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_563.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_563_sw.png";
		// v1.6.5 — plain Perk only. Previously this was
		// `Perk | StatusEffect`, which made the engine render the perk
		// itself as an under-portrait status icon ON TOP OF the dedicated
		// effects.bp_aug.doctrine_endurance_active icon (attached in
		// onAdded) — two icons for one effect. The under-portrait indicator
		// is owned solely by that effect (Overlay + IconMini), exactly like
		// monk_training/monk_stance and every other perk in this branch.
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	function getBonus()
	{
		local resolve = this.getContainer().getActor().getBravery();
		return ::Math.min(this.m.BonusCap, ::Math.floor(resolve * 0.12));
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();

		tooltip.push({
			id = 10,
			type = "text",
			icon = "ui/icons/special.png",
			text = "承受全部生命值与护甲伤害的[color=" + ::Const.UI.Color.PositiveValue + "]" + (100 - this.getBonus())
				+ "%[/color]"
		});

		tooltip.push({
			id = 11,
			type = "text",
			icon = "ui/icons/special.png",
			text = "免疫[color=" + ::Const.UI.Color.PositiveValue + "]击晕[/color]"
		});

		return tooltip;
	}

	function onUpdate( _properties )
	{
		_properties.IsImmuneToStun = true;

		local bonus = this.getBonus();
		_properties.DamageReceivedArmorMult   *= 1.0 - bonus * 0.01;
		_properties.DamageReceivedRegularMult *= 1.0 - bonus * 0.01;
	}

	// ----- Under-portrait status indicator --------------------------------
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.doctrine_endurance_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_doctrine_endurance_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.doctrine_endurance_active"))
		{
			container.removeByID("effects.bp_aug.doctrine_endurance_active");
		}
	}
});
