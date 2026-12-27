// =============================================================================
//  ai_rr_reload — crossbow reload for Reforged Rogues crossbowmen.
//
//  Vanilla ai_reload multiplies its score by (1 - danger / ReloadMaxDanger),
//  where danger grows with every enemy that can reach the shooter within a
//  turn. A crossbowman that has fired once then "keeps his distance" forever:
//  ai_engage_ranged moves him away, reload scores ~0, the leftover AP after
//  moving is not enough to reload, and he never shoots again.
//
//  Here: same behavior ID / order as vanilla Reload (it replaces it in the
//  agent), but
//    * no danger penalty — an unloaded crossbow is useless, reload first;
//    * a strong score boost so reloading wins over moving at the start of the
//      turn (moving afterwards is still possible with the AP left);
//    * still never reloads with an enemy adjacent (vanilla rule).
// =============================================================================
this.ai_rr_reload <- this.inherit("scripts/ai/tactical/behaviors/ai_reload", {
	m = {},

	function onEvaluate( _entity )
	{
		this.m.Skill = null;
		local scoreMult = this.getProperties().BehaviorMult[this.m.ID];

		if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP)
			return this.Const.AI.Behavior.Score.Zero;

		if (_entity.getMoraleState() == this.Const.MoraleState.Fleeing)
			return this.Const.AI.Behavior.Score.Zero;

		if (this.queryTargetsInMeleeRange().len() != 0)
			return this.Const.AI.Behavior.Score.Zero;

		this.m.Skill = this.selectSkill(this.m.PossibleSkills);
		if (this.m.Skill == null)
			return this.Const.AI.Behavior.Score.Zero;

		scoreMult = scoreMult * this.getFatigueScoreMult(this.m.Skill);
		return this.Const.AI.Behavior.Score.Reload * scoreMult * 3.0;
	}
});
