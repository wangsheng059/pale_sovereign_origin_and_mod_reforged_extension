// Necromancer raised undead wrapper: Bound Decrepit Skeleton (rr_skeleton_ancient)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_ancient
this.bgp_undead_rr_skeleton_ancient <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_ancient", {
	m = {
		BGP_MinionName = "受缚衰朽骷髅"
	},
	function create()
	{
		this.rr_skeleton_ancient.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_ancient.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
