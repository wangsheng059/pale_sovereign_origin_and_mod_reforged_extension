// ============================================================
// Black Pyramid: Smith — Anvil dialog (backend)
//
// A town-screen module, opened from a weaponsmith's shop window.
//
// Anvil slots (m.Slots):
//   0      — top slot: a weapon to smelt or temper / the result
//   1..4   — lower slots: metal ingots (forging), lindwurm blood + gold ingot
//            (tempering) or gold items (casting) — one kind of work at a time
//   5      — schematic
//
// The action button follows what lies in the lower slots:
//   ingots / schematic -> Forge, blood / gold ingot -> Temper, gold items -> Cast.
//
// Items on the anvil are taken OUT of the company stash. Every way of leaving
// the window (back, leave, Esc, closing the town, saving the game) puts them
// back with returnAll(). The anvil never holds more items than were taken
// from the stash (smelting 1 -> 1, forging 5 -> 1), so they always fit back.
//
// The forging smith's pouch (сумка Подмастерья) is shown next to the anvil:
// a click puts a material from it on the anvil. Such an item remembers its
// pouch slot (m.Origins) and goes back into the pouch, not into the stash,
// when it leaves the anvil unused.
// ============================================================

this.bps_anvil_dialog_module <- this.inherit("scripts/ui/screens/ui_module", {
	m = {
		Slots = null,
		Origins = null,     // per anvil slot: { Item, Slot } if the item came from the pouch
		InventoryFilter = 0
	},

	function create()
	{
		this.m.ID = "BPSAnvilDialogModule";
		this.m.Slots = [null, null, null, null, null, null];
		this.m.Origins = [null, null, null, null, null, null];
		this.m.InventoryFilter = this.Const.Items.ItemFilter.All;
		this.ui_module.create();
	}

	function destroy()
	{
		this.returnAll();
		this.ui_module.destroy();
	}

	function clear()
	{
		this.returnAll();
	}

	// ── Leaving ──
	function onLeaveButtonPressed()
	{
		this.returnAll();
		this.m.Parent.onModuleClosed();
	}

	function onBackButtonPressed()
	{
		this.returnAll();
		this.m.Parent.showShopDialog();
	}

	function onModuleHidden()
	{
		this.returnAll();
		this.ui_module.onModuleHidden();
	}

	// Was the item in this anvil slot taken from the smith's pouch? (null if not)
	function getOriginSlot( _i )
	{
		if (this.m.Origins == null || this.m.Slots == null) return null;
		local o = this.m.Origins[_i];
		if (o == null) return null;
		if (o.Item != this.m.Slots[_i]) { this.m.Origins[_i] = null; return null; }   // used up / replaced
		return o.Slot;
	}

	// Takes the item off the anvil slot: back into the pouch it came from, or into the stash.
	// Returns false only if the stash is full (and _force is false).
	function releaseSlot( _i, _force )
	{
		local it = this.m.Slots[_i];
		if (it == null) return true;
		local origin = this.getOriginSlot(_i);
		if (origin != null)
		{
			local smith = ::BPSmith.getSmith();
			if (smith != null && ::BPSmith.Pouch.put(smith, it, origin) != null)
			{
				this.m.Slots[_i] = null;
				this.m.Origins[_i] = null;
				return true;
			}
		}

		local stash = this.World.Assets.getStash();
		if (stash.add(it) == null)
		{
			if (!_force) return false;
			// Should never happen (see header); never lose the item.
			// Fix: used to call stash.makeEmptySlots(1), which deletes the cheapest
			// ordinary stash item. Now the item goes above the stash limit instead.
			::logWarning("BP Smith: stash full while returning " + it.getName() + " from the anvil, placing it above the limit.");
			if (!::BPSmith.Pouch.toStash(it)) return false;
		}
		this.m.Slots[_i] = null;
		if (this.m.Origins != null) this.m.Origins[_i] = null;
		return true;
	}

	// Put everything on the anvil back (into the pouch it came from, or the stash).
	function returnAll()
	{
		if (this.m.Slots == null) return;
		try { if (this.World.Assets.getStash() == null) return; } catch (e) { return; }

		for (local i = 0; i < this.m.Slots.len(); i++)
		{
			if (this.m.Slots[i] == null) continue;
			this.releaseSlot(i, true);
		}
	}

	// ============================================================
	//  Data for the UI
	// ============================================================

	function queryData()
	{
		::BPSmith.Pouch.sweep();
		local smith = ::BPSmith.getSmith();
		local ret = {
			Title = ::BPSmith.T("AnvilTitle"),
			SubTitle = ::BPSmith.T("AnvilSubTitle"),
			Texts = {
				AnvilHeader = ::BPSmith.T("AnvilHeader"),
				StashHeader = ::BPSmith.T("StashHeader"),
				Smelt = ::BPSmith.T("ButtonSmelt"),
				Forge = ::BPSmith.T("ButtonForge"),
				Temper = ::BPSmith.T("ButtonTemper"),
				Cast = ::BPSmith.T("ButtonCast"),
				Back = ::BPSmith.T("ButtonBack"),
				Name = ::BPSmith.T("NameLabel"),
				MaxNameLength = ::BPSmith.Config.MaxNameLength
			},
			SmithLine = smith == null ? ::BPSmith.T("HintNoSmith")
				: ::BPSmith.Tf("SmithLine", smith.getName(), "" + smith.getLevel(), "" + ::BPSmith.getBonusCap(smith.getLevel())),
			Assets = this.m.Parent.queryAssetsInformation()
		};
		this.addStashData(ret);
		this.addAnvilData(ret);
		return ret;
	}

	function addStashData( _ret )
	{
		local stash = this.World.Assets.getStash();
		_ret.Stash <- [];
		this.UIDataHelper.convertItemsToUIData(stash.getItems(), _ret.Stash, this.Const.UI.ItemOwner.Stash, this.m.InventoryFilter);
		_ret.StashSpaceUsed <- stash.getNumberOfFilledSlots();
		_ret.StashSpaceMax <- stash.getCapacity();
	}

	function addAnvilData( _ret )
	{
		_ret.Anvil <- [];
		foreach (it in this.m.Slots)
			_ret.Anvil.push(it == null ? null : this.UIDataHelper.convertItemToUIData(it, true, this.Const.UI.ItemOwner.Stash));
		local st = this.getState();
		_ret.CanSmelt <- st.CanSmelt;
		_ret.CanForge <- st.CanForge;
		_ret.Action <- st.Action;
		_ret.ActionLabel <- ::BPSmith.T(st.Action == "temper" ? "ButtonTemper" : (st.Action == "cast" ? "ButtonCast" : "ButtonForge"));
		_ret.Hint <- st.Hint;

		local smith = ::BPSmith.getSmith();
		_ret.Pouch <- smith == null ? null : ::BPSmith.Pouch.toUIData(smith, "bps-anvil-pouch");
	}

	function queryFullUpdate( _error = null )
	{
		local ret = { Assets = this.m.Parent.queryAssetsInformation() };
		this.addStashData(ret);
		this.addAnvilData(ret);
		if (_error != null) ret.Error <- _error;
		return ret;
	}

	// ============================================================
	//  Rules
	// ============================================================

	// What kind of work an item in the lower slots belongs to:
	// "ingot" (metal ingots), "temper" (blood, gold ingot), "gold" (gold items), or null.
	function getGroupOf( _item )
	{
		if (_item == null) return null;
		local id = _item.getID();
		if (id == ::BPSmith.IngotID || id == ::BPSmith.FineIngotID) return "ingot";
		if (::BPSmith.isBlood(_item) || ::BPSmith.isGoldIngot(_item)) return "temper";
		if (::BPSmith.getGoldWeight(_item) > 0) return "gold";
		return null;
	}

	function getLowerInfo()
	{
		local r = { Count = 0, Group = null, Kind = null, Mixed = false, Blood = 0, GoldIngot = 0, Weight = 0 };
		for (local i = 1; i <= 4; i++)
		{
			local it = this.m.Slots[i];
			if (it == null) continue;
			r.Count++;
			local g = this.getGroupOf(it);
			if (r.Group == null) r.Group = g;
			if (g == "ingot")
			{
				if (r.Kind == null) r.Kind = it.getID();
				else if (r.Kind != it.getID()) r.Mixed = true;
			}
			else if (g == "temper")
			{
				if (::BPSmith.isBlood(it)) r.Blood++;
				else r.GoldIngot++;
			}
			else if (g == "gold")
			{
				r.Weight += ::BPSmith.getGoldWeight(it);
			}
		}
		return r;
	}

	// Old name, still used here and there.
	function getIngotInfo()
	{
		return this.getLowerInfo();
	}

	function getAction()
	{
		local low = this.getLowerInfo();
		if (low.Group == "temper") return "temper";
		if (low.Group == "gold") return "cast";
		return "forge";
	}

	function getState()
	{
		local smith = ::BPSmith.getSmith();
		local top = this.m.Slots[0];
		local schematic = this.m.Slots[5];
		local low = this.getLowerInfo();
		local need = ::BPSmith.Config.IngotsPerForge;
		local c = ::BPSmith.Config;

		local st = { CanSmelt = false, CanForge = false, Action = this.getAction(), Hint = "" };

		if (smith == null)
		{
			st.Hint = ::BPSmith.T("HintNoSmith");
			return st;
		}

		// ── Tempering ──
		if (st.Action == "temper")
		{
			if (top == null) st.Hint = ::BPSmith.T("HintTemperNeedWeapon");
			else if (!::BPSmith.isFamedWeapon(top)) st.Hint = ::BPSmith.T("HintTemperNotFamed");
			else if (low.Blood < c.TemperBloodCount || low.GoldIngot < c.TemperGoldCount)
				st.Hint = ::BPSmith.Tf("HintTemperNeed", "" + c.TemperBloodCount, "" + low.Blood, "" + c.TemperGoldCount, "" + low.GoldIngot);
			else if (::BPSmith.getTemperOptions(top).len() == 0) st.Hint = ::BPSmith.T("HintTemperNothing");
			else
			{
				st.CanForge = true;
				st.Hint = ::BPSmith.Tf("HintTemperReady", top.getName());
			}
			return st;
		}

		// ── Casting gold ──
		if (st.Action == "cast")
		{
			local w = low.Weight;
			local needW = c.CastWeightNeeded;
			if (w < needW) st.Hint = ::BPSmith.Tf("HintCastWeight", "" + w, "" + needW);
			else if (top != null) st.Hint = ::BPSmith.T("HintClearTop");
			else
			{
				st.CanForge = true;
				st.Hint = w > needW ? ::BPSmith.Tf("HintCastExcess", "" + (w - needW)) : ::BPSmith.T("HintCastReady");
			}
			return st;
		}

		// ── Smelting ── (a non-weapon on top is a finished gold ingot: nothing to say)
		if (top != null && top.isItemType(this.Const.Items.ItemType.Weapon))
		{
			local res = ::BPSmith.getSmeltResult(top);
			if (res != null)
			{
				st.CanSmelt = true;
				st.Hint = ::BPSmith.Tf("HintSmelt", ::BPSmith.T(res == ::BPSmith.FineIngotID ? "FineIngotName" : "IngotName"));
			}
			else
			{
				st.Hint = ::BPSmith.T("HintCantSmelt");
			}
		}

		// ── Forging (a hint about forging wins only if smelting is not on the table) ──
		if (low.Count > 0 || schematic != null)
		{
			local hint = null;
			if (low.Mixed) hint = ::BPSmith.T("HintMixed");
			else if (low.Count < need) hint = ::BPSmith.Tf("HintNeedIngots", "" + need, "" + low.Count);
			else if (schematic == null) hint = ::BPSmith.T("HintNeedSchematic");
			else if (top != null) hint = ::BPSmith.T("HintClearTop");
			else
			{
				local fine = low.Kind == ::BPSmith.FineIngotID;
				local script = schematic.getWeaponScript();
				if (script != null && (!fine || ::BPSmith.getNamedScript(script) != null))
				{
					st.CanForge = true;
					hint = fine ? ::BPSmith.T("HintForgeFamed") : ::BPSmith.Tf("HintForgeRegular", "" + ::BPSmith.getBonusCap(smith.getLevel()));
				}
				else hint = ::BPSmith.T("SchematicUnknown");
			}
			if (!st.CanSmelt) st.Hint = hint;
		}

		if (st.Hint == "") st.Hint = ::BPSmith.T("HintEmpty");
		return st;
	}

	function getFreeLowerSlot()
	{
		for (local i = 1; i <= 4; i++)
			if (this.m.Slots[i] == null) return { Slot = i };
		return { Error = ::BPSmith.T("SlotTaken") };
	}

	// Which anvil slot an item goes to. Returns { Slot } or { Error }.
	function findSlotFor( _item )
	{
		local id = _item.getID();
		local low = this.getLowerInfo();
		local group = this.getGroupOf(_item);
		local c = ::BPSmith.Config;

		if (group != null)
		{
			// one kind of work at a time; a schematic means forging
			if (low.Group != null && low.Group != group) return { Error = ::BPSmith.T("HintMixedKinds") };
			if (group != "ingot" && this.m.Slots[5] != null) return { Error = ::BPSmith.T("HintMixedKinds") };

			if (group == "ingot" && low.Kind != null && low.Kind != id) return { Error = ::BPSmith.T("HintMixed") };
			if (group == "temper")
			{
				if (::BPSmith.isBlood(_item) && low.Blood >= c.TemperBloodCount) return { Error = ::BPSmith.T("HintTooManyBlood") };
				if (::BPSmith.isGoldIngot(_item) && low.GoldIngot >= c.TemperGoldCount) return { Error = ::BPSmith.T("HintTooManyGold") };
			}
			return this.getFreeLowerSlot();   // gold items: any mix
		}

		if (id == ::BPSmith.SchematicID)
		{
			if (low.Group != null && low.Group != "ingot") return { Error = ::BPSmith.T("HintMixedKinds") };
			if (this.m.Slots[5] == null) return { Slot = 5 };
			return { Error = ::BPSmith.T("SlotTaken") };
		}

		if (_item.isItemType(this.Const.Items.ItemType.Weapon))
		{
			// a famed weapon may always go up (tempering); others only if they can be smelted
			if (!::BPSmith.isFamedWeapon(_item) && ::BPSmith.getSmeltResult(_item) == null) return { Error = ::BPSmith.T("HintCantSmelt") };
			if (this.m.Slots[0] == null) return { Slot = 0 };
			return { Error = ::BPSmith.T("SlotTaken") };
		}

		return { Error = ::BPSmith.T("NotForAnvil") };
	}

	// ============================================================
	//  Actions (called from JS)
	// ============================================================

	// Stash item -> anvil (right click or drag onto the anvil).
	function onStashItemToAnvil( _stashIndex )
	{
		local stash = this.World.Assets.getStash();
		local entry = stash.getItemAtIndex(_stashIndex);
		if (entry == null || entry.item == null) return this.queryFullUpdate();

		local where = this.findSlotFor(entry.item);
		if ("Error" in where) return this.queryFullUpdate(where.Error);

		local item = stash.removeByIndex(_stashIndex);
		if (item == null) return this.queryFullUpdate();
		this.m.Slots[where.Slot] = item;
		try { item.playInventorySound(this.Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
		return this.queryFullUpdate();
	}

	// Anvil slot -> stash (right click or drag onto the stash).
	// An item taken from the smith's pouch goes back into the pouch.
	function onAnvilItemToStash( _slot )
	{
		if (_slot < 0 || _slot >= this.m.Slots.len()) return this.queryFullUpdate();
		local item = this.m.Slots[_slot];
		if (item == null) return this.queryFullUpdate();

		if (!this.releaseSlot(_slot, false)) return this.queryFullUpdate(::BPSmith.T("StashFull"));
		try { item.playInventorySound(this.Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
		return this.queryFullUpdate();
	}

	// Smith's pouch -> anvil (click on a pouch slot).
	function onPouchItemToAnvil( _pouchSlot )
	{
		local smith = ::BPSmith.getSmith();
		if (smith == null) return this.queryFullUpdate();
		local item = ::BPSmith.Pouch.getItemAt(smith, _pouchSlot);
		if (item == null) return this.queryFullUpdate();

		local where = this.findSlotFor(item);
		if ("Error" in where) return this.queryFullUpdate(where.Error);

		item = ::BPSmith.Pouch.take(smith, _pouchSlot);
		if (item == null) return this.queryFullUpdate();
		this.m.Slots[where.Slot] = item;
		this.m.Origins[where.Slot] = { Item = item, Slot = _pouchSlot };
		try { item.playInventorySound(this.Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
		return this.queryFullUpdate();
	}

	// Smith's pouch -> stash (pouch item dragged onto the stash list).
	function onPouchItemToStash( _pouchSlot )
	{
		local smith = ::BPSmith.getSmith();
		if (smith == null) return this.queryFullUpdate();
		if (::BPSmith.Pouch.getItemAt(smith, _pouchSlot) == null) return this.queryFullUpdate();
		local stash = this.World.Assets.getStash();
		if (!stash.hasEmptySlot()) return this.queryFullUpdate(::BPSmith.T("StashFull"));
		local item = ::BPSmith.Pouch.take(smith, _pouchSlot);
		if (item != null)
		{
			stash.add(item);
			try { item.playInventorySound(this.Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
		}
		return this.queryFullUpdate();
	}

	// _data = [ force ]
	function onSmelt( _data )
	{
		local force = _data != null && _data.len() > 0 && _data[0] == true;
		if (!this.getState().CanSmelt) return this.queryFullUpdate();

		local weapon = this.m.Slots[0];
		if (!force && (::BPSmith.hasLegacyHistory(weapon) || ::BPSmith.isForged(weapon) || ::BPSmith.getTemperTotals(weapon) != null))
		{
			local ret = this.queryFullUpdate();
			ret.Confirm <- {
				Title = ::BPSmith.T("ConfirmSmeltTitle"),
				Text = ::BPSmith.Tf("ConfirmSmeltText", weapon.getName()),
				Name = weapon.getName(),
				Icon = weapon.getIcon()
			};
			return ret;
		}

		local ingot = ::BPSmith.makeIngot(::BPSmith.getSmeltResult(weapon));
		this.m.Slots[0] = null;

		// The ingot goes to a free ingot slot if it matches the ingots already there.
		local placed = false;
		local ing = this.getLowerInfo();
		if ((ing.Group == null || ing.Group == "ingot") && (ing.Kind == null || ing.Kind == ingot.getID()))
		{
			for (local i = 1; i <= 4; i++)
			{
				if (this.m.Slots[i] == null) { this.m.Slots[i] = ingot; placed = true; break; }
			}
		}
		if (!placed) ::BPSmith.Pouch.toStash(ingot);	// fix: was a plain add — the ingot was lost with a full stash

		this.Sound.play("sounds/ambience/buildings/blacksmith_hot_water_00.wav", 1.0);
		this.World.Statistics.getFlags().increment("BPS_WeaponsSmelted");
		return this.queryFullUpdate();
	}

	// _data = [ name ]. The same button forges, tempers or casts (see getAction).
	function onForge( _data )
	{
		local st = this.getState();
		if (!st.CanForge) return this.queryFullUpdate(st.Hint);
		if (st.Action == "temper") return this.doTemper();
		if (st.Action == "cast") return this.doCast();

		local smith = ::BPSmith.getSmith();
		local schematic = this.m.Slots[5];
		local fine = this.getIngotInfo().Kind == ::BPSmith.FineIngotID;
		local name = (_data != null && _data.len() > 0) ? _data[0] : null;

		local weapon = null;
		try { weapon = ::BPSmith.forgeWeapon(schematic.getWeaponScript(), fine, smith, name); }
		catch (e) { ::logError("BP Smith: forging failed: " + e); }
		if (weapon == null) return this.queryFullUpdate(::BPSmith.T("SchematicUnknown"));

		for (local i = 1; i <= 5; i++) this.m.Slots[i] = null;
		this.m.Slots[0] = weapon;

		this.Sound.play("sounds/ambience/buildings/blacksmith_hammering_0" + this.Math.rand(0, 6) + ".wav", 1.0);
		this.World.Statistics.getFlags().increment("ItemsCrafted");
		this.World.Statistics.getFlags().increment("BPS_WeaponsForged");
		try { this.World.Ambitions.updateUI(); } catch (e) {}

		local c = ::BPSmith.Config;
		local grown = ::BPSmith.rollGrowth(smith, fine ? c.GrowthChanceFamed : c.GrowthChanceForge);
		local tired = ::BPSmith.exhaustSmith(smith);

		local ret = this.queryFullUpdate();
		ret.Forged <- true;
		local hint = grown != null ? ::BPSmith.describeGrowth(smith, grown) : "";
		if (tired) hint += (hint.len() > 0 ? " " : "") + ::BPSmith.Tf("ExhaustedDone", smith.getName());
		if (hint.len() > 0) ret.Hint = hint;
		return ret;
	}

	function doTemper()
	{
		local weapon = this.m.Slots[0];
		local d = null;
		try { d = ::BPSmith.temperWeapon(weapon); }
		catch (e) { ::logError("BP Smith: tempering failed: " + e); }
		if (d == null) return this.queryFullUpdate(::BPSmith.T("HintTemperNothing"));

		for (local i = 1; i <= 4; i++) this.m.Slots[i] = null;

		this.Sound.play("sounds/ambience/buildings/blacksmith_hot_water_00.wav", 1.0);
		this.World.Statistics.getFlags().increment("BPS_WeaponsTempered");

		local smith = ::BPSmith.getSmith();
		local grown = ::BPSmith.rollGrowth(smith, ::BPSmith.Config.GrowthChanceTemper);

		local ret = this.queryFullUpdate();
		local what = ::BPSmith.describeTemper(d);
		local hint = what != "" ? ::BPSmith.Tf("TemperDone", what) : "";
		if (grown != null) hint += (hint.len() > 0 ? " " : "") + ::BPSmith.describeGrowth(smith, grown);
		if (hint.len() > 0) ret.Hint = hint;
		return ret;
	}

	function doCast()
	{
		local ingot = null;
		try { ingot = ::new(::BPSmith.Config.TemperGoldScript); }
		catch (e) { ::logError("BP Smith: casting failed: " + e); }
		if (ingot == null) return this.queryFullUpdate(::BPSmith.T("NotForAnvil"));

		for (local i = 1; i <= 4; i++) this.m.Slots[i] = null;
		this.m.Slots[0] = ingot;

		this.Sound.play("sounds/ambience/buildings/blacksmith_hammering_0" + this.Math.rand(0, 6) + ".wav", 1.0);
		this.World.Statistics.getFlags().increment("BPS_GoldCast");
		return this.queryFullUpdate();
	}

	// ── Sorting / filters of the stash list ──
	function onSortButtonClicked()
	{
		this.World.Assets.getStash().sort();
		return this.queryFullUpdate();
	}

	function onFilter( _filter )
	{
		switch (_filter)
		{
			case "weapons": this.m.InventoryFilter = this.Const.Items.ItemFilter.Weapons; break;
			case "misc":    this.m.InventoryFilter = this.Const.Items.ItemFilter.Misc; break;
			default:        this.m.InventoryFilter = this.Const.Items.ItemFilter.All; break;
		}
		return this.queryFullUpdate();
	}

	// Used by the item tooltip hook (owner "bps-anvil").
	function getItemByInstanceID( _id )
	{
		if (this.m.Slots == null) return null;
		foreach (it in this.m.Slots)
			if (it != null && it.getInstanceID() == _id) return it;
		return null;
	}
});
