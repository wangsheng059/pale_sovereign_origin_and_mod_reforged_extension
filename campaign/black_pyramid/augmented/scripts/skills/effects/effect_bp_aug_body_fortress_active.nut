// =============================================================================
//  Body Fortress status indicator — effects.bp_aug.body_fortress_active
//
//  Reduces HP damage that bleeds past body armor, scaling with current HP.
//  Active any time the reduction is above zero (i.e. whenever the bro has
//  hitpoints), so the icon is effectively always present in combat and the
//  tooltip shows the live absorption percentage. Same attach/visibility model
//  as effects.bp_aug.monk_stance.
// =============================================================================

this.effect_bp_aug_body_fortress_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.body_fortress_active";
		this.m.Name  = "肉体堡垒";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_574.png";
		this.m.IconMini = "perk_bp_body_fortress_mini";
		this.m.Overlay = "perk_bp_body_fortress";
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
		local p = this.findPerk("perk.bp_aug.body_fortress");
		if (p == null) return true;
		local r = ("getReduction" in p) ? p.getReduction() : 0.0;
		return r <= 0.0;
	}

	function getDescription()
	{
		return "强健的体魄与旺盛的生命力能缓冲穿透护甲的打击。穿透身体护甲造成的生命值伤害会降低，减伤幅度随当前生命值提高（生命值达到143时减伤上限为20%）。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.body_fortress");
		local r = (p != null && "getReduction" in p) ? p.getReduction() : 0.0;
		local pct = (r * 100.0 + 0.5).tointeger();

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/regular_damage.png",
			text = "当前吸收 [color=" + ::Const.UI.Color.PositiveValue + "]"
				+ pct + "%[/color] 点穿透护甲后仍然造成的生命值伤害"
		});

		return tooltip;
	}
});
