this.perk_uc_necrotic_resonance <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_necrotic_resonance";
		this.uc_perk_stub.create();
	}
});
