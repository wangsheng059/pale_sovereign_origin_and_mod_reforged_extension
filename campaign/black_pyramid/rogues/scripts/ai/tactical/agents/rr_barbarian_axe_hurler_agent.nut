// =============================================================================
//  rr_barbarian_axe_hurler_agent — Barbarian Axe Hurler (human axe thrower).
//
//  Why not bandit_ranged_agent: its ai_engage_ranged only knows bows,
//  crossbows and the like (no throw_axe in its skill list), so it never found
//  a firing position — the hurler stood still and only acted once an enemy
//  walked up to him. (Same bug fixed for rr_skeleton_thrower_agent.)
//
//  Here: the vanilla HUMAN melee agent. Its engage range follows the weapon in
//  hand (setEngageRangeBasedOnWeapon), so with throwing axes he walks up to
//  throwing distance and throws via ai_attack_default (throw_axe is in its
//  list; targets via queryBestRangedTarget). Added:
//    * ai_switchto_ranged — takes the next bundle of axes from the bag when the
//      stack in hand runs out (3 spare stacks, Bags and Belts);
//    * ai_switchto_melee  — draws the two-handed axe from the bag when out of
//      axes / an enemy is on him;
//    * no "hold the line" wait — a thrower must advance at once.
//  The entity's own onTurnStart still handles the Quick-Hands swap to the big
//  axe (so the Sprint check sees it) plus the Sprint itself.
// =============================================================================
this.rr_barbarian_axe_hurler_agent <- this.inherit("scripts/ai/tactical/agents/bandit_melee_agent", {
	m = {},

	function onAddBehaviors()
	{
		this.bandit_melee_agent.onAddBehaviors();
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_switchto_ranged"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_switchto_melee"));
	}

	function onUpdate()
	{
		this.bandit_melee_agent.onUpdate();
		this.m.Properties.DontEngage = false;
		this.m.Properties.EngageTileLimit = 0;   // без лимита на путь до позиции броска
	}
});
