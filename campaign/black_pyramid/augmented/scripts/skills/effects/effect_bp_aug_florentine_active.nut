// =============================================================================
//  Florentine Stance status indicator — effects.bp_aug.florentine_active
//
//  Under-portrait icon that appears whenever the Florentine Stance bonus is
//  actually live, i.e. the bro is fighting with a melee weapon in the offhand
//  (two-weapon stance). Mirrors the visibility model of
//  effects.bp_aug.tactician_active: permanently attached by the Florentine perk's
//  onAdded, hidden/shown each render frame by the overridden isHidden() method.
//
//  This is a display-only skill. The actual Melee-Defence-from-Resolve bonus is
//  applied by perk_bp_aug_florentine_stance.onUpdate(); here we only surface the
//  live numbers so this data no longer has to live inside the Two-Weapon Stance
//  status. Its own sprite (perk_567 / perk_bp_florentine_stance) is what draws
//  the Florentine icon on the bro, separate from the two-weapon indicator.
// =============================================================================

this.effect_bp_aug_florentine_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.florentine_active";
		this.m.Name  = "佛罗伦萨双刃架势";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_567.png";
		this.m.IconMini = "perk_bp_florentine_stance_mini";
		this.m.Overlay  = "perk_bp_florentine_stance";
		this.m.Type  = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsSerialized = false;          // re-attached on load by the perk
		// NOTE: do NOT set m.IsHidden — visibility is driven by isHidden().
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

	// Shown only while the Florentine bonus is actually active — the perk is
	// present AND the bro is in two-weapon stance (melee weapon in the offhand).
	function isHidden()
	{
		local p = this.findPerk("perk.bp_aug.florentine_stance");
		if (p == null) return true;
		if (!("isInTwoWeaponStance" in p)) return true;
		return !p.isInTwoWeaponStance();
	}

	function getDescription()
	{
		return "该角色精通双刃战法，双持武器作战时能够运用两把武器的刃部格挡来袭攻击。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.florentine_stance");
		local def = (p != null && ("getDefenseBonus" in p)) ? p.getDefenseBonus() : 0;

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/melee_defense.png",
			text = "当前根据决心提供[color=" + ::Const.UI.Color.PositiveValue + "]+" + def
				+ "[/color]近战防御（上限+15）"
		});
		tooltip.push({
			id = 11, type = "text", icon = "ui/icons/special.png",
			text = "副手追击概率提高[color=" + ::Const.UI.Color.PositiveValue + "]5%[/color]（20% → 25%）"
		});

		return tooltip;
	}
});
