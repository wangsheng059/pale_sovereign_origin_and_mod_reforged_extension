// Visual indicator + numeric bonus: present whenever a Two-Weapon Fighter has
// a melee weapon equipped in the offhand slot.
//
// v1.5.12 changes:
//   * Adds +20% MeleeDamageMult while in stance (replaces the old Double Grip
//     preservation hack).  The bonus applies symmetrically to both hands —
//     mainhand AND offhand follow-up — because actor properties are shared.
//
// The follow-up chance shown here is the Two-Weapon Fighter base only (20%).
// Florentine Stance's +5% is surfaced by its own status effect now
// (effects.bp_aug.florentine_active), not in this tooltip.

this.effect_bp_aug_two_weapon_stance <- this.inherit("scripts/skills/skill", {
	m = {
		DamageMultBonus = 0.20   // flat +20% MeleeDamageMult while in stance
	},
	function create()
	{
		this.m.ID = "effects.bp_aug.two_weapon_stance";
		this.m.Name = "双武器架势";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_566.png";
		this.m.IconMini = "perk_bp_two_weapon_fighter_mini";
		this.m.Overlay = "perk_bp_two_weapon_fighter";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
		this.m.IsRemovedAfterBattle = false;  // persists outside combat too, while item is equipped
		this.m.IsSerialized = false;          // re-attached on load by the perk's onAdded
	}

	// Base offhand follow-up chance for Two-Weapon Fighter. Florentine Stance's
	// +5% is now surfaced by its own status (effects.bp_aug.florentine_active),
	// so this status shows only the base number that belongs to Two-Weapon
	// Fighter itself. (The actual roll — 20% base / 25% with Florentine — lives
	// in perk_bp_aug_two_weapon_fighter.onAnySkillExecutedFully.)
	function getFollowUpChance()
	{
		return 20;
	}

	// Helper: is EITHER hand holding a 2H melee weapon? The +20% stance damage
	// is suppressed in that case.
	//
	// Why ANY (not just both): the only way to have a 2H in either hand is a
	// Huge bro with Two-Weapon Fighter — vanilla blocks 2H + anything for
	// normal-sized actors. The combinations possible for a Huge bro are:
	//   * 2H mainhand + 2H offhand
	//   * 2H mainhand + 1H offhand
	//   * 1H mainhand + 2H offhand
	// In every one of those the offhand follow-up alone already deals very
	// large numbers; layering a 20% stance bonus on top would push the build
	// past the rest of the game's balance. The +20% therefore applies only
	// to 1H + 1H combos.
	function isAnyTwoHanded()
	{
		local container = this.getContainer();
		if (container == null) return false;
		local actor = container.getActor();
		if (actor == null || ::MSU.isNull(actor)) return false;
		// BUG2 FIX: masking clears the TwoHanded bit, so detect masked 2H via
		// the sentinels too — otherwise the +20% stance damage wrongly applies
		// to a 2H+2H combo it was meant to suppress.
		local mh = actor.getMainhandItem();
		if (mh != null && (mh.isItemType(::Const.Items.ItemType.TwoHanded)
			|| (("bp_aug_huge_mh_mask" in mh.m) && mh.m.bp_aug_huge_mh_mask))) return true;
		local oh = actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
		if (oh != null && (oh.isItemType(::Const.Items.ItemType.TwoHanded)
			|| (("bp_aug_huge_offhand_2h" in oh.m) && oh.m.bp_aug_huge_offhand_2h))) return true;
		return false;
	}

	function getDescription()
	{
		return "该角色正在双持武器作战。双手攻击都更具威力，每次使用主手进行普通攻击后，都有概率立即追加一次副手攻击。\n\n触及距离仅由主手（右手）武器决定。";
	}

	function getTooltip()
	{
		local pct = this.getFollowUpChance();
		local dmgPct = (this.m.DamageMultBonus * 100).tointeger();
		local anyTH = this.isAnyTwoHanded();
		local tooltip = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 10,
				type = "text",
				icon = "ui/icons/special.png",
				text = "可同时使用副手武器的技能与主手武器的技能"
			}
		];
		// Show the +20% line only when it actually applies. When a 2H is in
		// either hand we show a struck-through equivalent so the player can
		// see WHY the bonus is missing.
		if (!anyTH)
		{
			tooltip.push({
				id = 11,
				type = "text",
				icon = "ui/icons/regular_damage.png",
				text = "[color=" + ::Const.UI.Color.PositiveValue + "]+" + dmgPct + "%[/color]近战攻击伤害（主副手均生效）"
			});
		}
		else
		{
			tooltip.push({
				id = 11,
				type = "text",
				icon = "ui/icons/regular_damage.png",
				text = "[color=" + ::Const.UI.Color.NegativeValue + "]双手任一手持有双手武器时，不提供+" + dmgPct + "%架势伤害加成[/color]"
			});
		}
		tooltip.push({
			id = 12,
			type = "text",
			icon = "ui/icons/special.png",
			text = "普通主手攻击后，有[color=" + ::Const.UI.Color.PositiveValue + "]" + pct + "%[/color]概率追加一次副手武器攻击"
		});
		tooltip.push({
			id = 13,
			type = "text",
			icon = "ui/icons/rf_reach.png",
			text = "触及距离仅由[color=" + ::Const.UI.Color.PositiveValue + "]主手[/color]武器决定"
		});
		// v1.5.27: show the Huge-bro signature when the offhand is two-handed.
		{
			local container = this.getContainer();
			if (container != null)
			{
				local actor = container.getActor();
				if (actor != null && !::MSU.isNull(actor)
					&& actor.getSkills().hasSkill("trait.huge"))
				{
					local oh = actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
					if (oh != null && (oh.isItemType(::Const.Items.ItemType.TwoHanded)
						|| (("bp_aug_huge_offhand_2h" in oh.m) && oh.m.bp_aug_huge_offhand_2h)))
					{
						tooltip.push({
							id = 15,
							type = "text",
							icon = "ui/icons/special.png",
							text = "巨型体型：可以在[color=" + ::Const.UI.Color.PositiveValue + "]每只手[/color]各持一把双手武器"
						});
					}
				}
			}
		}
		return tooltip;
	}

	// FIX BUG 2 (v1.5.12): replaces the old Double Grip preservation hack.
	// Flat +20% MeleeDamageMult while wielding two weapons. Applies to both
	// hands because actor _properties are shared across all attacks; the
	// effect is only attached when both hands hold valid melee weapons (see
	// perk_bp_aug_two_weapon_fighter.refreshTwoWeaponEffect), so it is
	// guaranteed not to leak into single-hand or empty-hand states.
	//
	// v1.5.33: the +20% is SUPPRESSED when both hands hold 2H melee weapons.
	// That combo is only reachable by a Huge bro with Two-Weapon Fighter, and
	// it's already very strong — the stance damage bonus on top would push
	// it past the game's balance envelope.
	function onUpdate( _properties )
	{
		if (this.isAnyTwoHanded()) return;
		_properties.MeleeDamageMult *= (1.0 + this.m.DamageMultBonus);
	}

// (Reach handling: vanilla weapon.onUpdateProperties is skipped for the
// perk-offhanded weapon — see weapon hook in mod_bp_augmenteds_rf.nut —
// so only the mainhand contributes to _properties.Reach.)
});
