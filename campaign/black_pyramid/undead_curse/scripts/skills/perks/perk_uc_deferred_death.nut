this.perk_uc_deferred_death <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_deferred_death";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }
	// Логика — в хуке смерти (hooks/actor.nut): живой брат рядом не умирает, пока его не перевязали.
});
