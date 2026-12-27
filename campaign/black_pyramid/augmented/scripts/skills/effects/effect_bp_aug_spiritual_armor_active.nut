// =============================================================================
//  Spiritual Armor status indicator — effects.bp_aug.spiritual_armor_active
//
//  Spiritual Armor only functions in the Monk Stance (light/no body armor &
//  helmet, both hands empty) for an owner of Monastery Training. This icon
//  shows whenever the reduction is actually being applied, with a tooltip of
//  the live percentage. Same attach/visibility model as
//  effects.bp_aug.monk_stance.
//
//  Note: this overlaps with the Monk Stance icon's own Spiritual Armor line.
//  It is provided as a standalone indicator on request so the Spiritual Armor
//  bonus is legible at a glance like the other perks in this set.
// =============================================================================

this.effect_bp_aug_spiritual_armor_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.spiritual_armor_active";
		this.m.Name  = "灵性护甲";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_571.png";
		this.m.IconMini = "perk_bp_spiritual_armor_mini";
		this.m.Overlay = "perk_bp_spiritual_armor";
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
		local p = this.findPerk("perk.bp_aug.spiritual_armor");
		if (p == null) return true;
		// 1.6.2 FIX: the indicator must follow the same gate as the perk's
		// actual effect — Monk Stance held AND Monastery Training owned.
		// getReduction() is a pure Resolve->ratio function with NO stance
		// check, so it stays > 0 for any bro with positive Resolve. Keying
		// visibility off it alone made the icon show permanently, even out
		// of stance (in heavy armor, weapon in hand, etc.). Mirror the
		// effects.bp_aug.monk_stance visibility model instead.
		if (!("BP_isMonkPerkActive" in p) || !p.BP_isMonkPerkActive()) return true;
		local r = ("getReduction" in p) ? p.getReduction() : 0.0;
		return r <= 0.0;
	}

	function getDescription()
	{
		return "坚定的精神才是更好的盾牌。处于僧侣架势时，当前决心的一部分会转化为对所有来袭伤害的减免。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.spiritual_armor");
		local r = (p != null && "getReduction" in p) ? p.getReduction() : 0.0;
		local pct = ::Math.floor(r * 100.0);

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/damage_received.png",
			text = "受到的所有伤害降低 [color=" + ::Const.UI.Color.PositiveValue + "]"
				+ pct + "%[/color]（上限60%%）"
		});

		return tooltip;
	}
});
