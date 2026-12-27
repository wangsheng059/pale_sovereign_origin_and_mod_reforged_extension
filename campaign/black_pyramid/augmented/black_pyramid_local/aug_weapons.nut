local isPerkOffhanded = ::LocalBlackPyramid.Hands.isPerkOffhanded;


// Hook items/weapons/weapon — fix the "right-hand sprite disappears on
// settlement entry / save-load" symptom.
//
// Root cause: vanilla weapon.updateAppearance(), setBloodied() and
// onUnequip() all decide which appearance brush slot to paint based on
// `this.m.SlotType` (the class-declared slot), NOT on
// `getCurrentSlotType()` (where the item actually is). For our
// perk-offhanded item — m.SlotType=Mainhand, currently in the Offhand
// slot — they paint into appearance.Weapon (mainhand brush), wiping
// the actual mainhand item's sprite. v1.5.12 only post-fixed onEquip,
// which missed setBloodied calls (combat exit, settlement entry), the
// onUnequip path, and any other future vanilla call that triggers
// updateAppearance. v1.5.13 replaces these three methods entirely so
// they branch on getCurrentSlotType() instead.
//
// Same idea Legends uses (see legends/hooks/items/weapons/weapon.nut).
::mods_hookExactClass("items/weapons/weapon", function(cls) {

	// FIX BUG 1 (v1.5.13) — full replacement of vanilla updateAppearance.
	// Logic mirrors vanilla but reads getCurrentSlotType() to pick the
	// brush slot, so the perk-offhand item paints `appearance.Shield`
	// regardless of m.SlotType still saying Mainhand.
	cls.updateAppearance = function()
	{
		if (!this.isEquipped()) return;
		local container = this.getContainer();
		if (container == null) return;
		local app = container.getAppearance();
		if (app == null) return;

		local slot = this.getCurrentSlotType();
		local changed = false;

		if (this.m.ShowArmamentIcon)
		{
			if (slot == ::Const.ItemSlot.Offhand)
			{
				changed = app.Shield != this.m.ArmamentIcon;
				app.Shield = this.m.ArmamentIcon;
			}
			else
			{
				changed = app.Weapon != this.m.ArmamentIcon;
				app.Weapon = this.m.ArmamentIcon;
				app.TwoHanded = this.m.BlockedSlotType != null;
			}
		}
		else if (slot == ::Const.ItemSlot.Offhand)
		{
			changed = app.Shield != "";
			app.Shield = "";
		}
		else
		{
			changed = app.Weapon != "";
			app.Weapon = "";
			app.TwoHanded = false;
		}

		if (changed) container.updateAppearance();
	}

	// FIX BUG 1 (v1.5.13) — full replacement of vanilla setBloodied.
	// Vanilla writes appearance.Weapon directly when m.SlotType !=
	// Offhand, bypassing updateAppearance() and our hook. We reproduce
	// the exact logic but route through getCurrentSlotType().
	cls.setBloodied = function( _isBloodied )
	{
		if (_isBloodied == this.m.IsBloodied) return;
		this.m.IsBloodied = _isBloodied;

		if (!this.m.ShowArmamentIcon) return;
		local container = this.getContainer();
		if (container == null) return;
		local app = container.getAppearance();
		if (app == null) return;

		local slot = this.getCurrentSlotType();
		local hasBloodBrush = _isBloodied && this.doesBrushExist(this.m.ArmamentIcon + "_bloodied");
		local brush = hasBloodBrush ? this.m.ArmamentIcon + "_bloodied" : this.m.ArmamentIcon;

		if (slot == ::Const.ItemSlot.Offhand)
		{
			app.Shield = brush;
		}
		else
		{
			app.Weapon = brush;
		}

		container.updateAppearance();
	}

	// FIX BUG 1 (v1.5.13) — full replacement of vanilla onUnequip.
	// Vanilla clears appearance.Weapon when m.SlotType != Offhand, so
	// for our perk-offhand item it would wipe the mainhand brush slot
	// while in fact we need to clear appearance.Shield (the offhand
	// visual slot the item was actually occupying).
	cls.onUnequip = function()
	{
		this.m.IsBloodied = false;
		this.item.onUnequip();

		if (this.m.ShowArmamentIcon)
		{
			local container = this.getContainer();
			if (container != null)
			{
				local app = container.getAppearance();
				if (app != null)
				{
					local slot = this.getCurrentSlotType();
					if (slot == ::Const.ItemSlot.Offhand)
					{
						app.Shield = "";
					}
					else
					{
						app.Weapon = "";
						app.TwoHanded = false;
					}
				}
				container.updateAppearance();
			}
		}
	}

	// FIX: offhand weapon must NOT contribute its properties to the
	// character sheet (_properties — reach, damage display, etc.).
	// Vanilla weapon.onUpdateProperties runs for BOTH equipped weapons
	// and sums all values. We skip the call for the perk-offhanded
	// weapon so only the mainhand affects tooltips, reach and display.
	// Skill damage (Chop, etc.) reads from the item at attack time and
	// is unaffected.
	local origOnUpdateProperties = cls.onUpdateProperties;
	cls.onUpdateProperties = function( _properties )
	{
		if (isPerkOffhanded(this)) return;
		origOnUpdateProperties.call(this, _properties);
	}
});

// -------------------------------------------------------------------------------
// 4c-ter. Report the truth for isItemType(TwoHanded) on a masked 2H weapon.
//
//   maskOffhand2H / maskMainhand2H clear the TwoHanded bit from m.ItemType so
//   the JS character screen accepts a two-hander in the offhand slot. Side
//   effect: every perk that gates on weapon.isItemType(TwoHanded) — RF's
//   Leverage, Whirling Death, Juggernaut, Bone Breaker, Concussive Strikes and
//   any others — then sees a Huge bro's two-handers as one-handed and does
//   nothing. We restore the truth at the method level ONLY (a masked weapon is
//   flagged by its sentinel), while leaving the serialized m.ItemType number
//   untouched, so the JS masquerade is unaffected. The mod's own equip/swap/mask
//   logic already guards masked items by sentinel (or runs on the clean incoming
//   item before masking), so it is not disturbed by this. Only the TwoHanded
//   query is special-cased; every other type falls through unchanged.
//   NOTE: hooked on items/item (where isItemType is actually defined) — hooking
//   items/weapons/weapon throws "index 'isItemType' does not exist" because the
//   method is inherited there, not an own member. The sentinels only ever sit on
//   our masked weapons, so non-weapon items fall straight through.
::mods_hookExactClass("items/item", function(cls) {
	if (!("isItemType" in cls)) return;
	local origIsItemType = cls.isItemType;
	cls.isItemType = function( ... )
	{
		if (vargv.len() >= 1
			&& vargv[0] == ::Const.Items.ItemType.TwoHanded
			&& ((("bp_aug_huge_offhand_2h" in this.m) && this.m.bp_aug_huge_offhand_2h)
			 || (("bp_aug_huge_mh_mask" in this.m) && this.m.bp_aug_huge_mh_mask)))
		{
			return true;
		}
		if (vargv.len() == 1) return origIsItemType.call(this, vargv[0]);
		local args = [this];
		args.extend(vargv);
		return origIsItemType.acall(args);
	}
});
