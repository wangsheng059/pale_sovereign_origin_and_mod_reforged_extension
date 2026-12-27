// Некросавант: Кровавый Раж — урон по кровоточащим целям возвращает выносливость.
this.uc_form_necrosavant_effect <- this.inherit("scripts/skills/effects/uc_form_effect", {
	m = {},
	function create()
	{
		this.uc_form_effect.create();
		this.m.Name = ::UndeadCurse.L("Necrosavant", "Некросавант", "死灵吸血鬼");
		this.m.Description = ::UndeadCurse.L("It lives on the blood of others. To keep from crumbling, it must attack.", "Живёт чужой кровью. Чтобы не рассыпаться, он обязан атаковать.", "以他人之血为生。为了不让身体崩散，它必须不断攻击。");
	}

	function getFeatureLines()
	{
		local ret = this.uc_form_effect.getFeatureLines();
		ret.push({ id = 20, type = "text", icon = "ui/perks/perk_613.png",
			text = ::UndeadCurse.L("Blood Frenzy: hits on bleeding targets restore fatigue equal to [color=", "Кровавый Раж: удары по кровоточащим целям восстанавливают выносливость на [color=", "血之狂乱：攻击流血目标时，恢复相当于[color=") + ::Const.UI.Color.PositiveValue + "]" + ::Math.round(::UndeadCurse.Const.Necrosavant.LeechPct * 100) + ::UndeadCurse.L("%[/color] of the damage dealt; ranged attacks — [color=", "%[/color] нанесённого урона; атаки издалека — на [color=", "%[/color]所造成伤害的体力；远程攻击则恢复[color=") + ::Const.UI.Color.PositiveValue + "]" + ::Math.round(::UndeadCurse.Const.Necrosavant.LeechRangedPct * 100) + "%[/color]" });
		ret.push({ id = 21, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Any of the necrosavant's weapons opens bleeding if there is none yet: one, without stacks. With a cleaver or on a target that is already bleeding no new wound is opened — the necrosavant simply drinks", "Любое оружие некросаванта открывает кровотечение, если его ещё нет: одно, без стаков. С секачом или по уже кровоточащей цели рана не открывается повторно — некросавант просто пьёт кровь", "死灵吸血鬼的任何武器都能在目标尚未流血时造成流血：只施加一层，不会叠加。使用砍刀，或攻击已经流血的目标时，不会造成新的伤口——死灵吸血鬼只会吸血。") });
		return ret;
	}

	// Кровавый Раж. Отхил по кровоточащим целям (дальше одной клетки — вдвое слабее), со звуком высасывания крови.
	// Если на цели ещё нет кровотечения и оружие само его не открывает (не секач), пассивка открывает рану
	// один раз — без стаков. По нежити не работает.
	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		this.uc_form_effect.onTargetHit(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
		if (_damageInflictedHitpoints <= 0 || _targetEntity == null) return;
		if (_targetEntity.getFlags().has("undead")) return;
		local actor = this.getActor();
		local wasBleeding = _targetEntity.getSkills().hasSkill("effects.bleeding");

		if (wasBleeding && actor.getFatigue() > 0)
		{
			local pct = ::UndeadCurse.Const.Necrosavant.LeechPct;
			// Цель могла умереть от этого же удара: у мёртвой/снятой с поля цели клетку не спрашиваем (нативный вылет).
			local targetOnMap = _targetEntity.isAlive() && _targetEntity.isPlacedOnMap();
			if (!targetOnMap || (actor.isPlacedOnMap() && actor.getTile().getDistanceTo(_targetEntity.getTile()) > 1))
				pct = ::UndeadCurse.Const.Necrosavant.LeechRangedPct;
			::UndeadCurse.restore(actor, _damageInflictedHitpoints * pct);
			if (!actor.isHiddenToPlayer())
				::Sound.play(::MSU.Array.rand(::UndeadCurse.Const.Necrosavant.LeechSounds), ::Const.Sound.Volume.Skill, actor.getPos());
		}

		if (wasBleeding) return;
		local weapon = actor.getMainhandItem();
		if (weapon != null && weapon.isWeaponType(::Const.Items.WeaponType.Cleaver)) return;   // секач откроет рану сам
		if (_targetEntity.isAlive() && !_targetEntity.getCurrentProperties().IsImmuneToBleeding
			&& _damageInflictedHitpoints >= ::Const.Combat.MinDamageToApplyBleeding)
		{
			local effect = ::new("scripts/skills/effects/bleeding_effect");
			effect.setDamage(::UndeadCurse.Const.Necrosavant.BleedDamage);
			_targetEntity.getSkills().add(effect);
		}
	}

	function onAdded()
	{
		this.uc_form_effect.onAdded();
		local skills = this.getActor().getSkills();
		if (!skills.hasSkill("actives.uc_blood_flight"))
			skills.add(::new("scripts/skills/actives/uc_blood_flight_skill"));
		::UndeadCurse.syncDominionSkills(this.getActor());
	}

	function onRemoved()
	{
		this.getActor().getSkills().removeByID("actives.uc_blood_flight");
		this.getActor().getSkills().removeByID("actives.uc_necrosavant_bite");
		this.uc_form_effect.onRemoved();
	}

	// Секачи и мечи, кроме фехтовальных (ItemType RF_Fencing из Reforged).
	function isFormWeapon( _weapon )
	{
		if (_weapon.isWeaponType(::Const.Items.WeaponType.Cleaver)) return true;
		if (!_weapon.isWeaponType(::Const.Items.WeaponType.Sword)) return false;
		return !(("RF_Fencing" in ::Const.Items.ItemType) && _weapon.isItemType(::Const.Items.ItemType.RF_Fencing));
	}
	function getFormWeaponText() { return ::UndeadCurse.L("cleavers and swords (except fencing swords)", "секачи и мечи (кроме фехтовальных)", "砍刀和剑（不包括决斗剑）"); }
});
