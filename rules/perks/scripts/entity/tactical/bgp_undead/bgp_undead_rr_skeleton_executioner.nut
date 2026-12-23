// Necromancer raised undead wrapper: Bound Skeleton Executioner (rr_skeleton_executioner)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_executioner
this.bgp_undead_rr_skeleton_executioner <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_executioner", {
	m = {
		BGP_MinionName = "受缚骷髅刽子手"
	},
	function create()
	{
		this.rr_skeleton_executioner.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_executioner.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
