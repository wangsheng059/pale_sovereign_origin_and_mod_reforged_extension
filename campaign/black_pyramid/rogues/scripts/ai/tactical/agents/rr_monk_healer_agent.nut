// =============================================================================
//  RR Monk Healer Agent — Hand of Mercy.
//
//  Inherits rr_monk_agent (which inherits bandit_melee_agent). Adds:
//    - ai_rr_use_laying_on_hands behavior
//    - higher protect/defend weights (the healer wants to live longer)
//    - boosted TargetPriorityHittingAlliesMult so the healer doesn't AOE
//      his own (irrelevant for unarmed but kept for completeness).
//
//  AI orchestration:
//    1. Vanilla ai_engage_melee + bandit-melee target priorities still apply,
//       so the healer DOES attack when nothing nearby needs healing.
//    2. When a wounded ally is adjacent, ai_rr_use_laying_on_hands fires
//       (Score 600..1500 depending on wound severity) preempting attacks.
//    3. When fatigue >= 50% of max, vanilla ai_recover fires.
//    4. When the cult has a VIP (rare in this faction), ai_protect activates.
//
//  Movement: the healer relies on vanilla ai_engage_melee for movement. He
//  walks toward enemies like any other monk, but if a wounded ally happens
//  to be on the way the heal preempts the attack. We do NOT attempt to make
//  him pathfind toward wounded allies — that would require a custom
//  movement behavior (like ai_protect's tile-scoring), which is heavy code
//  and high risk. The simpler "heal when adjacent" pattern is robust and
//  enough to make the Hand of Mercy a tangible threat.
// =============================================================================

this.rr_monk_healer_agent <- ::inherit("scripts/ai/tactical/agents/rr_monk_agent", {
	m = {},

	function create()
	{
		this.rr_monk_agent.create();

		// Healer survives — slightly more defensive than a striker monk
		this.m.Properties.OverallDefensivenessMult = 1.3;     // was 1.1

		// Healer doesn't need to chase low-armor targets — he's situational
		this.m.Properties.TargetPriorityArmorMult         = 0.5;
		this.m.Properties.TargetPriorityFinishOpponentMult = 3.0;  // back to bandit baseline

		// Pad BehaviorMult so [RRHeal] index is a valid slot, then set weight.
		::ReforgedRogues.padBehaviorMult(this.m.Properties);
		this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.RRHeal] = 1.0;
	}

	function onAddBehaviors()
	{
		// Inherit all bandit_melee behaviors (engage, attack, defend, recover, etc).
		this.rr_monk_agent.onAddBehaviors();

		// Then add the heal behavior.
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_rr_use_laying_on_hands"));
	}
});
