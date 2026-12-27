// Волна Ужаса: крик вокруг себя по образцу ванильного horrific_scream гейста (ментальная проверка морали),
// но не по одной цели, а по всем живым на соседних клетках. Своих тоже, если нет Обуздания Праха.
// 9 ОД; можно применять повторно — проверки складываются.
this.uc_wave_of_terror_skill <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.uc_wave_of_terror";
		this.m.Name = ::UndeadCurse.L("Wave of Terror", "Волна Ужаса", "恐惧浪潮");
		this.m.Description = ::UndeadCurse.L("The dead man lets out a wail that freezes the blood of the living.", "Мертвец издаёт вопль, от которого у живых стынет кровь.", "亡者发出一声令人毛骨悚然的哀嚎，令生者不寒而栗。");
		this.m.Icon = "skills/perk_604_active.png";
		this.m.IconDisabled = "skills/perk_604_active_sw.png";
		this.m.Overlay = "uc_wave_of_terror_skill";
		this.m.SoundOnUse = ["sounds/enemies/horrific_scream_01.wav"];
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = false;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.IsVisibleTileNeeded = false;
		this.m.ActionPointCost = ::UndeadCurse.Const.Perks.WaveAPCost;
		this.m.FatigueCost = ::UndeadCurse.Const.Perks.WaveFatigueCost;
		this.m.MinRange = 0;
		this.m.MaxRange = 0;
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/morale.png",
			text = ::UndeadCurse.L("A morale check for all living creatures adjacent to you", "Проверка морали у всех живых существ рядом с вами", "对你周围所有相邻的活物进行一次士气检定") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/warning.png",
			text = ::UndeadCurse.L("Allies are affected too. It stops affecting allies once the Restraint of Dust perk is taken", "Затрагивает и союзников. Действие на союзников прекращается, если взят перк Обуздание Праха", "盟友也会受到影响。获得“尘埃的约束”特技后，盟友将不再受影响") });
		return ret;
	}

	function isUsable()
	{
		if (this.getContainer() == null) return false;
		return this.skill.isUsable() && ::UndeadCurse.isDeathless(this.getContainer().getActor());
	}

	function onUse( _user, _targetTile )
	{
		if (!_user.isHiddenToPlayer())
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + ::UndeadCurse.L(" unleashes a Wave of Terror", " издаёт Волну Ужаса", " 释放了恐惧浪潮"));
		foreach (a in ::Tactical.Entities.getAdjacentActors(_user.getTile()))
		{
			if (!::UndeadCurse.isAffectedByUndead(_user, a)) continue;
			a.checkMorale(-1, 0, ::Const.MoraleCheckType.MentalAttack);
		}
		return true;
	}
});
