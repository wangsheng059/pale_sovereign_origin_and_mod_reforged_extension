// ============================================================
// Black Pyramid — previous owner of famed (named) items
//
// WHAT
//   A named weapon / armor / helmet / shield taken from an enemy remembers
//   whom it was taken from, the same way BP rings do. The note is appended to
//   the item description: "... It once belonged to <enemy name>."
//
// WHEN AN ITEM IS TAGGED
//   When a non-player character dies (enemies; brothers' own items are never
//   tagged). Whether the item then reaches the player is up to the normal loot
//   rules. An item is tagged only once: the first owner is the one remembered.
//     - equipped / carried items — in actor.kill(), BEFORE the original call
//       (inside it the items are already dropped to the tile);
//     - items created as loot on death — in getLootForTile().
//
// PERSISTENCE
//   The name lives in item.m.Flags under "BP_PrevOwner" and is saved by the
//   Elemental world-level store (elem_store.nut + item_serialize.nut): the key is
//   simply added to the store's string keys. No new block in the item stream:
//   items owned by the company are saved via ::World.Flags under the item UID,
//   all others (shops, etc.) via the existing inline block. Old saves load as
//   before; their named items just have no previous owner.
// ============================================================

::Elemental.PrevOwnerKey <- "BP_PrevOwner";
::Elemental.StoreKeysStr.push(::Elemental.PrevOwnerKey);

::Elemental.isNamedItem <- function( _item )
{
	if (_item == null) return false;
	try { return _item.isItemType(::Const.Items.ItemType.Named); } catch (e) { return false; }
};

// Brothers (and the player's animals) are never "previous owners". Whether the item actually
// reaches the player is decided by the game's own loot rules (Reforged included); tagging an
// item that drops for nobody is harmless, so no killer check here.
::Elemental.prevOwnerCanTag <- function( _actor )
{
	try {
		local df = _actor.getFaction();
		if (df == ::Const.Faction.Player || df == ::Const.Faction.PlayerAnimals) return false;
		if (::isKindOf(_actor, "player")) return false;
	} catch (e) { return false; }
	return true;
};

::Elemental.prevOwnerName <- function( _actor )
{
	local n = null;
	try { n = _actor.getName(); } catch (e) { return null; }
	if (n == null) return null;
	n = "" + n;
	return n.len() > 0 ? n : null;
};

// Tag one item, if it is named and not tagged yet.
::Elemental.prevOwnerTag <- function( _item, _name )
{
	if (_name == null || !::Elemental.isNamedItem(_item)) return;
	local f = ::Elemental.storeEnsureFlags(_item);
	if (f == null || f.has(::Elemental.PrevOwnerKey)) return;
	f.set(::Elemental.PrevOwnerKey, _name);
};

::Elemental.prevOwnerGet <- function( _item )
{
	local f = ::Elemental.storeGetFlags(_item);
	if (f == null) return null;
	try { if (f.has(::Elemental.PrevOwnerKey)) return "" + f.get(::Elemental.PrevOwnerKey); } catch (e) {}
	return null;
};

// ── Equipped / carried items: tag before kill() drops them ──
::Elemental.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
	q.kill = @(__original) function( _killer = null, _skill = null, _fatalityType = ::Const.FatalityType.None, _silent = false )
	{
		try {
			if (this.isAlive() && ::Elemental.prevOwnerCanTag(this))
			{
				local name = ::Elemental.prevOwnerName(this);
				if (name != null)
					foreach (it in this.getItems().getAllItems())
						::Elemental.prevOwnerTag(it, name);
			}
		} catch (e) { ::logWarning("BP prev owner: tagging on kill failed: " + e); }
		return __original(_killer, _skill, _fatalityType, _silent);
	};
});

// ── Loot created on death ──
::Elemental.HooksMod.hookTree("scripts/entity/tactical/actor", function(q) {
	q.getLootForTile = @(__original) function( _killer, _loot )
	{
		local ret = __original(_killer, _loot);
		try {
			if (ret != null && typeof ret == "array" && ::Elemental.prevOwnerCanTag(this))
			{
				local name = ::Elemental.prevOwnerName(this);
				foreach (it in ret) ::Elemental.prevOwnerTag(it, name);
			}
		} catch (e) { ::logWarning("BP prev owner: tagging loot failed: " + e); }
		return ret;
	};
});

// ── Description note, like on rings ──
::Elemental.HooksMod.hook("scripts/items/item", function(q) {
	q.getDescription = @(__original) function()
	{
		local d = __original();
		local name = null;
		try { if (::Elemental.isNamedItem(this)) name = ::Elemental.prevOwnerGet(this); } catch (e) {}
		if (name == null) return d;
		return d + " 曾属于 " + name + ".";
	};
});

::logInfo("Black Pyramid: previous owner of named items installed.");
