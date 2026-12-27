// Проклятие Крови. Владелец стратегического состояния: Тлен лечится медикаментами по дням.
// Прототип: без Жажды, событий и ветки перков — только лечение Тлена.
this.uc_sanguine_affliction_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.uc_sanguine_affliction";
		this.m.Name = ::UndeadCurse.L("Living Dead", "Живой Мертвец", "活死人");
		this.m.Icon = "ui/perks/perk_593.png";   // иконка базового перка «Живой Мертвец»
		this.m.Description = ::UndeadCurse.L("Touched by an ancient curse of the undead.", "Затронут древним проклятьем нежити.", "受到古老不死诅咒的侵蚀。");
		this.m.Order = ::Const.SkillOrder.Trait - 1;
	}

	// Только при первом получении (IsNew), как фон Regent in Absentia в Reforged:
	// при загрузке сохранения дерево и перк восстанавливаются сами.
	function onAdded()
	{
		if (!this.m.IsNew) return;
		local actor = this.getContainer().getActor();
		if (!::MSU.isKindOf(actor, "player")) return;

		if (!actor.getPerkTree().hasPerkGroup("pg.uc_living_dead"))
			actor.getPerkTree().addPerkGroup("pg.uc_living_dead");

		if (!actor.getSkills().hasSkill("perk.uc_living_dead"))
			actor.getSkills().add(::new("scripts/skills/perks/perk_uc_living_dead"));   // IsRefundable = false внутри перка
	}

	// После выбора формы трейт выглядит как форма: имя, иконка, описание.
	function getFormLook()
	{
		local flags = this.getContainer().getActor().getFlags();
		if (!flags.has(::UndeadCurse.Const.FlagForm)) return null;
		local form = flags.get(::UndeadCurse.Const.FlagForm);
		return (form in ::UndeadCurse.Const.FormLook) ? ::UndeadCurse.Const.FormLook[form] : null;
	}

	function onUpdate( _properties )
	{
		// Жажда: проклятый не ест обычную еду (с момента заражения, а не с формы).
		try { _properties.DailyFood = 0.0; } catch (err) {}   // «in» на свойствах ненадёжен — пробуем напрямую

		local look = this.getFormLook();
		this.m.Name = look != null ? look.Name : ::UndeadCurse.L("Living Dead", "Живой Мертвец", "活死人");
		this.m.Icon = look != null ? look.Icon : "ui/perks/perk_593.png";
	}

	function getDescription()
	{
		local name = this.getContainer().getActor().getName();
		local look = this.getFormLook();
		if (look == null)
			return name + ::UndeadCurse.L(" is touched by an ancient curse of the undead. ", " затронут древним проклятьем нежити. ", "受到了古老不死诅咒的侵染。") + ::UndeadCurse.getLivingDeadText();
		return name + look.Text + "\n\n[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Undead abilities do not affect other undead.[/color]", "]Способности нежити не действуют на другую нежить.[/color]", "]不死者的能力不会影响其他不死者。[/color]");
	}

	function getRot()
	{
		local flags = this.getContainer().getActor().getFlags();
		return flags.has(::UndeadCurse.Const.FlagRot) ? flags.getAsInt(::UndeadCurse.Const.FlagRot) : 0;
	}

	// До выбора формы трейт виден и несёт всё о проклятии. После выбора формы он прячется: Жажда, Тлен и все
	// особенности формы показывает происхождение нежити (uc_undead_background). Механика остаётся здесь.
	function isHidden()
	{
		local c = this.getContainer();
		if (c != null && c.hasSkill("effects.uc_form")) return true;
		return this.character_trait.isHidden();
	}

	function getTooltip()
	{
		local ret = this.character_trait.getTooltip();
		ret.extend(::UndeadCurse.getCurseLines(this.getContainer().getActor()));
		return ret;
	}

	// Каждый день: сначала Жажда (медикаменты вместо еды), потом лечение Тлена у обращённых.
	// Нет медикаментов на Жажду — Голод: в первом бою брат пропустит первый ход.
	function onNewDay()
	{
		local actor = this.getContainer().getActor();
		local flags = actor.getFlags();

		// Если мертвецу уже после превращения выпал «живой» трейт (событием и т.п.) — снимаем.
		// Там же — переезд старых сохранений (до 0.29): у нежити, выбравшей форму раньше, фон ещё прежний.
		if (actor.getSkills().hasSkill("effects.uc_form"))
		{
			foreach (id in ::UndeadCurse.Const.TraitsRemovedOnTransform)
				if (actor.getSkills().hasSkill(id)) actor.getSkills().removeByID(id);
			// Не меняем фон прямо здесь: сейчас идёт обход навыков (onNewDay) — заменим сразу после него.
			::Time.scheduleEvent(::TimeUnit.Real, 1, function( _bro ) {
				if (!::MSU.isNull(_bro) && _bro.isAlive()) ::UndeadCurse.applyUndeadBackground(_bro);
			}, actor);
		}

		local thirst = flags.has(::UndeadCurse.Const.FlagStabilizedUntil) && flags.getAsInt(::UndeadCurse.Const.FlagStabilizedUntil) >= ::World.getTime().Days
			? 0 : ::UndeadCurse.Const.ThirstMedicinePerDay;
		if (thirst > 0)
		{
			if (::World.Assets.getMedicine() >= thirst)
			{
				::World.Assets.addMedicine(-thirst);
				if (flags.has(::UndeadCurse.Const.FlagHungryHum)) flags.remove(::UndeadCurse.Const.FlagHungryHum);
			}
			else
			{
				flags.set(::UndeadCurse.Const.FlagHungryHum, true);
				return;   // без медикаментов и Тлен не лечится
			}
		}

		local rot = this.getRot();
		if (rot <= 0) return;
		local cost = ::UndeadCurse.Const.RotHealMedicineCost;
		if (::World.Assets.getMedicine() < cost) return;
		::World.Assets.addMedicine(-cost);
		flags.set(::UndeadCurse.Const.FlagRot, ::Math.max(0, rot - ::UndeadCurse.Const.RotHealPerDay));
		actor.getSkills().update();
		::UndeadCurse.syncHitpoints(actor);
	}

	// Голод: в первом бою после голодного дня брат пропускает первый ход.
	function onCombatStarted()
	{
		local actor = this.getContainer().getActor();
		if (!actor.getFlags().has(::UndeadCurse.Const.FlagHungryHum)) return;
		actor.getFlags().remove(::UndeadCurse.Const.FlagHungryHum);
		if (!actor.getSkills().hasSkill("effects.stunned"))
			actor.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
	}
});
