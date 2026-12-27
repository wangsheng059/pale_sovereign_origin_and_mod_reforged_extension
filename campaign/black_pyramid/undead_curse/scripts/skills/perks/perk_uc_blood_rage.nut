// Removed perk, kept only so that old saves load (see uc_removed_perk.nut).
this.perk_uc_blood_rage <- this.inherit("scripts/skills/perks/uc_removed_perk", {
	m = {},
	function create()
	{
		this.uc_removed_perk.create();
		this.m.ID = "perk.uc_blood_rage";
	}
});
