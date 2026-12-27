// ============================================================
// Black Pyramid: Smith — Apprentice's Pouch (сумка Подмастерья)
//
// A personal store of crafting materials for a brother of the Smith group:
//   Apprentice — 4 slots, Smith — 12 (the same 4 + 8).
//   Moved by drag & drop or right click (character screen, anvil). A Smith whose hands
//   are crippled (the perk goes dark) is back to 4.
// Takes only: metal ingot, superior ingot, gold ingot, schematic, lindwurm blood.
//
// It is NOT a real bag: the items are not in the brother's item container,
// weigh nothing, do not exist in battle and cannot be used there.
//
// Storage: World.Statistics flags (saved with the world, no new data in any
// object stream, so old saves load as before):
//   BPS_P_<uid>   — the pouch: 12 records separated by ';' (empty = free slot),
//                   a record is  script  or  script|weaponScript|source  (schematic)
//   BPS_PIdx      — uids of all pouches, comma separated
//   BPS_PNextUID  — uid counter
// The brother carries his uid in his own flags (BPS_PouchUID).
//
// Everything that cannot stay in a pouch goes to the company stash, even above
// the stash limit (sweep()):
//   * the owner is gone (died, dismissed, deserted, retired ...) — all of it;
//   * fewer slots than items (perk lost or gone dark) — the extra slots.
// sweep() runs on the world map only: when the character screen or the anvil
// is opened, after dismissing a brother and before every save.
//
// Items are rebuilt from the records and cached (by uid + record string), so
// the UI can address them by instance ID as long as nothing changes.
// ============================================================

::BPSmith.Pouch <- {
	MaxSlots = 12,
	ApprenticeSlots = 4,
	SmithSlots = 12,

	KeyPrefix = "BPS_P_",
	KeyIndex  = "BPS_PIdx",
	KeyNextUID = "BPS_PNextUID",
	KeyBroUID = "BPS_PouchUID",

	Cache = {}      // uid (string) -> { Desc = string, Items = [12] }
};


// ============================================================
//  Rules
// ============================================================

// Number of open slots for this brother (0 = no pouch).
::BPSmith.Pouch.getCapacity <- function( _bro )
{
	if (_bro == null) return 0;
	try {
		local skills = _bro.getSkills();
		if (!skills.hasSkill(::BPSmith.PerkApprentice)) return 0;
		if (skills.hasSkill(::BPSmith.PerkSmith) && !::BPSmith.isCrippled(_bro)) return ::BPSmith.Pouch.SmithSlots;
		return ::BPSmith.Pouch.ApprenticeSlots;
	} catch (e) {}
	return 0;
};

// Can this item go into a pouch?
::BPSmith.Pouch.isAccepted <- function( _item )
{
	if (_item == null) return false;
	local id = null;
	try { id = _item.getID(); } catch (e) { return false; }
	if (id == ::BPSmith.IngotID || id == ::BPSmith.FineIngotID || id == ::BPSmith.SchematicID || id == ::BPSmith.NoteID) return true;
	return ::BPSmith.isBlood(_item) || ::BPSmith.isGoldIngot(_item);
};

// ============================================================
//  Storage
// ============================================================

::BPSmith.Pouch.flags <- function()
{
	return ::World.Statistics.getFlags();
};

// uid of the brother's pouch; with _create a new one is assigned.
::BPSmith.Pouch.getUID <- function( _bro, _create = false )
{
	if (_bro == null) return null;
	local f = _bro.getFlags();
	if (f.has(::BPSmith.Pouch.KeyBroUID)) return "" + f.getAsInt(::BPSmith.Pouch.KeyBroUID);
	if (!_create) return null;
	local sf = ::BPSmith.Pouch.flags();
	local n = sf.has(::BPSmith.Pouch.KeyNextUID) ? sf.getAsInt(::BPSmith.Pouch.KeyNextUID) : 1;
	sf.set(::BPSmith.Pouch.KeyNextUID, n + 1);
	f.set(::BPSmith.Pouch.KeyBroUID, n);
	return "" + n;
};

// Split keeping empty pieces (the stdlib split() drops them). _ch: one-char string.
::BPSmith.Pouch.splitKeep <- function( _s, _ch )
{
	local ret = [], start = 0, c = _ch[0];
	for (local i = 0; i <= _s.len(); i++)
	{
		if (i == _s.len() || _s[i] == c)
		{
			ret.push(_s.slice(start, i));
			start = i + 1;
		}
	}
	return ret;
};

::BPSmith.Pouch.getIndex <- function()
{
	local sf = ::BPSmith.Pouch.flags();
	if (!sf.has(::BPSmith.Pouch.KeyIndex)) return [];
	local s = "" + sf.get(::BPSmith.Pouch.KeyIndex);
	local ret = [];
	foreach (part in ::BPSmith.Pouch.splitKeep(s, ",")) if (part.len() > 0) ret.push(part);
	return ret;
};

::BPSmith.Pouch.setIndex <- function( _uids )
{
	local sf = ::BPSmith.Pouch.flags();
	if (_uids.len() == 0) { if (sf.has(::BPSmith.Pouch.KeyIndex)) sf.remove(::BPSmith.Pouch.KeyIndex); return; }
	local s = "";
	foreach (i, u in _uids) s += (i > 0 ? "," : "") + u;
	sf.set(::BPSmith.Pouch.KeyIndex, s);
};

::BPSmith.Pouch.clean <- function( _s )
{
	local s = "" + _s;
	s = ::MSU.String.replace(s, "|", "/", true);
	s = ::MSU.String.replace(s, ";", ",", true);
	return s;
};

::BPSmith.Pouch.encodeItem <- function( _item )
{
	if (_item == null) return "";
	local script = null;
	try { script = ::IO.scriptFilenameByHash(_item.ClassNameHash); } catch (e) {}
	if (script == null) return "";
	if (_item.getID() == ::BPSmith.SchematicID)
	{
		local w = _item.getWeaponScript();
		return script + "|" + (w == null ? "" : w) + "|" + ::BPSmith.Pouch.clean(_item.getSource());
	}
	return script;
};

::BPSmith.Pouch.decodeItem <- function( _rec )
{
	if (_rec == null || _rec.len() == 0) return null;
	local parts = ::BPSmith.Pouch.splitKeep(_rec, "|");
	if (parts.len() == 0) return null;
	local item = null;
	try { item = ::new(parts[0]); }
	catch (e) { ::logError("BP Smith: pouch item " + parts[0] + " cannot be created: " + e); return null; }
	if (item.getID() == ::BPSmith.SchematicID)
	{
		item.setWeapon(parts.len() > 1 && parts[1].len() > 0 ? parts[1] : null);
		item.setSource(parts.len() > 2 ? parts[2] : "");
	}
	return item;
};

::BPSmith.Pouch.decode <- function( _desc )
{
	local items = array(::BPSmith.Pouch.MaxSlots, null);
	local recs = ::BPSmith.Pouch.splitKeep(_desc, ";");
	for (local i = 0; i < recs.len() && i < ::BPSmith.Pouch.MaxSlots; i++)
		items[i] = ::BPSmith.Pouch.decodeItem(recs[i]);
	return items;
};

::BPSmith.Pouch.encode <- function( _items )
{
	local s = "";
	for (local i = 0; i < ::BPSmith.Pouch.MaxSlots; i++)
		s += (i > 0 ? ";" : "") + ::BPSmith.Pouch.encodeItem(i < _items.len() ? _items[i] : null);
	return s;
};

::BPSmith.Pouch.isEmptyArray <- function( _items )
{
	foreach (it in _items) if (it != null) return false;
	return true;
};

::BPSmith.Pouch.loadByUID <- function( _uid )
{
	local sf = ::BPSmith.Pouch.flags();
	local key = ::BPSmith.Pouch.KeyPrefix + _uid;
	local desc = sf.has(key) ? "" + sf.get(key) : "";
	if ((_uid in ::BPSmith.Pouch.Cache) && ::BPSmith.Pouch.Cache[_uid].Desc == desc) return ::BPSmith.Pouch.Cache[_uid].Items;
	local items = desc.len() > 0 ? ::BPSmith.Pouch.decode(desc) : array(::BPSmith.Pouch.MaxSlots, null);
	::BPSmith.Pouch.Cache[_uid] <- { Desc = desc, Items = items };
	return items;
};

::BPSmith.Pouch.saveByUID <- function( _uid, _items )
{
	local sf = ::BPSmith.Pouch.flags();
	local key = ::BPSmith.Pouch.KeyPrefix + _uid;
	local idx = ::BPSmith.Pouch.getIndex();
	local pos = idx.find(_uid);
	if (::BPSmith.Pouch.isEmptyArray(_items))
	{
		if (sf.has(key)) sf.remove(key);
		if (pos != null) { idx.remove(pos); ::BPSmith.Pouch.setIndex(idx); }
		::BPSmith.Pouch.Cache[_uid] <- { Desc = "", Items = _items };
		return;
	}
	local desc = ::BPSmith.Pouch.encode(_items);
	sf.set(key, desc);
	if (pos == null) { idx.push(_uid); ::BPSmith.Pouch.setIndex(idx); }
	::BPSmith.Pouch.Cache[_uid] <- { Desc = desc, Items = _items };
};

// ============================================================
//  API
// ============================================================

// The 12 slots of the brother's pouch (items or null). Never null itself.
::BPSmith.Pouch.getItems <- function( _bro )
{
	local uid = ::BPSmith.Pouch.getUID(_bro);
	if (uid == null) return array(::BPSmith.Pouch.MaxSlots, null);
	return ::BPSmith.Pouch.loadByUID(uid);
};

::BPSmith.Pouch.countItems <- function( _bro )
{
	local n = 0;
	foreach (it in ::BPSmith.Pouch.getItems(_bro)) if (it != null) n++;
	return n;
};

// Puts an item into a free open slot (_preferred first). Returns the slot or null.
::BPSmith.Pouch.put <- function( _bro, _item, _preferred = null )
{
	if (!::BPSmith.Pouch.isAccepted(_item)) return null;
	local cap = ::BPSmith.Pouch.getCapacity(_bro);
	if (cap <= 0) return null;
	local uid = ::BPSmith.Pouch.getUID(_bro, true);
	local items = clone ::BPSmith.Pouch.loadByUID(uid);
	local slot = null;
	if (_preferred != null && _preferred >= 0 && _preferred < cap && items[_preferred] == null) slot = _preferred;
	else
		for (local i = 0; i < cap; i++)
			if (items[i] == null) { slot = i; break; }
	if (slot == null) return null;
	items[slot] = _item;
	::BPSmith.Pouch.saveByUID(uid, items);
	return slot;
};

::BPSmith.Pouch.hasFreeSlot <- function( _bro )
{
	local cap = ::BPSmith.Pouch.getCapacity(_bro);
	local items = ::BPSmith.Pouch.getItems(_bro);
	for (local i = 0; i < cap; i++) if (items[i] == null) return true;
	return false;
};

// Takes the item out of a slot (any slot, open or not). Returns it or null.
::BPSmith.Pouch.take <- function( _bro, _slot )
{
	local uid = ::BPSmith.Pouch.getUID(_bro);
	if (uid == null || _slot < 0 || _slot >= ::BPSmith.Pouch.MaxSlots) return null;
	local items = clone ::BPSmith.Pouch.loadByUID(uid);
	local it = items[_slot];
	if (it == null) return null;
	items[_slot] = null;
	::BPSmith.Pouch.saveByUID(uid, items);
	return it;
};

// Swaps two open slots (either may be empty). Returns true if done.
::BPSmith.Pouch.swap <- function( _bro, _a, _b )
{
	local cap = ::BPSmith.Pouch.getCapacity(_bro);
	if (_a == _b || _a < 0 || _b < 0 || _a >= cap || _b >= cap) return false;
	local uid = ::BPSmith.Pouch.getUID(_bro);
	if (uid == null) return false;
	local items = clone ::BPSmith.Pouch.loadByUID(uid);
	local t = items[_a];
	items[_a] = items[_b];
	items[_b] = t;
	::BPSmith.Pouch.saveByUID(uid, items);
	return true;
};

::BPSmith.Pouch.getItemAt <- function( _bro, _slot )
{
	if (_slot < 0 || _slot >= ::BPSmith.Pouch.MaxSlots) return null;
	return ::BPSmith.Pouch.getItems(_bro)[_slot];
};

// Item of any cached pouch by instance ID (tooltips).
::BPSmith.Pouch.findByInstanceID <- function( _id )
{
	foreach (uid, c in ::BPSmith.Pouch.Cache)
		foreach (it in c.Items)
			if (it != null && it.getInstanceID() == _id) return it;
	return null;
};

// Into the company stash, above the limit if need be. Never loses an item.
//
// Fix: this used to call the vanilla stash.makeEmptySlots(1) when the stash was
// full. That function makes room by DELETING the cheapest ordinary item of the
// stash, so a dead smith's pouch (up to 12 items, moved by sweep()) silently
// destroyed up to 12 of the player's items; with only named/legendary/quest/food
// items in the stash nothing could be freed and the pouch item itself was lost.
// Now the stash is made resizable for this one add (the way battle loot and
// shops work), so the item goes into a new slot above the limit. The stash shows
// as overfull until the player frees space; compactStash() later drops the empty
// slots above the capacity so the stash does not grow for good.
::BPSmith.Pouch.toStash <- function( _item )
{
	if (_item == null) return false;
	local stash = ::World.Assets.getStash();
	if (stash.add(_item) != null) return true;

	local wasResizable = stash.isResizable();
	stash.setResizable(true);
	local idx = stash.add(_item);
	stash.setResizable(wasResizable);

	if (idx != null)
	{
		::logInfo("BP Smith: stash full, " + _item.getName() + " placed above the stash limit.");
		return true;
	}
	::logError("BP Smith: could not put " + _item.getName() + " into the stash!");
	return false;
};

// Drops empty slots above the stash capacity (left over after toStash() put
// something above the limit and the player freed space since).
::BPSmith.Pouch.compactStash <- function()
{
	if (!("Assets" in ::World) || ::World.Assets == null) return;
	local stash = ::World.Assets.getStash();
	if (stash == null || stash.isResizable()) return;

	local items = stash.m.Items;
	local cap = stash.getCapacity();
	for (local i = items.len() - 1; i >= 0 && items.len() > cap; i--)
	{
		if (items[i] == null) items.remove(i);
	}
};

// Owners gone -> everything to the stash; fewer slots than items -> the extra.
::BPSmith.Pouch.sweep <- function()
{
	try {
		if (::Tactical.isActive()) return;
		::BPSmith.giveNotes();
		local byUID = {};
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			local u = ::BPSmith.Pouch.getUID(bro);
			if (u != null) byUID[u] <- bro;
		}
		foreach (uid in ::BPSmith.Pouch.getIndex())
		{
			local items = ::BPSmith.Pouch.loadByUID(uid);
			local bro = (uid in byUID) ? byUID[uid] : null;
			local cap = bro == null ? 0 : ::BPSmith.Pouch.getCapacity(bro);
			local left = clone items;
			local moved = 0;
			for (local i = cap; i < ::BPSmith.Pouch.MaxSlots; i++)
			{
				if (left[i] == null) continue;
				::logInfo("[BP Smith pouch] sweep: slot " + i + " " + left[i].getName() + " of " + (bro == null ? "uid " + uid + " (owner not in the company)" : bro.getName() + " (capacity " + cap + ")") + " -> stash");
				::BPSmith.Pouch.toStash(left[i]);
				left[i] = null;
				moved++;
			}
			if (moved > 0)
			{
				::BPSmith.Pouch.saveByUID(uid, left);
				::logInfo("BP Smith: " + moved + " item(s) from the pouch of " + (bro == null ? "a brother who left" : bro.getName()) + " moved to the stash.");
			}
			else if (bro == null)
			{
				::logInfo("[BP Smith pouch] sweep: empty record of uid " + uid + " dropped (owner not in the company)");
				::BPSmith.Pouch.saveByUID(uid, left);   // empty pouch of someone gone: drop the record
			}
		}
		::BPSmith.Pouch.compactStash();
	} catch (e) { ::logError("BP Smith: pouch sweep failed: " + e); }
};

// ============================================================
//  Apprentice's Note — once per brother who has the Apprentice perk
// ============================================================
::BPSmith.NoteID <- "misc.bp_smith_note";
::BPSmith.NoteFlag <- "BPS_NoteGiven";

// Gives the note to every brother with the Apprentice perk who has not got it
// yet (into the company stash, above the limit if need be). World map only.
// Also covers saves made before the note existed.
::BPSmith.giveNotes <- function()
{
	try {
		if (::Tactical.isActive()) return;
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (!bro.getSkills().hasSkill(::BPSmith.PerkApprentice)) continue;
			local f = bro.getFlags();
			if (f.has(::BPSmith.NoteFlag)) continue;
			f.set(::BPSmith.NoteFlag, true);
			// into the company stash, not the pouch: a new player may not know the pouch yet,
			// and the note itself tells where the pouch is
			::BPSmith.Pouch.toStash(::new("scripts/items/misc/bp_smith_note_item"));
			::logInfo("BP Smith: Apprentice's Note for " + bro.getName() + " put into the stash");
		}
	} catch (e) { ::logError("BP Smith: giving the Apprentice's Note failed: " + e); }
};

// UI data of a pouch. null if the brother has no pouch (or in battle).
::BPSmith.Pouch.toUIData <- function( _bro, _owner )
{
	if (::Tactical.isActive()) return null;
	local cap = ::BPSmith.Pouch.getCapacity(_bro);
	if (cap <= 0) return null;
	local items = ::BPSmith.Pouch.getItems(_bro);
	local list = [];
	for (local i = 0; i < cap; i++)
		list.push(items[i] == null ? null : ::UIDataHelper.convertItemToUIData(items[i], true, _owner));
	return {
		Capacity = cap,
		Max = ::BPSmith.Pouch.MaxSlots,
		Items = list,
		Title = ::BPSmith.T("PouchTitle"),
		Count = ::BPSmith.Pouch.countItems(_bro)
	};
};

// ============================================================
//  Hooks
// ============================================================

// Brother data for the character screen: + the pouch.
::BPSmith.MH.hook("scripts/ui/global/data_helper", function(q) {
	// Items that may go into a pouch carry a flag, so the UI can refuse other
	// drops itself (snap back, like the vanilla paperdoll) before asking the game.
	q.convertItemToUIData = @(__original) function( _item, _forceSmallIcon, _owner = null )
	{
		local ret = __original(_item, _forceSmallIcon, _owner);
		try { if (ret != null && ::BPSmith.Pouch.isAccepted(_item)) ret.bpsPouchOk <- true; } catch (e) {}
		return ret;
	};

	q.convertEntityToUIData = @(__original) function( _entity, _activeEntity )
	{
		local ret = __original(_entity, _activeEntity);
		try {
			if (!::Tactical.isActive() && _entity != null)
			{
				local d = ::BPSmith.Pouch.toUIData(_entity, "bps-pouch");
				if (d != null) ret.bpsPouch <- d;
				else if (_entity.getFlags().has(::BPSmith.NoteFlag))
				{
					// DIAGNOSTIC: a brother who got the note must have a pouch
					local sk = _entity.getSkills();
					local ids = [];
					foreach (s in sk.m.Skills) { local id = s.getID(); if (id.find("smith") != null) ids.push(id + (s.isGarbage() ? "(garbage)" : "")); }
					::logWarning("BP Smith: no pouch for " + _entity.getName() + " although he got the note: tactical=" + ::Tactical.isActive()
						+ " hasApprentice=" + sk.hasSkill(::BPSmith.PerkApprentice) + " hasSmith=" + sk.hasSkill(::BPSmith.PerkSmith)
						+ " capacity=" + ::BPSmith.Pouch.getCapacity(_entity) + " smith skills: " + ids.len() + " " + (ids.len() > 0 ? ids[0] : "-"));
				}
			}
		} catch (e) { ::logWarning("BP Smith: pouch UI data failed: " + e); }
		return ret;
	};
});

// Character screen: right click on a stash item puts it into the selected
// brother's pouch (if it fits there); pouch -> stash; sweep on opening.
::BPSmith.MH.hook("scripts/ui/screens/character/character_screen", function(q) {
	q.general_onEquipStashItem = @(__original) function( _data )
	{
		if (!::Tactical.isActive())
		{
			try {
				local entity = ::Tactical.getEntityByID(_data[0]);
				local found = this.Stash.getItemByInstanceID(_data[1]);
				if (entity != null && found != null && ::BPSmith.Pouch.isAccepted(found.item) && ::BPSmith.Pouch.getCapacity(entity) > 0)
				{
					if (!::BPSmith.Pouch.hasFreeSlot(entity)) return { bpsError = ::BPSmith.T("PouchFull") };
					local item = this.Stash.removeByIndex(found.index);
					if (item != null)
					{
						if (::BPSmith.Pouch.put(entity, item) == null) ::BPSmith.Pouch.toStash(item);
						try { item.playInventorySound(::Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
						return this.UIDataHelper.convertStashAndEntityToUIData(entity, null, false, this.m.InventoryFilter);
					}
				}
			} catch (e) { ::logWarning("BP Smith: stash -> pouch failed: " + e); }
		}
		return __original(_data);
	};

	// _data = [ brotherID, slot ]
	q.bps_onPouchItemToStash <- function( _data )
	{
		if (::Tactical.isActive()) return null;
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity == null) return null;
		local item = ::BPSmith.Pouch.getItemAt(entity, _data[1]);
		if (item == null) return this.UIDataHelper.convertStashAndEntityToUIData(entity, null, false, this.m.InventoryFilter);
		if (!this.Stash.hasEmptySlot()) return { bpsError = ::BPSmith.T("StashFull") };
		item = ::BPSmith.Pouch.take(entity, _data[1]);
		if (item != null)
		{
			this.Stash.add(item);
			try { item.playInventorySound(::Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
		}
		return this.UIDataHelper.convertStashAndEntityToUIData(entity, null, false, this.m.InventoryFilter);
	};

	// Drag & drop: stash item onto a pouch slot. _data = [ brotherID, itemInstanceID, targetSlot ]
	q.bps_onStashItemToPouch <- function( _data )
	{
		if (::Tactical.isActive()) return null;
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity == null) return null;
		local found = this.Stash.getItemByInstanceID(_data[1]);
		if (found == null || !::BPSmith.Pouch.isAccepted(found.item)) return { bpsError = ::BPSmith.T("PouchFull") };
		if (!::BPSmith.Pouch.hasFreeSlot(entity)) return { bpsError = ::BPSmith.T("PouchFull") };
		local item = this.Stash.removeByIndex(found.index);
		if (item != null)
		{
			if (::BPSmith.Pouch.put(entity, item, _data.len() > 2 ? _data[2] : null) == null) ::BPSmith.Pouch.toStash(item);
			try { item.playInventorySound(::Const.Items.InventoryEventType.PlacedInBag); } catch (e) {}
		}
		return this.UIDataHelper.convertStashAndEntityToUIData(entity, null, false, this.m.InventoryFilter);
	};

	// Drag & drop inside the pouch. _data = [ brotherID, slotA, slotB ]
	q.bps_onPouchSwap <- function( _data )
	{
		if (::Tactical.isActive()) return null;
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity == null) return null;
		::BPSmith.Pouch.swap(entity, _data[1], _data[2]);
		return this.UIDataHelper.convertStashAndEntityToUIData(entity, null, true, this.m.InventoryFilter);
	};

	q.queryData = @(__original) function()
	{
		::BPSmith.Pouch.sweep();
		return __original();
	};

	// Learning Apprentice: the brother data sent back must already carry the
	// pouch, so the button shows at once (not only after reloading).
	q.onUnlockPerk = @(__original) function( _data )
	{
		local ret = __original(_data);
		try {
			if (typeof ret == "table" && !("bpsPouch" in ret) && !::Tactical.isActive())
			{
				local entity = ::Tactical.getEntityByID(_data[0]);
				if (entity != null)
				{
					entity.getSkills().update();
					local d = ::BPSmith.Pouch.toUIData(entity, "bps-pouch");
					if (d != null)
					{
						ret.bpsPouch <- d;
						::logInfo("BP Smith: pouch added to the brother data after learning " + _data[1] + " (" + entity.getName() + ")");
					}
				}
			}
		} catch (e) { ::logWarning("BP Smith: pouch after perk unlock failed: " + e); }
		return ret;
	};

	q.onDismissCharacter = @(__original) function( _data )
	{
		__original(_data);
		::BPSmith.Pouch.sweep();
	};
});

// Learning Apprentice on the character screen: the note right away (the brother's
// data returned to the screen already shows it in the pouch).
::BPSmith.MH.hook("scripts/entity/tactical/player", function(q) {
	q.unlockPerk = @(__original) function( _id )
	{
		local ret = __original(_id);
		if (ret && _id == ::BPSmith.PerkApprentice) ::BPSmith.giveNotes();
		return ret;
	};
});

// Before every save: nothing stays in the pouch of someone who has left.
::BPSmith.MH.hook("scripts/states/world_state", function(q) {
	q.onSerialize = @(__original) function( _out )
	{
		::BPSmith.Pouch.sweep();
		__original(_out);
	};

	q.onDeserialize = @(__original) function( _in )
	{
		::BPSmith.Pouch.Cache = {};
		__original(_in);
	};
});

// Tooltips of pouch items (character screen and anvil).
::BPSmith.MH.hook("scripts/ui/screens/tooltip/tooltip_events", function(q) {
	q.strategic_queryUIItemTooltipData = @(__original) function( _entityId, _itemId, _itemOwner )
	{
		if (_itemOwner == "bps-pouch" || _itemOwner == "bps-anvil-pouch")
		{
			local item = ::BPSmith.Pouch.findByInstanceID(_itemId);
			if (item == null) return null;
			local ret = item.getTooltip();
			ret.push({ id = 1, type = "hint", icon = "ui/icons/mouse_right_button.png",
				text = ::BPSmith.T(_itemOwner == "bps-pouch" ? "PouchHintToStash" : "PouchHintToAnvil") });
			return ret;
		}
		return __original(_entityId, _itemId, _itemOwner);
	};

	q.general_queryUIElementTooltipData = @(__original) function( _entityId, _elementId, _elementOwner )
	{
		if (_elementId == "bps.pouch-toggle")
			return [
				{ id = 1, type = "title", text = ::BPSmith.T("PouchTitle") },
				{ id = 2, type = "description", text = ::BPSmith.Tf("PouchTooltip", "" + ::BPSmith.Pouch.ApprenticeSlots, "" + ::BPSmith.Pouch.SmithSlots) }
			];
		return __original(_entityId, _elementId, _elementOwner);
	};
});
