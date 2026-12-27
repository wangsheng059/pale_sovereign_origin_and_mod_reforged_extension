this.perk_uc_dominion <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_dominion";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }
	function onAdded() { ::UndeadCurse.syncDominionSkills(this.getContainer().getActor()); }
	function onRemoved()
	{
		this.getContainer().removeByID("actives.uc_infect_corpse");
		this.getContainer().removeByID("actives.uc_necrosavant_bite");
	}
});
