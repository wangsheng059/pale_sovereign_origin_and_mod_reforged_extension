// Resurrected undead beast wrapper: Undead Unhold (inherits enemies/unhold with allied-safe bgp_undead_unhold_agent).
this.bgp_undead_unhold <- this.inherit("scripts/entity/tactical/enemies/unhold", {
	m = {
		BGP_MinionName = "亡灵巨魔"
	},
	function create()
	{
		this.unhold.create();
		::BGP.Necro.onMinionCreate(this);
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.unhold.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Mirrored equipment spawned on resurrection is never added to battle loot.
	}
});
