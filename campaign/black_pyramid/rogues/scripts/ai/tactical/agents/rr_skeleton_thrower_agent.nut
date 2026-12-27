// =============================================================================
//  rr_skeleton_thrower_agent — Skeleton Berserker (axe thrower).
//
//  Why not bandit_ranged_agent: its ai_engage_ranged only knows bows,
//  crossbows and the like (no throw_axe in its skill list), so it never found
//  a firing position — the skeleton stood still on turn 1 and threw only once
//  somebody walked up to him.
//
//  Here: the vanilla skeleton melee agent. Its engage range follows the weapon
//  in hand (setEngageRangeBasedOnWeapon), so with throwing axes it walks up to
//  throwing distance and throws via ai_attack_default (throw_axe is in its
//  list; targets are picked with queryBestRangedTarget). Added:
//    * ai_switchto_melee  — draws the khopesh from the bag when out of axes;
//    * ai_switchto_ranged — takes the next bundle of axes from the bag;
//    * no "hold the line" wait: skeleton_melee_agent sets DontEngage on the
//      first turns (legion formation) — a thrower must advance at once.
// =============================================================================
this.rr_skeleton_thrower_agent <- this.inherit("scripts/ai/tactical/agents/skeleton_melee_agent", {
	m = {},

	function onAddBehaviors()
	{
		this.skeleton_melee_agent.onAddBehaviors();
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_switchto_melee"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_switchto_ranged"));
	}

	function onUpdate()
	{
		this.skeleton_melee_agent.onUpdate();
		this.m.Properties.DontEngage = false;
		this.m.Properties.EngageTileLimit = 0;   // no limit on how far he walks to get a throw
	}
});
