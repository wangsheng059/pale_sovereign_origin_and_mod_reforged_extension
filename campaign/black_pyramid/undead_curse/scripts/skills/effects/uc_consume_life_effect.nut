// Поглощение жизни: навык (9 ОД) готовит мертвеца к следующему ходу. В СЛЕДУЮЩИЙ ход любой добивающий удар
// снимает выносливость на 50% максимального здоровья жертвы. Не добил в этот ход — ничего, эффект сгорает.
this.uc_consume_life_effect <- ::inherit("scripts/skills/skill", {
	m = { IsPrimed = false },
	function create()
	{
		this.m.ID = "effects.uc_consume_life";
		this.m.Name = ::UndeadCurse.L("Consume Life", "Поглощение жизни", "吞噬生命");
		this.m.Description = ::UndeadCurse.L("The dead man nurses his hunger. Next turn, every killing blow will drain the last of the victim's life.", "Мертвец затаил голод. В следующий ход каждое добивание вытянет из жертвы остатки жизни.", "死者压抑着饥渴。下一回合起，每次给予敌人致命一击，都会汲取受害者残余的生命。");
		this.m.Icon = "ui/perks/perk_610.png";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsActive = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsSerialized = false;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = this.m.IsPrimed
				? "[color=" + ::Const.UI.Color.PositiveValue + ::UndeadCurse.L("]Active this turn:[/color] every enemy finished off replenishes fatigue by ", "]Действует в этот ход:[/color] каждое добивание противника восполняет выносливость на ", "]本回合生效：[/color]每击杀一名敌人，恢复疲劳值：") + ::Math.round(::UndeadCurse.Const.Perks.ConsumeLifePct * 100) + ::UndeadCurse.L("% of the target's maximum hitpoints", "% от максимального здоровья цели", "（目标最大生命值的百分比）")
				: ::UndeadCurse.L("Takes effect next turn: every enemy finished off will replenish fatigue by ", "Подействует в следующий ход: каждое добивание противника восполнит выносливость на ", "下回合生效：每击杀一名敌人，将恢复疲劳值：") + ::Math.round(::UndeadCurse.Const.Perks.ConsumeLifePct * 100) + ::UndeadCurse.L("% of the target's maximum hitpoints", "% от максимального здоровья цели", "（目标最大生命值的百分比）") });
		return ret;
	}

	function onTurnStart() { this.m.IsPrimed = true; }

	function onTargetKilled( _targetEntity, _skill )
	{
		if (!this.m.IsPrimed || _targetEntity == null) return;
		local actor = this.getContainer().getActor();
		if (actor.getFatigue() <= 0) return;
		::UndeadCurse.restore(actor, _targetEntity.getHitpointsMax() * ::UndeadCurse.Const.Perks.ConsumeLifePct);
		if (!actor.isHiddenToPlayer())
		{
			::Sound.play(::MSU.Array.rand(::UndeadCurse.Const.ConsumeLifeSounds), ::Const.Sound.Volume.Skill, actor.getPos());
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" consumes the life of ", " поглощает жизнь ", "汲取了其生命：") + ::Const.UI.getColorizedEntityName(_targetEntity));
		}
	}

	// Сгорает в конце хода, в котором действовал.
	function onTurnEnd() { if (this.m.IsPrimed) this.removeSelf(); }
});
