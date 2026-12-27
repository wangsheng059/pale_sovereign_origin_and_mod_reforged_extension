// Укус Некросаванта — активка некросаванта из «Власти Могилы». Основа — ванильное очарование ведьмы
// (charm_skill: две ментальные проверки морали, иммунитет у нежити и бесстрашных, раб пропадает со смертью хозяина).
// Отличия: только вплотную (укус), звук альпа, свой статус «Подчинён»; Резонанс +1 ход; заряд Жатвы душ — сильнее проверка.
this.uc_necrosavant_bite_skill <- this.inherit("scripts/skills/actives/charm_skill", {
	m = {},
	function create()
	{
		this.charm_skill.create();
		this.m.ID = "actives.uc_necrosavant_bite";
		this.m.Name = ::UndeadCurse.L("Necrosavant's Bite", "Укус Некросаванта", "亡灵吸血鬼之咬");
		this.m.Description = ::UndeadCurse.L("The necrosavant sinks its fangs into the enemy's neck and bends it to its will.", "Некросавант впивается клыками в шею врага и подчиняет его своей воле.", "亡灵吸血鬼将尖牙刺入敌人的脖颈，使其屈服于自己的意志。");
		this.m.Icon = "skills/perk_617_active.png";
		this.m.IconDisabled = "skills/perk_617_active_sw.png";
		this.m.Overlay = "uc_necrosavant_bite_skill";
		this.m.SoundOnUse = ::UndeadCurse.Const.BiteSounds;
		this.m.SoundOnHit = ::UndeadCurse.Const.Necrosavant.LeechSounds;
		this.m.ActionPointCost = ::UndeadCurse.Const.Necrosavant.BiteAPCost;
		this.m.FatigueCost = ::UndeadCurse.Const.Necrosavant.BiteFatigueCost;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Adjacent only. The target makes two Resolve checks; if it fails, it fights for the necrosavant for 2 turns (+1 with Necrotic Resonance), acting on its own", "Только вплотную. Цель дважды проверяет решимость; провалила — сражается на стороне некросаванта 2 хода (+1 с Некротическим резонансом), под своим разумом", "仅限相邻目标。目标需进行两次决心检定；若均未抵抗成功，就会为亡灵吸血鬼作战 2 回合（拥有“坏死共鸣”时延长 1 回合），并自行行动") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("The undead, the fearless and those already subjugated are immune. With Soul Harvest at 3 charges the bite is more successful — the subjugation roll gets a bonus", "Нежить, бесстрашные и уже подчинённые иммунны. С Жатвой душ при 3 зарядах укус более успешен — бросок на подчинение проходит с бонусом", "不死生物、无畏者以及已经被支配的目标免疫此技能。灵魂收割达到 3 层充能时，撕咬更容易成功，支配检定获得加成") });
		return ret;
	}

	function isUsable()
	{
		if (this.getContainer() == null) return false;
		return this.skill.isUsable() && ::UndeadCurse.isDeathless(this.getContainer().getActor());
	}

	function isViableTarget( _user, _target )
	{
		if (_target.getFlags().has("undead")) return false;
		return this.charm_skill.isViableTarget(_user, _target);
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		if (!_targetTile.IsOccupiedByActor) return false;
		return this.isViableTarget(this.getContainer().getActor(), _targetTile.getEntity());
	}

	function onUse( _user, _targetTile )
	{
		local target = _targetTile.getEntity();
		local difficulty = ::UndeadCurse.Const.Necrosavant.BiteDifficulty;
		local harvest = this.getContainer().getSkillByID("perk.uc_soul_harvest");
		if (harvest != null && harvest.isFull()) difficulty += ::UndeadCurse.Const.Necrosavant.BiteHarvestBonus;   // Жатва душ (3 заряда)

		::Sound.play(::MSU.Array.rand(this.m.SoundOnUse), ::Const.Sound.Volume.Skill, _user.getPos());
		for (local i = 0; i < 2; i++)
		{
			if (target.checkMorale(0, difficulty, ::Const.MoraleCheckType.MentalAttack))
			{
				if (!_user.isHiddenToPlayer()) ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(target) + ::UndeadCurse.L(" resists the bite by force of will", " сопротивляется укусу силой воли", "凭借意志抵抗了撕咬"));
				return true;
			}
		}
		if (target.getCurrentProperties().IsResistantToAnyStatuses && ::Math.rand(1, 100) <= 50)
		{
			if (!_user.isHiddenToPlayer()) ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(target) + ::UndeadCurse.L(" resists the bite by its very nature", " сопротивляется укусу благодаря своей природе", "凭借自身特性抵抗了撕咬"));
			return true;
		}

		this.m.Slaves.push(target.getID());
		local effect = ::new("scripts/skills/effects/uc_subjugated_effect");
		effect.setMasterFaction(::Const.Faction.PlayerAnimals);
		effect.setMaster(this);
		target.getSkills().add(effect);
		if (this.getContainer().hasSkill(::UndeadCurse.Const.PerkResonance)) effect.addTurns(1);
		if (!_user.isHiddenToPlayer()) ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(target) + ::UndeadCurse.L(" is subjugated by the necrosavant's bite", " подчинён укусом некросаванта", "被亡灵吸血鬼的撕咬所支配"));
		_user.setCharming(true);
		return true;
	}
});
