this.perk_uc_wave_of_terror <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_wave_of_terror";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }
	function onAdded()
	{
		if (!this.getContainer().hasSkill("actives.uc_wave_of_terror"))
			this.getContainer().add(::new("scripts/skills/actives/uc_wave_of_terror_skill"));
	}
	function onRemoved() { this.getContainer().removeByID("actives.uc_wave_of_terror"); }
});
