// Resurrected undead beast wrapper: Undead Frost Unhold (inherits enemies/unhold_frost with allied-safe bgp_undead_unhold_agent).
this.bgp_undead_unhold_frost <- this.inherit("scripts/entity/tactical/enemies/unhold_frost", {
	m = {
		BGP_MinionName = "亡灵冰霜巨魔"
	},
	function create()
	{
		this.unhold_frost.create();
		::BGP.Necro.onMinionCreate(this);
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.unhold_frost.onInit();
		::BGP.Necro.onMinionInit(this);
	}

	function onBeforeCombatResult()
	{
		// Mirrored equipment spawned on resurrection is never added to battle loot.
	}
});
