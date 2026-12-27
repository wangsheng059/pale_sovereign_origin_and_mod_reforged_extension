// =============================================================================
//  rr_skirmisher_agent — Brigand Skirmisher.
//  Reforged's rf_bandit_fast_agent plus the vanilla net-throwing behavior
//  (bandit_melee_agent has none, so a skirmisher with a net never used it).
// =============================================================================
this.rr_skirmisher_agent <- this.inherit("scripts/ai/tactical/agents/rf_bandit_fast_agent", {
	m = {},

	function onAddBehaviors()
	{
		this.rf_bandit_fast_agent.onAddBehaviors();
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_attack_throw_net"));
	}
});
