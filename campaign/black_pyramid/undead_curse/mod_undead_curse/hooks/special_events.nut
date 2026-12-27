// ── Особые события: регистрация в менеджере событий (0.31.1) ─────────────────
// Флаг m.IsSpecial = true САМ ПО СЕБЕ событие не запускает. Ванильный
// event_manager каждый кадр проверяет только события из своего списка
// m.SpecialEvents (их туда кладёт addSpecialEvent, ваниль — в event_manager.create);
// всё остальное идёт в случайный пул по очкам (Score), а у наших событий очков 0 —
// пул их пропускает. Ни MSU, ни Reforged, ни Hardened чужие события в этот список
// не добавляют (проверено по исходникам). Поэтому «скелет просит искать зиккурат»,
// «скелет вернулся» и «Вернувшийся» в обычной игре не приходили никогда — только
// по отладочным клавишам. То же с «Пробуждением» и «Возвращённым».
// (Заражение uc_sanguine_affliction мод вызывает сам — оно работало и так.)
// После регистрации менеджер сам проверяет isValid() каждый кадр на карте мира и
// открывает событие сразу (если нельзя — повторяет через 4 с: бой, меню, враг рядом).
// «Пробуждение» после выбора формы, «Вернувшийся» (поднятый скелетом в бою),
// «Возвращённый» (поднятый из АЭОН-диска у зиккурата): их isValid() смотрит только
// флаги бойцов в ростере — безопасно и без Legacy.
::UndeadCurse.SpecialEvents <- ["event.uc_form_awakening", "event.uc_fallen_risen", "event.uc_fallen_returned"];
// Зиккурат: isValid() этих событий зовёт функции из hooks/legacy_graves.nut,
// которые есть только с Legacy.
if (::Hooks.hasMod("mod_legacy"))
{
	::UndeadCurse.SpecialEvents.push("event.uc_seek_ziggurat");
	::UndeadCurse.SpecialEvents.push("event.uc_ziggurat_found");
}

::UndeadCurse.MH.hook("scripts/events/event_manager", function(q) {
	q.create = @(__original) function()
	{
		__original();
		foreach (id in ::UndeadCurse.SpecialEvents)
		{
			if (this.getEvent(id) == null) { ::logWarning("[UC] special event not found: " + id); continue; }
			if (this.m.SpecialEvents.find(id) == null) this.addSpecialEvent(id);
		}
	}
});
