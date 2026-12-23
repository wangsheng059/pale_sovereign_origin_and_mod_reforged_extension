// Necromancer raised undead wrapper: Bound Skeleton Chief (rr_skeleton_chief)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_chief
this.bgp_undead_rr_skeleton_chief <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_chief", {
	m = {
		BGP_MinionName = "受缚骷髅首领"
	},
	function create()
	{
		this.rr_skeleton_chief.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_chief.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
