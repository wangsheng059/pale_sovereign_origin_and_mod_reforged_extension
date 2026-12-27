this.perk_uc_consume_life <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_consume_life";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }
	function onAdded()
	{
		if (!this.getContainer().hasSkill("actives.uc_consume_life"))
			this.getContainer().add(::new("scripts/skills/actives/uc_consume_life_skill"));
	}
	function onRemoved() { this.getContainer().removeByID("actives.uc_consume_life"); }
});
