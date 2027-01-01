// -------------------------------------------------------------------------------
// 4a. Allow valid 1H melee weapons into the offhand slot.
//
//     Architecture (rewritten in 1.5.11 — pure Legends-style, no SlotType mutation):
//
//     Why the rewrite?
//       * 1.4.9 mutated item.m.SlotType permanently to Offhand. Engine paths
//         worked natively (no ghost), but town/settlement entry triggers an
//         autosave with an item-restoration pass that doesn't go through
//         our cls.unequip — which leaks an item with m.SlotType=Offhand into
//         transient state, and on the next save/load the sword can be lost.
//       * 1.5.8 hybrid (mutate + onDeserialize fallback) hid the symptom but
//         the underlying state-mismatch still surfaced when the player's
//         party entered a settlement.
//       * Legends has the same offhand-1H-melee feature working for years
//         without any of these issues. Inspecting their code shows the
//         answer: never mutate m.SlotType. Identify the item by its
//         CURRENT slot (getCurrentSlotType()=Offhand) instead.
//         The visual "ghost on unequip" symptom that scared us off this
//         approach in 1.5.2 is solved by overriding weapon.onEquip /
//         onUnequip to update the appearance based on the CURRENT slot,
//         not on m.SlotType.
//
//     Identifying "perk-offhanded" weapons:
//       item.getSlotType()        == Mainhand   (its declared/class slot)
//       item.getCurrentSlotType() == Offhand    (where it's actually placed)
//       AND it's a 1H melee weapon (not throwing/2H — the offhand placement
//       only ever holds those by our perk's hand)
//
//     Vanilla never produces this combination on its own — real offhand
//     items (shields, throwing nets, banners, grenades) declare
//     m.SlotType=Offhand at class level, so getSlotType()==Mainhand
//     uniquely identifies our placement.
//
//     Save/load: nothing custom in the stream. Vanilla onSerialize writes
//     the slot-key from m.Items as-is (Offhand for our sword), and on load
//     our onDeserialize override sees "slotType=Offhand + item.getSlotType()
//     ==Mainhand" and places the sword directly into m.Items[Offhand][0],
//     bypassing vanilla equip() validation. Old 1.4.x and 1.5.8+ saves
//     both load: in 1.5.8+ saves the item has m.SlotType=Offhand, which
//     we revert on load (see "SANITY MIGRATION" below) so subsequent
//     handling can use the new identification scheme.
// -------------------------------------------------------------------------------
local TwoWeaponPerkID = "perk.bp_aug.two_weapon_fighter";

// True if `_item` is a 1H melee weapon currently sitting in the offhand
// slot — i.e. our perk's placement.
local function isPerkOffhanded( _item )
{
	if (_item == null || _item == -1) return false;
	if (_item.getCurrentSlotType() != ::Const.ItemSlot.Offhand) return false;
	// BUG2 FIX: masked 2H offhand (Huge dual-wield). maskOffhand2H forced
	// m.SlotType=Offhand and cleared the One/TwoHanded bits, so the 1H-style
	// identification below misses it. The sentinel uniquely marks our 2H
	// placement, so accept it here.
	if (("bp_aug_huge_offhand_2h" in _item.m) && _item.m.bp_aug_huge_offhand_2h)
		return true;
	if (_item.getSlotType() != ::Const.ItemSlot.Mainhand) return false;
	if (!::MSU.isKindOf(_item, "weapon")) return false;
	if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
	if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
	if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
	if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;
	return true;
}

// =====================================================================================
// FIX: Reforged "Offhand Training" must NOT zero the AP cost of a melee
// weapon we placed in the offhand via Two-Weapon Fighter.
// =====================================================================================
// perk_rf_offhand_training.onAfterUpdate() grants a free first-use-per-turn
// by iterating the OFFHAND item's skills and setting their m.ActionPointCost
// to 0 (intended for light offhand *items*: bucklers, tools, throwing nets).
//
// Two-Weapon Fighter repurposes the offhand slot to hold a real 1H/2H melee
// weapon. Since a dagger's StaminaModifier (0) clears the perk's
// StaminaModifierThreshold (-10), Offhand Training happily zeroes the dagger's
// basic Stab AP cost — so on the tactical map the dagger attack shows 0 AP
// instead of its real cost. This is the "0 AP dagger attack" bug.
//
// Fix: when the offhand currently holds one of OUR perk-offhanded melee
// weapons, skip Offhand Training's discount entirely. A perk-offhanded melee
// weapon and a light offhand item can never occupy the offhand at the same
// time, so this never removes a free use the player should have kept.
//
// Wrapped in try/catch so Augmenteds still loads if Reforged is absent or
// renames the class (mods_hookExactClass throws on unknown classes).
try {
	::mods_hookExactClass("skills/perks/perk_rf_offhand_training", function(cls) {
		local originalOnAfterUpdate = cls.onAfterUpdate;
		cls.onAfterUpdate = function( _properties )
		{
			local actor = this.getContainer().getActor();
			if (actor != null && !::MSU.isNull(actor))
			{
				local offhand = actor.getOffhandItem();
				if (offhand != null && isPerkOffhanded(offhand))
					return;   // our melee offhand weapon — no free-AP discount
			}
			originalOnAfterUpdate.call(this, _properties);
		}
	});
} catch (error) {}

// True if `_item` is *eligible* for the offhand placement.
// Used by tryDualWieldEquip and the perk's own checks.
//
// v1.5.27: a Huge bro may also place a TWO-HANDED melee weapon in his
// offhand. Pass the actor to enable that branch — the existing 1H case
// always works regardless of the actor argument.
local function isOffhandableMelee( _item, _actor = null )
{
	if (_item == null || _item == -1) return false;
	if (_item.getSlotType() != ::Const.ItemSlot.Mainhand) return false;
	if (!::MSU.isKindOf(_item, "weapon")) return false;
	if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
	if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
	if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;

	local huge = _actor != null && !::MSU.isNull(_actor)
		&& _actor.getSkills() != null
		&& _actor.getSkills().hasSkill("trait.huge");

	if (_item.isItemType(::Const.Items.ItemType.TwoHanded))
	{
		// 2H weapons block the offhand by design; only allowed for Huge bros.
		return huge;
	}
	// 1H melee: unchanged from <=1.5.26 behaviour.
	if (_item.getBlockedSlotType() != null) return false;
	if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
	return true;
}

// Predicate used in onDeserialize to detect a 1H melee weapon by its
// type flags alone (slot-independent). Same as isOffhandableMelee but
// without the m.SlotType==Mainhand check, since legacy 1.5.8+ saves
// have m.SlotType=Offhand on these items and need to be migrated.
local function isOneHandedMeleeWeaponClass( _item )
{
	if (_item == null || _item == -1) return false;
	if (_item.getBlockedSlotType() != null) return false;
	if (!::MSU.isKindOf(_item, "weapon")) return false;
	if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
	if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
	if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
	if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;
	return true;
}

// ===================================================================
// 2H masquerade helpers — Huge dual-wield support.
//
// The BB JS character-screen rejects any state where a TwoHanded item
// has a peer item in the offhand slot. To keep dual-wield 2H+2H
// (and 2H mh + 1H oh) viable on Huge bros, we temporarily strip the
// engine flags that trigger this rejection. Item identity is preserved
// via the bp_aug_huge_* sentinels so we can restore canonical state
// when the item leaves the slot.
//
// Offhand 2H mask (all three fields):
//   m.SlotType        Mainhand -> Offhand
//   m.BlockedSlotType Offhand  -> null
//   m.ItemType        clears the TwoHanded bit
//
// Mainhand 2H mask (only fired when offhand is occupied):
//   m.BlockedSlotType Offhand  -> null
//   m.ItemType        clears the TwoHanded bit
//
// Combat impact of clearing TwoHanded:
//   * Heavy Weapons perk doesn't apply to masked items
//   * Two-Weapon Fighter perk DOES apply (the items "look" 1H)
//   * Damage / AP / animation read from m.RegularDamage /
//     m.WeaponBaseDamage / per-skill m.ActionPointCost — unaffected
// ===================================================================
local function maskOffhand2H( _item )
{
	_item.m.SlotType = ::Const.ItemSlot.Offhand;
	_item.m.BlockedSlotType = null;
	_item.m.ItemType = _item.m.ItemType & (~::Const.Items.ItemType.TwoHanded);
	if (!("bp_aug_huge_offhand_2h" in _item.m))
		_item.m.bp_aug_huge_offhand_2h <- true;
	else
		_item.m.bp_aug_huge_offhand_2h = true;
}
local function unmaskOffhand2H( _item )
{
	_item.m.SlotType = ::Const.ItemSlot.Mainhand;
	_item.m.BlockedSlotType = ::Const.ItemSlot.Offhand;
	_item.m.ItemType = _item.m.ItemType | ::Const.Items.ItemType.TwoHanded;
	_item.m.bp_aug_huge_offhand_2h = false;
}
local function maskMainhand2H( _item, _container )
{
	_item.m.BlockedSlotType = null;
	_item.m.ItemType = _item.m.ItemType & (~::Const.Items.ItemType.TwoHanded);
	if (!("bp_aug_huge_mh_mask" in _item.m))
		_item.m.bp_aug_huge_mh_mask <- true;
	else
		_item.m.bp_aug_huge_mh_mask = true;

	// Critical: vanilla 2H equip leaves a -1 ghost marker in
	// m.Items[Offhand][0]. The character-screen UI reads this marker
	// to render the offhand as "blocked by 2H" — invisible to clicks,
	// invisible to anything we'd want to put there. Clear it now so
	// the offhand reads as truly empty and our placement can land.
	if (_container != null)
	{
		local ohArr = _container.m.Items[::Const.ItemSlot.Offhand];
		for (local i = 0; i < ohArr.len(); i++)
		{
			if (ohArr[i] == -1) ohArr[i] = null;
		}
	}
}
local function unmaskMainhand2H( _item, _container )
{
	_item.m.BlockedSlotType = ::Const.ItemSlot.Offhand;
	_item.m.ItemType = _item.m.ItemType | ::Const.Items.ItemType.TwoHanded;
	_item.m.bp_aug_huge_mh_mask = false;

	// Restore the -1 ghost marker now that we're back to canonical
	// single-2H state. Vanilla render code expects it; without it the
	// offhand slot looks "open" even though equipping anything would
	// fail vanilla's BlockedSlotType check.
	if (_container != null)
	{
		local ohArr = _container.m.Items[::Const.ItemSlot.Offhand];
		if (ohArr.len() > 0 && ohArr[0] == null)
		{
			ohArr[0] = -1;
		}
	}
}

// Count free bag slots — only the UnlockedBagSlots prefix is usable
// per vanilla addToBag semantics. Used by the cls.unequip cascade
// to bail out when there's not enough room for the offhand item
// plus the mainhand item that vanilla will try to bag after us.
local function countBagFreeSlots( _container )
{
	if (_container == null) return 0;
	if (!("Items" in _container.m)) return 0;
	local arr = _container.m.Items[::Const.ItemSlot.Bag];
	if (arr == null) return 0;
	local limit = _container.m.UnlockedBagSlots;
	if (limit > arr.len()) limit = arr.len();
	local free = 0;
	for (local i = 0; i < limit; i++)
	{
		if (arr[i] == null) free = free + 1;
	}
	return free;
}

// A raw weapon refresh rebuilds the weapon's own skills, but skips the
// item-container callbacks. Replay only the melee mastery grants. Replaying
// all perks here would replace Weapon Master's temporary stack mid-swap.
local function restoreMeleeMastery( _actor, _item )
{
    local skills = _actor.getSkills();
    if (skills == null || !_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return;
    foreach (row in [
        [::Const.Items.WeaponType.Axe, "perk.mastery.axe"],
        [::Const.Items.WeaponType.Hammer, "perk.mastery.hammer"]
    ])
    {
        if (!_item.isWeaponType(row[0])) continue;
        local perk = skills.getSkillByID(row[1]);
        if (perk == null || ::MSU.isNull(perk) || perk.isGarbage()) continue;

        // Huge masks the two-handed flag for the UI while both hands are occupied.
        local flags = _item.m.ItemType;
        if (("bp_aug_huge_mh_mask" in _item.m && _item.m.bp_aug_huge_mh_mask)
            || ("bp_aug_huge_offhand_2h" in _item.m && _item.m.bp_aug_huge_offhand_2h))
            _item.m.ItemType = flags | ::Const.Items.ItemType.TwoHanded;
        try { perk.onEquip(_item); }
        catch (e) { _item.m.ItemType = flags; throw e; }
        _item.m.ItemType = flags;
    }
}

::LocalBlackPyramid.Hands <- {
    restoreMeleeMastery = restoreMeleeMastery,
    TwoWeaponPerkID = TwoWeaponPerkID,
    isPerkOffhanded = isPerkOffhanded,
    isOffhandableMelee = isOffhandableMelee,
    isOneHandedMeleeWeaponClass = isOneHandedMeleeWeaponClass,
    maskOffhand2H = maskOffhand2H,
    unmaskOffhand2H = unmaskOffhand2H,
    maskMainhand2H = maskMainhand2H,
    unmaskMainhand2H = unmaskMainhand2H,
    countBagFreeSlots = countBagFreeSlots
};
