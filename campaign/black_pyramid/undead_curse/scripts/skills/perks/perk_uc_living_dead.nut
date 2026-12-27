// Базовое проклятие: даётся при заражении, но, как и вся ветка, спит до выбора формы —
// иначе брат без превращения получал бы бесплатный бафф. Полный иммунитет к морали — в hooks/morale.nut.
this.perk_uc_living_dead <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_living_dead";
		this.m.Name = ::Const.Perks.findById(this.m.ID).Name;
		this.m.Description = ::Const.Perks.findById(this.m.ID).Tooltip;
		this.m.Icon = ::Const.Perks.findById(this.m.ID).Icon;
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
		this.m.IsRefundable = false;
	}

	function onUpdate( _properties )
	{
		if (!::UndeadCurse.isDeathless(this.getContainer().getActor())) return;
		_properties.IsImmuneToPoison = true;
		_properties.IsImmuneToBleeding = true;
		_properties.IsAffectedByLosingHitpoints = false;
		_properties.IsAffectedByDyingAllies = false;
		_properties.IsAffectedByFleeingAllies = false;
	}
});
