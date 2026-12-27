// =============================================================================
//  RR Monk Agent — opportunist striker driven by vanilla AI Properties.
//
//  v1.5 — Full rewrite after reading the decompiled vanilla AI scripts:
//
//    - bandit_melee_agent already registers ai_recover behavior, which
//      handles tired-rest decisions natively (fires when fatigue >= 50% of
//      max, respects ZoneOfControl, scales score with current fatigue).
//      The v1.4 onTurnStart hook and RR_tryAutoRecover helper were both
//      redundant — removed.
//
//    - The vanilla AI target selection runs through behavior.queryTargetValue,
//      driven by m.Properties.TargetPriority* weights. The v1.4 rr_monk_agent
//      defined a custom findTarget() method, but THE ENGINE NEVER CALLS IT —
//      agent.nut has no such method. So the v1.4 custom scoring was dead code.
//      Removed. The same low-HP preference is now expressed properly through
//      TargetPriorityHitpointsMult.
//
//  Properties tuned for the monk concept:
//    TargetPriorityHitpointsMult = 1.0   — strongly prefer wounded targets
//                                          (vanilla bandit_melee uses 0.3)
//    TargetPriorityArmorMult     = 0.25  — armor is largely bypassed by Qi,
//                                          so it shouldn't push the monk away
//                                          (vanilla bandit_melee uses 0.75)
//    TargetPriorityFinishOpponentMult = 4.0  — finish weak targets aggressively
//                                              (vanilla bandit_melee uses 3.0)
//    OverallDefensivenessMult    = 1.1   — slightly more cautious than a
//                                          regular brigand; the monk is fragile
//                                          in HP terms (no armor to absorb).
//
//  Behaviors: all inherited from bandit_melee_agent (ai_engage_melee,
//  ai_attack_default, ai_recover, ai_protect, etc). Nothing added or removed.
// =============================================================================

this.rr_monk_agent <- ::inherit("scripts/ai/tactical/agents/bandit_melee_agent", {
	m = {},

	function create()
	{
		this.bandit_melee_agent.create();

		// Reuse bandit's ID — we don't need a unique slot in Const.AI.Agent.ID
		// for behavior wiring, only for debug labels.
		// (If you want a distinct label, register Const.AI.Agent.ID.RRMonk
		//  elsewhere; not required for function.)

		// Target priority — push toward wounded enemies, ignore armor
		this.m.Properties.TargetPriorityHitpointsMult     = 1.0;   // was 0.3
		this.m.Properties.TargetPriorityArmorMult         = 0.25;  // was 0.75
		this.m.Properties.TargetPriorityFinishOpponentMult = 4.0;  // was 3.0

		// Slight extra caution — the monk has good MD but low HP/armor
		this.m.Properties.OverallDefensivenessMult = 1.1;          // was 1.0
	}
});
