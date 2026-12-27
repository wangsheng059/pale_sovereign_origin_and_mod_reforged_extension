// Resurrected undead beast wrapper: Undead Armored Unhold (replaces unhold_slave_agent with allied-safe bgp_undead_unhold_agent).
this.bgp_undead_unhold_armored <- this.inherit("scripts/entity/tactical/enemies/unhold_armored", {
	m = {
		BGP_MinionName = "亡灵披甲巨魔"
	},
	function create()
	{
		this.unhold_armored.create();
		::BGP.Necro.onMinionCreate(this);
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.unhold_armored.onInit();
		// The inherited barbarian thrall checks this latch before defecting to
		// Beasts on an unwhipped turn. Reanimated and bound pets have no master.
		this.m.HasTurned = true;
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Mirrored equipment spawned on resurrection is never added to battle loot.
	}
});
