// =============================================================================
//  rr_crossbow_agent — Brigand Crossbowman.
//  Vanilla bandit_ranged_agent, but with ai_rr_reload instead of ai_reload
//  (see the header of ai_rr_reload.nut: he must reload instead of running).
// =============================================================================
this.rr_crossbow_agent <- this.inherit("scripts/ai/tactical/agents/bandit_ranged_agent", {
	m = {},

	function onAddBehaviors()
	{
		this.bandit_ranged_agent.onAddBehaviors();
		this.removeBehavior(this.Const.AI.Behavior.ID.Reload);
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_rr_reload"));
	}
});
