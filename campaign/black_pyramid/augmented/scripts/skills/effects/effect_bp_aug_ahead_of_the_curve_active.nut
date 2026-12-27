// =============================================================================
//  Ahead of the Curve status indicator — effects.bp_aug.ahead_of_the_curve_active
//
//  Grants bonus Melee/Ranged Skill scaling with current Initiative (10%, cap
//  +20 each). The icon appears whenever the bonus is above zero, with a live
//  tooltip. Same attach/visibility model as effects.bp_aug.monk_stance.
// =============================================================================

this.effect_bp_aug_ahead_of_the_curve_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.ahead_of_the_curve_active";
		this.m.Name  = "先发制人";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_561.png";
		this.m.IconMini = "perk_bp_ahead_of_the_curve_mini";
		this.m.Overlay = "perk_bp_ahead_of_the_curve";
		this.m.Type  = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsSerialized = false;
	}

	function findPerk( _id )
	{
		local container = this.getContainer();
		if (container == null) return null;
		foreach (s in container.m.Skills)
		{
			if (s == null) continue;
			if (s.isGarbage()) continue;
			if (s.getID() == _id) return s;
		}
		return null;
	}

	function isHidden()
	{
		local p = this.findPerk("perk.bp_aug.ahead_of_the_curve");
		if (p == null) return true;
		local bonus = ("getBonus" in p) ? p.getBonus() : 0;
		return bonus <= 0;
	}

	function getDescription()
	{
		return "主动值会转化为命中精度。加成随当前主动值变化，因此疲劳累积、主动值下降时，加成也会随之降低。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.ahead_of_the_curve");
		local bonus = (p != null && "getBonus" in p) ? p.getBonus() : 0;

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/melee_skill.png",
			text = "当前提供 [color=" + ::Const.UI.Color.PositiveValue + "]+"
				+ bonus + "[/color] 近战技能"
		});
		tooltip.push({
			id = 11, type = "text", icon = "ui/icons/ranged_skill.png",
			text = "当前提供 [color=" + ::Const.UI.Color.PositiveValue + "]+"
				+ bonus + "[/color] 远程技能（每项上限+20）"
		});

		return tooltip;
	}
});
