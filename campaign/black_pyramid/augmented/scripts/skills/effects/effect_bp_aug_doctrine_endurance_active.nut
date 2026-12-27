// =============================================================================
//  Doctrine of Endurance status indicator — effects.bp_aug.doctrine_endurance_active
//
//  Doctrine of Endurance is an always-on passive (Stun immunity plus a
//  Resolve-scaled damage reduction), so this icon is shown whenever the perk
//  is owned. The tooltip reports the live reduction percentage. Same
//  attach/visibility model as effects.bp_aug.monk_stance.
// =============================================================================

this.effect_bp_aug_doctrine_endurance_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.doctrine_endurance_active";
		this.m.Name  = "坚忍教义";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_563.png";
		this.m.IconMini = "perk_bp_doctrine_of_endurance_mini";
		this.m.Overlay = "perk_bp_doctrine_of_endurance";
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
		// Always-on passive: show whenever the perk is owned.
		return this.findPerk("perk.bp_aug.doctrine_endurance") == null;
	}

	function getDescription()
	{
		return "信念是痛苦的良药。当前决心的一部分会转化为伤害减免，并使角色免疫击晕。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.doctrine_endurance");
		local bonus = (p != null && "getBonus" in p) ? p.getBonus() : 0;

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/special.png",
			text = "受到的生命值与护甲伤害降低至[color=" + ::Const.UI.Color.PositiveValue + "]" + (100 - bonus)
				+ "%[/color]"
		});
		tooltip.push({
			id = 11, type = "text", icon = "ui/icons/special.png",
			text = "免疫[color=" + ::Const.UI.Color.PositiveValue + "]击晕[/color]"
		});

		return tooltip;
	}
});
