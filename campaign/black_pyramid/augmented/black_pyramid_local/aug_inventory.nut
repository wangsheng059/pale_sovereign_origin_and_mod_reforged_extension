local isOffhandableMelee = ::LocalBlackPyramid.Hands.isOffhandableMelee;
local TwoWeaponPerkID = ::LocalBlackPyramid.Hands.TwoWeaponPerkID;
local isPerkOffhanded = ::LocalBlackPyramid.Hands.isPerkOffhanded;
local isOneHandedMeleeWeaponClass = ::LocalBlackPyramid.Hands.isOneHandedMeleeWeaponClass;
local maskOffhand2H = ::LocalBlackPyramid.Hands.maskOffhand2H;
local unmaskOffhand2H = ::LocalBlackPyramid.Hands.unmaskOffhand2H;
local maskMainhand2H = ::LocalBlackPyramid.Hands.maskMainhand2H;
local unmaskMainhand2H = ::LocalBlackPyramid.Hands.unmaskMainhand2H;
local countBagFreeSlots = ::LocalBlackPyramid.Hands.countBagFreeSlots;

// Hook items/item_container — pure Legends-style.
::mods_hookExactClass("items/item_container", function(cls) {

	// Helper callbacks mirroring MSU's item_container equip/unequip hooks so
	// custom dual-wield and Huge 2H branches still notify actor skills (e.g.
	// weapon masteries and RF_WeaponMaster).
	local fireSkillsOnEquip = function( _container, _item )
	{
		try
		{
			if (_container != null && ("Actor" in _container.m) && _container.m.Actor != null && !::MSU.isNull(_container.m.Actor) && _container.m.Actor.isAlive())
				_container.m.Actor.getSkills().onEquip(_item);
		}
		catch (e) {}
	};

	local fireSkillsOnUnequip = function( _container, _item )
	{
		try
		{
			if (_container != null && ("Actor" in _container.m) && _container.m.Actor != null && !::MSU.isNull(_container.m.Actor) && _container.m.Actor.isAlive())
				_container.m.Actor.getSkills().onUnequip(_item);
		}
		catch (e) {}
	};

	// equip() — when a 1H melee mainhand-class weapon is equipped while
	// mainhand is full and offhand is free, place it directly into
	// m.Items[Offhand][0] bypassing vanilla equip()'s slot-type
	// validation. Mirrors Legends' approach exactly.
	//
	// v1.5.27 additions:
	//   * TINY actors: refuse to equip any 2H weapon (mainhand or offhand).
	//   * HUGE actors: 2H weapons may be placed in mainhand WITHOUT marking
	//     the offhand slot as blocked, and a SECOND 2H weapon may be
	//     placed directly into the offhand if Two-Weapon Fighter is owned.
	local origEquip = cls.equip;
	cls.equip = function( _item )
	{
		if (_item == null || _item == -1) return false;

		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return origEquip.call(this, _item);
		// Respect Reforged 0.10.1 RF_canEquip restrictions (e.g. Old Swordmaster weapon rules)
		// before taking any custom Huge/dual-wield placement branch.
		try { if (!this.RF_canEquip(_item)) return false; } catch (e) {}
		local actor = this.m.Actor;
		local actorOK = actor != null && !::MSU.isNull(actor) && actor.getSkills() != null;
		local tiny = actorOK && actor.getSkills().hasSkill("trait.tiny");
		local huge = actorOK && actor.getSkills().hasSkill("trait.huge");
		local isTwoHanded = _item.isItemType(::Const.Items.ItemType.TwoHanded);

		local isRanged    = _item.isItemType(::Const.Items.ItemType.RangedWeapon);

		// ---------------- TINY: refuse 2H MELEE weapons --------------
		// Bows, crossbows and other 2H ranged weapons remain allowed —
		// a small frame can pull a string just fine, what's prohibitive
		// is two-handed *melee* (great swords, polehammers, mauls, etc.).
		// Throwing weapons that are also flagged TwoHanded (e.g. boulder)
		// pass through as well, since RangedWeapon overrides the block.
		if (tiny && isTwoHanded && !isRanged)
		{
			return false;
		}

		// ---------------- HUGE: 2H melee handling --------------------
		// Huge bros bypass the BlockedSlotType check entirely. A 2H going
		// into the mainhand never marks the offhand as -1, and a second
		// 2H may go into the offhand if the perk is owned and the slot
		// is free.
		//
		// v1.5.64: diagnostic build. Every meaningful condition + path
		// logs to log.html so we can pinpoint what the UI is actually
		// calling. Strip this once the duplicate-on-right-click case
		// is solved.
		if (huge && isTwoHanded
			&& _item.isItemType(::Const.Items.ItemType.MeleeWeapon)
			&& !_item.isItemType(::Const.Items.ItemType.RangedWeapon)
			&& _item.getSlotType() == ::Const.ItemSlot.Mainhand)
		{
			local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
			local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
			local hasPerk = actor.getSkills().hasSkill(TwoWeaponPerkID);
			if (mh != null && (!hasPerk || !::LocalBlackPyramid.allowHand(actor, _item))) return false;

			// Migrate any legacy -1 marker the offhand may carry from a
			// pre-1.5.27 save where this Huge bro had a 2H in mainhand
			// under vanilla rules. A leftover -1 would otherwise block
			// further placements forever.
			if (oh == -1)
			{
				this.m.Items[::Const.ItemSlot.Offhand][0] = null;
				oh = null;
			}

			local target;
			if (mh == null)
			{
				// Place into mainhand without setting the -1 blocked marker.
				target = ::Const.ItemSlot.Mainhand;
			}
			else if (oh == null
				&& hasPerk
				&& !mh.isItemType(::Const.Items.ItemType.RangedWeapon))
			{
				// Mainhand occupied → perk-offhand placement.
				target = ::Const.ItemSlot.Offhand;
			}
			else
			{
				return false;
			}

			// Clean up wherever the item currently lives. We can't rely
			// on unequip()/removeFromBag() because:
			//   * unequip() bails if CurrentSlotType is None or Bag
			//   * removeFromBag() bails if CurrentSlotType isn't Bag
			// Walk the source container manually instead.
			local src = _item.getContainer();

			if (src != null)
			{
				local prevSlot = _item.getCurrentSlotType();
				if (prevSlot != ::Const.ItemSlot.Bag && prevSlot != ::Const.ItemSlot.None)
					fireSkillsOnUnequip(src, _item);

				// Scan every slot type on the source container.
				foreach (slotType, slotArr in src.m.Items)
				{
					for (local i = 0; i < slotArr.len(); i++)
					{
						if (slotArr[i] == _item)
						{
							slotArr[i] = null;
						}
					}
				}

				// Clear any -1 marker the item left in its blocked
				// slot on the source container (for vanilla 2H placed
				// into mainhand, this marker lives in offhand).
				if (_item.getBlockedSlotType() != null)
				{
					local bsl = src.m.Items[_item.getBlockedSlotType()];
					for (local i = 0; i < bsl.len(); i++)
					{
						if (bsl[i] == -1) { bsl[i] = null; break; }
					}
				}
				// Fire onUnequip / onRemovedFromBag so anything that
				// the item attached to the source (sprites, listeners)
				// gets cleaned. Wrap in try/catch — some items don't
				// implement these and we don't want a crash.
				try {
					if (prevSlot == ::Const.ItemSlot.Bag)
						_item.onRemovedFromBag();
					else if (prevSlot != ::Const.ItemSlot.None)
						_item.onUnequip();
				} catch (e) {}
			}

			// Defensive sweep: the engine's UI rollback path can leave
			// a stale reference to _item in the world (party) stash,
			// which manifests as a visible duplicate in the inventory
			// pane after the bro picks up its equip-side. Catch and
			// scrub. Wrapped because ::World.Assets may not be
			// populated in every call context (e.g. on world init).
			try {
				if ("World" in ::getroottable()
					&& "Assets" in ::World
					&& !::MSU.isNull(::World.Assets))
				{
					local stash = ::World.Assets.getStash();
					if (stash != null && "m" in stash && "Items" in stash.m)
					{
						foreach (slotArr in stash.m.Items)
						{
							if (slotArr == null) continue;
							for (local i = 0; i < slotArr.len(); i++)
							{
								if (slotArr[i] == _item)
								{
									slotArr[i] = null;
								}
							}
						}
					}
				}
			} catch (e) {}
			_item.setContainer(null);
			_item.setCurrentSlotType(::Const.ItemSlot.None);

			// Now place into target slot.
			this.m.Items[target][0] = _item;
			_item.setContainer(this);
			_item.setCurrentSlotType(target);

			// SlotType + BlockedSlotType + ItemType masquerade. The JS
			// character-screen validator at
			// character_screen_datasource.js:909 fires "Invalid data
			// result" if it finds an item whose ItemType has the
			// TwoHanded bit but is sitting in the offhand slot. It
			// also renders the offhand slot as a "ghost" (the -1
			// blocked-slot visual) whenever the MAINHAND item has
			// BlockedSlotType=Offhand — which every vanilla 2H does.
			// v1.5.64 cleared SlotType and BlockedSlotType alone —
			// that wasn't enough; the validator still rolled back the
			// equip AND the inventory still rendered a ghost.
			//
			// v1.5.65: full masquerade for the offhand 2H plus a
			// separate mask on the mainhand 2H to suppress the ghost
			// render. Sentinels stored on m so the unequip hooks can
			// restore canonical state when each item leaves the slot.
			// Combat behavior is preserved because damage/AP/animation
			// read from m.RegularDamage / m.WeaponBaseDamage /
			// m.WeaponType (none of which are touched). Only perks
			// gated explicitly on isItemType(TwoHanded) — Heavy
			// Weapons being the notable one — won't apply to the
			// offhanded 2H. That's acceptable: a Huge bro using a 2H
			// as a side weapon shouldn't get the same bonus as
			// wielding it properly.
			if (target == ::Const.ItemSlot.Mainhand
				&& _item.isItemType(::Const.Items.ItemType.TwoHanded))
			{
				// Mainhand 2H going in fresh. If offhand is already
				// occupied (rare — usually offhand items get placed
				// after the mh), apply the full mask now. Otherwise
				// leave canonical state until the user equips
				// something to offhand and we mask then. This way a
				// Huge bro using a single 2H still gets Heavy Weapons
				// and other TwoHanded-gated perks.
				local existingOh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
				if (existingOh != null && existingOh != -1)
				{
					maskMainhand2H(_item, this);
				}
				else if (_item.m.BlockedSlotType != null)
				{
					// Canonical single-2H state. Vanilla equip would
					// have stamped a -1 ghost into the cell pointed
					// to by m.BlockedSlotType (always Offhand for
					// vanilla 2H). Our direct-placement code above
					// bypassed that step. Add it now — several vanilla
					// code paths assume the ghost is present whenever
					// the mainhand has BlockedSlotType set. Notably:
					// the dropPaperdollItemIntoBag callback at
					// character_screen_datasource.js:1313 bails with
					// "Invalid data result" when the C++ binding's
					// state serializer hits the inconsistency
					// (TwoHanded item in mh, null where -1 expected
					// in offhand). User-reported in v1.5.71.
					local bs = _item.m.BlockedSlotType;
					if (bs >= 0 && bs < this.m.Items.len())
					{
						local bsArr = this.m.Items[bs];
						if (bsArr.len() > 0 && bsArr[0] == null)
						{
							bsArr[0] = -1;
						}
					}
				}
			}
			else if (target == ::Const.ItemSlot.Offhand
				&& _item.isItemType(::Const.Items.ItemType.TwoHanded))
			{
				// BUG1 ROOT FIX (v1.5.78): call onEquip() BEFORE masking.
				// Weapon attack skills are registered in the weapon's own
				// m.Skills and copied into the actor's skill container by
				// item.onEquip(). If we mask first (clearing the TwoHanded
				// bit and forcing m.SlotType=Offhand) and THEN call onEquip,
				// the engine binds the attacks to an inconsistent item state
				// — the skill dump showed getItem() != offhand and
				// offhand.getSkills() intermittently collapsing to len=0,
				// so skills.update() kept evicting the offhand attacks (the
				// "sometimes shows, sometimes doesn't" bug). Equipping while
				// the item is still a clean 2H binds the attacks to the
				// correct instance; the mask then applies on top and the
				// attacks persist.
				_item.onEquip();
				fireSkillsOnEquip(this, _item);

				maskOffhand2H(_item);

				// Now also mask the mainhand 2H (if any) so the JS
				// inventory renderer doesn't decide "mh has 2H, oh
				// must be ghost" — which has been overriding our
				// real offhand item visually and forcing the engine
				// rollback regardless of the offhand's own state.
				local existingMh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
				if (existingMh != null && existingMh != -1
					&& existingMh.isItemType(::Const.Items.ItemType.TwoHanded))
				{
					maskMainhand2H(existingMh, this);
				}

				actor.getSkills().update();
				actor.setDirty(true);
				return true;
			}

			_item.onEquip();
			fireSkillsOnEquip(this, _item);
			actor.getSkills().update();
			actor.setDirty(true);
			return true;
		}

		// ---------------- Existing 1H melee → offhand path -----------
		if (_item.getSlotType() == ::Const.ItemSlot.Mainhand
			&& _item.getBlockedSlotType() == null)
		{
			local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
			local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);

			if (mh != null
				&& oh == null
				// Don't dual-wield over a thrown-weapon mainhand (player is
				// in a ranged loadout — the mainhand isn't really "occupied"
				// in melee terms).
				&& !mh.isItemType(::Const.Items.ItemType.RangedWeapon)
				// Item must not already be equipped somewhere else.
				&& _item.getCurrentSlotType() == ::Const.ItemSlot.None)
			{
				// Note: previous versions had a `!this.hasBlockedSlot(Offhand)`
				// guard here. That check evaluated true whenever the mainhand
				// 2H had its canonical BlockedSlotType=Offhand and the engine
				// had stamped a -1 ghost into the offhand cell — which is
				// THE standard state for a 2H bro and exactly the state in
				// which we want this branch to fire. The guard was rejecting
				// every legitimate dual-wield equip onto a 2H bro. Removed.
				// The maskMainhand2H call below clears that ghost.

				// Restore a recorded matching pair on a risen or bound orc. Do not
				// grant enemy follow-up perks or relax any player/2H restrictions.
				local pairedOrc = actorOK && (actor.ClassName.find("bgp_undead_orc_") == 0 || actor.ClassName.find("bgp_pet_orc_") == 0)
					&& (mh.ClassName == "orc_axe" || mh.ClassName == "orc_cleaver") && mh.ClassName == _item.ClassName;
				if (actorOK && (pairedOrc || actor.getSkills().hasSkill(TwoWeaponPerkID)) && isOffhandableMelee(_item, actor)
					&& ::LocalBlackPyramid.allowHand(actor, _item))
				{
					// If mainhand is a 2H (Huge bro 2H+1H combo), mask
					// it BEFORE we place. The mask helper also clears
					// the -1 offhand ghost vanilla 2H equip left behind,
					// so the slot is free for our placement.
					if (mh.isItemType(::Const.Items.ItemType.TwoHanded)
						&& mh.m.BlockedSlotType != null)
					{
						maskMainhand2H(mh, this);
					}

					this.m.Items[::Const.ItemSlot.Offhand][0] = _item;
					_item.setContainer(this);
					_item.setCurrentSlotType(::Const.ItemSlot.Offhand);

					_item.onEquip();
					fireSkillsOnEquip(this, _item);
					actor.getSkills().update();
					actor.setDirty(true);
					return true;
				}
			}
		}

		return origEquip.call(this, _item);
	}

	// unequip() — handles the perk-offhanded case (1H melee whose
	// m.SlotType=Mainhand currently sits in Offhand). Vanilla unequip()
	// looks at item.m.SlotType (Mainhand) and tries to clear the
	// mainhand slot, missing the actual placement. Mirrors Legends.
	local origUnequip = cls.unequip;
	cls.unequip = function( _item )
	{
		if (_item == null || _item == -1) return null;

		// ---- Hacked mainhand 2H mask - cascade unequip first ----
		// User-stated requirement: unequipping the mainhand in a
		// dual-wield setup should clear the offhand too, **putting
		// it into the bag** rather than dropping the reference on
		// the floor. Pre-check: we need TWO free bag slots — one
		// for the offhand item that we'll bag here, and one for
		// the mainhand item that the vanilla character-screen
		// handler will try to bag right after us. If there isn't
		// enough room we refuse the entire operation: both items
		// stay equipped, neither is lost. The user has to free
		// space in the bag first. (User-reported edge case in
		// v1.5.70 where the offhand item disappeared because the
		// bag was full.)
		//
		// Order when we DO cascade: cascade-unequip oh first. Its
		// offhand-2h / 1h-in-offhand branch detects the mh_mask
		// sentinel and runs unmaskMainhand2H(mh, this) which both
		// restores the canonical mh fields AND re-inserts the -1
		// offhand ghost. Then we fall through to vanilla unequip
		// on the mh itself, which will clear that ghost on the way
		// out.
		if ("bp_aug_huge_mh_mask" in _item.m
			&& _item.m.bp_aug_huge_mh_mask
			&& _item.getCurrentSlotType() == ::Const.ItemSlot.Mainhand)
		{
			local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
			if (oh != null && oh != -1)
			{
				// Need bag space for both oh (here) and mh (vanilla
				// addToBag after us). If not available, abort the
				// entire unequip — both items stay equipped, neither
				// is lost. Returning false from this hook means
				// origUnequip never runs; mh.CurrentSlotType stays
				// Mainhand; vanilla's subsequent addToBag(mh) bails
				// with "already placed somewhere else"; user sees
				// nothing happened.
				if (countBagFreeSlots(this) < 2)
				{
					return false;
				}

				this.unequip(oh);     // recurses; oh's branch unmasks mh
				this.addToBag(oh);    // bag space verified, succeeds
			}

			// Defensive: if the cascade didn't unmask mh (e.g. oh
			// was absent), restore now.
			if ("bp_aug_huge_mh_mask" in _item.m && _item.m.bp_aug_huge_mh_mask)
			{
				unmaskMainhand2H(_item, this);
			}
			// Fall through to vanilla unequip for the mh itself.
		}

		// ---- Hacked 2H-in-offhand (Huge perk dual-wield) -------
		// Detected via the sentinel m.bp_aug_huge_offhand_2h we set on
		// equip. Unequip removes the item from offhand directly (the
		// item lives in m.Items[Offhand] but its m.SlotType also says
		// Offhand, so vanilla unequip would handle the find but would
		// not restore the canonical 2H markers afterwards). Restore
		// SlotType=Mainhand, BlockedSlotType=Offhand, ItemType
		// |= TwoHanded, sentinel=false — putting the item back to its
		// original shape so it works normally in the bag, stash, or on
		// a different bro.
		if ("bp_aug_huge_offhand_2h" in _item.m
			&& _item.m.bp_aug_huge_offhand_2h
			&& _item.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
		{
			if (this.getItemAtSlot(::Const.ItemSlot.Offhand) == _item)
			{
				fireSkillsOnUnequip(this, _item);
				_item.onUnequip();
				_item.setContainer(null);
				_item.setCurrentSlotType(::Const.ItemSlot.None);
				this.m.Items[::Const.ItemSlot.Offhand][0] = null;

				unmaskOffhand2H(_item);

				// Offhand is now empty. If the mainhand still carries
				// the mh mask (e.g. unequip was called directly on
				// the offhand without going through the mh cascade),
				// restore the mh too.
				local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
				if (mh != null && mh != -1
					&& "bp_aug_huge_mh_mask" in mh.m
					&& mh.m.bp_aug_huge_mh_mask)
				{
					unmaskMainhand2H(mh, this);
				}

				local actor = this.m.Actor;
				if (actor != null && !::MSU.isNull(actor) && actor.isAlive())
				{
					actor.getSkills().update();
					actor.setDirty(true);
				}
				return true;
			}
			return false;
		}

		if (_item.getSlotType() == ::Const.ItemSlot.Mainhand
			&& _item.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
		{
			if (this.getItemAtSlot(::Const.ItemSlot.Offhand) == _item)
			{
				fireSkillsOnUnequip(this, _item);
				_item.onUnequip();
				_item.setContainer(null);
				_item.setCurrentSlotType(::Const.ItemSlot.None);
				this.m.Items[::Const.ItemSlot.Offhand][0] = null;

				local actor = this.m.Actor;
				if (actor != null && !::MSU.isNull(actor) && actor.isAlive())
				{
					// Offhand emptied — if mainhand 2H is masked,
					// restore now.
					local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
					if (mh != null && mh != -1
						&& "bp_aug_huge_mh_mask" in mh.m
						&& mh.m.bp_aug_huge_mh_mask)
					{
						unmaskMainhand2H(mh, this);
					}

					// Re-equip the mainhand so any shared skill instances
					// that the offhand provided get re-attached.
					if (mh != null)
					{
						mh.onUnequip();
						mh.onEquip();
						::LocalBlackPyramid.Hands.restoreMeleeMastery(actor, mh);
					}
					actor.getSkills().update();
				}
				return true;
			}
			return false;
		}

		local result = origUnequip.call(this, _item);

		// If the user just took the mainhand off and our 1H melee is in
		// the offhand, re-stamp it via onUnequip+onEquip so any shared
		// skill instances get re-attached correctly to the actor.
		if (result
			&& _item.getSlotType() == ::Const.ItemSlot.Mainhand
			&& this.m.Actor != null && !::MSU.isNull(this.m.Actor)
			&& this.m.Actor.isAlive())
		{
			local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
			if (oh != null && isPerkOffhanded(oh))
			{
				oh.onUnequip();
				oh.onEquip();
				::LocalBlackPyramid.Hands.restoreMeleeMastery(this.m.Actor, oh);
			}
		}

		return result;
	}

	// ===================================================================
	// cls.swap hook — block engine fallback after JS validator rollback.
	//
	// When the JS character-screen validator at
	// character_screen_datasource.js:909 rejects our 2H-in-offhand
	// placement, the engine falls back to vanilla swap() to "fix" the
	// state: unequip the original mainhand, addToBag it, removeFromBag
	// the new item, equip the new item — landing it in mainhand
	// instead of offhand and dragging the old mainhand to the bag.
	//
	// That fallback is exactly the "weapon replaces mainhand, old
	// mainhand falls to bag, no dual-wield" behavior the user
	// reported. We can't suppress the validator itself (it's in JS),
	// but we CAN refuse the fallback swap when we detect it.
	//
	// Detection: if either side of the swap carries our
	// bp_aug_huge_offhand_2h sentinel, this is the rollback path —
	// abort.
	// ===================================================================
	local origSwap = cls.swap;
	cls.swap = function( _itemA, _itemB )
	{
		local taggedA = _itemA != null && _itemA != -1
			&& "bp_aug_huge_offhand_2h" in _itemA.m
			&& _itemA.m.bp_aug_huge_offhand_2h;
		local taggedB = _itemB != null && _itemB != -1
			&& "bp_aug_huge_offhand_2h" in _itemB.m
			&& _itemB.m.bp_aug_huge_offhand_2h;

		// Also refuse the engine's swap() fallback when it touches one of our
		// perk-offhanded 1H weapons. That fallback fires after a refused / no-op
		// equip and would otherwise shove the incoming weapon into the mainhand,
		// breaking the "bag full -> nothing happens" rule.
		local perkA = _itemA != null && _itemA != -1 && isPerkOffhanded(_itemA);
		local perkB = _itemB != null && _itemB != -1 && isPerkOffhanded(_itemB);

		if (taggedA || taggedB || perkA || perkB)
		{
			return false;
		}

		return origSwap.call(this, _itemA, _itemB);
	};

	// onDeserialize override — Legends-style.
	// Detects "slot=Offhand AND item is a 1H melee mainhand-class weapon"
	// and places the item directly into m.Items[Offhand][0], bypassing
	// vanilla equip() validation.
	//
	// Also runs a "MIGRATION" pass: if a save was made by 1.5.8/1.5.10
	// (when we mutated m.SlotType=Offhand), the item arrives with
	// m.SlotType=Offhand. We revert it to Mainhand so the runtime no
	// longer relies on the mutation.
	cls.onDeserialize = function( _in )
	{
		this.m.UnlockedBagSlots = _in.readU8();

		local numItems = _in.readU8();
		for (local i = 0; i < numItems; ++i)
		{
			local slotType = _in.readU8();
			local item = ::new(::IO.scriptFilenameByHash(_in.readI32()));
			item.onDeserialize(_in);

			// MIGRATION: if a 1H melee weapon arrives with the legacy
			// m.SlotType=Offhand mutation (saved by 1.5.8 / 1.5.10),
			// revert to Mainhand. The new architecture identifies these
			// items by slot location, not by m.SlotType.
			if (item.m.SlotType == ::Const.ItemSlot.Offhand
				&& isOneHandedMeleeWeaponClass(item))
			{
				item.m.SlotType = ::Const.ItemSlot.Mainhand;
			}

			local placed = false;

			local weaponOffhand = slotType == ::Const.ItemSlot.Offhand && item.isItemType(::Const.Items.ItemType.MeleeWeapon);
			if (weaponOffhand && !::LocalBlackPyramid.allowHand(this.m.Actor, item))
			{
				::World.Assets.getOverflowItems().push(item);
				continue;
			}
			if (slotType == ::Const.ItemSlot.Bag)
			{
				placed = this.addToBag(item);
			}
			else if (slotType == ::Const.ItemSlot.Offhand
				&& isOneHandedMeleeWeaponClass(item))
			{
				// Perk-offhanded weapon: place directly into the offhand
				// slot, bypassing equip() validation.
				this.m.Items[::Const.ItemSlot.Offhand][0] = item;
				item.setContainer(this);
				item.setCurrentSlotType(::Const.ItemSlot.Offhand);
				item.onEquip();
				fireSkillsOnEquip(this, item);
				placed = true;
			}
			else if (slotType == ::Const.ItemSlot.Offhand
				&& ::MSU.isKindOf(item, "weapon")
				&& item.isItemType(::Const.Items.ItemType.Weapon)
				&& item.isItemType(::Const.Items.ItemType.MeleeWeapon)
				&& !item.isItemType(::Const.Items.ItemType.RangedWeapon))
			{
				// 2H melee weapon in offhand (Huge dual-wield, v1.5.27+).
				// Save format options:
				//   (a) vanilla item.onSerialize wrote canonical fields,
				//       so the loaded item has m.SlotType=Mainhand,
				//       m.BlockedSlotType=Offhand, TwoHanded bit set.
				//   (b) our runtime masquerade was serialized too —
				//       m.SlotType=Offhand, BlockedSlotType=null,
				//       TwoHanded bit cleared, sentinel present.
				// Either way, place first and notify skills while canonical
				// fields remain intact (matching v1.5.78), then re-apply
				// the masquerade idempotently.
				this.m.Items[::Const.ItemSlot.Offhand][0] = item;
				item.setContainer(this);
				item.setCurrentSlotType(::Const.ItemSlot.Offhand);
				item.onEquip();
				fireSkillsOnEquip(this, item);
				maskOffhand2H(item);
				placed = true;

				// If the mainhand has already been deserialized and
				// is a 2H, mask it too — the JS UI and our cls.equip
				// hook both rely on the matched mh+oh masquerade.
				local existingMh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
				if (existingMh != null && existingMh != -1
					&& existingMh.isItemType(::Const.Items.ItemType.TwoHanded)
					&& existingMh.m.BlockedSlotType != null)
				{
					maskMainhand2H(existingMh, this);
				}
			}
			else
			{
				placed = this.equip(item);
			}

			// LAST-RESORT: don't drop perk-eligible 1H melees on the floor.
			// If placement failed but offhand is free, force-place it
			// rather than overflow.
			if (!placed && slotType == ::Const.ItemSlot.Offhand
				&& isOneHandedMeleeWeaponClass(item)
				&& this.m.Items[::Const.ItemSlot.Offhand][0] == null)
			{
				this.m.Items[::Const.ItemSlot.Offhand][0] = item;
				item.setContainer(this);
				item.setCurrentSlotType(::Const.ItemSlot.Offhand);
				item.onEquip();
				fireSkillsOnEquip(this, item);
				placed = true;
			}

			if (!placed)
			{
				try {
					::World.Assets.getOverflowItems().push(item);
				} catch (e) {
					// Overflow stash unavailable (e.g. tactical pre-init).
				}
			}
		}
	}
});
