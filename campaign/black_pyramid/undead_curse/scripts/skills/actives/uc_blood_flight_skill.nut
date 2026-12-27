// Кровавый полёт — врождённая активка некросаванта, на основе ванильного Darkflight
// (анимация, звук, частицы, телепорт без атак по возможности). Только в лёгкой броне.
// С перком Дитя Ночи: полностью без брони — на 1 клетку дальше (днём и ночью).
this.uc_blood_flight_skill <- this.inherit("scripts/skills/actives/darkflight", {
	m = {},
	function create()
	{
		this.darkflight.create();
		this.m.ID = "actives.uc_blood_flight";
		this.m.Name = ::UndeadCurse.L("Blood Flight", "Кровавый полёт", "血蝠飞行");
		this.m.Description = ::UndeadCurse.L("The necrosavant bursts into a swarm of bats and gathers again a few steps away, ignoring zones of control.", "Некросавант рассыпается стаей летучих мышей и собирается вновь в нескольких шагах, не обращая внимания на зону контроля.", "亡灵吸血鬼化作一群蝙蝠，在数格之外重新凝聚，且无视敌人的控制区域。");
		this.m.Icon = "skills/perk_612_active.png";
		this.m.IconDisabled = "skills/perk_612_active_sw.png";
		this.m.Overlay = "uc_blood_flight_skill";
		this.m.ActionPointCost = ::UndeadCurse.Const.Necrosavant.FlightAPCost;
		this.m.FatigueCost = ::UndeadCurse.Const.Necrosavant.FlightFatigueCost;
		this.m.MinRange = 1;
		this.m.MaxRange = ::UndeadCurse.Const.Necrosavant.FlightRange;
	}

	function getActor() { local c = this.getContainer(); return c == null ? null : c.getActor(); }

	function isNightBonus()
	{
		local actor = this.getActor();
		if (actor == null) return false;
		return actor.getSkills().hasSkill("perk.uc_child_of_night") && ::UndeadCurse.isFullyUnarmored(actor);
	}

	function getMaxRange()
	{
		return ::UndeadCurse.Const.Necrosavant.FlightRange + (this.isNightBonus() ? 1 : 0);
	}

	function getGearProblem()
	{
		if (this.getActor() == null) return "";
		return ::UndeadCurse.getFormGearProblem(this.getActor(), "uc_form_necrosavant_effect");
	}

	// Дитя Ночи изучен и сейчас ночь — а мешает ли броня ночному бонусу.
	function isNightPossible()
	{
		local actor = this.getActor();
		return actor != null && actor.getSkills().hasSkill("perk.uc_child_of_night");
	}

	function getTooltip()
	{
		local g = ::UndeadCurse.Const.FormGear;
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() },
			{ id = 3, type = "text", text = this.getCostString() },
			{ id = 10, type = "text", icon = "ui/icons/vision.png",
				text = ::UndeadCurse.L("Range: [color=", "Дальность: [color=", "移动距离：[color=") + ::Const.UI.Color.PositiveValue + "]" + this.getMaxRange() + ::UndeadCurse.L("[/color] tiles", "[/color] клетки", "[/color] 格") },
			{ id = 11, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("Maximum body armor weight: ", "Максимальный вес брони тела — не больше ", "身体护甲最大重量：") + g.NecroBodyWeight + ::UndeadCurse.L(", head armor: ", ", брони головы — не больше ", "，头部护甲最大重量：") + g.NecroHeadWeight + ::UndeadCurse.L(". In heavier armor the necrosavant cannot take flight.", ". В более тяжёлой броне некросавант не взлетит.", "。穿戴更重的护甲时，亡灵吸血鬼无法飞行。") }
		];
		if (this.isNightBonus())
			ret.push({ id = 12, type = "text", icon = "ui/perks/perk_611.png", text = "[color=" + ::Const.UI.Color.PositiveValue + ::UndeadCurse.L("]Child of the Night is active[/color]: flight reaches 1 tile farther", "]Активен перк Дитя Ночи[/color]: полёт на 1 клетку дальше", "]“夜之子”特技已生效[/color]：飞行距离增加 1 格") });
		else if (this.isNightPossible())
			ret.push({ id = 12, type = "text", icon = "ui/perks/perk_611.png", text = ::UndeadCurse.L("Child of the Night: armor hinders the flight. Remove it to fly farther.", "Дитя Ночи: броня мешает полёту. Снимите её, чтобы взлететь дальше.", "“夜之子”：护甲会限制飞行距离。脱下护甲即可飞得更远。") });

		ret.push({ id = 14, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("Cannot take flight while netted, rooted or stunned", "Нельзя взлететь в сети, прикованным или оглушённым", "被网住、定身或击晕时无法飞行") });
		if (this.isPinned())
			ret.push({ id = 15, type = "text", icon = "ui/icons/warning.png", text = "[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Cannot take flight now: the necrosavant is held fast[/color]", "]Сейчас взлететь нельзя: некросавант скован[/color]", "]当前无法飞行：亡灵吸血鬼被束缚[/color]") });
		local problem = this.getGearProblem();
		if (problem != "")
			ret.push({ id = 13, type = "text", icon = "ui/icons/warning.png", text = "[color=" + ::Const.UI.Color.NegativeValue + "]" + problem + "[/color]" });
		return ret;
	}

	// В сети, прикованным или оглушённым не взлететь.
	function isPinned()
	{
		if (this.getActor() == null) return false;
		local p = this.getActor().getCurrentProperties();
		return p.IsRooted || p.IsStunned;
	}

	function isUsable()
	{
		if (this.getContainer() == null) return false;
		return this.skill.isUsable() && this.getGearProblem() == "" && !this.isPinned();
	}

	function onUse( _user, _targetTile )
	{
		local tag = {
			Skill = this,
			User = _user,
			TargetTile = _targetTile,
			OnDone = this.onTeleportDone,
			OnFadeIn = this.onFadeIn,
			OnFadeDone = this.onFadeDone,
			OnTeleportStart = this.onTeleportStart,
			IgnoreColors = false
		};

		if (!_user.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer)
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + ::UndeadCurse.L(" uses Blood Flight", " использует Кровавый полёт", "使用了血蝠飞行"));

		if (_user.getTile().IsVisibleForPlayer)
		{
			foreach (p in ::Const.Tactical.DarkflightStartParticles)
				::Tactical.spawnParticleEffect(false, p.Brushes, _user.getTile(), p.Delay, p.Quantity, p.LifeTimeQuantity, p.SpawnRate, p.Stages);
			_user.storeSpriteColors();
			_user.fadeTo(::createColor("00000000"), 400);
			::Time.scheduleEvent(::TimeUnit.Virtual, 400, this.onTeleportStart, tag);
		}
		else if (_targetTile.IsVisibleForPlayer)
		{
			_user.storeSpriteColors();
			_user.fadeTo(::createColor("00000000"), 0);
			this.onTeleportStart(tag);
		}
		else
		{
			tag.IgnoreColors = true;
			this.onTeleportStart(tag);
		}
		return true;
	}
});
