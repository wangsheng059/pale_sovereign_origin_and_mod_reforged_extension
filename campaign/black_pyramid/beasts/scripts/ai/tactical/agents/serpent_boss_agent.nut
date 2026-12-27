// Serpent Boss AI
// ai_defend_rotation handles defensive swaps (like barbarians).
// Offensive positioning rotation is done manually in onUpdate.

this.serpent_boss_agent <- this.inherit("scripts/ai/tactical/agent", {
	m = {
		RotationSkill = null
	},

	function create()
	{
		this.agent.create();
		this.m.ID = this.Const.AI.Agent.ID.Serpent;

		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 0.5;
		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 3.0;
		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackBow]     = 8.0;
		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BreakFree]     = 1.0;
		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 1.0;
		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 1.0;
		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Defend]        = 1.0;

		this.m.Properties.OverallDefensivenessMult = 0.4;
		this.m.Properties.PreferCarefulEngage      = true;
		this.m.Properties.EngageRangeIdeal         = 2;
	}

	function onAddBehaviors()
	{
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_flee"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_retreat"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_engage_melee"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_break_free"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_attack_bow"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_attack_default"));
		this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_defend"));

		// Защитная ротация — ванильный behavior ai_defend_rotation.
		// Пушим наш скилл в его PossibleSkills (как Reforged для своих скиллов).
		// Скилл наследует ванильный rotation -> имеет AIBehaviorID = Rotation,
		// поэтому behavior его распознаёт и использует.
		local rot = this.new("scripts/ai/tactical/behaviors/ai_defend_rotation");
		if (!("PossibleSkills" in rot.m) || rot.m.PossibleSkills == null)
			rot.m.PossibleSkills = [];
		rot.m.PossibleSkills.push("actives.serpent_boss_rotation");
		this.addBehavior(rot);
		this.logInfo("black_pyramid | serpent agent: ai_defend_rotation ADDED (+serpent rotation)");

		this.getBehavior(this.Const.AI.Behavior.ID.AttackBow).m.PossibleSkills = ["actives.serpent_boss_spit"];
	}

	// Считает сколько врагов в радиусе 2 от тайла (для spit + bite)
	function _countEnemiesNear( _actor, _tile )
	{
		local count = 0;
		for (local i = 0; i < 6; i++)
		{
			if (!_tile.hasNextTile(i)) continue;
			local n = _tile.getNextTile(i);
			if (n.IsOccupiedByActor)
			{
				local e = n.getEntity();
				if (e != null && !_actor.isAlliedWith(e) && e.isAlive() && !e.isDying())
					count++;
			}
			// Проверяем тайлы на дистанции 2 (для spit)
			for (local j = 0; j < 6; j++)
			{
				if (!n.hasNextTile(j)) continue;
				local n2 = n.getNextTile(j);
				if (n2.SquareCoords.X == _tile.SquareCoords.X && n2.SquareCoords.Y == _tile.SquareCoords.Y) continue;
				if (n2.IsOccupiedByActor)
				{
					local e2 = n2.getEntity();
					if (e2 != null && !_actor.isAlliedWith(e2) && e2.isAlive() && !e2.isDying())
						count++;
				}
			}
		}
		return count;
	}

	// Ищет союзную змею рядом чья позиция даёт больше целей
	function _findOffensiveRotationTarget( _actor )
	{
		local myTile = _actor.getTile();
		local myScore = this._countEnemiesNear(_actor, myTile);

		local bestAlly = null;
		local bestScore = myScore;

		local allies = this.Tactical.Entities.getInstancesOfFaction(_actor.getFaction());
		foreach (e in allies)
		{
			if (e.getID() == _actor.getID()) continue;
			if (e.getType() != this.Const.EntityType.Serpent) continue;
			if (!e.isAlive() || e.isDying()) continue;
			if (e.getCurrentProperties().IsRooted || e.getCurrentProperties().IsStunned) continue;
			if (myTile.getDistanceTo(e.getTile()) != 1) continue;

			local allyScore = this._countEnemiesNear(_actor, e.getTile());
			if (allyScore > bestScore)
			{
				bestScore = allyScore;
				bestAlly = e;
			}
		}
		return bestAlly;
	}

	function onUpdate()
	{
		local actor    = this.getActor();
		local hpPct    = actor.getHitpoints() * 1.0 / actor.getHitpointsMax();
		local isRooted = actor.getCurrentProperties().IsRooted;

		if (isRooted)
		{
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BreakFree]     = 50.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackBow]     = 0.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 0.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 0.0;
			return;
		}

		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BreakFree] = 1.0;

		// Наступательная ротация раньше шла через RotationSkill.use() здесь,
		// но onUpdate агента движком надёжно не исполняется → она никогда
		// не срабатывала. Убрано. Защитная ротация работает через
		// AI-behavior ai_defend_rotation (см. onAddBehaviors), spit — через
		// ai_attack_bow. Они исполняются нормально.

		// ── Behavior mults ──
		if (hpPct <= 0.50)
		{
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackBow]     = 5.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 2.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 0.2;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Defend]        = 3.0;
			this.m.Properties.OverallDefensivenessMult = 1.5;
		}
		else if (actor.getTile().hasZoneOfOccupationOtherThan(actor.getAlliedFactions()))
		{
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackBow]     = 9.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 4.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Defend]        = 1.5;
			this.m.Properties.OverallDefensivenessMult = 0.4;
		}
		else
		{
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackBow]     = 12.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 3.0;
			this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Defend]        = 1.0;
			this.m.Properties.OverallDefensivenessMult = 0.4;
		}
	}
});
