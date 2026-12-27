this.perk_bp_aug_ahead_of_the_curve <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bp_aug.ahead_of_the_curve";
		this.m.Name = "先发制人";
		this.m.Description = "有时，取胜的最佳方式就是先发制人。\n\n获得相当于当前主动值[color=" + ::Const.UI.Color.PositiveValue
            + "]10%[/color]的额外近战技能和远程技能，两项加成各自最高为+20。\n\n加成根据战斗中的当前主动值动态计算，因此随着疲劳累积、主动值下降，加成也会降低。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_561.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_561_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	// Live skill bonus: 10% of current Initiative, capped at +20. Returns 0
	// if the actor isn't wired up yet (defensive for early lifecycle hooks).
	function getBonus()
	{
		local container = this.getContainer();
		if (container == null) return 0;
		local actor = container.getActor();
		if (actor == null || ::MSU.isNull(actor)) return 0;
		local init = actor.getInitiative();
		return ::Math.min(20, ::Math.floor(init * 0.10));
	}

	function onUpdate( _properties )
	{
		local bonus = this.getBonus();
		_properties.MeleeSkill += bonus;
		_properties.RangedSkill += bonus;
	}

	// ----- Under-portrait status indicator --------------------------------
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.ahead_of_the_curve_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_ahead_of_the_curve_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.ahead_of_the_curve_active"))
		{
			container.removeByID("effects.bp_aug.ahead_of_the_curve_active");
		}
	}
});
