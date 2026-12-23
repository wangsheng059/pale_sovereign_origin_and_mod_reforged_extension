// Necromancer raised undead wrapper: Bound Skeleton Berserker (rr_skeleton_berserker)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_berserker
this.bgp_undead_rr_skeleton_berserker <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_berserker", {
	m = {
		BGP_MinionName = "受缚骷髅狂战士"
	},
	function create()
	{
		this.rr_skeleton_berserker.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_berserker.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
