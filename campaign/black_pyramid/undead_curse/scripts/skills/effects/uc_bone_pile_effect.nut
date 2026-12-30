// Груда костей: скелет рассыпался вместо смерти (заряд «Восстать из костей»).
// Как убитый зомби, который ещё встанет: скелет убирается с поля (removeFromMap, как при отступлении),
// на клетке остаются кости (деталь клетки), в очереди ходов его нет, полосок и значков над ним нет.
// Пролежав весь следующий раунд, он возвращается на поле (Tactical.addEntityToMap — так игра ставит
// братьев в начале боя) на свою клетку или соседнюю свободную, в очередь ходов — и встаёт (riseFromGround).
// Исключение: если он последний боец игрока на поле, убирать его нельзя (игра засчитает поражение) —
// тогда он остаётся на месте: уходит в землю, не может быть целью, оглушён и пропускает ходы.
this.uc_bone_pile_effect <- ::inherit("scripts/skills/skill", {
	m = { StartRound = 0, IsStaying = false },
	function create()
	{
		this.m.ID = "effects.uc_bone_pile";
		this.m.Name = ::UndeadCurse.L("Pile of Bones", "Груда костей", "骸骨堆");
		this.m.Description = ::UndeadCurse.L("The skeleton has collapsed into a pile of bones. Soon the bones will gather again.", "Скелет рассыпался грудой костей. Скоро кости снова соберутся.", "骷髅已经散落成一堆骸骨。很快，这些骸骨便会重新聚合。");
		this.m.Icon = "ui/perks/perk_596.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.RiseFromBones;
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsSerialized = false;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("Cannot be targeted, exerts no zone of control, and is out of the turn order", "Нельзя выбрать целью, не держит зону контроля, выбыл из очереди ходов", "无法被选为目标，不具有控制区域，且已退出行动顺序") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("Will rise at the start of the round after next", "Встанет в начале раунда после следующего", "将在下下个回合开始时复起") });
		return ret;
	}

	function setUnattackable()
	{
		local actor = this.getContainer().getActor();
		if (actor != null && actor.isAlive()) actor.m.IsAttackable = false;
	}

	function isLastPlayerUnit( _actor )
	{
		foreach (e in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
			if (e != null && e.isAlive() && e.getID() != _actor.getID() && e.isPlacedOnMap() && !e.getSkills().hasSkill("effects.uc_bone_pile")) return false;
		return true;
	}

	function getBonesBrush( _actor )
	{
		local flags = _actor.getFlags();
		local body = flags.has(::UndeadCurse.LookFlags.Body) ? flags.get(::UndeadCurse.LookFlags.Body) : "bust_skeleton_body_01";
		return body + "_dead";
	}

	function onAdded()
	{
		local actor = this.getContainer().getActor();
		if (!::Tactical.isActive() || !actor.isPlacedOnMap()) return;
		this.m.StartRound = ::Tactical.TurnSequenceBar.getCurrentRound();
		local tile = actor.getTile();
		local pile = { Actor = ::MSU.asWeakTableRef(actor), StartRound = this.m.StartRound, X = tile.Coords.X, Y = tile.Coords.Y, Stay = false };

		if (this.isLastPlayerUnit(actor))
		{
			// Последний на поле — остаётся в очереди, просто лежит и пропускает ходы.
			this.m.IsStaying = true;
			pile.Stay = true;
			actor.sinkIntoGround();
			this.setUnattackable();
			::Time.scheduleEvent(::TimeUnit.Virtual, ::Const.Combat.ResurrectAnimationTime * 1000 + 200, function( _skill ) {
				if (!::MSU.isNull(_skill) && !_skill.isGarbage() && _skill.getContainer() != null) _skill.setUnattackable();
			}, ::MSU.asWeakTableRef(this));
		}
		else
		{
			// Рассыпается сразу, в момент удара, как ванильный скелет: звук смерти, разлёт костей (кровь типа «кости»),
			// кости на клетке, а сам боец мгновенно гаснет. С поля снимаем чуть позже — мы ещё внутри обработки удара.
			this.setUnattackable();
			actor.playSound(::Const.Sound.ActorEvent.Death, ::Const.Sound.Volume.Actor);
			try { actor.spawnBloodEffect(tile, 1.0); actor.spawnBloodSplatters(tile, 1.0); } catch (err) {}
			try { tile.spawnDetail(this.getBonesBrush(actor), ::Const.Tactical.DetailFlag.SpecialOverlay, false); }
			catch (err) { ::logWarning("[UC] кости на клетке: " + err); }
			actor.storeSpriteColors();
			actor.fadeTo(::createColor("00000000"), 0);
			// A round transition or combat end can restore the actor before the timer fires.
			pile.Pending <- true;
			local retire = null, attempts = 0;
			retire = function( _skill )
			{
				if (!::Tactical.isActive() || !pile.Pending || ::MSU.isNull(_skill) || _skill.isGarbage()
					|| ::MSU.isNull(_skill.getContainer())) return;
				local a = _skill.getContainer().getActor();
				if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying()) return;
				if (::Tactical.getNavigator().isTravelling(a))
				{
					if (++attempts < 40) ::Time.scheduleEvent(::TimeUnit.Virtual, 50, retire, _skill);
					else _skill.m.IsStaying = true;
					return;
				}
				if (!a.isPlacedOnMap()) return;
				pile.Pending = false;
				local name = a.getName();
				a.removeFromMap();
				::UndeadCurse.logBones(name + ": снят с поля");
			};
			::Time.scheduleEvent(::TimeUnit.Virtual, 200, retire, ::MSU.asWeakTableRef(this));
		}
		::UndeadCurse.BonePiles[actor.getID()] <- pile;
		::UndeadCurse.logBones(actor.getName() + ": груда костей в раунде " + this.m.StartRound + (pile.Stay ? " (остаётся на поле — последний боец)" : " (снимается с поля)") + ", клетка " + pile.X + "," + pile.Y);
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" collapses into a pile of bones", " рассыпается грудой костей", "散落成一堆骸骨"));
	}

	function onUpdate( _properties )
	{
		if (this.m.IsStaying) _properties.IsStunned = true;   // пропуск хода и нет зоны контроля
	}

	function onRemoved()
	{
		local actor = this.getContainer().getActor();
		if (actor == null || !actor.isAlive()) return;
		// Встаёт — только теперь получает половину пула (не раньше: лежащий скелет не «отхиливается»).
		::UndeadCurse.setPoolPct(actor, ::UndeadCurse.Const.Skeleton.RisePoolPct);
		if (::Tactical.isActive() && actor.isPlacedOnMap())
		{
			actor.riseFromGround();   // в конце анимации снова IsAttackable = true
			::UndeadCurse.logBones(actor.getName() + ": встаёт (ХП " + actor.getHitpoints() + ")");
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" pulls itself together from the pile of bones", " собирается из груды костей", "从骸骨堆中重新聚合"));
		}
		else
		{
			actor.m.IsAttackable = true;
			actor.setPos(::createVec(0, 0));
		}
	}
});
