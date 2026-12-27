// Дитя Ночи — перк стихии некросаванта: ночью +10% урона; без брони Кровавый полёт на 1 клетку дальше (днём и ночью)
// (дальность считает сам навык полёта).
this.perk_uc_child_of_night <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_child_of_night";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }

	function isActiveHere()
	{
		local actor = this.getContainer().getActor();
		return actor.getFlags().has(::UndeadCurse.Const.FlagForm) && actor.getFlags().get(::UndeadCurse.Const.FlagForm) == "uc_form_necrosavant_effect"
			&& this.getContainer().hasSkill("special.night");
	}

	function onUpdate( _properties )
	{
		if (this.isActiveHere()) _properties.DamageTotalMult *= ::UndeadCurse.Const.Necrosavant.NightDamageMult;
	}
});
