// =============================================================================
//  RR Monk Battle-Healer Agent — Hollow Penitent.
//
//  Inherits rr_monk_agent (the aggressive combat monk) and ADDS the
//  ai_rr_use_laying_on_hands behavior — the same heal the Hand of Mercy uses —
//  but at HALF weight (BehaviorMult 0.5 vs the healer's 1.0).
//
//  Effect: the Penitent fights first like any striker monk, and only preempts
//  an attack to lay hands on an ADJACENT, seriously-wounded ally (the 0.5 mult
//  means a lightly-scratched ally won't pull him off a kill; a near-dead one
//  or a poisoned/charmed ally still will). Unlike the Hand of Mercy he keeps
//  full striker aggression (no defensiveness/target-priority overrides), so he
//  stays a genuine threat that happens to also patch up the cult around him.
//
//  Requires: Const.AI.Behavior.ID.RRHeal / Score.RRHeal / Order.RRHeal and
//  ::ReforgedRogues.padBehaviorMult — all already registered by the mod (the
//  Hand of Mercy's rr_monk_healer_agent uses the same).
// =============================================================================

this.rr_monk_battle_healer_agent <- ::inherit("scripts/ai/tactical/agents/rr_monk_agent", {
	m = {},

	function create()
	{
		this.rr_monk_agent.create();

		// Keep the striker aggression inherited from rr_monk_agent — just
		// switch the heal on, at half the dedicated healer's priority.
		::ReforgedRogues.padBehaviorMult(this.m.Properties);
		this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.RRHeal] = 0.5;
	}

	function onAddBehaviors()
	{
		// Inherit all combat behaviors (engage, attack, defend, recover, etc).
		this.rr_monk_agent.onAddBehaviors();

		// Then add the opportunistic heal.
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_rr_use_laying_on_hands"));
	}
});
