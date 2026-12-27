this.perk_uc_rot_restraint <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_rot_restraint";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }
	// Флаг для других навыков нежити: своих не трогать.
});
