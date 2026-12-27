// Поглощение жизни: 9 ОД сейчас — эффект на СЛЕДУЮЩИЙ ход: каждое добивание сбрасывает выносливость
// на 50% максимума здоровья жертвы, с чавкающим звуком секача.
this.uc_consume_life_skill <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.uc_consume_life";
		this.m.Name = ::UndeadCurse.L("Consume Life", "Поглощение жизни", "吞噬生命");
		this.m.Description = ::UndeadCurse.L("The dead man nurses his hunger. Next turn, every killing blow will drain the last of the victim's life.", "Мертвец затаивает голод. В следующий ход каждое добивание вытянет из жертвы остатки жизни.", "死者压抑着饥饿。下一回合，每次给予敌人致命一击时，都会汲取受害者最后的生命力。");
		this.m.Icon = "skills/perk_610_active.png";
		this.m.IconDisabled = "skills/perk_610_active_sw.png";
		this.m.Overlay = "uc_consume_life_skill";
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = false;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.ActionPointCost = ::UndeadCurse.Const.Perks.ConsumeAPCost;
		this.m.FatigueCost = 0;
		this.m.MinRange = 0;
		this.m.MaxRange = 0;
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("During the next turn, every enemy finished off replenishes the undead's fatigue by ", "В следующий ход каждое добивание противника восполняет выносливость нежити на ", "在下一回合，每击杀一名敌人，都会为不死者恢复相当于目标最大生命值") + ::Math.round(::UndeadCurse.Const.Perks.ConsumeLifePct * 100) + ::UndeadCurse.L("% of the target's maximum hitpoints. If no enemy is finished off that turn, the effect is wasted", "% от максимального здоровья цели. Если не смог добить ни одного противника за ход — эффект сгорает", "%的疲劳值。如果该回合没有击杀任何敌人，效果就会白白浪费。") });
		return ret;
	}

	function isUsable()
	{
		if (this.getContainer() == null) return false;
		local actor = this.getContainer().getActor();
		return this.skill.isUsable() && ::UndeadCurse.isDeathless(actor) && !this.getContainer().hasSkill("effects.uc_consume_life");
	}

	function onUse( _user, _targetTile )
	{
		this.getContainer().add(::new("scripts/skills/effects/uc_consume_life_effect"));
		return true;
	}
});
