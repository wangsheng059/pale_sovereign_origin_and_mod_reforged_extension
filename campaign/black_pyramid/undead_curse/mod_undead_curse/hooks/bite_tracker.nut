// Трекер укуса: брат, которому некросавант (или вампир-лорд Reforged) нанёс временную травму
// или удар, после которого брат пал и выжил с увечьем, получает флаги с днём укуса.
// Событие заражения приходит в тот же день, пока рана не зажила.
::UndeadCurse.isVampire <- function( _actor )
{
	if (_actor == null || !_actor.isAlive()) return false;
	local type = _actor.getType();
	if (type == ::Const.EntityType.Vampire) return true;
	if (("RF_VampireLord" in ::Const.EntityType) && type == ::Const.EntityType.RF_VampireLord) return true;
	return _actor.getFlags().has("vampire");
}

::UndeadCurse.getInjuryIDs <- function( _actor )
{
	local ret = [];
	foreach (s in _actor.getSkills().query(::Const.SkillType.TemporaryInjury))
		ret.push(s.getID());
	return ret;
}

::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
	{
		local attacker = typeof _attacker == "instance" ? _attacker.get() : _attacker;
		local track = ::MSU.isKindOf(this, "player") && ::UndeadCurse.isVampire(attacker)
			&& !::LocalBlackPyramid.isPaleBrother(this)
			&& !this.getSkills().hasSkill("trait.uc_sanguine_affliction")
			&& ("Assets" in ::World) && ::World.Assets != null;
		local before = track ? ::UndeadCurse.getInjuryIDs(this) : null;
		local permBefore = track ? this.getSkills().query(::Const.SkillType.PermanentInjury).len() : 0;

		local ret = __original(_attacker, _skill, _hitInfo);

		if (track)
		{
			local flags = this.getFlags();
			if (this.isAlive())
			{
				// Временная травма от этого удара.
				local tagged = false;
				foreach (id in ::UndeadCurse.getInjuryIDs(this))
				{
					if (before.find(id) != null) continue;
					flags.set(::UndeadCurse.Const.FlagBittenDay, ::World.getTime().Days);
					flags.set(::UndeadCurse.Const.FlagBiteInjury, id);
					tagged = true;
					if (::UndeadCurse.Const.DebugCurseLog)
						::logInfo("[UC curse] УКУС: " + this.getName() + " укушен(" + (attacker != null ? attacker.getName() : "?")
							+ ") день=" + ::World.getTime().Days + " травма=" + id + " -> флаг укуса поставлен");
					break;
				}
				if (!tagged && ::UndeadCurse.Const.DebugCurseLog)
					::logInfo("[UC curse] удар вампира по " + this.getName() + ", но НОВОЙ временной травмы нет -> флаг НЕ ставим (событие не придёт)");
			}
			else
			{
				// Пал от вампира: если после боя выживет с увечьем — это тоже заражение.
				flags.set(::UndeadCurse.Const.FlagBittenDay, ::World.getTime().Days);
				flags.set(::UndeadCurse.Const.FlagBitePermCount, permBefore);
				if (flags.has(::UndeadCurse.Const.FlagBiteInjury)) flags.remove(::UndeadCurse.Const.FlagBiteInjury);
				if (::UndeadCurse.Const.DebugCurseLog)
					::logInfo("[UC curse] УКУС(смертельный): " + this.getName() + " пал от вампира, день=" + ::World.getTime().Days
						+ " увечий до удара=" + permBefore + " -> флаг укуса поставлен (сработает, если выживет с новым увечьем)");
			}
		}
		return ret;
	}
});

// Форс-триггер события заражения после боя.
// Событие помечено IsSpecial = true, поэтому в случайном пуле мировых событий НЕ
// крутится — его обязательно форсить через ::World.Events.fire().
//
// v2: раньше проверка откладывалась через ::Time.scheduleEvent(Real, 1) прямо из
// onCombatFinished. Но onCombatFinished вызывается ДО того, как тактическое
// состояние завершится (TacticalState::onFinish идёт после него), и отложенный
// колбэк молча пропадал вместе с ним: в логе не было даже строки «после боя».
// Теперь: в onCombatFinished только ставим отметку, а саму проверку делаем в
// world_state.onUpdate — когда карта мира уже реально активна, загрузка
// завершена и не открыто ни меню, ни другое событие.
::UndeadCurse.PendingBiteCheck <- false;

::UndeadCurse.hasFreshBite <- function()
{
	local today = ::World.getTime().Days;
	foreach (bro in ::World.getPlayerRoster().getAll())
	{
		local f = bro.getFlags();
		if (!::LocalBlackPyramid.isPaleBrother(bro) && f.has(::UndeadCurse.Const.FlagBittenDay)
			&& (today - f.getAsInt(::UndeadCurse.Const.FlagBittenDay)) <= 1
			&& !bro.getSkills().hasSkill("trait.uc_sanguine_affliction"))
			return true;
	}
	return false;
};

// Сразу после боя: проверяем кризис, «использованность» и кандидата (isValid).
// Если всё сходится — НЕ показываем событие сразу, а назначаем его на брата:
// через CurseDelayHoursMin..Max игровых часов оно придёт гарантированно,
// уже без повторных проверок раны и кризиса (как ожидание посла в контракте).
// Устаревшие флаги укуса (старше окна 0–1 дн.) больше ни на что не влияют —
// событие по ним уже не придёт. Снимаем их после каждого боя, чтобы они не
// копились и не засоряли лог строками «пропуск».
::UndeadCurse.cleanStaleBites <- function()
{
	local today = ::World.getTime().Days;
	foreach (bro in ::World.getPlayerRoster().getAll())
	{
		local f = bro.getFlags();
		if (!f.has(::UndeadCurse.Const.FlagBittenDay)) continue;
		local days = today - f.getAsInt(::UndeadCurse.Const.FlagBittenDay);
		if (days >= 0 && days <= 1) continue;
		f.remove(::UndeadCurse.Const.FlagBittenDay);
		if (f.has(::UndeadCurse.Const.FlagBiteInjury))    f.remove(::UndeadCurse.Const.FlagBiteInjury);
		if (f.has(::UndeadCurse.Const.FlagBitePermCount)) f.remove(::UndeadCurse.Const.FlagBitePermCount);
		if (::UndeadCurse.Const.DebugCurseLog)
			::logInfo("[UC curse] снят устаревший флаг укуса: " + bro.getName() + " (" + days + " дн.)");
	}
};

::UndeadCurse.runBiteCheck <- function()
{
	local ev = ::World.Events.getEvent("event.uc_sanguine_affliction");
	if (ev == null)
	{
		::logError("[UC curse] событие event.uc_sanguine_affliction не найдено в менеджере событий!");
		return;
	}

	if (!::UndeadCurse.hasFreshBite()) return;   // свежих укусов нет — тихо выходим

	if (::UndeadCurse.Const.DebugCurseLog)
		::logInfo("[UC curse] после боя: есть свежий укус, проверяю условия события...");

	if (!ev.isValid())
	{
		if (::UndeadCurse.Const.DebugCurseLog)
		{
			if (!::World.FactionManager.isUndeadScourge())
				::logInfo("[UC curse]   -> НЕ придёт: кризис Нежити не активен (isUndeadScourge=false)");
			else if (::World.Flags.has(::UndeadCurse.Const.FlagCrisisInfectionUsed))
				::logInfo("[UC curse]   -> НЕ придёт: заражение уже разыграно в этом кризисе");
			else
				::logInfo("[UC curse]   -> НЕ придёт: кандидата в окне нет (проверь findBitten выше)");
		}
		return;
	}

	local bro = ev.findBitten();
	if (bro == null) return;

	local hours = ::Math.rand(::UndeadCurse.Const.CurseDelayHoursMin, ::UndeadCurse.Const.CurseDelayHoursMax);
	local due = ::Time.getVirtualTimeF() + hours * (::World.getTime().SecondsPerDay / 24.0);

	local f = bro.getFlags();
	f.set(::UndeadCurse.Const.FlagCurseDue, due);
	// Один укус — одно событие: снимаем флаги укуса и разыгрываем заражение кризиса сейчас,
	// чтобы новые укусы до срабатывания не назначили второе событие.
	if (f.has(::UndeadCurse.Const.FlagBittenDay))     f.remove(::UndeadCurse.Const.FlagBittenDay);
	if (f.has(::UndeadCurse.Const.FlagBiteInjury))    f.remove(::UndeadCurse.Const.FlagBiteInjury);
	if (f.has(::UndeadCurse.Const.FlagBitePermCount)) f.remove(::UndeadCurse.Const.FlagBitePermCount);
	::World.Flags.set(::UndeadCurse.Const.FlagCrisisInfectionUsed, true);

	if (::UndeadCurse.Const.DebugCurseLog)
		::logInfo("[UC curse]   -> заражение назначено: " + bro.getName() + ", событие через " + hours + " ч. игрового времени");
};

// Брат, у которого подошёл срок события заражения (или null).
// Флаг срока лежит на самом брате и сохраняется вместе с ним; погиб или ушёл
// из отряда — событие просто не придёт.
::UndeadCurse.findCurseDue <- function()
{
	local now = ::Time.getVirtualTimeF();
	foreach (bro in ::World.getPlayerRoster().getAll())
	{
		local f = bro.getFlags();
		if (!f.has(::UndeadCurse.Const.FlagCurseDue)) continue;
		if (::LocalBlackPyramid.isPaleBrother(bro) || bro.getSkills().hasSkill("trait.uc_sanguine_affliction"))
		{
			f.remove(::UndeadCurse.Const.FlagCurseDue);   // уже заражён другим путём
			continue;
		}
		if (f.get(::UndeadCurse.Const.FlagCurseDue) <= now) return bro;
	}
	return null;
};

::UndeadCurse.CurseDueBro <- null;   // кого показать в событии (читает onPrepare события)
::UndeadCurse.CurseScanTick <- 0;    // счётчик обновлений карты между проверками срока

::UndeadCurse.MH.hook("scripts/states/world_state", function(q) {
	q.onCombatFinished = @(__original) function()
	{
		__original();
		try { ::UndeadCurse.cleanStaleBites(); }
		catch (e) { ::logError("[UC curse] cleanStaleBites: " + e); }
		try
		{
			if (::UndeadCurse.hasFreshBite())
			{
				::UndeadCurse.PendingBiteCheck = true;
				if (::UndeadCurse.Const.DebugCurseLog)
					::logInfo("[UC curse] бой окончен, есть свежий укус -> проверка отложена до карты мира");
			}
		}
		catch (e) { ::logError("[UC curse] onCombatFinished: " + e); }
	}

	q.onUpdate = @(__original) function()
	{
		__original();

		// Ждём, пока карта мира действительно готова: без загрузочного экрана,
		// без открытых меню и без другого активного события.
		try
		{
			if (("isInLoadingScreen" in this) && this.isInLoadingScreen()) return;
			if (this.m.MenuStack != null && this.m.MenuStack.hasBacksteps()) return;
			if (("hasActiveEvent" in ::World.Events) && ::World.Events.hasActiveEvent()) return;
		}
		catch (e) {}

		// 1) Сразу после боя — проверка и назначение.
		if (::UndeadCurse.PendingBiteCheck)
		{
			::UndeadCurse.PendingBiteCheck = false;
			try { ::UndeadCurse.runBiteCheck(); }
			catch (e) { ::logError("[UC curse] runBiteCheck: " + e); }
		}

		// 2) Срок назначенного события (не каждый кадр — раз в 30 обновлений).
		::UndeadCurse.CurseScanTick++;
		if (::UndeadCurse.CurseScanTick < 30) return;
		::UndeadCurse.CurseScanTick = 0;

		try
		{
			local bro = ::UndeadCurse.findCurseDue();
			if (bro == null) return;
			::UndeadCurse.CurseDueBro = bro;
			if (::UndeadCurse.Const.DebugCurseLog)
				::logInfo("[UC curse] срок подошёл: событие заражения для " + bro.getName());
			if (::World.Events.fire("event.uc_sanguine_affliction"))
				bro.getFlags().remove(::UndeadCurse.Const.FlagCurseDue);
			::UndeadCurse.CurseDueBro = null;
		}
		catch (e) { ::UndeadCurse.CurseDueBro = null; ::logError("[UC curse] curse due: " + e); }
	}
});
