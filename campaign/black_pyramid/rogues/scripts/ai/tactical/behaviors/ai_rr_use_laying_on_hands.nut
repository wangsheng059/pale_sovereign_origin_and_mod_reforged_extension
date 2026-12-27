// =============================================================================
//  ai_rr_use_laying_on_hands — Hand of Mercy heal behavior.
//
//  Modeled directly on vanilla ai_recover (decompiled in 2025-05). Same shape,
//  same control flow — only the evaluation condition differs.
//
//  Trigger: there exists an ADJACENT ally whose HP fraction is below 80%, OR
//  an adjacent ally has a poison/bleed/charm/hex effect we can cleanse.
//
//  Score: scales with how wounded the target is — the worse off the ally, the
//  higher the score. The most-wounded adjacent ally is picked as the target.
//
//  Notes:
//    - Range is enforced by the skill itself (1..1 in laying_on_hands).
//      No path finding required — the healer must already be adjacent.
//    - Self-target is disabled in the skill (see header of the .nut file),
//      so we filter self out here too.
//    - Once-per-turn lock-out is handled by the skill (m.IsSpent), so we
//      simply ask isUsable() and the skill says no on repeat attempts.
//    - We do NOT register the skill in PossibleSkills as a list because
//      there is only one ID. selectSkill() works fine with a one-element
//      list, but a direct getSkillByID lookup is clearer here.
// =============================================================================

this.ai_rr_use_laying_on_hands <- this.inherit("scripts/ai/tactical/behavior", {
	m = {
		SkillID = "actives.bp_aug.laying_on_hands",
		Skill   = null,
		Target  = null,    // tile of the chosen ally
	},

	function create()
	{
		this.m.ID    = this.Const.AI.Behavior.ID.RRHeal;
		this.m.Order = this.Const.AI.Behavior.Order.RRHeal;
		this.behavior.create();
	}

	// -------------------------------------------------------------------------
	//  Find the best adjacent ally to heal. Returns the ally entity, or null
	//  if no adjacent ally is wounded or status-afflicted.
	// -------------------------------------------------------------------------
	function findBestAdjacentAlly( _entity, _skill = null )
	{
		local myTile = _entity.getTile();
		if (myTile == null) return null;

		local best       = null;
		local bestWeight = 0.0;   // weight 0 = no reason to heal this ally

		// Iterate over the 6 adjacent tiles
		for (local i = 0; i < 6; i = i + 1)
		{
			if (!myTile.hasNextTile(i)) continue;
			local adj = myTile.getNextTile(i);
			if (!adj.IsOccupiedByActor) continue;
			if (_skill != null && !_skill.isUsableOn(adj, myTile)) continue;

			local ally = adj.getEntity();
			if (ally == null) continue;
			if (!ally.isAlive()) continue;
			if (ally.getID() == _entity.getID()) continue;     // self-target blocked
			if (!_entity.isAlliedWith(ally)) continue;

			local hpMax = ::Math.max(1, ally.getHitpointsMax());
			local hpFrac = ally.getHitpoints().tofloat() / hpMax;

			// Base weight: how wounded is this ally? 1.0 - frac, so:
			//   HP 100% -> weight 0.0  (don't heal a healthy ally)
			//   HP 50%  -> weight 0.5
			//   HP 10%  -> weight 0.9  (urgent)
			local weight = 1.0 - hpFrac;

			// Cleansing bonus: any DoT (poison/bleed) or charm/hex on the
			// ally is worth healing for, even at full HP.
			local skills = ally.getSkills();
			if (skills != null)
			{
				if (skills.hasSkillOfType(::Const.SkillType.DamageOverTime)) weight = weight + 0.4;
				if (skills.hasSkill("effects.charmed"))   weight = weight + 0.6;
				if (skills.hasSkill("effects.hex_slave")) weight = weight + 0.6;
			}

			// Threshold: don't heal an ally that's only slightly hurt and has
			// no afflictions. The heal is once-per-turn — spend it on someone
			// who actually needs it.
			if (weight < 0.2) continue;

			if (weight > bestWeight)
			{
				bestWeight = weight;
				best       = ally;
			}
		}

		return best;
	}

	function onEvaluate( _entity )
	{
		this.m.Skill  = null;
		this.m.Target = null;

		if (_entity.getMoraleState() == this.Const.MoraleState.Fleeing)
		{
			return this.Const.AI.Behavior.Score.Zero;
		}

		if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP)
		{
			return this.Const.AI.Behavior.Score.Zero;
		}

		local skill = _entity.getSkills().getSkillByID(this.m.SkillID);
		if (skill == null) return this.Const.AI.Behavior.Score.Zero;
		if (!skill.isUsable()) return this.Const.AI.Behavior.Score.Zero;
		if (!skill.isAffordable()) return this.Const.AI.Behavior.Score.Zero;

		local target = this.findBestAdjacentAlly(_entity, skill);
		if (target == null) return this.Const.AI.Behavior.Score.Zero;

		this.m.Skill  = skill;
		this.m.Target = target.getTile();

		// Score scales by how badly the target needs healing. The base score
		// (Score.RRHeal = 1500) is higher than typical attack scores so a
		// genuine emergency heal preempts an attack, but multiplied by the
		// wound weight (0..1.5) so a lightly-scratched ally doesn't pull us
		// off a finishing-blow opportunity.
		local hpFrac = target.getHitpoints().tofloat() / ::Math.max(1, target.getHitpointsMax());
		local urgency = (1.0 - hpFrac);   // 0..1
		urgency = ::Math.maxf(0.4, urgency);   // floor — cleansing always at least 0.4

		return this.Const.AI.Behavior.Score.RRHeal * urgency;
	}

	function onExecute( _entity )
	{
		if (this.Const.AI.VerboseMode)
		{
			this.logInfo("* " + _entity.getName() + ": Laying on Hands on " +
				this.m.Target.getEntity().getName() + "!");
		}

		this.m.Skill.use(this.m.Target);

		if (!_entity.isHiddenToPlayer())
		{
			this.getAgent().declareAction();
		}

		this.m.Skill  = null;
		this.m.Target = null;
		return true;
	}
});
