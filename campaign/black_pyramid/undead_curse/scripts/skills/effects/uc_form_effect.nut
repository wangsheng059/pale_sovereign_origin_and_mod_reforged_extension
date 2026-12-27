// Базовый эффект формы нежити: зеркало ХП, правила выносливости, иммунитеты, раны и Тлен.
// Наследники добавляют врождённый движок выносливости и особенности формы.
this.uc_form_effect <- this.inherit("scripts/skills/skill", {
	m = {
		IsInjuryListApplied = false,
	},

	function create()
	{
		this.m.ID = "effects.uc_form";
		this.m.Name = ::UndeadCurse.L("Undead", "Нежить", "亡灵");
		this.m.Description = ::UndeadCurse.L("The curse is complete. This fighter's life is now his fatigue.", "Проклятие завершилось. Жизнь этого бойца теперь — его выносливость.", "转化仪式已经完成。这名战士将以疲劳值代替生命值承受伤害。");
		this.m.Icon = "ui/perks/perk_32.png";
		this.m.IconMini = "";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.VeryLast;
		this.m.IsActive = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsStacking = false;
		this.m.IsHidden = true;   // особенности формы показывает трейт формы на брате
	}

	function getActor()
	{
		return this.getContainer().getActor();
	}

	function getRot()
	{
		local flags = this.getActor().getFlags();
		return flags.has(::UndeadCurse.Const.FlagRot) ? flags.getAsInt(::UndeadCurse.Const.FlagRot) : 0;
	}

	function getPoolBonus()
	{
		local flags = this.getActor().getFlags();
		return flags.has(::UndeadCurse.Const.FlagPoolBonus) ? flags.getAsInt(::UndeadCurse.Const.FlagPoolBonus) : 0;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.extend(this.getFeatureLines());
		return ret;
	}

	// Строки особенностей формы — их выводит трейт формы в своём тултипе.
	function getFeatureLines()
	{
		local actor = this.getActor();
		local ret = [];
		ret.push({ id = 10, type = "text", icon = "ui/icons/fatigue.png",
			text = ::UndeadCurse.L("Pool: ", "Пул: ", "池值：") + (actor.getFatigueMax() - actor.getFatigue()) + " / " + actor.getFatigueMax() + ::UndeadCurse.L(" (hitpoints mirror the remaining pool)", " (ХП зеркалят остаток пула)", "（生命值与剩余池值同步）") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Moving and taking hits cost no fatigue; it does not recover on its own", "Движение и получение ударов не тратят выносливость; сама она не восстанавливается", "移动和受到攻击不会消耗疲劳值；疲劳值也不会自行恢复") });
		if (this.getFormWeaponText() != "")
			ret.push({ id = 13, type = "text", icon = "ui/icons/regular_damage.png",
				text = "[color=" + ::Const.UI.Color.PositiveValue + "]+" + ::Math.round((::UndeadCurse.Const.FormWeaponDamageMult - 1.0) * 100) + ::UndeadCurse.L("%[/color] damage: ", "%[/color] урона: ", "%[/color]伤害：") + this.getFormWeaponText() });
		foreach (line in this.getFormTraitLines()) ret.push(line);   // свойства формы (стрелы, огонь...)
		if (this.getRot() > 0)
			ret.push({ id = 12, type = "text", icon = "ui/icons/days_wounded.png",
				text = ::UndeadCurse.L("Rot: [color=", "Тлен: [color=", "腐朽： [color=") + ::Const.UI.Color.NegativeValue + "]-" + this.getRot() + ::UndeadCurse.L("[/color] to the pool", "[/color] к пулу", "[/color]池值") });
		return ret;
	}

	// Оружие формы: маленький бонус к урону, подсказывающий выбор оружия. Наследники переопределяют.
	function isFormWeapon( _weapon ) { return false; }
	function getFormTraitLines() { return []; }
	function getFormWeaponText() { return ""; }

	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (!_skill.isAttack()) return;
		local weapon = this.getActor().getMainhandItem();
		if (weapon != null && this.isFormWeapon(weapon))
			_properties.DamageTotalMult *= ::UndeadCurse.Const.FormWeaponDamageMult;
	}

	function applyInjuryList()
	{
		if (this.m.IsInjuryListApplied) return;
		local actor = this.getActor();
		foreach (id in ::Const.Injury.ExcludedInjuries.get(::Const.Injury.ExcludedInjuries.UC_Undead))
		{
			if (actor.m.ExcludedInjuries.find(id) == null) actor.m.ExcludedInjuries.push(id);
		}
		this.m.IsInjuryListApplied = true;
	}

	function onAdded()
	{
		local actor = this.getActor();
		actor.m.UC_IsDeathless = true;
		// Флаг нежити: миазмы (ванильные и BP) его не ранят, святая вода и перки «против нежити» — наоборот.
		actor.getFlags().add("undead");
		this.applyInjuryList();
		actor.getSkills().update();
		::UndeadCurse.syncHitpoints(actor);
		::UndeadCurse.applyLook(actor);
		if (actor.getSkills().hasSkill("actives.recover")) actor.getSkills().removeByID("actives.recover");   // передышка мертвецу не нужна
	}

	function onRemoved()
	{
		local actor = this.getActor();
		actor.m.UC_IsDeathless = false;
		actor.m.UC_Wounds = 0;
		actor.getFlags().remove("undead");
		// Список исключённых травм не откатываем: обратное превращение пока не предусмотрено.
		actor.getSkills().update();
		actor.setHitpoints(actor.getHitpointsMax());
	}

	function onUpdate( _properties )
	{
		// Страховка на случай, если onAdded не вызвался при загрузке сохранения.
		local actor = this.getActor();
		actor.m.UC_IsDeathless = true;
		this.applyInjuryList();

		_properties.Stamina += this.getPoolBonus() - this.getRot();

		_properties.FatigueReceivedPerHitMult = 0.0;
		_properties.MovementFatigueCostMult = 0.0;   // движение не тратит выносливость (ванильное свойство, см. actor.getFatigueCosts)
		_properties.FatigueRecoveryRate = 0;
		try { _properties.FatigueRecoveryRateMult = 0.0; } catch (err) {}
		_properties.FatigueToInitiativeRate = 0.0;

		_properties.IsImmuneToBleeding = true;
		_properties.IsImmuneToPoison = true;
		_properties.IsAffectedByLosingHitpoints = false;
		_properties.IsAffectedByDyingAllies = false;
		_properties.IsAffectedByFleeingAllies = false;

		_properties.IsAffectedByInjuries = true;
		_properties.ThresholdToReceiveInjuryMult *= ::UndeadCurse.Const.InjuryThresholdMult;
	}

	function onQueryTooltip( _skill, _tooltip )
	{
		if (::UndeadCurse.Const.BlockedSkills.find(_skill.getID()) != null)
			_tooltip.push({ id = 100, type = "text", icon = "ui/icons/warning.png",
				text = ::UndeadCurse.L("Not available to the undead", "Недоступно нежити", "亡灵无法使用") });
	}

	function onCombatStarted()
	{
		local actor = this.getActor();
		actor.m.UC_Wounds = 0;
		// Починка состояния после оборванной смерти (ошибка 0.20.8 с «_dead»-картинками): живой мертвец с залипшим
		// IsDying не мог жать навыки и не синхронизировал ХП.
		if (actor.m.IsDying && actor.getHitpoints() > 0) actor.m.IsDying = false;
		actor.setMoraleState(::Const.MoraleState.Ignore);   // нежить не тильтует: ни флажка, ни бегства
		::UndeadCurse.hideMoraleIcon(actor);
		if (actor.getSkills().hasSkill("actives.recover")) actor.getSkills().removeByID("actives.recover");   // мертвецу передышка не нужна
		if (!actor.getSkills().hasSkill("effects.uc_dead_kin"))
			actor.getSkills().add(::new("scripts/skills/effects/uc_dead_kin_effect"));
		::UndeadCurse.checkRevealers();
		::UndeadCurse.syncHitpoints(actor);
		::UndeadCurse.applySounds(actor);   // на случай, если фон брата переписал голос после загрузки
	}

	// Трата выносливости на удар и навык сразу отнимает ХП (движок может менять усталость в обход setFatigue).
	// (onAnySkillUsed не годится: он вызывается и при предпросмотре шанса попадания.)
	function onAnySkillExecuted( _skill, _targetTile, _targetEntity, _forFree )
	{
		local actor = this.getActor();
		if (::UndeadCurse.Const.DebugFatigueLog)
			::logInfo("[UC] " + actor.getName() + " — " + (_skill != null ? _skill.getID() : "?") + ": выносливость " + actor.getFatigue() + "/" + actor.getFatigueMax() + ", ХП до синхронизации " + actor.getHitpoints());
		::UndeadCurse.syncHitpoints(actor);
		if (_skill != null && _skill.isAttack() && ::Tactical.isActive()) ::UndeadCurse.revealBro(this.getActor());   // напал — «Свой среди мёртвых» снят
	}

	// Дополнительные точки синхронизации: свои удары (попал / промахнулся), конец хода, ожидание.
	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor ) { ::UndeadCurse.syncHitpoints(this.getActor()); }
	function onTargetMissed( _skill, _targetEntity ) { ::UndeadCurse.syncHitpoints(this.getActor()); }
	function onWaitTurn() { ::UndeadCurse.syncHitpoints(this.getActor()); }

	function onTurnStart()
	{
		::UndeadCurse.syncHitpoints(this.getActor());
		::UndeadCurse.hideMoraleIcon(this.getActor());
	}
	function onTurnEnd() { ::UndeadCurse.syncHitpoints(this.getActor()); }

	// Раны за бой переходят в Тлен; потом выносливость обнуляется, ХП = новый (уменьшенный) пул.
	function onCombatFinished()
	{
		local actor = this.getActor();
		local fullPool = actor.getFatigueMax() + this.getRot();
		local rot = ::Math.min(this.getRot() + actor.m.UC_Wounds, ::Math.floor(fullPool * ::UndeadCurse.Const.RotCapPct));
		actor.getFlags().set(::UndeadCurse.Const.FlagRot, rot);
		actor.m.UC_Wounds = 0;

		actor.getSkills().update();
		actor.m.UC_IsSyncing = true;
		actor.setFatigue(0);
		actor.m.UC_IsSyncing = false;
		::UndeadCurse.syncHitpoints(actor);
	}
});
