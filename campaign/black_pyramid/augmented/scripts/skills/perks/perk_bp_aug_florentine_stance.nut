// Tier 7 of pg.bp_aug.two_weapon - mastery of two-weapon style.
// Effects:
//   1. While holding a melee weapon in the offhand, gain 12% of current
//      Resolve as Melee Defense (cap +15). Does NOT grant Ranged Defense -
//      this is parrying, not a shield.
//   2. Buffs the chance of Two-Weapon Fighter follow-up from 20% to 25%.
//      The buff is a flat +5; it's read by the main perk (`two_weapon_fighter`)
//      at follow-up roll time (no logic here).
//
// FIX BUG 3b: The previous implementation checked isInTwoWeaponStance() which
// depended on the `effects.bp_aug.two_weapon_stance` status effect. Because that
// effect is removed via refreshTwoWeaponEffect() → onUpdate() (one tick later),
// the MeleeDefense bonus could linger for an extra tick after removing the offhand
// weapon. Now we read the offhand slot directly in getDefenseBonus() so the bonus
// drops to 0 the instant the offhand weapon is removed — no buffering through the
// status effect.

this.perk_bp_aug_florentine_stance <- this.inherit("scripts/skills/skill", {
	m = {
		ResolveCoeff = 0.12,
		DefenseCap = 15
	},
	function create()
	{
		this.m.ID = "perk.bp_aug.florentine_stance";
		this.m.Name = "佛罗伦萨双刃架势";
		this.m.Description = "你精通双刃格斗之术。双持武器时，你能以两把武器的刃锋格挡迎面而来的攻击。\n\n"
			+ "副手装备近战武器时，额外获得相当于当前决心[color=" + ::Const.UI.Color.PositiveValue + "]12%[/color]的近战防御，最高[color=" + ::Const.UI.Color.PositiveValue + "]+15[/color]。该加成不作用于远程防御。\n\n"
			+ "副手追击概率提高[color=" + ::Const.UI.Color.PositiveValue + "]5%[/color]（从20%提高至[color=" + ::Const.UI.Color.PositiveValue + "]25%[/color]）。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_567.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_567_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	// FIX BUG 3b: Check the offhand slot directly rather than relying on the
	// `effects.bp_aug.two_weapon_stance` status effect. The status effect is
	// removed asynchronously (on the next onUpdate tick) after the offhand
	// weapon is unequipped, which caused the MeleeDefense bonus to persist for
	// an extra frame. A direct slot check is always in sync with the item state.
	function isInTwoWeaponStance()
	{
		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return false;

		local items = actor.getItems();
		if (items == null) return false;

		local offhand = items.getItemAtSlot(::Const.ItemSlot.Offhand);
		if (offhand == null) return false;
		if (!::MSU.isKindOf(offhand, "weapon")) return false;
		if (!offhand.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
		// BUG2 FIX: a masked 2H offhand (Huge dual-wield) has the OneHanded bit
		// cleared; accept it via the sentinel so Florentine still applies.
		local isMasked2H = ("bp_aug_huge_offhand_2h" in offhand.m) && offhand.m.bp_aug_huge_offhand_2h;
		if (!offhand.isItemType(::Const.Items.ItemType.OneHanded) && !isMasked2H) return false;
		if (offhand.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;

		return true;
	}

	function getDefenseBonus()
	{
		if (!this.isInTwoWeaponStance()) return 0;

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return 0;

		local resolve = actor.getBravery();
		return ::Math.min(this.m.DefenseCap, ::Math.floor(resolve * this.m.ResolveCoeff));
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();

		if (this.isInTwoWeaponStance())
		{
			tooltip.push({
				id = 10,
				type = "text",
				icon = "ui/icons/melee_defense.png",
				text = "当前根据决心提供[color=" + ::Const.UI.Color.PositiveValue + "]+" + this.getDefenseBonus() + "[/color]点近战防御"
			});
		}

		return tooltip;
	}

	function onUpdate( _properties )
	{
		_properties.MeleeDefense += this.getDefenseBonus();
	}

	// ----- Under-portrait status indicator --------------------------------
	// Attaches the visual indicator (effects.bp_aug.florentine_active) when the
	// perk is owned and detaches it when removed. The effect's own isHidden()
	// then shows/hides the icon based on whether the bro is currently in
	// two-weapon stance (offhand melee weapon equipped).
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.florentine_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_florentine_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.florentine_active"))
		{
			container.removeByID("effects.bp_aug.florentine_active");
		}
	}
});
