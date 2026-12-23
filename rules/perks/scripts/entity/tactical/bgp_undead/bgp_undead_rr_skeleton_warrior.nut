// Necromancer raised undead wrapper: Bound Skeleton Warrior (rr_skeleton_warrior)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_warrior
this.bgp_undead_rr_skeleton_warrior <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_warrior", {
	m = {
		BGP_MinionName = "受缚骷髅战士"
	},
	function create()
	{
		this.rr_skeleton_warrior.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_warrior.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
