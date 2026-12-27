// =============================================================================
//  Last Chance status indicator — effects.bp_aug.last_chance_active
//
//  Engages once Hitpoints fall below the 45% threshold, granting Melee/Ranged
//  Defense scaled by HP missing past that threshold (plus injury / morale
//  immunity below 20%). The icon appears only while the defense bonus is
//  actually being granted. Same attach/visibility model as
//  effects.bp_aug.monk_stance.
// =============================================================================

this.effect_bp_aug_last_chance_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.last_chance_active";
		this.m.Name  = "最后机会";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_577.png";
		this.m.IconMini = "perk_bp_last_chance_mini";
		this.m.Overlay = "perk_bp_last_chance";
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
		local p = this.findPerk("perk.bp_aug.last_chance");
		if (p == null) return true;
		local bonus = ("getDefenseBonus" in p) ? p.getDefenseBonus() : 0;
		return bonus <= 0;
	}

	function getDescription()
	{
		return "处境越危急，此人反而越冷静。生命值低于45%时，沉着的身手会额外提高防御；低于20%时，还能免疫新受的伤势以及因受伤造成的士气损失。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.last_chance");
		local bonus = (p != null && "getDefenseBonus" in p) ? p.getDefenseBonus() : 0;
		local cap   = (p != null && "getBonusCap"     in p) ? p.getBonusCap()     : 0;

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/melee_defense.png",
			text = "当前提供[color=" + ::Const.UI.Color.PositiveValue + "]+"
				+ bonus + "[/color]近战防御和[color="
				+ ::Const.UI.Color.PositiveValue + "]+" + bonus + "[/color]远程防御"
				+ "（该角色上限：[color=" + ::Const.UI.Color.PositiveValue + "]+"
				+ cap + "[/color]）"
		});

		if (p != null && "isImmunityActive" in p && p.isImmunityActive())
		{
			tooltip.push({
				id = 11, type = "text", icon = "ui/icons/special.png",
				text = "免疫新受伤势，以及因生命值损失导致的士气下降"
			});
		}

		return tooltip;
	}
});
