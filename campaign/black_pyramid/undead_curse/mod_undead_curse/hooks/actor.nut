::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	if (!("setCharming" in q)) q.setCharming <- function( _f ) {};  // vanilla charm_skill / uc_necrosavant_bite calls setCharming on non-Hexe actors
	q.m.UC_IsDeathless <- false;  // ставит эффект формы; кэш, чтобы не искать навык на каждом вызове
	q.m.UC_IsSyncing <- false;    // защита от рекурсии setHitpoints <-> setFatigue
	q.m.UC_Wounds <- 0;           // счётчик ран W за бой (часть выносливости «от ударов»)

	// Зеркало: максимум ХП нежити = пул выносливости (Hardened считает его как getStamina()).
	q.getHitpointsMax = @(__original) function()
	{
		if (this.m.UC_IsDeathless) return this.getFatigueMax();
		return __original();
	}

	// Единая точка учёта. Любое изменение ХП нежити переводится в выносливость:
	// удар из конвейера MV, горение и элементальный урон BP, лайфлич, лечение.
	// Раз ХП = пул − Fatigue, новое значение _h уже посчитано верно — сдвигаем только Fatigue.
	q.setHitpoints = @(__original) function( _h )
	{
		if (!this.m.UC_IsDeathless || this.m.UC_IsSyncing) return __original(_h);

		local delta = _h - this.getHitpoints();
		this.m.UC_IsSyncing = true;
		try
		{
			if (delta < 0)
			{
				local wound = -delta;
				this.setFatigue(::Math.min(this.getFatigueMax(), this.getFatigue() + wound));
				this.m.UC_Wounds += wound;
			}
			else if (delta > 0)
			{
				this.setFatigue(::Math.max(0, this.getFatigue() - delta));
				this.m.UC_Wounds = ::Math.min(this.m.UC_Wounds, this.getFatigue());
			}
		}
		catch (err) { this.m.UC_IsSyncing = false; throw err; }
		this.m.UC_IsSyncing = false;

		return __original(::Math.min(_h, this.getHitpointsMax()));
	}

	// Трата выносливости (навыки) и её возврат двигают ХП. Раны не могут превышать текущую Fatigue:
	// восстановление сначала «съедает» потраченное на навыки, потом раны.
	q.setFatigue = @(__original) function( _f )
	{
		local ret = __original(_f);
		if (this.m.UC_IsDeathless && !this.m.UC_IsSyncing)
		{
			this.m.UC_Wounds = ::Math.min(this.m.UC_Wounds, this.getFatigue());
			::UndeadCurse.syncHitpoints(this);
		}
		return ret;
	}

	// Шаг Modular Vanilla, где работают Nine Lives и зелье Хранителя знаний.
	// Nine Lives срабатывает первой, как обычно; если спасла — выносливость на 50% пула, а не 11–15 ХП.
	// Если брат всё ещё мёртв, а у скелета есть заряд «Восстать из костей» — встаёт с половиной пула.
	q.MV_onBeforeDeathConfirmed = @(__original) function( _attacker, _skill, _hitInfo )
	{
		__original(_attacker, _skill, _hitInfo);
		if (!this.m.UC_IsDeathless)
		{
			if (this.getHitpoints() <= 0) ::UndeadCurse.tryDeferredDeath(this);
			return;
		}

		if (this.getHitpoints() > 0)
		{
			::UndeadCurse.setPoolPct(this, ::UndeadCurse.Const.NineLivesFatiguePct);
			return;
		}

		local rise = this.getSkills().getSkillByID("effects.uc_rise_from_bones");
		::UndeadCurse.logBones(this.getName() + ": смертельный удар, заряд костей = " + (rise == null ? "нет эффекта" : "" + rise.m.Charges));
		if (rise == null || !rise.hasCharge()) return;
		rise.consume();
		// Пока лежит грудой костей — на последнем издыхании (1 ХП, пул пуст). Половину пула он получит, только когда встанет.
		::UndeadCurse.setPoolPct(this, 0.0);
		::UndeadCurse.logBones(this.getName() + ": заряд потрачен, лежит грудой с " + this.getHitpoints() + " ХП");
		// Груда костей: лежит до конца следующего раунда, нельзя выбрать целью, без зоны контроля.
		if (!this.getSkills().hasSkill("effects.uc_bone_pile"))
			this.getSkills().add(::new("scripts/skills/effects/uc_bone_pile_effect"));
	}

	// Стук костей при движении — только через раз, как у ванильного скелета (skeleton.nut: playSound).
	q.playSound = @(__original) function( _type, _volume, _pitch = 1.0 )
	{
		if (_type == ::Const.Sound.ActorEvent.Move && this.m.UC_IsDeathless && ::Math.rand(1, 100) <= 50
			&& this.getFlags().has(::UndeadCurse.Const.FlagForm) && this.getFlags().get(::UndeadCurse.Const.FlagForm) == "uc_form_skeleton_effect")
			return;
		return __original(_type, _volume, _pitch);
	}

	// Hardened направляет любое лечение в recoverHitpoints и пишет ХП напрямую, минуя наш setHitpoints.
	// У нежити лечение — это снятие выносливости (с тем же множителем лечения Hardened).
	if ("recoverHitpoints" in q)
	{
		q.recoverHitpoints = @(__original) function( _hitpointsToRecover, _printLog = false )
		{
			if (!this.m.UC_IsDeathless) return __original(_hitpointsToRecover, _printLog);
			if (_hitpointsToRecover <= 0) return 0;
			local amount = ::Math.floor(_hitpointsToRecover * this.getCurrentProperties().HitpointRecoveryMult);
			amount = ::Math.min(amount, this.getFatigue());
			if (amount > 0) ::UndeadCurse.restore(this, amount);
			return amount;
		}
	}
});

// Отсроченная смерть (по образцу Nine Lives): живой брат рядом со скелетом с этим перком не умирает от смертельного
// удара — остаётся с 1 ХП и статусом «На краю». Раз за бой на брата. Не работает, пока скелет оглушён, прикован или в сети.
::UndeadCurse.tryDeferredDeath <- function( _actor )
{
	if (!::Tactical.isActive() || !_actor.isPlacedOnMap() || _actor.getFlags().has("undead")) return;
	if (!::MSU.isKindOf(_actor, "player") || ::LocalBlackPyramid.isPaleBrother(_actor)) return;
	if (_actor.getFlags().has("uc.DeferredDeathUsed") || _actor.getSkills().hasSkill("effects.uc_on_the_edge")) return;

	local saver = null;
	foreach (a in ::Tactical.Entities.getAdjacentActors(_actor.getTile()))
	{
		if (!::UndeadCurse.hasActivePerk(a, "perk.uc_deferred_death") || !a.isAlliedWith(_actor)) continue;
		local p = a.getCurrentProperties();
		if (p.IsStunned || p.IsRooted) continue;
		saver = a;
		break;
	}
	if (saver == null) return;

	_actor.getFlags().set("uc.DeferredDeathUsed", true);
	_actor.m.Hitpoints = 1;
	_actor.getSkills().add(::new("scripts/skills/effects/uc_on_the_edge_effect"));
	if (!_actor.isHiddenToPlayer())
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(saver) + ::UndeadCurse.L(" holds ", " удерживает ", "扶住了") + ::Const.UI.getColorizedEntityName(_actor) + ::UndeadCurse.L(" on the edge of death", " на краю смерти", "，使其免于濒死"));
}

// Перевязка снимает «На краю» (ванильный навык перевязки союзника).
::UndeadCurse.MH.hook("scripts/skills/actives/bandage_ally_skill", function(q) {
	q.onUse = @(__original) function( _user, _targetTile )
	{
		local ret = __original(_user, _targetTile);
		if (_targetTile != null && _targetTile.IsOccupiedByActor)
		{
			local target = _targetTile.getEntity();
			if (target.getSkills().hasSkill("effects.uc_on_the_edge"))
			{
				target.getSkills().removeByID("effects.uc_on_the_edge");
				::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(target) + ::UndeadCurse.L(" is bandaged and pulled back from the edge of death", " перевязан и вырван с края смерти", "已被包扎，暂时脱离濒死状态"));
			}
		}
		return ret;
	}
});
