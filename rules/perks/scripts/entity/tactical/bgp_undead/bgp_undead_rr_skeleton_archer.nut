// Necromancer raised undead wrapper: Bound Skeleton Archer (rr_skeleton_archer)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_archer
this.bgp_undead_rr_skeleton_archer <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_archer", {
	m = {
		BGP_MinionName = "受缚骷髅弓箭手"
	},
	function create()
	{
		this.rr_skeleton_archer.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_archer.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
