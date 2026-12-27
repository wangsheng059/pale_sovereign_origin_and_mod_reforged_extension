// Removed perk, kept only so that old saves load (see uc_removed_perk.nut).
this.perk_uc_open_vein <- this.inherit("scripts/skills/perks/uc_removed_perk", {
	m = {},
	function create()
	{
		this.uc_removed_perk.create();
		this.m.ID = "perk.uc_open_vein";
	}
});
