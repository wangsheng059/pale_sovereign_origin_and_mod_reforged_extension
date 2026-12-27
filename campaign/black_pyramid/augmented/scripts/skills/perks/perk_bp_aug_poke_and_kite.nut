this.perk_bp_aug_poke_and_kite <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bp_aug.poke_and_kite";
		this.m.Name = "刺击游走";
		this.m.Description = "利用你的主动优势造成更高伤害。\n\n获得相当于当前主动值[color=" + ::Const.UI.Color.PositiveValue
            + "]8%[/color]的额外最低与最高伤害，最高加成+15。\n\n加成根据战斗中的当前主动值动态计算，因此随着疲劳累积、主动值下降，加成也会降低。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_562.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_562_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	// Live damage bonus: 8% of current Initiative, capped at +15. Returns 0
	// if the actor isn't wired up yet (defensive for early lifecycle hooks).
	function getBonus()
	{
		local container = this.getContainer();
		if (container == null) return 0;
		local actor = container.getActor();
		if (actor == null || ::MSU.isNull(actor)) return 0;
		local init = actor.getInitiative();
		return ::Math.min(15, ::Math.floor(init * 0.08));
	}

	function onUpdate( _properties )
	{
		local bonus = this.getBonus();
		_properties.DamageRegularMin += bonus;
		_properties.DamageRegularMax += bonus;
	}

	// ----- Under-portrait status indicator --------------------------------
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.poke_and_kite_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_poke_and_kite_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.poke_and_kite_active"))
		{
			container.removeByID("effects.bp_aug.poke_and_kite_active");
		}
	}
});
