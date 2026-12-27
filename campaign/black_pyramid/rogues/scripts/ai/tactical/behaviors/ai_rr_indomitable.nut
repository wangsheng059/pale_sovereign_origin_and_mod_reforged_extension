// =============================================================================
//  ai_rr_indomitable — Indomitable for Reforged Rogues champions.
//
//  Added by ::ReforgedRogues.Champ.addIndomitable (champions.nut), which also
//  switches the vanilla Indomitable behavior off for that actor. The rules are
//  read from the actor flag "RR_IndomitableMode":
//
//    "threat"  (Hand of Mercy, Skeleton Chief)
//        used FIRST in the turn when 2+ enemies are adjacent, or when the
//        actor was hit since its last turn and an enemy is within 2 tiles;
//    "half_hp" (Dark Prior)
//        used only once Hitpoints are at 50% or less and an enemy is within
//        3 tiles. After that the turn goes on as usual: the remaining Action
//        Points go to whatever attack the AI rates best (strike or kick).
//
//  Never used while Indomitable is already active, or while fleeing.
// =============================================================================
this.ai_rr_indomitable <- this.inherit("scripts/ai/tactical/behavior", {
	m = {
		SkillID = "actives.indomitable",
		EffectID = "effects.indomitable",
		Skill = null,
		LastHealth = null	// Hitpoints + armor at the previous evaluation, to notice hits between turns
	},

	function create()
	{
		this.m.ID = this.Const.AI.Behavior.ID.RRIndomitable;
		this.m.Order = this.Const.AI.Behavior.Order.RRIndomitable;
		this.behavior.create();
	}

	function getHealth( _entity )
	{
		local h = _entity.getHitpoints();
		try { h += _entity.getArmor(::Const.BodyPart.Head) + _entity.getArmor(::Const.BodyPart.Body); } catch (e) {}
		return h;
	}

	function countAdjacentEnemies( _entity, _tile )
	{
		local n = 0;
		for (local i = 0; i < 6; i++)
		{
			if (!_tile.hasNextTile(i)) continue;
			local t = _tile.getNextTile(i);
			if (!t.IsOccupiedByActor) continue;
			local e = t.getEntity();
			if (e != null && e.isAlive() && !_entity.isAlliedWith(e)) n++;
		}
		return n;
	}

	function hasEnemyWithin( _entity, _tile, _range )
	{
		local all = [];
		try { all = ::Tactical.Entities.getAllInstancesAsArray(); } catch (e) { return true; }
		foreach (e in all)
		{
			if (e == null || !e.isAlive() || !e.isPlacedOnMap()) continue;
			if (_entity.isAlliedWith(e)) continue;
			if (e.getTile().getDistanceTo(_tile) <= _range) return true;
		}
		return false;
	}

	function onEvaluate( _entity )
	{
		this.m.Skill = null;
		local zero = this.Const.AI.Behavior.Score.Zero;

		local health = this.getHealth(_entity);
		local wasHit = this.m.LastHealth != null && health < this.m.LastHealth;
		this.m.LastHealth = health;

		if (_entity.getMoraleState() == this.Const.MoraleState.Fleeing) return zero;
		if (_entity.getSkills().hasSkill(this.m.EffectID)) return zero;

		local skill = _entity.getSkills().getSkillByID(this.m.SkillID);
		if (skill == null || !skill.isUsable() || !skill.isAffordable()) return zero;

		local tile = _entity.getTile();
		if (tile == null) return zero;

		local mode = "threat";
		try { if (_entity.getFlags().has("RR_IndomitableMode")) mode = _entity.getFlags().get("RR_IndomitableMode"); } catch (e) {}

		local adjacent = this.countAdjacentEnemies(_entity, tile);
		local mult = 0.0;
		if (mode == "half_hp")
		{
			local hpShare = _entity.getHitpoints().tofloat() / ::Math.max(1, _entity.getHitpointsMax());
			if (hpShare <= 0.5 && (adjacent > 0 || this.hasEnemyWithin(_entity, tile, 3)))
				mult = 1.0 + 0.25 * adjacent;
		}
		else
		{
			if (adjacent >= 2) mult = 1.0 + 0.5 * (adjacent - 2);
			else if (wasHit && (adjacent > 0 || this.hasEnemyWithin(_entity, tile, 2))) mult = 1.0;
		}
		if (mult <= 0.0) return zero;

		this.m.Skill = skill;
		local score = this.Const.AI.Behavior.Score.RRIndomitable * mult;
		score *= this.getProperties().BehaviorMult[this.m.ID];
		return score;
	}

	function onExecute( _entity )
	{
		if (this.Const.AI.VerboseMode)
			this.logInfo("* " + _entity.getName() + ": 不屈（Reforged Rogues冠军）");

		this.m.Skill.use(_entity.getTile());
		if (!_entity.isHiddenToPlayer()) this.getAgent().declareAction();

		this.m.Skill = null;
		return true;
	}
});
