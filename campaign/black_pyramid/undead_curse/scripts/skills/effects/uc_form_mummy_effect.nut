// Мумия: Бинты Мумии — пропитанные магией бинты защищают части тела без брони (пул поглощения),
// пул восстанавливается только в стойке Погребальных Пелен, врождённые миазмы.
// Ловкач не действует на удары по забинтованным частям; Боевая закалка считает бинты бронёй.
this.uc_form_mummy_effect <- this.inherit("scripts/skills/effects/uc_form_effect", {
	m = {
		Shell = [0, 0],        // [Body, Head] — текущий пул скорлупы (Const.BodyPart.Body = 0, Head = 1)
		LastHitPart = 0,
		HasAttackedThisTurn = false,
	},

	function create()
	{
		this.uc_form_effect.create();
		this.m.Name = ::UndeadCurse.L("Mummy", "Мумия", "木乃伊");
		this.m.Shell = [0, 0];   // массив создаём в create(): поля m у экземпляров иначе общие
		this.m.Description = ::UndeadCurse.L("The mummy's wraps are soaked in ancient magic and take a blow as well as forged armor. Every strike it makes spends precious fatigue.", "Бинты мумии пропитаны древней магией и держат удар не хуже кованой брони. Каждый собственный удар — трата драгоценной выносливости.", "木乃伊的裹布浸透了古老魔法，坚韧程度不亚于锻造盔甲。但它每次攻击都会消耗宝贵的疲劳值。");
	}

	function getShellMax( _part )
	{
		return _part == ::Const.BodyPart.Head ? ::UndeadCurse.Const.Mummy.ShellHead : ::UndeadCurse.Const.Mummy.ShellBody;
	}

	// Бинты закрывают только ту часть тела, где нет брони: тело — без брони тела, голова — без шлема.
	function isPartCovered( _part )
	{
		local slot = _part == ::Const.BodyPart.Head ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body;
		return this.getActor().getItems().getItemAtSlot(slot) == null;
	}

	// Текущая прочность бинтов на открытых частях — для Боевой закалки.
	function getWrapsArmor()
	{
		local sum = 0;
		foreach (part in [::Const.BodyPart.Body, ::Const.BodyPart.Head])
			if (this.isPartCovered(part)) sum += this.m.Shell[part];
		return sum;
	}

	function restoreShell( _pct )
	{
		foreach (part in [::Const.BodyPart.Body, ::Const.BodyPart.Head])
		{
			local max = this.getShellMax(part);
			this.m.Shell[part] = ::Math.min(max, this.m.Shell[part] + ::Math.round(max * _pct));
		}
	}

	function getFeatureLines()
	{
		local ret = this.uc_form_effect.getFeatureLines();
		local part = function( _name, _p )
		{
			return this.isPartCovered(_p) ? _name + " " + this.m.Shell[_p] + "/" + this.getShellMax(_p) : _name + ::UndeadCurse.L(" — covered by armor", " — закрыто бронёй", "——受到护甲保护");
		}.bindenv(this);
		ret.push({ id = 20, type = "text", icon = "ui/icons/armor_body.png",
			text = ::UndeadCurse.L("Mummy Wraps: ", "Бинты Мумии: ", "木乃伊裹布：") + part(::UndeadCurse.L("body", "тело", "身体"), ::Const.BodyPart.Body) + ", " + part(::UndeadCurse.L("head", "голова", "头部"), ::Const.BodyPart.Head) });
		ret.push({ id = 21, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Hit on a wrapped part: damage taken ×", "Удар по забинтованной части: получаемый урон ×", "命中裹布覆盖部位：所受伤害 ×") + ::UndeadCurse.Const.Mummy.DamageReceivedMult });
		ret.push({ id = 23, type = "text", icon = "ui/perks/perk_598.png",
			text = ::UndeadCurse.L("Grave Miasma: ", "Могильные миазмы: ", "墓穴瘴气：") + this.getMiasmaChance() + ::UndeadCurse.L("% to release a cloud when the mummy is hit", "% выпустить облако после попадания по мумии", "% 的几率在木乃伊受到攻击时释放一团瘴气") });
		ret.push({ id = 22, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("No dodging in wraps: Nimble does not apply to hits on wrapped parts. Battle Forged counts the wraps as armor", "В бинтах не увернёшься: Ловкач не действует на удары по забинтованным частям. Боевая закалка считает бинты бронёй", "裹布限制闪避：灵巧不适用于命中裹布覆盖部位的攻击。钢铁之躯会将裹布视为护甲。") });
		return ret;
	}

	function onAdded()
	{
		this.uc_form_effect.onAdded();
		local skills = this.getActor().getSkills();
		if (!skills.hasSkill("actives.uc_funeral_shrouds"))
			skills.add(::new("scripts/skills/actives/uc_funeral_shrouds_skill"));
		::UndeadCurse.syncDominionSkills(this.getActor());
		this.restoreShell(1.0);
		this.syncMiasma();
	}

	// Врождённые миазмы: шанс после попадания по мумии (10%, с перком Могильные миазмы — 20%).
	// Свой выброс вместо порогового навыка Black Pyramid; старый навык с мумий-братьев снимаем.
	function syncMiasma()
	{
		local skills = this.getActor().getSkills();
		if (skills.hasSkill("effects.mummy_miasma_aura")) skills.removeByID("effects.mummy_miasma_aura");
	}

	function getMiasmaChance()
	{
		return this.getContainer().hasSkill("perk.uc_grave_miasma") ? ::UndeadCurse.Const.Mummy.MiasmaChancePerk : ::UndeadCurse.Const.Mummy.MiasmaChance;
	}

	function tryReleaseMiasma()
	{
		if (::Math.rand(1, 100) > this.getMiasmaChance()) return;
		local actor = this.getActor();
		if (!actor.isAlive() || actor.getTile() == null) return;
		local rounds = ::UndeadCurse.Const.Mummy.MiasmaRounds + (this.getContainer().hasSkill(::UndeadCurse.Const.PerkResonance) ? 1 : 0);
		local harvest = this.getContainer().getSkillByID("perk.uc_soul_harvest");   // Жатва душ (3 заряда): облако на ход дольше
		if (harvest != null && harvest.isFull()) rounds++;
		::UndeadCurse.releaseMiasma(actor, actor.getTile(), rounds);
	}

	function onRemoved()
	{
		this.getActor().getSkills().removeByID("actives.uc_funeral_shrouds");
		this.getActor().getSkills().removeByID("actives.uc_infect_corpse");
		this.getActor().getSkills().removeByID("effects.uc_funeral_shrouds");
		this.uc_form_effect.onRemoved();
	}

	function onUpdate( _properties )
	{
		this.uc_form_effect.onUpdate(_properties);
	}

	// Сухие бинты горят: огонь бьёт мумию сильнее.
	function isFireHit( _skill, _hitInfo )
	{
		if (_hitInfo != null && ("DamageType" in _hitInfo) && _hitInfo.DamageType == ::Const.Damage.DamageType.Burning) return true;
		return _skill != null && ("getDamageType" in _skill) && _skill.getDamageType().contains(::Const.Damage.DamageType.Burning);
	}

	function getFormTraitLines()
	{
		return [{ id = 14, type = "text", icon = "ui/icons/warning.png",
			text = ::UndeadCurse.L("Flammable Wraps: [color=", "Горючие пелены: [color=", "易燃裹布：[color=") + ::Const.UI.Color.NegativeValue + "]+" + ::Math.round((::UndeadCurse.Const.Mummy.FireDamageMult - 1.0) * 100) + ::UndeadCurse.L("%[/color] damage from fire", "%[/color] урона от огня", "%[/color] 火焰伤害") }];
	}

	// Бинты работают как броня: ванильная формула сама считает пробитие и смягчение.
	function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		if (this.isFireHit(_skill, _hitInfo)) _properties.DamageReceivedTotalMult *= ::UndeadCurse.Const.Mummy.FireDamageMult;
		if (!this.isPartCovered(_hitInfo.BodyPart)) return;
		this.m.LastHitPart = _hitInfo.BodyPart;
		_properties.Armor[_hitInfo.BodyPart] += this.m.Shell[_hitInfo.BodyPart];
		_properties.DamageReceivedTotalMult *= ::UndeadCurse.Const.Mummy.DamageReceivedMult;
	}

	// Движок списал бы броню с предмета, а предмета нет — списываем скорлупу сами.
	function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
	{
		if (_damageHitpoints > 0 || _damageArmor > 0) this.tryReleaseMiasma();

		local part = this.m.LastHitPart;
		if (!this.isPartCovered(part) || _damageArmor <= 0) return;
		this.m.Shell[part] = ::Math.max(0, this.m.Shell[part] - ::Math.round(_damageArmor));
	}

	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (_skill.isAttack()) this.m.HasAttackedThisTurn = true;
		this.uc_form_effect.onAnySkillUsed(_skill, _targetEntity, _properties);
	}

	function onTurnStart()
	{
		this.m.HasAttackedThisTurn = false;
		this.uc_form_effect.onTurnStart();
		::UndeadCurse.detonateInfectedCorpses(this.getActor());   // заражённые трупы взрываются миазмами
	}

	// Пул мумии восстанавливается только в стойке Погребальных Пелен (+5% в конце хода).
	// Бинты: ход без атаки чинит их; в стойке — и в ходы с атакой, вдвое медленнее.
	function onTurnEnd()
	{
		local inShrouds = this.getContainer().hasSkill("effects.uc_funeral_shrouds");
		if (!this.m.HasAttackedThisTurn) this.restoreShell(::UndeadCurse.Const.Mummy.ShellRegenPct);
		else if (inShrouds) this.restoreShell(::UndeadCurse.Const.Mummy.ShellRegenPct * ::UndeadCurse.Const.Mummy.ShroudsRegenMult);
		if (inShrouds)
		{
			// Пропустила ход в стойке (не потратила ни одного ОД) — бонус: 15% вместо 5%.
			local actor = this.getActor();
			local skipped = actor.getActionPoints() >= actor.getActionPointsMax();
			local pct = ::UndeadCurse.Const.Mummy.ShroudsRestorePct + (skipped ? ::UndeadCurse.Const.Mummy.ShroudsSkipBonusPct : 0.0);
			::UndeadCurse.restore(actor, actor.getFatigueMax() * pct);
		}
		this.uc_form_effect.onTurnEnd();
	}

	// Прототип: бинты полностью восстанавливаются к каждому бою (открытый вопрос в документе).
	function onCombatStarted()
	{
		this.restoreShell(1.0);
		this.m.HasAttackedThisTurn = false;
		this.syncMiasma();
		this.uc_form_effect.onCombatStarted();
	}

	function isFormWeapon( _weapon )
	{
		return _weapon.isWeaponType(::Const.Items.WeaponType.Axe) || _weapon.isWeaponType(::Const.Items.WeaponType.Spear);
	}
	function getFormWeaponText() { return ::UndeadCurse.L("axes and spears", "топоры и копья", "斧类与长矛"); }
});
