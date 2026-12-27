// Происхождение нежити. После выбора формы оно заменяет прежний фон брата (мельник, наёмник, дворянин…):
// прошлая жизнь кончилась. Что остаётся от прежнего фона:
//  — дерево перков (DPF хранит его на самом брате, а не на фоне, и после найма не перестраивает);
//  — жалованье (копируется из прежнего фона при замене и хранится во флагах брата);
//  — характеристики, таланты, трейты и увечья — они тоже живут на брате.
// Что уходит: ID прежнего фона (события «для мельников», «для монахов» и т.п. брата больше не касаются),
// пассивные особенности фона и его описание. Имя и описание прежнего фона сохраняются во флагах (uc.Origin.*):
// они видны в тултипе и нужны, чтобы вернуть фон, если форму снимут (отладка).
// Наследники задают только ID, иконку и тексты формы.
this.uc_undead_background <- this.inherit("scripts/skills/backgrounds/character_background", {
	m = {},

	function create()
	{
		this.character_background.create();
		this.m.ID = "background.uc_undead";
		this.m.Name = this.getFormName();
		this.m.Icon = "ui/perks/perk_593.png";
		this.m.HiringCost = 0;
		this.m.DailyCost = 0;            // настоящее жалованье — из прежнего фона, см. syncFromOrigin
		this.m.Excluded = clone ::UndeadCurse.Const.TraitsRemovedOnTransform;   // события не выдадут мертвецу «живые» трейты
		this.m.Titles = [];
		try { this.m.IsCombatBackground = true; } catch (err) {}
		try { this.m.BackgroundDescription = this.getFormName(); } catch (err) {}
		this.m.GoodEnding = ::UndeadCurse.L("%name% left the company one night and was never seen again. They say that in some forgotten crypt an old soldier still stands guard, and he does not need to sleep.",
			"%name% однажды ночью ушёл из отряда, и больше его не видели. Говорят, в каком-то забытом склепе до сих пор стоит на часах старый солдат, которому не нужен сон.",
			"%name%某天夜里离开了战团，此后再无人见过他。据说在某座被遗忘的墓穴里，仍有一名老兵在站岗，而他不需要睡觉。");
		this.m.BadEnding = ::UndeadCurse.L("Without the company, %name% had nowhere to go. A village priest finally laid him to rest — properly, this time.",
			"Без отряда %name% оказался никому не нужен. В конце концов деревенский священник упокоил его — на этот раз как положено.",
			"失去战团后，%name%无处可去。最后，村里的牧师终于让他安息了——这一次是按规矩来的。");
	}

	// ── Тексты формы (наследники переопределяют) ─────────────────────────────
	function getFormName() { return ::UndeadCurse.L("Undead", "Нежить", "不死者"); }
	function getFormStory() { return ::UndeadCurse.L(" is one of the undead.", " — нежить.", "是亡灵的一员。"); }

	// Язык мода переключается на лету — имя и описание собираем при каждом обращении.
	function getName() { return this.getFormName(); }

	function getDescription()
	{
		local actor = this.getActorSafe();
		local name = actor != null ? actor.getName() : this.getFormName();
		return name + this.getFormStory();
	}

	function getActorSafe()
	{
		local c = this.getContainer();
		if (::MSU.isNull(c)) return null;
		local a = c.getActor();
		return ::MSU.isNull(a) ? null : a;
	}

	function getOriginName()
	{
		local actor = this.getActorSafe();
		if (actor == null || !actor.getFlags().has(::UndeadCurse.OriginFlags.Name)) return "";
		local name = actor.getFlags().get(::UndeadCurse.OriginFlags.Name);
		// Некоторые фоны (и моды) отдают имя уже с приставкой «Background: » — срезаем, чтобы не было двойной.
		foreach (prefix in ["Background: ", "Происхождение: ", "背景："])
			if (name.find(prefix) == 0) name = name.slice(prefix.len());
		return name;
	}

	// Всё о нежити — здесь: прежний фон, Жажда, Голод, Тлен и особенности формы (отдельного трейта после формы не видно).
	function getTooltip()
	{
		local ret = this.character_background.getTooltip();
		local origin = this.getOriginName();
		if (origin != "")
			ret.push({ id = 20, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("Background: ", "Происхождение: ", "背景：") + origin });
		local actor = this.getActorSafe();
		if (actor != null) ret.extend(::UndeadCurse.getCurseLines(actor));
		return ret;
	}

	// Описание движок собирает при buildDescription — отдаём текст формы (имя подставится само).
	function onBuildDescription() { return "%name%" + this.getFormStory(); }

	// Характеристики при найме не бросаются — фон выдаётся уже готовому бойцу.
	function onChangeAttributes()
	{
		return {
			Hitpoints = [0, 0], Bravery = [0, 0], Stamina = [0, 0], MeleeSkill = [0, 0], RangedSkill = [0, 0],
			MeleeDefense = [0, 0], RangedDefense = [0, 0], Initiative = [0, 0]
		};
	}
	// Внешность и снаряжение фона не трогаем: вид нежити задаёт форма (core.nut, applyLook).
	function setAppearance() {}
	function onSetAppearance() {}
	function onAddEquipment() {}

	// Жалованье прежнего фона: берём из флагов перед каждым пересчётом свойств.
	function syncFromOrigin()
	{
		local actor = this.getActorSafe();
		if (actor == null) return;
		local f = actor.getFlags();
		if (f.has(::UndeadCurse.OriginFlags.DailyCost)) this.m.DailyCost = f.get(::UndeadCurse.OriginFlags.DailyCost).tofloat();
		if (f.has(::UndeadCurse.OriginFlags.DailyCostMult))
			try { this.m.DailyCostMult = f.get(::UndeadCurse.OriginFlags.DailyCostMult).tofloat(); } catch (err) {}
	}

	function onUpdate( _properties )
	{
		this.syncFromOrigin();
		this.m.Name = this.getFormName();   // для модов, которые читают m.Name напрямую
		this.character_background.onUpdate(_properties);
	}
});

