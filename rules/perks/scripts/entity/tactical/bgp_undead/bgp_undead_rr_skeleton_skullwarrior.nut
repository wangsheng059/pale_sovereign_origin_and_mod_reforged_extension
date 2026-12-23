// Necromancer raised undead wrapper: Bound Skull Warrior (rr_skeleton_skullwarrior)
// Parent: scripts/entity/tactical/enemies/rr_skeleton_skullwarrior
this.bgp_undead_rr_skeleton_skullwarrior <- this.inherit("scripts/entity/tactical/enemies/rr_skeleton_skullwarrior", {
	m = {
		BGP_MinionName = "受缚骸骨骷髅战士"
	},
	function create()
	{
		this.rr_skeleton_skullwarrior.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rr_skeleton_skullwarrior.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Do not drop resurrected equipment as loot.
	}
});
