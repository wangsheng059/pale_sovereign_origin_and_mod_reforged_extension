// =============================================================================
//  Ghost Step status indicator — effects.bp_aug.ghost_step_active
//
//  Ghost Step only functions in the Monk Stance (light/no body armor &
//  helmet, both hands empty) for an owner of Monastery Training. This icon
//  shows whenever the perk is actually active, with a tooltip of the live
//  Initiative-derived defense bonus. Same attach/visibility model as
//  effects.bp_aug.spiritual_armor_active and effects.bp_aug.monk_stance:
//  the effect is permanently attached by the perk's onAdded() and its
//  visibility is governed by the overridden isHidden() method, which the UI
//  queries every render frame.
// =============================================================================

this.effect_bp_aug_ghost_step_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.ghost_step_active";
		this.m.Name  = "幽灵步";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_570.png";
		this.m.IconMini = "perk_bp_ghost_step_mini";
		this.m.Overlay = "perk_bp_ghost_step";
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

	// Dynamic visibility — UI calls this every frame. Hidden unless the perk
	// is present AND currently active (Monk Stance + Monastery Training).
	function isHidden()
	{
		local p = this.findPerk("perk.bp_aug.ghost_step");
		if (p == null) return true;
		if (!("BP_isMonkPerkActive" in p) || !p.BP_isMonkPerkActive()) return true;
		return false;
	}

	function getDescription()
	{
		return "世间皆为幻象，战斗不过是一场影之舞。处于僧侣架势时，旋身与步法几乎不消耗疲劳，当前主动值的一部分还会转化为防御。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.ghost_step");
		local bonus = (p != null && "getDefenseBonus" in p) ? p.getDefenseBonus() : 0;

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/special.png",
			text = "旋身 / 步法消耗 [color=" + ::Const.UI.Color.PositiveValue
				+ "]0点疲劳，2点行动点[/color]"
		});
		tooltip.push({
			id = 11, type = "text", icon = "ui/icons/melee_defense.png",
			text = "[color=" + ::Const.UI.Color.PositiveValue + "]+" + bonus
				+ "[/color]近战防御与远程防御（由主动值转化）"
		});

		return tooltip;
	}
});
