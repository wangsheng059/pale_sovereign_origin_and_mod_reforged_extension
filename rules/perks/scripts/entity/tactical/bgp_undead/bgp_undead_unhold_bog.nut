// Resurrected undead beast wrapper: Undead Bog Unhold (inherits enemies/unhold_bog with allied-safe bgp_undead_unhold_agent).
this.bgp_undead_unhold_bog <- this.inherit("scripts/entity/tactical/enemies/unhold_bog", {
	m = {
		BGP_MinionName = "亡灵沼泽巨魔"
	},
	function create()
	{
		this.unhold_bog.create();
		::BGP.Necro.onMinionCreate(this);
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.unhold_bog.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Mirrored equipment spawned on resurrection is never added to battle loot.
	}
});
