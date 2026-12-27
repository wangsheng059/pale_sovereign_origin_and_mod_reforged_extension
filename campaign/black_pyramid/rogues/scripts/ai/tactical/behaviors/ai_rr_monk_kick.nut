// =============================================================================
//  ai_rr_monk_kick — enemy monks use Monk's Kick (actives.bp_aug.monk_kick).
//
//  MSU adds this behavior automatically to any AI actor that has the kick
//  (the skill's m.AIBehaviorID = Const.AI.Behavior.ID.RRKick), so every
//  Rogues monk with Monastery Training gets it — no agent changes needed.
//
//  When to kick (only adjacent enemies, the kick has range 1):
//    * the monk is being surrounded (2+ adjacent enemies) and a target can be
//      knocked back — clears space;
//    * or a target has less Resolve than the monk — the kick deals damage.
//  Which target: the one that gives most of
//    - damage (monk's Resolve - target's Resolve),
//    - knock back distance (0 / 1 / 2 tiles, if there is room),
//    - weakness (low Hitpoints share),
//  times the hit chance. The more enemies around, the higher the score.
// =============================================================================
this.ai_rr_monk_kick <- this.inherit("scripts/ai/tactical/behavior", {
	m = {
		SkillID = "actives.bp_aug.monk_kick",
		Skill = null,
		TargetTile = null
	},

	function create()
	{
		this.m.ID = this.Const.AI.Behavior.ID.RRKick;
		this.m.Order = this.Const.AI.Behavior.Order.RRKick;
		this.behavior.create();
	}

	function onEvaluate( _entity )
	{
		this.m.Skill = null;
		this.m.TargetTile = null;
		local zero = this.Const.AI.Behavior.Score.Zero;

		if (_entity.getMoraleState() == this.Const.MoraleState.Fleeing) return zero;
		if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP) return zero;

		local skill = _entity.getSkills().getSkillByID(this.m.SkillID);
		if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable()) return zero;

		local myTile = _entity.getTile();
		if (myTile == null) return zero;
		local myResolve = _entity.getBravery();

		// adjacent enemies
		local enemies = [];
		for (local i = 0; i < 6; i++)
		{
			if (!myTile.hasNextTile(i)) continue;
			local t = myTile.getNextTile(i);
			if (!t.IsOccupiedByActor) continue;
			local e = t.getEntity();
			if (e == null || !e.isAlive() || _entity.isAlliedWith(e)) continue;
			enemies.push(e);
		}
		if (enemies.len() == 0) return zero;
		local surrounded = enemies.len() >= 2;

		local best = null, bestWeight = 0.0;
		foreach (e in enemies)
		{
			local tile = e.getTile();
			if (!skill.isUsableOn(tile)) continue;

			local dmg = ::Math.max(0, myResolve - e.getBravery());

			local kb = 0;
			local p = e.getCurrentProperties();
			if (!p.IsImmuneToKnockBackAndGrab && !p.IsRooted)
			{
				local d = skill.getKnockBackDistance(e);
				if (d > 0)
				{
					local to = skill.findKnockBackTile(myTile, tile, d);
					if (to != null) kb = to.getDistanceTo(tile);
				}
			}

			// worth kicking at all?
			if (dmg <= 0 && !(surrounded && kb > 0)) continue;

			local hpShare = e.getHitpoints().tofloat() / ::Math.max(1, e.getHitpointsMax());
			local weight = dmg / 20.0                 // 20 Resolve difference = 1.0
				+ (surrounded ? 0.6 : 0.25) * kb      // knock back matters most when surrounded
				+ 0.5 * (1.0 - hpShare);              // the weakest target first

			local hit = 0.5;
			try { hit = skill.getHitchance(e) / 100.0; } catch (err) {}
			weight *= ::Math.maxf(0.2, hit);

			if (weight > bestWeight) { bestWeight = weight; best = e; }
		}
		if (best == null) return zero;

		this.m.Skill = skill;
		this.m.TargetTile = best.getTile();

		local mult = 1.0 + 0.5 * (enemies.len() - 1);   // 1 enemy: x1, 2: x1.5, 3: x2 ...
		local score = this.Const.AI.Behavior.Score.RRKick * bestWeight * mult;
		score *= this.getProperties().BehaviorMult[this.m.ID];
		return score;
	}

	function onExecute( _entity )
	{
		if (this.Const.AI.VerboseMode)
			this.logInfo("* " + _entity.getName() + ": Monk's Kick on " + this.m.TargetTile.getEntity().getName());

		this.m.Skill.use(this.m.TargetTile);
		if (!_entity.isHiddenToPlayer()) this.getAgent().declareAction();

		this.m.Skill = null;
		this.m.TargetTile = null;
		return true;
	}
});
