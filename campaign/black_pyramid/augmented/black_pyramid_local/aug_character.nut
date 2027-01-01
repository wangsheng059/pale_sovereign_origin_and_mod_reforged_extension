local TwoWeaponPerkID = ::LocalBlackPyramid.Hands.TwoWeaponPerkID;
local isPerkOffhanded = ::LocalBlackPyramid.Hands.isPerkOffhanded;
local isOffhandableMelee = ::LocalBlackPyramid.Hands.isOffhandableMelee;
local maskMainhand2H = ::LocalBlackPyramid.Hands.maskMainhand2H;
local unmaskMainhand2H = ::LocalBlackPyramid.Hands.unmaskMainhand2H;
local countBagFreeSlots = ::LocalBlackPyramid.Hands.countBagFreeSlots;

// -------------------------------------------------------------------------------

// FIX: when the player equips a throwing weapon (1H + RangedWeapon)
// to mainhand while a 1H melee occupies the offhand, the 1H melee should
// drop into the inventory — switching to a thrown loadout implies "free
// your hands for ranged play." Vanilla doesn't unequip the offhand on its
// own here because throwing weapons don't block offhand (BlockedSlotType
// is null, exactly so you can carry a shield).
local function dropPerkOffhandIfRangedIncoming( _entity, _newItem )
{
	if (_newItem == null) return;
	if (!_newItem.isItemType(::Const.Items.ItemType.RangedWeapon)) return;
	if (_newItem.getSlotType() != ::Const.ItemSlot.Mainhand) return;

	local inventory = _entity.getItems();
	local oh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);
	if (oh == null) return;
	// Only drop if it's our perk's offhand placement (1H melee in offhand).
	if (!isPerkOffhanded(oh)) return;

	// SPEC-aligned: stow the displaced offhand weapon in the BRO'S BAG only
	// (unlocked slots). If there is no usable free bag slot, leave the offhand
	// weapon equipped rather than losing it — a ranged loadout simply won't
	// auto-clear the offhand when there is nowhere to put the weapon.
	// No usable bag slot -> keep the offhand weapon equipped rather than lose it.
	if (countBagFreeSlots(inventory) <= 0) return;
	if (inventory.unequip(oh) == false) return;   // our hook detaches + cleans skills
	inventory.addToBag(oh);
}

// Wraps a call to `_origFn(_data)` (vanilla character_screen handler).
// Vanilla decides what to do based on sourceItem.getSlotType() — for our
// 1H melee that's Mainhand, so vanilla unequips the existing mainhand
// and tries to equip the new item INTO the mainhand slot. The result:
// the existing mainhand goes to bag, the new weapon takes its place,
// and the offhand stays empty — not what the player wants.
//
// Trick: temporarily flip sourceItem.m.SlotType to Offhand for the
// duration of the vanilla call. Now vanilla's helper_queryEquipmentTargetItems
// takes the "Offhand source" branch (firstItem = current offhand =
// null, slotsNeeded=1), skips the unequip(mainhand) step entirely,
// and calls inventory.equip(sourceItem) which places it into Offhand
// because m.SlotType=Offhand matches the slot key.
//
// We revert the mutation right after the call so it never persists in
// the item's permanent state — saves stay clean, character behaves
// naturally outside the offhand slot.
local function tryDualWieldEquip( _origFn, _self, _data, _resolveSourceItem )
{
	local entity = ::Tactical.getEntityByID(_data[0]);
	if (entity == null || !entity.isPlayerControlled())
		return _origFn.call(_self, _data);

	local sourceItem = _resolveSourceItem(_self, entity, _data);
	if (sourceItem == null)
		return _origFn.call(_self, _data);

	// Eligibility: must be a 1H melee weapon — or, for a Huge bro, a 2H
	// melee weapon (v1.5.27).
	if (!isOffhandableMelee(sourceItem, entity) || !::LocalBlackPyramid.allowHand(entity, sourceItem))
		return _origFn.call(_self, _data);

	// Actor must own the perk.
	if (!entity.getSkills().hasSkill(TwoWeaponPerkID))
		return _origFn.call(_self, _data);

	local inventory = entity.getItems();
	local mh = inventory.getItemAtSlot(::Const.ItemSlot.Mainhand);
	local oh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);

	local huge = entity.getSkills().hasSkill("trait.huge");

	// Pre-1.5.27 saves: a Huge bro who already had a 2H in mainhand
	// under vanilla rules carries a stale -1 marker in the offhand slot.
	// Clear it so the new dual-wield path can proceed. (v1.5.72: this
	// also runs in regular play now that our cls.equip stamps the -1
	// ghost on canonical-2H mainhand placement.)
	if (huge
		&& inventory.hasBlockedSlot(::Const.ItemSlot.Offhand)
		&& mh != null
		&& mh.isItemType(::Const.Items.ItemType.TwoHanded)
		&& mh.isItemType(::Const.Items.ItemType.MeleeWeapon))
	{
		inventory.m.Items[::Const.ItemSlot.Offhand][0] = null;
		oh = null;  // refresh local — we just cleared the cell
	}

	// BUG1 ROOT FIX (v1.5.80): offhand already occupied by OUR perk weapon.
	//
	// The log showed the heavy form of bug #1: dragging a new weapon onto an
	// already-occupied offhand. Previously this fell straight through to the
	// vanilla _origFn (oh != null below), which knows nothing about our
	// masked offhand item: it evicts it without going through our cls.unequip,
	// so the old offhand weapon's attack skills are NEVER removed from the
	// skill container. They pile up as orphans (itemSlot=none), one of them
	// ends up pointing at a -1 ghost, and the UI data helper crashes with
	// "the index '-1' does not exist", jamming equip/unequip.
	//
	// Fix: if the offhand currently holds one of our perk-offhanded weapons,
	// unequip it THROUGH our own cls.unequip first (which removes its skills,
	// clears the mask, and frees the cell). Then fall through to the normal
	// placement path for the incoming weapon. Skip if the incoming item IS
	// the current offhand (no-op drag onto itself).
	if (oh != null && oh != sourceItem && isPerkOffhanded(oh))
	{
		// Both hands are occupied and the offhand holds one of our perk-placed
		// 1H weapons. Where the displaced offhand weapon can land decides the
		// outcome (per spec): it goes to the bro's own bag; if there is no
		// usable bag slot the click is refused; the one exception is a same-bag
		// 1H swap, where a "full" bag is not a blocker.
		local bagFree    = countBagFreeSlots(inventory);   // respects UnlockedBagSlots
		local fromBag    = sourceItem.getCurrentSlotType() == ::Const.ItemSlot.Bag;
		local incoming1H = sourceItem.isItemType(::Const.Items.ItemType.OneHanded)
			&& !sourceItem.isItemType(::Const.Items.ItemType.TwoHanded);
		local offhand1H  = oh.isItemType(::Const.Items.ItemType.OneHanded)
			&& !oh.isItemType(::Const.Items.ItemType.TwoHanded)
			&& !(("bp_aug_huge_offhand_2h" in oh.m) && oh.m.bp_aug_huge_offhand_2h);
		// Same-bag 1H swap: the incoming leaving the bag frees exactly the slot
		// the displaced offhand weapon needs (both must be plain 1H).
		local canBagSwap = fromBag && incoming1H && offhand1H;

		// Bag full and not a same-bag swap -> NO-OP: leave both hands as they
		// are and return WITHOUT falling through to vanilla (which would swap
		// the mainhand instead).
		if (bagFree <= 0 && !canBagSwap) return null;

		if (bagFree <= 0)
		{
			// Same-bag 1H swap on a full bag. Delegate the whole swap to
			// vanilla's native offhand-swap: by presenting BOTH weapons as plain
			// Offhand items for the duration of the call, vanilla evicts the
			// current offhand into the slot the incoming vacates AND serializes
			// the final bag state itself. That last part matters — re-homing the
			// displaced weapon manually AFTER the call would leave the character
			// screen's returned snapshot stale (item present in-game but missing
			// from the UI until the next action reconciles it).
			local ohSlot   = oh.m.SlotType;
			local inSlot   = sourceItem.m.SlotType;
			local ohBefore = oh;
			oh.m.SlotType = ::Const.ItemSlot.Offhand;
			sourceItem.m.SlotType = ::Const.ItemSlot.Offhand;
			local ret = null;
			try { ret = _origFn.call(_self, _data); } catch (e) {}
			oh.m.SlotType = ohSlot;
			sourceItem.m.SlotType = inSlot;

			// Safety net: should vanilla ever leave the displaced weapon
			// detached, re-home it so nothing is ever lost.
			if (ohBefore.getContainer() == null)
			{
				if (inventory.hasEmptySlot(::Const.ItemSlot.Bag)) inventory.addToBag(ohBefore);
				else if (inventory.getItemAtSlot(::Const.ItemSlot.Offhand) == null)
				{
					inventory.m.Items[::Const.ItemSlot.Offhand][0] = ohBefore;
					ohBefore.setContainer(inventory);
					ohBefore.setCurrentSlotType(::Const.ItemSlot.Offhand);
					try { ohBefore.onEquip(); ::LocalBlackPyramid.Hands.restoreMeleeMastery(entity, ohBefore); } catch (e) {}
				}
			}

			// Re-attach mainhand shared skill instances + recompute so the new
			// offhand weapon's attack skills appear immediately.
			local mhNow = inventory.getItemAtSlot(::Const.ItemSlot.Mainhand);
			if (mhNow != null && mhNow != -1) { try { mhNow.onUnequip(); mhNow.onEquip(); ::LocalBlackPyramid.Hands.restoreMeleeMastery(entity, mhNow); } catch (e) {} }
			if (entity.getSkills() != null) entity.getSkills().update();
			entity.setDirty(true);
			return ret;
		}

		// Bag has room: stow the displaced weapon now, then let the flip +
		// _origFn path below place the incoming into the freed offhand.
		inventory.unequip(oh);                       // our hook: cleans skills + mask
		inventory.addToBag(oh);
		oh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);   // now free
		if (entity.getSkills() != null) entity.getSkills().update();
	}

	// Need: mainhand full (non-ranged), offhand free.
	if (mh == null || oh != null || inventory.hasBlockedSlot(::Const.ItemSlot.Offhand))
		return _origFn.call(_self, _data);
	if (mh.isItemType(::Const.Items.ItemType.RangedWeapon))
		return _origFn.call(_self, _data);

	// ---------------- HUGE + 2H source ---------------- //
	// Earlier versions (1.5.27 — 1.5.68) called inventory.equip()
	// directly here and returned a bool. The JS character-screen
	// callback at character_screen_datasource.js:909 expects an
	// OBJECT (with Brother / Stash / stashSpaceUsed keys) and rejects
	// anything else with "Failed to equip inventory item. Invalid
	// data result." — that's the source of the rollback cycle.
	//
	// Fix: route through _origFn (vanilla character_screen handler)
	// using the same SlotType-flip trick as the 1H path, plus extra
	// mainhand-2H masking. Vanilla _origFn builds the proper data
	// object for the JS callback. After _origFn returns, we stamp
	// our sentinel + keep the masqueraded fields in place so the
	// rest of our hooks (unequip, swap, etc.) still recognize the
	// item as a perk-offhanded 2H.
	if (huge && sourceItem.isItemType(::Const.Items.ItemType.TwoHanded))
	{
		local originalSlotType = sourceItem.m.SlotType;
		local originalBlockedSlot = sourceItem.m.BlockedSlotType;
		local originalItemType = sourceItem.m.ItemType;

		// Mask the source item so vanilla code treats it as a 1H
		// going to Offhand.
		sourceItem.m.SlotType = ::Const.ItemSlot.Offhand;
		sourceItem.m.BlockedSlotType = null;
		sourceItem.m.ItemType = sourceItem.m.ItemType & (~::Const.Items.ItemType.TwoHanded);

		// Mask the mainhand 2H if present — clears the -1 offhand
		// ghost vanilla 2H equip leaves behind, which would
		// otherwise make vanilla _origFn reject our placement with
		// "no vacancy in offhand".
		local mhMasked = false;
		if (mh.isItemType(::Const.Items.ItemType.TwoHanded)
			&& mh.m.BlockedSlotType != null)
		{
			maskMainhand2H(mh, inventory);
			mhMasked = true;
		}

		local ret;
		try {
			ret = _origFn.call(_self, _data);
		} catch (e) {
			// Restore source item canonical state on exception.
			sourceItem.m.SlotType = originalSlotType;
			sourceItem.m.BlockedSlotType = originalBlockedSlot;
			sourceItem.m.ItemType = originalItemType;
			if (mhMasked) unmaskMainhand2H(mh, inventory);
			throw e;
		}

		// Verify the source item actually landed in offhand. If
		// vanilla _origFn failed (e.g. cross-check rejected
		// something we didn't anticipate), the item is somewhere
		// else and our masquerade would be a permanent corruption.
		// Revert in that case so the item walks away canonical.
		local actualOh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);
		if (actualOh != sourceItem)
		{
			sourceItem.m.SlotType = originalSlotType;
			sourceItem.m.BlockedSlotType = originalBlockedSlot;
			sourceItem.m.ItemType = originalItemType;
			if (mhMasked) unmaskMainhand2H(mh, inventory);
			return ret;
		}

		// Stamp our sentinel on the source item so cls.unequip's
		// hacked-offhand-2H branch recognizes it later.
		if (!("bp_aug_huge_offhand_2h" in sourceItem.m))
			sourceItem.m.bp_aug_huge_offhand_2h <- true;
		else
			sourceItem.m.bp_aug_huge_offhand_2h = true;

		// Leave m.SlotType / BlockedSlotType / ItemType in the
		// masqueraded shape — that's the perk-offhanded state.
		// They'll be restored to canonical 2H form by
		// unmaskOffhand2H when the item leaves the slot.
		//
		// NOTE (v1.5.82): do NOT call clearSkills() here. Weapon attack
		// skills are created ONCE in the weapon's create() and stored in
		// m.SkillPtrs; clearSkills() destroys those pointers and nothing
		// recreates them (create() doesn't run again), so the offhand lost
		// all its attacks (1.5.81 log: post-fix ran, attacks vanished).
		// The skills still live in the item's m.SkillPtrs after _origFn;
		// the real task is getting them transferred into the actor's skill
		// container, which is handled below by the proper container method.

		entity.getSkills().update();
		entity.setDirty(true);
		return ret;
	}

	// ---------------- 1H source: SlotType-flip + mh ghost cleanup --- //
	// Same idea as the 2H path above, but for 1H sources.
	//
	// The fix added here (v1.5.70): if the mainhand carries a
	// vanilla 2H, the offhand cell holds a -1 ghost AND the mh
	// item still has ItemType.TwoHanded set. Both make vanilla
	// _origFn refuse the placement (`m.Items[Offhand][0] == -1`
	// has no vacancy) OR return a non-object so the JS callback
	// at character_screen_datasource.js:909 bails with "Invalid
	// data result" and skips the UI refresh — leaving the 1H
	// drawn on the paperdoll but absent from the inventory slot
	// (the symptom the user reported for v1.5.69).
	//
	// Mask the mainhand 2H BEFORE _origFn runs: clears the
	// offhand ghost via maskMainhand2H and strips TwoHanded.
	// Restore on failure.
	local originalSlotType = sourceItem.m.SlotType;
	sourceItem.m.SlotType = ::Const.ItemSlot.Offhand;

	local mhMasked1H = false;
	if (mh.isItemType(::Const.Items.ItemType.TwoHanded)
		&& mh.m.BlockedSlotType != null)
	{
		maskMainhand2H(mh, inventory);
		mhMasked1H = true;
	}

	local ret;
	try {
		ret = _origFn.call(_self, _data);
	} catch (e) {
		sourceItem.m.SlotType = originalSlotType;
		if (mhMasked1H) unmaskMainhand2H(mh, inventory);
		throw e;
	}

	// Always revert SlotType to its class default (Mainhand). The item
	// is now in the offhand slot but declares itself Mainhand-class,
	// which is exactly the perk-offhanded state we want.
	sourceItem.m.SlotType = originalSlotType;

	// Verify placement landed. If it didn't (vanilla rejected for
	// some reason), revert the mh mask so we don't leave a
	// corrupt mainhand floating around.
	local actualOh1H = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);
	if (actualOh1H != sourceItem)
	{
		if (mhMasked1H) unmaskMainhand2H(mh, inventory);
	}
	// Force-refresh: ensure Double Grip and other status icons recompute
	// IMMEDIATELY (otherwise the icon only appears on the next periodic
	// onUpdate tick — visible delay of several seconds).
	entity.getSkills().update();
	entity.setDirty(true);
	return ret;
}

::mods_hookExactClass("ui/screens/character/character_screen", function(cls) {
	// Resolver for items in the actor's bag/inventory.
	local resolveBagItem = function(_self, _entity, _data) {
		local inventory = _entity.getItems();
		if (inventory == null) return null;
		return inventory.getItemByInstanceID(_data[1]);
	};
	// Resolver for items in the world stash OR the ground (Ground inventory mode).
	local resolveStashItem = function(_self, _entity, _data) {
		local mode = _self.m.InventoryMode;
		local groundMode = ("CharacterScreen" in ::Const && "InventoryMode" in ::Const.CharacterScreen
		                     && "Ground" in ::Const.CharacterScreen.InventoryMode)
		                     ? ::Const.CharacterScreen.InventoryMode.Ground : -1;

		if (mode == groundMode)
		{
			local tile = _entity.getTile();
			if (tile == null || tile.Items == null) return null;
			local idx = _data.len() >= 3 && _data[2] != null ? _data[2] : null;
			if (idx == null || idx < 0 || idx >= tile.Items.len()) return null;
			return tile.Items[idx];
		}

		local stash = null;
		try { stash = _self.Stash; } catch (e) {}
		if (stash == null) {
			try { stash = ::World.Assets.getStash(); } catch (e) {}
		}
		if (stash == null) return null;

		local result = stash.getItemByInstanceID(_data[1]);
		if (result != null && "item" in result) result = result.item;
		return result;
	};
	local resolveGroundItem = function(_self, _entity, _data) {
		local tile = _entity.getTile();
		if (tile == null || tile.Items == null) return null;
		local id = _data[1];
		foreach (item in tile.Items) {
			if (item.getInstanceID() == id) return item;
		}
		return null;
	};

	local origBag = cls.general_onEquipBagItem;
	cls.general_onEquipBagItem = function( _data )
	{
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity != null) {
			local item = resolveBagItem(this, entity, _data);
			dropPerkOffhandIfRangedIncoming(entity, item);
		}
		return tryDualWieldEquip(origBag, this, _data, resolveBagItem);
	}

	local origStash = cls.general_onEquipStashItem;
	cls.general_onEquipStashItem = function( _data )
	{
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity != null) {
			local item = resolveStashItem(this, entity, _data);
			dropPerkOffhandIfRangedIncoming(entity, item);
		}
		return tryDualWieldEquip(origStash, this, _data, resolveStashItem);
	}

	local origGround = cls.tactical_onEquipGroundItem;
	cls.tactical_onEquipGroundItem = function( _data )
	{
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity != null) {
			local item = resolveGroundItem(this, entity, _data);
			dropPerkOffhandIfRangedIncoming(entity, item);
		}
		return tryDualWieldEquip(origGround, this, _data, resolveGroundItem);
	}
});
