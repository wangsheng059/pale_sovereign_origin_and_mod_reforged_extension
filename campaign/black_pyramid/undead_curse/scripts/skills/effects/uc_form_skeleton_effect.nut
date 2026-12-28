// Скелет: пассивной регенерации нет. «Смерть питает кости»: в конце своего хода скелет восстанавливает
// 5% пула за каждый труп рядом с собой или на своей клетке.
this.uc_form_skeleton_effect <- this.inherit("scripts/skills/effects/uc_form_effect", {
	m = {},
	function create()
	{
		this.uc_form_effect.create();
		this.m.Name = ::UndeadCurse.L("Skeleton", "Скелет", "骷髅");
		this.m.Description = ::UndeadCurse.L("Nothing but bones and stubbornness. Brittle, but tireless.", "Одни кости и упрямство. Хрупок, но не устаёт.", "只剩骨头与顽固意志。脆弱，却永不疲倦。");
	}

	function getFeatureLines()
	{
		local ret = this.uc_form_effect.getFeatureLines();
		ret.push({ id = 20, type = "text", icon = "ui/icons/fatigue.png",
			text = ::UndeadCurse.L("Death Feeds the Bones: at the end of its turn — [color=", "Смерть питает кости: в конце хода — [color=", "死亡滋养骸骨：在其回合结束时——[color=") + ::Const.UI.Color.PositiveValue + "]+" + ::Math.round(::UndeadCurse.Const.Skeleton.CorpseRestorePct * 100) + ::UndeadCurse.L("%[/color] of its maximum fatigue for every corpse adjacent to it and on its own tile", "%[/color] от своей максимальной выносливости за каждый труп рядом с собой и на своей клетке", "%[/color]疲劳值上限，附近及所在格每有一具尸体便恢复一次") });
		return ret;
	}

	function countCorpsesAround()
	{
		local actor = this.getActor();
		if (!actor.isPlacedOnMap()) return 0;
		local tile = actor.getTile();
		local n = tile.IsCorpseSpawned ? 1 : 0;
		for (local i = 0; i < 6; i++)
			if (tile.hasNextTile(i) && tile.getNextTile(i).IsCorpseSpawned) n++;
		return n;
	}

	function onTurnEnd()
	{
		local actor = this.getActor();
		if (this.getContainer().hasSkill("effects.uc_bone_pile")) { this.uc_form_effect.onTurnEnd(); return; }   // груда костей не лечится
		local n = this.countCorpsesAround();
		if (n > 0 && actor.getFatigue() > 0)
		{
			::UndeadCurse.restore(actor, actor.getFatigueMax() * ::UndeadCurse.Const.Skeleton.CorpseRestorePct * n);
			if (!actor.isHiddenToPlayer())
				::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" draws strength from the dead around it (", " набирается сил от мертвецов вокруг (", "从周围的死者身上汲取力量（") + n + ")");
		}
		this.uc_form_effect.onTurnEnd();
	}

	function isFormWeapon( _weapon ) { return _weapon.getID().find("scythe") != null; }
	function getFormWeaponText() { return ::UndeadCurse.L("scythes", "косы", "镰刀"); }

	function onAdded()
	{
		this.uc_form_effect.onAdded();
		local skills = this.getActor().getSkills();
		// Восставший из мёртвых сам мёртвых не поднимает (и мешки костей без этого навыка не работают).
		if (!skills.hasSkill("actives.uc_raise_dead") && !::UndeadCurse.isRisen(this.getActor()))
			skills.add(::new("scripts/skills/actives/uc_raise_dead_skill"));
		if (!skills.hasSkill("effects.uc_rise_from_bones"))
			skills.add(::new("scripts/skills/effects/uc_rise_from_bones_effect"));
	}

	function onRemoved()
	{
		this.getActor().getSkills().removeByID("actives.uc_raise_dead");
		this.getActor().getSkills().removeByID("effects.uc_rise_from_bones");
		this.uc_form_effect.onRemoved();
	}

	// Стрелы сквозь рёбра: меньше урона от стрелковых и колющих атак (как у ванильных скелетов, но мягче).
	function hitsThroughRibs( _skill )
	{
		if (_skill == null || !_skill.isAttack()) return false;
		if (_skill.isRanged()) return true;
		return ("getDamageType" in _skill) && _skill.getDamageType().contains(::Const.Damage.DamageType.Piercing);
	}

	function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		if (this.hitsThroughRibs(_skill)) _properties.DamageReceivedRegularMult *= ::UndeadCurse.Const.Skeleton.RibsDamageMult;
	}

	function getFormTraitLines()
	{
		local ret = [];
		local actor = this.getActor();
		if (::UndeadCurse.isRisen(actor))
		{
			local neg = ::Const.UI.Color.NegativeValue;
			ret.push({ id = 16, type = "text", icon = "ui/tooltips/warning.png",
				text = ::UndeadCurse.L("Risen from death: [color=", "Восставший из мёртвых: [color=", "死而复生：[color=") + neg + "]-" + ::Math.round((1.0 - ::UndeadCurse.Const.Skeleton.RisenXPMult) * 100)
					+ ::UndeadCurse.L("%[/color] experience. Cannot raise the dead. Of the undead perks only Living Dead and Skeleton Form are available", "%[/color] опыта. Не может поднимать мёртвых. Из перков нежити доступны только Живой Мертвец и Форма скелета", "%[/color]经验值。无法复活死者。亡灵专长中仅可使用「活死人」和「骷髅形态」") });
		}
		else
		ret.push({ id = 15, type = "text", icon = "skills/perk_619_active.png",
			text = ::UndeadCurse.L("Keeps on the field: up to ", "Держит на поле: до ", "战场上最多保留：") + ::UndeadCurse.getMinionLimit(actor) + ::UndeadCurse.L(" (minions and raised brothers). After battle, surviving minions go into free bag slots as Bags of Bones; those that do not fit crumble", " (приспешники и поднятые братья). Выжившие приспешники после боя ложатся «Мешками с костями» в свободные слоты сумки, не влезли — рассыпаются", "（包括仆从和复活的战友）。战斗结束后，存活的仆从会以「骨袋」形式放入背包空位；放不下的将化为尘土") });
		ret.push({ id = 14, type = "text", icon = "ui/icons/ranged_defense.png",
			text = ::UndeadCurse.L("Arrows Through the Ribs: [color=", "Стрелы сквозь рёбра: [color=", "箭矢穿肋：[color=") + ::Const.UI.Color.PositiveValue + "]-" + ::Math.round((1.0 - ::UndeadCurse.Const.Skeleton.RibsDamageMult) * 100) + ::UndeadCurse.L("%[/color] damage from ranged and piercing attacks", "%[/color] урона от стрелковых и колющих атак", "%[/color]远程及穿刺攻击伤害") });
		return ret;
	}

	// Скелет погиб окончательно (не встал из костей) — его приспешники рассыпаются.
	// Пока скелет лежит грудой костей, он формально жив, и приспешники держатся.
	// По образцу Black Pyramid: матка-паук при смерти перебирает своих паучков по флагу.
	function onDeath( _fatalityType )
	{
		if (!::Tactical.isActive()) return;
		local ownerID = this.getActor().getID();
		local minions = [];
		foreach (e in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
		{
			if (e == null || !e.isAlive()) continue;
			if (e.getFlags().has("uc.Minion") && e.getFlags().getAsInt("uc.MinionOwner") == ownerID) minions.push(e);
		}
		if (minions.len() == 0) return;
		if (!this.getActor().isHiddenToPlayer())
			::Tactical.EventLog.log(::UndeadCurse.L("With the death of ", "Со смертью ", "随着") + ::Const.UI.getColorizedEntityName(this.getActor()) + ::UndeadCurse.L(", his minions crumble to dust", " его приспешники рассыпаются в прах", "的死亡，其仆从也会化为尘土"));
		foreach (e in minions)
		{
			try { e.kill(null, null, ::Const.FatalityType.None); }
			catch (err) { ::logError("[UC] не удалось рассыпать приспешника: " + err); }
		}
	}

	// Восставший из мёртвых: -50% опыта.
	function onUpdate( _properties )
	{
		this.uc_form_effect.onUpdate(_properties);
		if (::UndeadCurse.isRisen(this.getActor())) _properties.XPGainMult *= ::UndeadCurse.Const.Skeleton.RisenXPMult;
	}

	function onCombatStarted()
	{
		this.uc_form_effect.onCombatStarted();
		local actor = this.getActor();
		// Старые сейвы: у восставшего мог остаться навык подъёма мёртвых — убираем.
		if (::UndeadCurse.isRisen(actor) && actor.getSkills().hasSkill("actives.uc_raise_dead"))
			actor.getSkills().removeByID("actives.uc_raise_dead");
		::UndeadCurse.migrateFlagBag(actor);
		::UndeadCurse.syncSummonSkills(actor);
	}
});
