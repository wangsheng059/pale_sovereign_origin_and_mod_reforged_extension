// Necromancer raised undead wrapper: Bound Ash Skeleton (rr_skeleton_ash)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_ash
this.bgp_undead_rr_skeleton_ash <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_ash", {
	m = {
		BGP_MinionName = "受缚灰烬骷髅"
	},
	function create()
	{
		this.rr_skeleton_ash.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_ash.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
