// ── Интеграция с Legacy: запись павшего у могилы на АЭОН-диск ─────────────────
// Включается ТОЛЬКО если установлен Legacy (include гейтится в load.nut по hasMod).
// Механика двухшаговая:
//   1) зиккурат выдаёт ПУСТОЙ диск;
//   2) у могилы «настоящий» скелет ЗАПИСЫВАЕТ на пустой диск лист павшего
//      (диск → полный, могила осквернена);
//   3) полный диск несут в зиккурат, где брат воскресает (restoreSheet + Risen).
// Полный диск можно носить и потерять. Здесь — шаги 1(дебаг)/2; шаг 3 пока дебаг-заглушка.

::UndeadCurse.AeonDiskScript <- "scripts/items/misc/uc_aeon_disk_item";
::UndeadCurse.AeonDiskID <- "misc.uc_aeon_disk";
::UndeadCurse.RecordGrave <- null;    // контекст для события event.uc_record_fallen
::UndeadCurse.ZigguratLoc <- null;    // контекст для события event.uc_ziggurat
::UndeadCurse.ZIG_DISK_DAYS <- 200;   // период выдачи пустого диска зиккуратом

// «Настоящий» скелет: умеет поднимать мёртвых, не поднят (не Risen) и не главный герой
// (главного из ростера изымать нельзя).
::UndeadCurse.getRaiserInParty <- function()
{
	foreach (b in ::World.getPlayerRoster().getAll())
	{
		if (b == null) continue;
		if (b.getFlags().has("IsPlayerCharacter")) continue;
		if (b.getSkills().hasSkill("actives.uc_raise_dead") && !::UndeadCurse.isRisen(b)) return b;
	}
	return null;
};

// Диски в обозе по состоянию.
::UndeadCurse.findEmptyAeonDisk <- function()
{
	foreach (it in ::World.Assets.getStash().getItems())
		if (it != null && it.getID() == ::UndeadCurse.AeonDiskID && !it.isRecorded()) return it;
	return null;
};
::UndeadCurse.findFullAeonDisk <- function()
{
	foreach (it in ::World.Assets.getStash().getItems())
		if (it != null && it.getID() == ::UndeadCurse.AeonDiskID && it.isRecorded()) return it;
	return null;
};

// Павшие, годные к записи на диск (общие правила): тело ещё в могиле, полный лист
// бойца, уровень не ниже порога могил Legacy (по умолчанию 8). Братская могила — тоже.
::UndeadCurse.getRaisableEntries <- function( _grave )
{
	local out = [];
	if (_grave == null || _grave.m.Entries == null) return out;
	local minLevel = 8;
	try { minLevel = ::LegacyGraves.getMinLevel(); } catch (e) {}
	foreach (e in _grave.m.Entries)
	{
		if (!("Sheet" in e) || e.Sheet == null) continue;
		if (("BodyState" in e) && e.BodyState != 0) continue;   // поднят / тела нет
		local lvl = ("Level" in e.Sheet) ? e.Sheet.Level : 0;
		if (lvl < minLevel) continue;
		out.push(e);
	}
	return out;
};

::UndeadCurse.isRaisableGrave <- function( _grave )
{
	return ::UndeadCurse.getRaisableEntries(_grave).len() > 0;
};

// Выбранный для записи павший (братская могила); null — единственный годный.
::UndeadCurse.RecordEntry <- null;

// Клик по могиле: при пустом диске + скелете предлагаем ЗАПИСАТЬ павшего.
// true = перехватили, false = обычный обряд Legacy.
::UndeadCurse.onGraveRaiseClick <- function( _grave )
{
	if (!::UndeadCurse.isRaisableGrave(_grave)) return false;      // не ветеранская запись
	if (::UndeadCurse.getRaiserInParty() == null) return false;    // нет «настоящего» скелета
	if (::UndeadCurse.findEmptyAeonDisk() == null) return false;   // нет пустого диска
	::UndeadCurse.RecordGrave = _grave;
	::World.Events.fire("event.uc_record_fallen");
	return true;
};

// Шаг 2: записать павшего из могилы на пустой диск (зовётся из события).
// Возвращает true при успехе.
::UndeadCurse.recordFromGrave <- function( _grave, _entry = null )
{
	local list = ::UndeadCurse.getRaisableEntries(_grave);
	if (list.len() == 0) return false;
	if (::UndeadCurse.getRaiserInParty() == null) return false;
	local disk = ::UndeadCurse.findEmptyAeonDisk();
	if (disk == null) return false;

	local entry = (_entry != null && list.find(_entry) != null) ? _entry : list[0];
	disk.record(entry.Name, entry.Sheet);   // диск становится полным
	entry.Sheet = null;                      // осквернить: повторно не записать (мемориал остаётся)
	// Тела в могиле больше нет. Снаряжение остаётся — могилу потом можно
	// разграбить без последствий (Legacy: BodyState 1 = поднят через диск).
	if ("BodyState" in entry) entry.BodyState = 1; else entry.BodyState <- 1;

	::logInfo("[UC] recorded " + disk.getFallenName() + " onto an AEON disc at the grave");
	return true;
};

// Шаг 3: воскрешение из полного диска (будущий зиккурат; пока зовёт дебаг-клавиша).
// Возвращает поднятого брата или null.
::UndeadCurse.raiseFromDisk <- function( _disk )
{
	if (_disk == null || !_disk.isRecorded()) return null;
	if (!("LegacyGraves" in ::getroottable()) || !("restoreSheet" in ::LegacyGraves)) return null;

	local bro = ::LegacyGraves.restoreSheet(_disk.getSheet());   // обычный голый брат
	if (bro == null) return null;

	::UndeadCurse.convertRaisedFallen(bro);          // Risen-хвост: форма скелета + флаги
	bro.getFlags().remove("uc.RisenFromDeath");      // без пост-боевого «Вернувшийся» (битва) — у нас своё
	bro.getFlags().set("uc.ZigguratReturned", true); // → событие event.uc_fallen_returned

	try { ::World.Assets.getStash().remove(_disk); } catch (e) { ::logWarning("[UC] aeon disk remove failed: " + e); }

	::logInfo("[UC] raised " + bro.getName() + " from a full AEON disc (Risen skeleton, lvl " + bro.getLevel() + ")");
	return bro;
};

// ── Зиккурат ─────────────────────────────────────────────────
::UndeadCurse.ZigguratScript <- "scripts/entity/world/locations/uc_ziggurat_location";

::UndeadCurse.findZiggurat <- function()
{
	foreach (loc in ::World.EntityManager.getLocations())
		if (loc != null && loc.getTypeID() == "location.uc_ziggurat") return loc;
	return null;
};

::UndeadCurse.ZIG_SITE_MIN <- 8;        // дальность «отметки» зиккурата от отряда, тайлов
::UndeadCurse.ZIG_SITE_MAX <- 16;
::UndeadCurse.ZIG_SITE_SETTLEMENT <- 8;  // не ближе этого к любому селу (глушь)

// Валидная клетка в кольце [min,max] от origin (дальняя «отметка на карте»), вдали от сёл.
// Кольцами наружу; внутри кольца — случайный порядок. Запасной — ближняя.
::UndeadCurse.findDistantTile <- function( _origin, _min, _max )
{
	local settlements = ::World.EntityManager.getSettlements();
	local farFromTowns = function( t ) {
		foreach (s in settlements)
			if (t.getDistanceTo(s.getTile()) < ::UndeadCurse.ZIG_SITE_SETTLEMENT) return false;
		return true;
	};
	local good = function( t ) {
		if (!farFromTowns(t)) return false;
		return ("LegacyGraves" in ::getroottable()) && ("isGoodTile" in ::LegacyGraves)
			? ::LegacyGraves.isGoodTile(t, settlements) : (!t.IsOccupied && !t.HasRoad);
	};
	local key = @(t) t.SquareCoords.X + "," + t.SquareCoords.Y;
	local visited = {}; visited[key(_origin)] <- true;
	local ring = [_origin];
	local candidates = [];
	for (local r = 0; r <= _max && ring.len() != 0; r++)
	{
		if (r >= _min) foreach (t in ring) if (good(t)) candidates.push(t);
		local next = [];
		foreach (t in ring)
			for (local d = 0; d < 6; d++)
			{
				if (!t.hasNextTile(d)) continue;
				local n = t.getNextTile(d); local k = key(n);
				if (k in visited) continue;
				visited[k] <- true; next.push(n);
			}
		ring = next;
	}
	if (candidates.len() == 0) return null;
	return candidates[::Math.rand(0, candidates.len() - 1)];
};

// Поставить зиккурат (один на отряд). _tile — конкретная клетка (дальняя «отметка»);
// null → ближняя (для дебага). _lastDiskDay — для дебага.
::UndeadCurse.spawnZiggurat <- function( _lastDiskDay = null, _finderName = "", _tile = null )
{
	if (::UndeadCurse.findZiggurat() != null) return null;   // уже есть
	local player = ::World.State.getPlayer();
	if (player == null) return null;
	local tile = _tile;
	if (tile == null)
	{
		local tiles = ("LegacyGraves" in ::getroottable()) && ("findFreeTiles" in ::LegacyGraves)
			? ::LegacyGraves.findFreeTiles(player.getTile(), 1) : [];
		if (tiles.len() == 0) { ::logWarning("[UC] no free tile for the ziggurat"); return null; }
		tile = tiles[0];
	}
	local loc = ::World.spawnLocation(::UndeadCurse.ZigguratScript, tile.Coords);
	if (loc == null) return null;
	loc.setup(_lastDiskDay, _finderName);
	return loc;
};

// Клик по зиккурату → событие взаимодействия.
::UndeadCurse.onZigguratEntered <- function( _loc )
{
	::UndeadCurse.ZigguratLoc = _loc;
	::World.Events.fire("event.uc_ziggurat");
};

// ── Зов зиккурата: скелет уходит искать его на 20 дней ───────
::UndeadCurse.ZIG_SEEK_DAYS <- 20;        // сколько дней скелет ищет зиккурат
::UndeadCurse.ZIG_SEEK_COST <- 10000;     // плата за поход скелета к зиккурату
::UndeadCurse.ZIG_SEEK_COOLDOWN <- 15;    // перезарядка события после мягкого отказа

::UndeadCurse.BuilderTokenScript <- "scripts/items/misc/uc_builder_token_item";
::UndeadCurse.BuilderTokenID <- "misc.uc_builder_token";
::UndeadCurse._restoredBuilder <- null;   // последний вернувшийся строитель (для портрета события)
::UndeadCurse._lastZiggurat <- null;      // последняя поставленная локация зиккурата (для раскрытия/камеры)

// Раскрыть зиккурат на карте и подвести к нему камеру (как событие с картой у ваниль).
::UndeadCurse.revealZiggurat <- function()
{
	local loc = ("_lastZiggurat" in ::UndeadCurse) ? ::UndeadCurse._lastZiggurat : null;
	if (loc == null) return;
	try {
		::World.uncoverFogOfWar(loc.getTile().Pos, 700.0);
		loc.getFlags().set("IsEventLocation", true);
		loc.setDiscovered(true);
		::World.getCamera().moveTo(loc);
	} catch (e) { ::logWarning("[UC] reveal ziggurat: " + e); }
};

::UndeadCurse.F_ReturnDay    <- "uc.ZigReturnDay";       // день возврата (есть флаг = поход идёт)
::UndeadCurse.F_BuilderName  <- "uc.ZigBuilderName";     // имя ушедшего скелета (для текстов)
::UndeadCurse.F_RefusedEver  <- "uc.ZigRefusedForever";  // отказ навсегда
::UndeadCurse.F_SeekCooldown <- "uc.ZigSeekCooldown";    // до какого дня событие не приходит

::UndeadCurse.isSeekInProgress <- function()
{
	return ::World.Flags.has(::UndeadCurse.F_ReturnDay);
};

// Событие-зов валидно: Legacy есть, зиккурата нет, поход не идёт, не отказано навсегда,
// перезарядка прошла, в отряде «настоящий» скелет, в казне хватает денег.
::UndeadCurse.isSeekEligible <- function()
{
	if (!("LegacyGraves" in ::getroottable())) return false;
	if (::UndeadCurse.findZiggurat() != null) return false;
	if (::UndeadCurse.isSeekInProgress()) return false;
	if (::World.Flags.has(::UndeadCurse.F_RefusedEver)) return false;
	if (::World.Flags.has(::UndeadCurse.F_SeekCooldown)
		&& ::World.getTime().Days < ::World.Flags.getAsInt(::UndeadCurse.F_SeekCooldown)) return false;
	if (::UndeadCurse.getRaiserInParty() == null) return false;
	if (::World.Assets.getMoney() < ::UndeadCurse.ZIG_SEEK_COST) return false;
	return true;
};

// Согласие: списать деньги; скелет ИЗЫМАЕТСЯ из ростера (лист → предмет-носитель в обозе,
// снаряжение → в обоз); назначить день возврата.
::UndeadCurse.startSeek <- function( _skel )
{
	if (_skel == null) return;
	local returnDay = ::World.getTime().Days + ::UndeadCurse.ZIG_SEEK_DAYS;

	local sheet = ("LegacyGraves" in ::getroottable()) && ("captureSheet" in ::LegacyGraves)
		? ::LegacyGraves.captureSheet(_skel) : null;
	if (("LegacyGraves" in ::getroottable()) && ("dropGearToStash" in ::LegacyGraves))
		::LegacyGraves.dropGearToStash(_skel);

	local token = ::new(::UndeadCurse.BuilderTokenScript);
	token.setBuilder(_skel.getName(), sheet, returnDay);
	::UndeadCurse.toStash(token);	// сверх лимита, не теряется

	::World.Flags.set(::UndeadCurse.F_ReturnDay, returnDay);
	::World.Flags.set(::UndeadCurse.F_BuilderName, _skel.getName());
	::World.Assets.addMoney(-::UndeadCurse.ZIG_SEEK_COST);

	::World.getPlayerRoster().remove(_skel);   // полностью убрать из ростера
	::logInfo("[UC] builder left to seek the ziggurat (returns day " + returnDay + "); stored on token");
};

::UndeadCurse.softRefuseSeek <- function()
{
	::World.Flags.set(::UndeadCurse.F_SeekCooldown, ::World.getTime().Days + ::UndeadCurse.ZIG_SEEK_COOLDOWN);
};

::UndeadCurse.refuseSeekForever <- function()
{
	::World.Flags.set(::UndeadCurse.F_RefusedEver, true);
};

::UndeadCurse.findBuilderToken <- function()
{
	foreach (it in ::World.Assets.getStash().getItems())
		if (it != null && it.getID() == ::UndeadCurse.BuilderTokenID) return it;
	return null;
};

::UndeadCurse.isSeekReturnDue <- function()
{
	if (!::UndeadCurse.isSeekInProgress()) return false;
	return ::World.getTime().Days >= ::World.Flags.getAsInt(::UndeadCurse.F_ReturnDay);
};

// Возврат: восстановить скелета из токена обратно в ростер, поставить зиккурат на дальней
// клетке, очистить флаги похода. Возвращает имя нашедшего (для текста события).
::UndeadCurse.completeSeek <- function()
{
	local token = ::UndeadCurse.findBuilderToken();
	local bro = null;
	if (token != null && ("LegacyGraves" in ::getroottable()) && ("restoreSheet" in ::LegacyGraves))
		bro = ::LegacyGraves.restoreSheet(token.getSheet());

	// Гарантируем форму скелета (на случай, если перк формы не пересоздал её сам).
	if (bro != null && !bro.getSkills().hasSkill("effects.uc_form"))
	{
		try {
			::UndeadCurse.transform(bro, "uc_form_skeleton_effect");
			::UndeadCurse.applyUndeadBackground(bro);
			bro.getSkills().update();
		} catch (e) { ::logWarning("[UC] builder form restore: " + e); }
	}

	local finderName = bro != null ? bro.getName()
		: (::World.Flags.has(::UndeadCurse.F_BuilderName) ? ::World.Flags.get(::UndeadCurse.F_BuilderName) : ::UndeadCurse.L("the skeleton", "скелет", "骷髅"));

	if (token != null) ::World.Assets.getStash().remove(token);
	::UndeadCurse._restoredBuilder = bro;

	// «Отметка на карте»: зиккурат встаёт на дальней клетке, раскрытой на карте.
	local player = ::World.State.getPlayer();
	local tile = player != null ? ::UndeadCurse.findDistantTile(player.getTile(), ::UndeadCurse.ZIG_SITE_MIN, ::UndeadCurse.ZIG_SITE_MAX) : null;
	// Первый диск готов сразу по нахождении; забор (collectDisk) запустит перезарядку.
	::UndeadCurse._lastZiggurat = ::UndeadCurse.spawnZiggurat(::World.getTime().Days, finderName, tile);   // tile==null → запасная ближняя
	if (::UndeadCurse._lastZiggurat != null) ::UndeadCurse._lastZiggurat.markFirstDiscReady();
	::World.Flags.remove(::UndeadCurse.F_ReturnDay);
	::World.Flags.remove(::UndeadCurse.F_BuilderName);
	::logInfo("[UC] ziggurat found by " + finderName + " at a distant site; builder restored to roster");
	return finderName;
};

// Интеграция в событие «У могилы» (Legacy): добавляем вариант «Положить АЭОН-диск
// на могилу» (когда есть ветеранская запись, «настоящий» скелет и пустой диск) и
// экран записи. Нужны точки расширения из свежего Legacy.
if (("LegacyGraves" in ::getroottable()) && ("RiteExtraOptions" in ::LegacyGraves) && ("RiteScreens" in ::LegacyGraves))
{
	::LegacyGraves.RiteExtraOptions.push(function( _event )
	{
		local g = _event.m.Grave;
		if (!::UndeadCurse.isRaisableGrave(g)) return null;         // не ветеранская запись / уже записана
		if (::UndeadCurse.getRaiserInParty() == null) return null;  // нет «настоящего» скелета
		if (::UndeadCurse.findEmptyAeonDisk() == null) return null; // нет пустого диска в обозе
		return {
			Text = ::UndeadCurse.L("Lay an AEON disc upon the grave", "Положить АЭОН-диск на могилу", "把AEON石盘放在坟上"),
			function getResult( _event )
			{
				::UndeadCurse.RecordEntry = null;
				// Братская могила с несколькими годными павшими — сначала выбор.
				return ::UndeadCurse.getRaisableEntries(_event.m.Grave).len() > 1 ? "uc_aeon_choose" : "uc_aeon_record";
			}
		};
	});

	// Выбор павшего на братской могиле (только годные по общим правилам).
	::LegacyGraves.RiteScreens.push({
		ID = "uc_aeon_choose",
		Text = "",
		Image = "",
		List = [],
		Characters = [],
		Options = [],
		function start( _event )
		{
			this.List = [];
			this.Characters = [];
			this.Text = _event.img() + ::UndeadCurse.L(
				"The disc lies on the mass grave, cold as river ice. Many rest under this earth, but the stone can hold only one of them. Whose name will the skeleton whisper?",
				"Диск лежит на братской могиле, холодный, как речной лёд. Под этой землёй покоятся многие, но камень удержит лишь одного. Чьё имя прошепчет скелет?",
				"石盘躺在乱葬坑上，冷得像河冰。许多人长眠在这片土地下，但石头只能留住其中一个。骷髅会低声念出谁的名字？");
			this.Options = [];
			local list = ::UndeadCurse.getRaisableEntries(_event.m.Grave);
			foreach (i, e in list)
			{
				if (i >= 8) break;   // не больше 8 имён на экране
				local entry = e;
				local lvl = ("Level" in e.Sheet) ? e.Sheet.Level : 0;
				this.Options.push({
					Text = e.Name + ::UndeadCurse.L(" (level " + lvl + ")", " (ур. " + lvl + ")", "（等级" + lvl + "）"),
					getResult = function( _event ) { ::UndeadCurse.RecordEntry = entry; return "uc_aeon_record"; }
				});
			}
			this.Options.push({
				Text = ::UndeadCurse.L("Take the disc back", "Забрать диск обратно", "把石盘取回"),
				function getResult( _event ) { ::UndeadCurse.RecordEntry = null; return 0; }
			});
		}
	});

	::LegacyGraves.RiteScreens.push({
		ID = "uc_aeon_record",
		Text = "",
		Image = "",
		List = [],
		Characters = [],
		Options = [],
		function start( _event )
		{
			this.List = [];
			this.Characters = [];
			this.Text = _event.img() + ::UndeadCurse.L(
				"You lay the disc upon the grave. A sharp cold breathes from it — just for an instant.",
				"Вы кладёте диск на могилу. От диска пахнуло резким холодом ...всего на мгновенье.",
				"你把石盘放在坟上。一股刺骨的寒意从中涌出——只持续了一瞬。");
			this.Options = [{
				Text = ::UndeadCurse.L("Take the disc", "Забрать диск.", "取回石盘"),
				function getResult( _event )
				{
					::UndeadCurse.recordFromGrave(_event.m.Grave, ::UndeadCurse.RecordEntry);
					::UndeadCurse.RecordEntry = null;
					return 0;
				}
			}];
		}
	});
}

/* ── ДЕБАГ-КЛАВИШИ (отключены к релизу; раскомментировать для теста) ──────────
// ВРЕМЕННО (тест):
//   Ctrl+Shift+5 — выдать один ПУСТОЙ АЭОН-диск в обоз.
//   Ctrl+Shift+4 — воскресить из первого полного диска (заглушка зиккурата).
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugAeonEmpty", "ctrl+shift+5", ::MSU.Key.State.World, function()
{
	::World.Assets.getStash().add(::new(::UndeadCurse.AeonDiskScript));
	::logInfo("[UC] debug: empty AEON disk added to stash");
	return true;
}, "UC debug: grant empty AEON disk");

::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugAeonRaise", "ctrl+shift+4", ::MSU.Key.State.World, function()
{
	local disk = ::UndeadCurse.findFullAeonDisk();
	if (disk == null) { ::logInfo("[UC] debug: no full AEON disk in stash"); return false; }
	return ::UndeadCurse.raiseFromDisk(disk) != null;
}, "UC debug: raise from a full AEON disk (ziggurat stand-in)");

// Ctrl+Shift+6 — поставить зиккурат рядом с отрядом (с готовым пустым диском сразу).
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugZiggurat", "ctrl+shift+z", ::MSU.Key.State.World, function()
{
	local raiser = ::UndeadCurse.getRaiserInParty();
	local loc = ::UndeadCurse.spawnZiggurat(::World.getTime().Days, raiser != null ? raiser.getName() : "");
	if (loc == null) { ::logInfo("[UC] debug: ziggurat already exists or no tile"); return false; }
	loc.markFirstDiscReady();   // диск готов немедленно
	::logInfo("[UC] debug: ziggurat spawned near the party (empty disc ready)");
	return true;
}, "UC debug: spawn a ziggurat near the party");

// Ctrl+Shift+7 — показать событие-зов (поиск зиккурата) сразу.
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugSeek", "ctrl+shift+x", ::MSU.Key.State.World, function()
{
	::World.Events.fire("event.uc_seek_ziggurat");
	return true;
}, "UC debug: fire the seek-ziggurat event");

// Ctrl+Shift+8 — если поход идёт, вернуть строителя немедленно (показать событие возврата).
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugSeekReturn", "ctrl+shift+c", ::MSU.Key.State.World, function()
{
	if (!::UndeadCurse.isSeekInProgress()) { ::logInfo("[UC] debug: no seek in progress"); return false; }
	::World.Flags.set(::UndeadCurse.F_ReturnDay, ::World.getTime().Days);
	::World.Events.fire("event.uc_ziggurat_found");
	return true;
}, "UC debug: force the builder to return now");

// Ctrl+Shift+V — сразу сделать случайного бойца СКЕЛЕТОМ на карте (без боя и без рандома формы).
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugMakeSkeleton", "ctrl+shift+v", ::MSU.Key.State.World, function()
{
	local pool = ::World.getPlayerRoster().getAll().filter(@(_, b) b != null && !b.getSkills().hasSkill("effects.uc_form"));
	if (pool.len() == 0) { ::logInfo("[UC] debug: no eligible brother for skeleton"); return false; }
	local bro = ::MSU.Array.rand(pool);
	::UndeadCurse.transform(bro, "uc_form_skeleton_effect");
	::UndeadCurse.applyUndeadBackground(bro);
	bro.getSkills().update();
	::logInfo("[UC] debug: " + bro.getName() + " is now a skeleton");
	return true;
}, "UC debug: make a random brother a skeleton (world map)");
── конец дебаг-клавиш ───────────────────────────────────────────────────── */
