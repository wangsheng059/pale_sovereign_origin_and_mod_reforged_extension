::UndeadCurse.DebugSkipInjuryCheck <- false;   // только для отладочной клавиши события

// В обоз сверх лимита — предмет никогда не теряется. Ванильный stash.add при
// полном обозе возвращает null (предмет пропадает); АЭОН-диск, жетон строителя
// и скелет «в мешке» — сюжетные предметы, терять их нельзя. Обоз на один вызов
// становится растягиваемым (как лут после боя) и предмет ложится в слот сверх
// лимита; игрок видит переполнение и сам освобождает место. Пустые слоты сверх
// вместимости потом убирает ::BPSmith.Pouch.compactStash (sweep перед сохранением),
// а если BP Smith нет — они просто остаются свободными.
::UndeadCurse.toStash <- function( _item )
{
	if (_item == null) return false;
	local stash = ::World.Assets.getStash();
	if (stash.add(_item) != null) return true;
	local wasResizable = stash.isResizable();
	stash.setResizable(true);
	local idx = stash.add(_item);
	stash.setResizable(wasResizable);
	if (idx == null) { ::logError("Undead Curse: could not put " + _item.getName() + " into the stash!"); return false; }
	::logInfo("Undead Curse: stash full, " + _item.getName() + " placed above the stash limit.");
	return true;
}

// Общие функции ядра. Зеркало ХП: у нежити ХП = пул − Fatigue, пул = getFatigueMax().

::UndeadCurse.isDeathless <- function( _actor )
{
	// НЕ через «"ключ" in _actor.m»: поля, добавленные хуком в прототип (q.m.UC_IsDeathless <- …), видны через
	// делегирование, но оператор in их не находит — isDeathless всегда был false (ХП не синхронизировались,
	// скелет не вставал из костей, статус морали не прятался). Читаем напрямую.
	if (_actor == null) return false;
	try { return _actor.m.UC_IsDeathless == true; } catch (err) { return false; }
}

// Выставить ХП по зеркалу. Выносливость сама по себе не убивает: минимум 1 ХП.
// Пишем m.Hitpoints напрямую, как ванильный setHitpoints: цепочка хуков setHitpoints в сборке
// (Hardened перенаправляет любой рост ХП в recoverHitpoints) не должна мешать зеркалу.
// _force — для намеренного «возвращения к жизни» (Nine Lives, Восстать из костей): тогда ХП ≤ 0 не помеха.
::UndeadCurse.syncHitpoints <- function( _actor, _force = false )
{
	if (!::UndeadCurse.isDeathless(_actor)) return;
	// Смертельный удар уже прошёл (ХП ≤ 0) или боец умирает — не «воскрешаем» его синхронизацией:
	// иначе пересчёт характеристик посреди удара вернёт 1 ХП, и мертвец останется стоять.
	// Только ХП ≤ 0: флаг IsDying может «залипнуть» (снятие с поля, оборванная смерть) — тогда ХП замерзали навсегда.
	if (_actor.m.Hitpoints <= 0 && !_force) return;
	local value = ::Math.max(1, _actor.getHitpointsMax() - _actor.getFatigue());
	if (::UndeadCurse.Const.DebugFatigueLog)
		::logInfo("[UC sync] " + _actor.getName() + ": пул " + _actor.getHitpointsMax() + " (выносл. макс " + _actor.getFatigueMax() + "), выносл. " + _actor.getFatigue() + ", ХП " + _actor.m.Hitpoints + " -> " + value);
	if (_actor.m.Hitpoints == value) return;
	_actor.m.Hitpoints = value;
	_actor.onUpdateInjuryLayer();
}

// Выставить остаток пула в долю от максимума (Nine Lives, подъём из костей).
::UndeadCurse.setPoolPct <- function( _actor, _pct )
{
	local previous = _actor.m.UC_IsSyncing;
	_actor.m.UC_IsSyncing = true;
	try { _actor.setFatigue(::Math.round(_actor.getFatigueMax() * (1.0 - _pct))); }
	catch (err) { _actor.m.UC_IsSyncing = previous; throw err; }
	_actor.m.UC_IsSyncing = previous;
	::UndeadCurse.syncHitpoints(_actor, true);   // сознательно поднимаем: встал из костей / спасла Nine Lives
}

// Вернуть выносливость (лайфлич, терпение, кости). Хук setFatigue сам пересчитает ХП.
::UndeadCurse.restore <- function( _actor, _amount )
{
	if (_amount <= 0 || !::UndeadCurse.isDeathless(_actor)) return;
	_actor.setFatigue(::Math.max(0, _actor.getFatigue() - ::Math.round(_amount)));
}

// Превращение. _formScript: "uc_form_necrosavant_effect" | "uc_form_mummy_effect" | "uc_form_skeleton_effect"
::UndeadCurse.transform <- function( _actor, _formScript )
{
	if (::LocalBlackPyramid.isPaleBrother(_actor)) return;
	local skills = _actor.getSkills();
	if (!skills.hasSkill("trait.uc_sanguine_affliction"))
		skills.add(::new("scripts/skills/traits/uc_sanguine_affliction_trait"));

	local flags = _actor.getFlags();
	if (!flags.has(::UndeadCurse.Const.FlagPoolBonus))
	{
		// Здоровье бойца на момент превращения (с трейтами и перками, напр. Колоссом) уходит в выносливость.
		// Форма ещё не выдана, поэтому getHitpointsMax() возвращает настоящее здоровье, а не пул.
		local bonus = ::Math.round(_actor.getHitpointsMax() * ::UndeadCurse.Const.PoolBonusFromHitpointsMult);
		flags.set(::UndeadCurse.Const.FlagPoolBonus, bonus);
	}

	if (!_actor.getSkills().hasSkill("effects.uc_form"))
	{
		::UndeadCurse.removeSoftInjuries(_actor);   // мёртвому сердце не нужно
		foreach (id in ::UndeadCurse.Const.TraitsRemovedOnTransform)   // мертвец не ест
			if (_actor.getSkills().hasSkill(id)) _actor.getSkills().removeByID(id);
	}
	::UndeadCurse.chooseLook(_actor, _formScript);   // вид выбирается один раз и не меняется
	if (!flags.has(::UndeadCurse.Const.FlagFormLevel)) flags.set(::UndeadCurse.Const.FlagFormLevel, _actor.getLevel());
	skills.removeByID("effects.uc_form");
	skills.collectGarbage();   // иначе add() может увидеть старую форму с тем же ID
	skills.add(::new("scripts/skills/effects/" + _formScript));
	flags.set(::UndeadCurse.Const.FlagForm, _formScript);
}

::UndeadCurse.revert <- function( _actor )
{
	_actor.getSkills().removeByID("effects.uc_form");
	_actor.getFlags().remove(::UndeadCurse.Const.FlagForm);
	::UndeadCurse.restoreOriginBackground(_actor);
}

// Строки проклятия для тултипа: Жажда, Голод, а дальше — особенности формы или (до формы) Тлен.
// Их показывает трейт «Живой Мертвец» до выбора формы и происхождение нежити после.
::UndeadCurse.getCurseLines <- function( _actor )
{
	local ret = [];
	ret.push({ id = 9, type = "text", icon = "ui/icons/asset_medicine.png",
		text = ::UndeadCurse.L("Thirst: eats no ordinary food, consumes [color=", "Жажда: не ест обычную еду, тратит [color=", "饥渴：不吃普通食物，每天消耗[color=") + ::Const.UI.Color.NegativeValue + "]" + ::UndeadCurse.Const.ThirstMedicinePerDay + ::UndeadCurse.L("[/color] medicine per day. Without medicine — Hunger: skips the first turn in battle", "[/color] медикамент(а) в день. Без медикаментов — Голод: пропуск первого хода в бою", "[/color]药剂。若没有药剂——将陷入饥饿：战斗第一回合跳过行动") });
	local flags = _actor.getFlags();
	if (flags.has(::UndeadCurse.Const.FlagHungryHum))
		ret.push({ id = 9, type = "text", icon = "ui/perks/perk_618.png", text = "[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Hunger: will skip the first turn of the next battle[/color]", "]Голод: в следующем бою пропустит первый ход[/color]", "]饥饿：下一场战斗的第一回合将跳过行动[/color]") });
	local form = _actor.getSkills().getSkillByID("effects.uc_form");
	if (form != null)
	{
		ret.extend(form.getFeatureLines());
		return ret;
	}
	local rot = flags.has(::UndeadCurse.Const.FlagRot) ? flags.getAsInt(::UndeadCurse.Const.FlagRot) : 0;
	if (rot > 0)
		ret.push({ id = 10, type = "text", icon = "ui/icons/days_wounded.png",
			text = ::UndeadCurse.L("Rot: ", "Тлен: ", "腐朽：") + rot + ::UndeadCurse.L(". Each day consumes ", ". Каждый день тратит ", "。每天消耗") + ::UndeadCurse.Const.RotHealMedicineCost
				+ ::UndeadCurse.L(" medicine and removes ", " медикаментов и снимает ", "份药剂，并消除") + ::UndeadCurse.Const.RotHealPerDay + ::UndeadCurse.L(" Rot", " Тлена", "层腐朽") });
	return ret;
}

// ── Происхождение нежити ──────────────────────────────────────────────────────
// Форма заменяет прежний фон брата (scripts/skills/backgrounds/uc_*_background). Данные прежнего фона —
// во флагах: имя для тултипа, скрипт и описание для возврата, жалованье для нового фона.
::UndeadCurse.OriginFlags <- {
	ID = "uc.Origin.ID", Script = "uc.Origin.Script", Name = "uc.Origin.Name", Description = "uc.Origin.Description",
	DailyCost = "uc.Origin.DailyCost", DailyCostMult = "uc.Origin.DailyCostMult"
};

::UndeadCurse.FormBackgrounds <- {
	uc_form_skeleton_effect = "scripts/skills/backgrounds/uc_skeleton_background",
	uc_form_mummy_effect = "scripts/skills/backgrounds/uc_mummy_background",
	uc_form_necrosavant_effect = "scripts/skills/backgrounds/uc_necrosavant_background"
};

::UndeadCurse.isUndeadBackground <- function( _bg )
{
	return _bg != null && _bg.getID().find("background.uc_") == 0;
}

// Поставить фон формы. Безопасно вызывать сколько угодно раз: если фон уже нужный — ничего не делает.
// Не вызывать во время загрузки сохранения (onAdded с IsNew == false): фон и так сохранён вместе с братом.
::UndeadCurse.applyUndeadBackground <- function( _actor )
{
	if (_actor == null || !::MSU.isKindOf(_actor, "player")) return;
	local flags = _actor.getFlags();
	if (!flags.has(::UndeadCurse.Const.FlagForm)) return;
	local form = flags.get(::UndeadCurse.Const.FlagForm);
	if (!(form in ::UndeadCurse.FormBackgrounds)) return;
	local script = ::UndeadCurse.FormBackgrounds[form];

	local old = _actor.getBackground();
	if (old != null && ::IO.scriptFilenameByHash(old.ClassNameHash) == script) return;

	// Прежний (живой) фон запоминаем один раз — смена формы отладкой не должна затереть его фоном нежити.
	if (old != null && !::UndeadCurse.isUndeadBackground(old) && !flags.has(::UndeadCurse.OriginFlags.ID))
	{
		local o = ::UndeadCurse.OriginFlags;
		flags.set(o.ID, old.getID());
		flags.set(o.Script, ::IO.scriptFilenameByHash(old.ClassNameHash));
		flags.set(o.Name, old.getName());
		try { flags.set(o.Description, old.getDescription()); } catch (err) {}
		try { flags.set(o.DailyCost, old.m.DailyCost.tofloat()); } catch (err) {}
		try { flags.set(o.DailyCostMult, old.m.DailyCostMult.tofloat()); } catch (err) {}
	}

	local bg = ::new(script);
	if (old != null) _actor.getSkills().removeByID(old.getID());
	_actor.getSkills().add(bg);
	_actor.m.Background = bg;
	try { bg.buildDescription(true); } catch (err) { ::logWarning("[UC] описание фона нежити: " + err); }
	_actor.getSkills().update();
	::logInfo("[UC] " + _actor.getName() + ": происхождение заменено на " + bg.getID());
}

// Вернуть прежний фон (снятие формы — сейчас только отладкой). Описание — то, что было у брата.
::UndeadCurse.restoreOriginBackground <- function( _actor )
{
	if (_actor == null || !::MSU.isKindOf(_actor, "player")) return;
	local o = ::UndeadCurse.OriginFlags;
	local flags = _actor.getFlags();
	local old = _actor.getBackground();
	if (!::UndeadCurse.isUndeadBackground(old) || !flags.has(o.Script)) return;

	local bg = null;
	try { bg = ::new(flags.get(o.Script)); } catch (err) { ::logWarning("[UC] прежний фон не найден: " + err); return; }
	_actor.getSkills().removeByID(old.getID());
	_actor.getSkills().add(bg);
	_actor.m.Background = bg;
	if (flags.has(o.Description)) bg.m.Description = flags.get(o.Description);
	else try { bg.buildDescription(true); } catch (err) {}
	foreach (key, flag in o) if (flags.has(flag)) flags.remove(flag);
	_actor.getSkills().update();
}

// ── Внешний вид формы ─────────────────────────────────────────────────────────
// Вид выбирается один раз при первом превращении и хранится во флагах брата,
// чтобы больше никогда не перевыбираться. Слои «tattoo_head» / «tattoo_body» игрока
// используем под детали нежити (лицо черепа, детали тела), которых у игрока нет.
::UndeadCurse.LookFlags <- {
	Body = "uc.Look.Body", Head = "uc.Look.Head",
	HeadDetail = "uc.Look.HeadDetail", BodyDetail = "uc.Look.BodyDetail",
	HeadInjury = "uc.Look.HeadInjury", BodyInjury = "uc.Look.BodyInjury",
	KeepHair = "uc.Look.KeepHair"
};

::UndeadCurse.chooseLook <- function( _actor, _form )
{
	local flags = _actor.getFlags();
	if (flags.has(::UndeadCurse.LookFlags.Body)) return;   // уже выбран — не перевыбираем

	local look = { Body = "", Head = "", HeadDetail = "", BodyDetail = "", HeadInjury = "", BodyInjury = "", KeepHair = false };
	switch (_form)
	{
		case "uc_form_skeleton_effect":
			// Как скелеты Hardened: тело 01–02, голова + отдельное «лицо» черепа 01–06.
			look.Body = "bust_skeleton_body_0" + ::Math.rand(1, 2);
			look.Head = "bust_skeleton_head";
			look.HeadDetail = "bust_skeleton_face_0" + ::Math.rand(1, 6);
			look.HeadInjury = "bust_skeleton_head_injured";
			look.BodyInjury = "bust_skeleton_body_injured";
			break;

		case "uc_form_necrosavant_effect":
			// Как некросаванты Reforged.
			look.Body = "bust_skeleton_body_05";
			// Голова Reforged есть всегда: Reforged — обязательная зависимость. Проверку кисти не делаем:
			// doesBrushExist у брата на карте мира недоступен.
			look.Head = ::Math.rand(0, 1) == 1 ? "bust_skeleton_head_05" : "bust_rf_vampire_head_01";
			if (::Math.rand(1, 100) <= 50) look.HeadDetail = "bust_skeleton_head_detail_01";
			if (::Math.rand(1, 100) <= 75) look.BodyDetail = "bust_skeleton_detail_0" + ::Math.rand(2, 3);
			look.HeadInjury = "bust_skeleton_head_05_injured";
			look.BodyInjury = "bust_skeleton_body_05_injured";
			break;

		case "uc_form_mummy_effect":
			// Как мумия Black Pyramid: тело 08, голова 09–13 (08 исключена).
			look.Body = "bust_skeleton_body_08";
			look.Head = format("bust_skeleton_head_%02d", ::Math.rand(9, 13));
			look.HeadInjury = "bust_skeleton_head_05_injured";
			look.BodyInjury = "bust_skeleton_body_08_injured";
			break;

		default:
			return;
	}

	foreach (key, flag in ::UndeadCurse.LookFlags)
		flags.set(flag, look[key]);
}

::UndeadCurse.applyLook <- function( _actor )
{
	local flags = _actor.getFlags();
	if (!flags.has(::UndeadCurse.LookFlags.Body)) return;
	local get = @(_key) flags.get(::UndeadCurse.LookFlags[_key]);
	local white = ::createColor("#ffffff");

	local setLayer = function( _name, _brush )
	{
		if (!_actor.hasSprite(_name)) return;
		local sprite = _actor.getSprite(_name);
		if (_brush == "" || _brush == null) { sprite.resetBrush(); return; }
		sprite.setBrush(_brush);
		sprite.Color = white;
		sprite.Saturation = 1.0;
	}

	setLayer("body", get("Body"));
	setLayer("head", get("Head"));
	setLayer("tattoo_head", get("HeadDetail"));
	setLayer("tattoo_body", get("BodyDetail"));
	if (_actor.hasSprite("tattoo_head")) _actor.getSprite("tattoo_head").Visible = get("HeadDetail") != "";
	if (_actor.hasSprite("tattoo_body")) _actor.getSprite("tattoo_body").Visible = get("BodyDetail") != "";

	// Слои ран: у игрока имя слоя тела может отличаться, ставим во все, что есть.
	if (_actor.hasSprite("injury")) _actor.getSprite("injury").setBrush(get("HeadInjury"));
	foreach (name in ["body_injury", "injury_body"])
		if (_actor.hasSprite(name)) _actor.getSprite(name).setBrush(get("BodyInjury"));

	// Человеческие детали убираем. Волосы оставляем только некросаванту.
	local hide = ["hair", "beard", "beard_top", "eye_rings", "closed_eyes", "dirt", "body_blood"];   // волос нет ни у одной формы

	// Кровь при ранении не летит: у скелета и мумии — костная крошка (если такой тип есть), у некросаванта — ничего.
	// Кровь как в оригинале: скелет — кости (skeleton.nut), некросавант — красная (vampire.nut),
	// мумия — костная крошка, как скелет.
	local isNecro = flags.has(::UndeadCurse.Const.FlagForm) && flags.get(::UndeadCurse.Const.FlagForm) == "uc_form_necrosavant_effect";
	_actor.m.BloodType = isNecro ? ::Const.BloodType.Red : ::Const.BloodType.Bones;   // мумия — сухая, как скелет

	::UndeadCurse.applySounds(_actor);
	foreach (name in hide)
		if (_actor.hasSprite(name)) _actor.getSprite(name).resetBrush();

	_actor.setDirty(true);
}

// Звуки формы вместо человеческих. m.Sound клонируем: массив не должен оказаться общим с другими братьями.
::UndeadCurse.applySounds <- function( _actor )
{
	local flags = _actor.getFlags();
	if (!flags.has(::UndeadCurse.Const.FlagForm)) return;
	local form = flags.get(::UndeadCurse.Const.FlagForm);
	if (!(form in ::UndeadCurse.Const.FormSounds)) return;

	_actor.m.Sound = clone _actor.m.Sound;
	foreach (event, sounds in ::UndeadCurse.Const.FormSounds[form])
		if (event in ::Const.Sound.ActorEvent) _actor.m.Sound[::Const.Sound.ActorEvent[event]] = clone sounds;
	foreach (event in ::UndeadCurse.Const.MutedHumanSounds)
		if (event in ::Const.Sound.ActorEvent) _actor.m.Sound[::Const.Sound.ActorEvent[event]] = [];
}

// ── Помощники для событий у костра ───────────────────────────────────────────
::UndeadCurse.getCursedBros <- function()
{
	return ::World.getPlayerRoster().getAll().filter(@(_, _b) _b.getSkills().hasSkill("trait.uc_sanguine_affliction"));
}

::UndeadCurse.getBrosWithBackground <- function( _ids, _exclude = null )
{
	return ::World.getPlayerRoster().getAll().filter(@(_, _b) _ids.find(_b.getBackground().getID()) != null
		&& (_exclude == null || _b.getID() != _exclude.getID()) && !_b.getSkills().hasSkill("trait.uc_sanguine_affliction"));
}

::UndeadCurse.moodLine <- function( _bro )
{
	return { id = 10, icon = ::Const.MoodStateIcon[_bro.getMoodState()], text = _bro.getName() + ::Const.MoodStateEvent[_bro.getMoodState()] };
}

// Найти в обозе первый предмет из списка ID (вино, собаки и т.п.).
::UndeadCurse.findStashItem <- function( _ids )
{
	foreach (item in ::World.Assets.getStash().getItems())
		if (item != null && _ids.find(item.getID()) != null) return item;
	return null;
}

// ── Снаряжение для врождённых активок форм ───────────────────────────────────
// Вес предмета = −StaminaModifier. Обзор шлема — поле m.Vision (штраф шлема, напр. −1, −2).
::UndeadCurse.getItemWeight <- function( _actor, _slot )
{
	local item = _actor.getItems().getItemAtSlot(_slot);
	return item == null ? 0 : -item.getStaminaModifier();
}

::UndeadCurse.getHelmetVision <- function( _actor )
{
	local helmet = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Head);
	if (helmet == null) return 0;
	try { return helmet.m.Vision; } catch (err) { return 0; }
}

// Возвращает "" если активка формы доступна, иначе причину для тултипа.
::UndeadCurse.getFormGearProblem <- function( _actor, _form )
{
	local g = ::UndeadCurse.Const.FormGear;
	switch (_form)
	{
		case "uc_form_necrosavant_effect":
			if (::UndeadCurse.getItemWeight(_actor, ::Const.ItemSlot.Body) > g.NecroBodyWeight
				|| ::UndeadCurse.getItemWeight(_actor, ::Const.ItemSlot.Head) > g.NecroHeadWeight)
				return ::UndeadCurse.L("Maximum body armor weight: ", "Максимальный вес брони тела — не больше ", "身体护甲最大重量：") + g.NecroBodyWeight + ::UndeadCurse.L(", head armor: ", ", брони головы — не больше ", "，头部护甲最大重量：") + g.NecroHeadWeight + ::UndeadCurse.L(". In heavier armor the necrosavant cannot take flight.", ". В более тяжёлой броне некросавант не взлетит.", "。穿戴更重的护甲时，死灵吸血鬼无法飞行。");
			return "";
		case "uc_form_mummy_effect":
			if (_actor.getItems().getItemAtSlot(::Const.ItemSlot.Body) != null || _actor.getItems().getItemAtSlot(::Const.ItemSlot.Head) != null)
				return ::UndeadCurse.L("Funeral Shrouds cannot be wrapped over armor: remove your armor and helmet", "Погребальные Пелены не наложить поверх брони: снимите броню и шлем", "裹尸布无法覆盖在护甲外：请脱下护甲和头盔");
			return "";
		case "uc_form_skeleton_effect":
			local off = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
			if (off != null && off.isItemType(::Const.Items.ItemType.Shield))
				return ::UndeadCurse.L("A shield gets in the way of raising other skeletons", "Щит мешает призывать других скелетов", "盾牌会妨碍你复起其他骷髅");
			return "";
	}
	return "";
}

// Полностью без брони (для ночного бонуса полёта с Дитя Ночи).
::UndeadCurse.isFullyUnarmored <- function( _actor )
{
	local items = _actor.getItems();
	return items.getItemAtSlot(::Const.ItemSlot.Body) == null && items.getItemAtSlot(::Const.ItemSlot.Head) == null;
}

// ── Миазмы нежити (по образцу Black Pyramid / миазм скелета-жреца) ───────────
// Облако вокруг клетки на _rounds раундов. Нежить не задевает; своих живых — только без Обуздания Праха.
::UndeadCurse.releaseMiasma <- function( _actor, _center, _rounds )
{
	if (_center == null) return;
	::Sound.play(::MSU.Array.rand(["sounds/enemies/miasma_spell_01.wav", "sounds/enemies/miasma_spell_02.wav", "sounds/enemies/miasma_spell_03.wav"]),
		::Const.Sound.Volume.Skill * 1.2, _actor.getPos());

	local tiles = [_center];
	for (local i = 0; i < 6; i++)
		if (_center.hasNextTile(i)) tiles.push(_center.getNextTile(i));

	local timeout = ::Time.getRound() + _rounds;
	local p = {
		Type = "miasma",
		Tooltip = ::UndeadCurse.L("Grave miasma, deadly to any living thing", "Могильные миазмы, опасные для любого живого существа", "墓穴瘴气，对所有活物都致命"),
		IsPositive = false,
		IsAppliedAtRoundStart = false,
		IsAppliedAtTurnEnd = true,
		IsAppliedOnMovement = false,
		IsAppliedOnEnter = false,
		IsByPlayer = _actor.isPlayerControlled(),
		Timeout = timeout,
		Callback = ::Const.Tactical.Common.onApplyMiasma,
		UC_Faction = _actor.getFaction(),
		UC_Restrained = _actor.getSkills().hasSkill("perk.uc_rot_restraint"),
		function Applicable( _a )
		{
			if (_a.getFlags().has("undead")) return false;
			if (this.UC_Restrained && _a.getFaction() == this.UC_Faction) return false;
			return true;
		}
	};

	foreach (tile in tiles)
	{
		if (tile.Properties.Effect != null && tile.Properties.Effect.Type == "miasma")
		{
			tile.Properties.Effect.Timeout = ::Math.max(tile.Properties.Effect.Timeout, timeout);   // облака складываются по длительности
			continue;
		}
		if (tile.Properties.Effect != null) ::Tactical.Entities.removeTileEffect(tile);
		tile.Properties.Effect = clone p;
		local particles = [];
		foreach (mp in ::Const.Tactical.MiasmaParticles)
			particles.push(::Tactical.spawnParticleEffect(true, mp.Brushes, tile, mp.Delay, mp.Quantity, mp.LifeTimeQuantity, mp.SpawnRate, mp.Stages));
		::Tactical.Entities.addTileEffect(tile, tile.Properties.Effect, particles);
	}

	if (!_actor.isHiddenToPlayer())
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + ::UndeadCurse.L(" releases a cloud of grave miasma", " выпускает облако могильных миазм", "释放出一团墓穴瘴气"));
}

// При превращении снимаются все травмы и увечья мягких тканей — у нежити их больше нет.
// Временные: всё из списка исключений нежити (UC_Undead), постоянные: SoftPermanentInjuries.
::UndeadCurse.removeSoftInjuries <- function( _actor )
{
	local skills = _actor.getSkills();
	local soft = ::Const.Injury.ExcludedInjuries.get(::Const.Injury.ExcludedInjuries.UC_Undead);
	foreach (injury in skills.query(::Const.SkillType.TemporaryInjury))
		if (soft.find(injury.getID()) != null) skills.removeByID(injury.getID());
	foreach (id in ::UndeadCurse.Const.SoftPermanentInjuries)
		if (skills.hasSkill(id)) skills.removeByID(id);
	// Снять и ОБЛИК мягких травм: при подъёме у могилы в облик переносятся слои
	// permanent_injury_1..4 (напр. отрезанный нос), а applyLook их не трогает.
	// Сбрасываем слои и перерисовываем по реально оставшимся травмам.
	foreach (name in ["permanent_injury_1", "permanent_injury_2", "permanent_injury_3", "permanent_injury_4"])
		if (_actor.hasSprite(name)) try { _actor.getSprite(name).resetBrush(); } catch (e) {}
	try { _actor.onUpdateInjuryLayer(); } catch (e) {}
}

// Перк нежити работает только после выбора формы.
::UndeadCurse.hasActivePerk <- function( _actor, _perkID )
{
	return _actor != null && _actor.isAlive() && ::UndeadCurse.isDeathless(_actor) && _actor.getSkills().hasSkill(_perkID);
}

// Действует ли «штраф нежити» источника на цель: живая цель; своих не трогает, если у источника Обуздание Праха.
::UndeadCurse.isAffectedByUndead <- function( _source, _target )
{
	if (_target == null || !_target.isAlive() || _target.getFlags().has("undead")) return false;
	if (_target.getID() == _source.getID()) return false;
	if (_source.isAlliedWith(_target) && _source.getSkills().hasSkill("perk.uc_rot_restraint")) return false;
	return true;
}

// Раздать всем на поле скрытого менеджера аур нежити (по образцу rf_frostbound_manager Reforged).
::UndeadCurse.ensureAuraManagers <- function()
{
	if (!::Tactical.isActive()) return;
	foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
		if (a != null && a.isAlive() && !a.getSkills().hasSkill("special.uc_aura_manager"))
			a.getSkills().add(::new("scripts/skills/special/uc_aura_manager"));
}

// ── Заражённые трупы (мумия) ─────────────────────────────────────────────────
::UndeadCurse.InfectedCorpses <- [];   // { OwnerID, X, Y }

::UndeadCurse.isInfectedTile <- function( _tile )
{
	foreach (c in ::UndeadCurse.InfectedCorpses)
		if (c.X == _tile.Coords.X && c.Y == _tile.Coords.Y && c.Corpse == ::LocalBlackPyramid.usableCorpse(_tile)) return true;
	return false;
}

::UndeadCurse.infectCorpse <- function( _user, _tile )
{
	local corpse = ::LocalBlackPyramid.usableCorpse(_tile);
	if (corpse == null || !_tile.IsEmpty || ::UndeadCurse.isInfectedTile(_tile)) return false;
	// Мухи — эффект клетки с частицами, как маркер воскрешения Hardened (proxy-эффект с таймаутом).
	if (_tile.Properties.Effect == null)
	{
		local proxy = { Type = "uc_flies", Timeout = ::Time.getRound() + 2 };
		local particles = [];
		foreach (def in ::UndeadCurse.Const.FliesParticles)
			particles.push(::Tactical.spawnParticleEffect(true, def.Brushes, _tile, def.Delay, def.Quantity, def.LifeTimeQuantity, def.SpawnRate, def.Stages));
		::Tactical.Entities.addTileEffect(_tile, proxy, particles);
	}
	if (_tile.IsVisibleForPlayer)
	{
		::Sound.play(::MSU.Array.rand(["sounds/enemies/swarm_of_insects_01.wav", "sounds/enemies/swarm_of_insects_02.wav", "sounds/enemies/swarm_of_insects_03.wav"]),
			::Const.Sound.Volume.Skill, _user.getPos());
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + ::UndeadCurse.L(" infects a corpse — flies swarm above it", " заражает труп — над ним вьются мухи", "感染了一具尸体——苍蝇在尸体上方盘旋"));
	}
	::UndeadCurse.InfectedCorpses.push({ OwnerID = _user.getID(), X = _tile.Coords.X, Y = _tile.Coords.Y, Corpse = corpse });
	return true;
}

// В начале хода мумии: мухи пропадают, на её заражённых трупах загораются миазмы.
::UndeadCurse.detonateInfectedCorpses <- function( _owner )
{
	local keep = [];
	foreach (c in ::UndeadCurse.InfectedCorpses)
	{
		if (c.OwnerID != _owner.getID()) { keep.push(c); continue; }
		local tile = ::Tactical.getTile(c.X, c.Y);
		if (::LocalBlackPyramid.usableCorpse(tile) != c.Corpse) continue;
		if (tile.Properties.Effect == null) ::Tactical.Entities.removeTileEffect(tile);
		local rounds = ::UndeadCurse.Const.Mummy.MiasmaRounds + (_owner.getSkills().hasSkill(::UndeadCurse.Const.PerkResonance) ? 1 : 0);
		::UndeadCurse.releaseMiasma(_owner, tile, rounds);
	}
	::UndeadCurse.InfectedCorpses = keep;
}

// Скиллы «Власти Могилы» по форме: мумия — Заразить труп, некросавант — Укус Некросаванта.
::UndeadCurse.syncDominionSkills <- function( _actor )
{
	local skills = _actor.getSkills();
	local flags = _actor.getFlags();
	local form = flags.has(::UndeadCurse.Const.FlagForm) ? flags.get(::UndeadCurse.Const.FlagForm) : "";
	local dominion = skills.hasSkill("perk.uc_dominion");
	foreach (pair in [["uc_form_mummy_effect", "actives.uc_infect_corpse", "scripts/skills/actives/uc_infect_corpse_skill"],
	                  ["uc_form_necrosavant_effect", "actives.uc_necrosavant_bite", "scripts/skills/actives/uc_necrosavant_bite_skill"]])
	{
		local want = dominion && form == pair[0];
		if (want && !skills.hasSkill(pair[1])) skills.add(::new(pair[2]));
		if (!want && skills.hasSkill(pair[1])) skills.removeByID(pair[1]);
	}
}

// ── Помощники для сценок ─────────────────────────────────────────────────────
::UndeadCurse.getFormBros <- function( _form = null )
{
	return ::World.getPlayerRoster().getAll().filter(function( _, _b ) {
		if (!_b.getSkills().hasSkill("effects.uc_form")) return false;
		if (_form == null) return true;
		return _b.getFlags().has(::UndeadCurse.Const.FlagForm) && _b.getFlags().get(::UndeadCurse.Const.FlagForm) == _form;
	});
}

::UndeadCurse.getLivingBros <- function( _exclude = null )
{
	return ::World.getPlayerRoster().getAll().filter(@(_, _b) !_b.getSkills().hasSkill("effects.uc_form")
		&& (_exclude == null || _b.getID() != _exclude.getID()));
}

// Ближайшее поселение в пределах _range клеток (null — нет). _filter(settlement) -> bool, необязательный.
::UndeadCurse.getNearbySettlement <- function( _range, _filter = null )
{
	local playerTile = ::World.State.getPlayer().getTile();
	foreach (s in ::World.EntityManager.getSettlements())
	{
		if (s.getTile().getDistanceTo(playerTile) > _range) continue;
		if (_filter != null && !_filter(s)) continue;
		return s;
	}
	return null;
}

// Боевой пёс отряда: надет на брате или лежит в обозе. Возвращает { Item, Bro } или null.
::UndeadCurse.findWardog <- function()
{
	local ids = ["accessory.wardog", "accessory.armored_wardog", "accessory.warhound", "accessory.armored_warhound"];
	foreach (bro in ::World.getPlayerRoster().getAll())
	{
		local item = bro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
		if (item != null && ids.find(item.getID()) != null) return { Item = item, Bro = bro };
	}
	local item = ::UndeadCurse.findStashItem(ids);
	return item != null ? { Item = item, Bro = null } : null;
}

::UndeadCurse.moodAll <- function( _list, _screen, _delta, _reason, _maxLines = 4 )
{
	local shown = 0;
	foreach (bro in _list)
	{
		if (_delta >= 0) bro.improveMood(_delta, _reason); else bro.worsenMood(-_delta, _reason);
		if (shown++ < _maxLines) _screen.List.push(::UndeadCurse.moodLine(bro));
	}
}

// Отношения с фракцией поселения (для сценок).
::UndeadCurse.addTownRelation <- function( _town, _value, _reason )
{
	if (_town == null) return;
	try { ::World.FactionManager.getFaction(_town.getFaction()).addPlayerRelation(_value, _reason); }
	catch (err) { ::logWarning("[UC] отношения с поселением: " + err); }
}

// Общий каркас простых сценок: мертвец формы _form + поселение рядом (по желанию).
::UndeadCurse.pickRandom <- function( _arr ) { return _arr.len() == 0 ? null : ::MSU.Array.rand(_arr); }

// Снять часть Тлена (бальзамировщик и т.п.). Возвращает, сколько снято.
::UndeadCurse.reduceRot <- function( _bro, _amount )
{
	local flags = _bro.getFlags();
	local rot = flags.has(::UndeadCurse.Const.FlagRot) ? flags.getAsInt(::UndeadCurse.Const.FlagRot) : 0;
	local removed = ::Math.min(rot, _amount);
	if (removed <= 0) return 0;
	flags.set(::UndeadCurse.Const.FlagRot, rot - removed);
	_bro.getSkills().update();
	::UndeadCurse.syncHitpoints(_bro);
	return removed;
}

// Лог «груды костей» (отладка, см. DebugBonesLog в config.nut).
::UndeadCurse.logBones <- function( _text )
{
	if (::UndeadCurse.Const.DebugBonesLog) ::logInfo("[UC bones] " + _text);
}

// Добавить Тлен (сценки). Потолок — как у боевого Тлена.
::UndeadCurse.addRot <- function( _bro, _amount )
{
	local flags = _bro.getFlags();
	local rot = flags.has(::UndeadCurse.Const.FlagRot) ? flags.getAsInt(::UndeadCurse.Const.FlagRot) : 0;
	local cap = ::Math.floor(_bro.getFatigueMax() * ::UndeadCurse.Const.RotCapPct);
	local next = ::Math.min(cap, rot + _amount);
	flags.set(::UndeadCurse.Const.FlagRot, next);
	_bro.getSkills().update();
	::UndeadCurse.syncHitpoints(_bro);
	return next - rot;
}

// Любая еда из обоза (для сценок, где что-то портится).
::UndeadCurse.findStashFood <- function()
{
	local food = [];
	foreach (item in ::World.Assets.getStash().getItems())
		if (item != null && item.isItemType(::Const.Items.ItemType.Food)) food.push(item);
	return food.len() == 0 ? null : ::MSU.Array.rand(food);
}


// ── Risen: a brother raised as a skeleton after his death (hooks/fallen_raise.nut) ──
// Flag "uc.Risen" is set on conversion; older saves: "uc.RaiserName" is set for every
// raised brother and stays forever, so it marks them too.
::UndeadCurse.isRisen <- function( _actor )
{
	if (_actor == null) return false;
	try {
		local f = _actor.getFlags();
		return f.has("uc.Risen") || f.has("uc.RaiserName");
	} catch (e) {}
	return false;
};
