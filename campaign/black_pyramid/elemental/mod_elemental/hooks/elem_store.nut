// ============================================================
// Elemental Reforged — World-level Elemental Store  (Option A)
//
// WHY
//   Elemental data for weapons/armor used to be written INTO EACH ITEM'S STREAM
//   (item.onSerialize, a variable-length block). Any desync of that stream —
//   from another serializer on the same item (e.g. Legacy's WK block) or from a
//   change of mod set/version between save and load — shifted bytes and some
//   items lost their flags (the name stayed, the damage vanished).
//
//   Elemental DATA is now stored at WORLD level (::World.Flags) keyed by a stable
//   per-item UID, and the item stream carries only that UID (one string). There
//   is no variable-length block in the item stream any more → this class of
//   desync is impossible by construction.
//
//   IN MEMORY (during play) the data still lives in item.m.Flags — combat code
//   and tooltips (flags_io, actor_on_damage, weapon_tooltip) are unchanged. The
//   Store only PERSISTS the data and RESTORES it after loading.
//
// TIMING NOTE
//   ::World.Flags is not available while the roster (brothers) is deserialized —
//   that was the cause of the old bug. So linking "UID -> item" is DEFERRED:
//   item.onDeserialize only remembers the (item, UID) pair in StorePending, and
//   the actual hand-out (storeResolvePending) runs AFTER the world is fully
//   restored, once ::World.Flags is up.
//
// SCOPE
//   Persisted items are the ones the player OWNS: equipped + bags of all brothers
//   and the company stash. That covers everything the player sees. (Elemental
//   weapons "in the wild" — in shops, in uncollected loot, on living enemies —
//   are not covered by the Store; in practice named elemental weapons live in the
//   company/stash.)
// ============================================================

// ── Fields of one elemental record (the same keys formerly written to the stream) ──
::Elemental.StoreKeysInt <- [
    "Elem_FireDmg", "Elem_IceDmg", "Elem_ThunderDmg",
    "Elem_DmgBonus", "Elem_ThreshMult", "Elem_HighPool",
    "Elem_FireMin", "Elem_FireMax",
    "Elem_IceMin", "Elem_IceMax",
    "Elem_ThunderMin", "Elem_ThunderMax",
    "Elem_WeaponRolled",
    "Elem_ShieldMax", "Elem_Shield", "Elem_ShieldAbsorb", "Elem_GearRolled",
    "Elem_Counter", "Elem_Absorb", "Elem_Blessing"
];
::Elemental.StoreKeysStr <- [
    "Elem_Color", "Elem_PrimaryType", "Elem_SecondaryType",
    "Elem_BaseName", "Elem_ShieldType"
];

// (item, UID) pairs collected on load; resolved after the world is restored.
::Elemental.StorePending <- [];

// Set of UIDs actually written to ::World.Flags by the last storeRefresh().
// item.onSerialize writes a UID handle ONLY for these UIDs; every other
// elemental item (shops, loot on the ground, sold weapons with a stale UID)
// writes its data as an inline ver==2 block — otherwise it would lose its
// element on load.
::Elemental.StoreLive <- null;

// Key prefixes in ::World.Flags.
::Elemental.STORE_PFX  <- "ElemS_";      // ElemS_<uid>_<key>
::Elemental.STORE_LIST <- "ElemS_uids";  // comma-separated list of live uids
::Elemental.STORE_NEXT <- "ElemS_next";  // next-uid counter

// ── Get an item's Flags (as in flags_io) ──
::Elemental.storeGetFlags <- function( _item )
{
    local f = null;
    try {
        if ("m" in _item && "Flags" in _item.m && _item.m.Flags != null) f = _item.m.Flags;
        else if ("getFlags" in _item) f = _item.getFlags();
    } catch(e) {}
    return f;
};

::Elemental.storeEnsureFlags <- function( _item )
{
    local f = ::Elemental.storeGetFlags(_item);
    if (f == null) {
        try { _item.m.Flags <- ::new("scripts/tools/tag_collection"); f = _item.m.Flags; } catch(e) { return null; }
    }
    return f;
};

// Does the item currently carry REAL elemental data (not just a UID)?
::Elemental.storeItemHasData <- function( _item )
{
    local f = ::Elemental.storeGetFlags(_item);
    if (f == null) return false;
    foreach (k in ::Elemental.StoreKeysInt) if (f.has(k)) return true;
    foreach (k in ::Elemental.StoreKeysStr) if (f.has(k)) return true;
    return false;
};

// Key in World.Flags
::Elemental.storeKey <- function( _uid, _field ) { return ::Elemental.STORE_PFX + _uid + "_" + _field; };

// Next UID. Fail closed: never hand out a value unless the increment is persisted
// and can be read back. A failed allocation may leave a harmless gap, not a duplicate.
::Elemental.storeNextUID <- function()
{
    if (::World == null || !("Flags" in ::World) || ::World.Flags == null) return null;
    local n = 1;
    try {
        if (::World.Flags.has(::Elemental.STORE_NEXT))
            n = ::World.Flags.getAsInt(::Elemental.STORE_NEXT);
        if (n < 1) n = 1;
        // Avoid signed 32-bit overflow when persisting the next counter value.
        if (n >= 2147483647) return null;
        ::World.Flags.set(::Elemental.STORE_NEXT, n + 1);
        if (!::World.Flags.has(::Elemental.STORE_NEXT)) return null;
        if (::World.Flags.getAsInt(::Elemental.STORE_NEXT) != n + 1) return null;
    }
    catch(e) {
        ::logWarning("Elemental store: UID counter read/write failed: " + e);
        return null;
    }
    return "" + n;
};

// Assign a UID to an item that lacks one; return it only after verifying the item flag.
::Elemental.storeAssignUID <- function( _item )
{
    local f = ::Elemental.storeEnsureFlags(_item);
    if (f == null) return null;
    try {
        if (f.has("Elem_UID")) {
            local existing = "" + f.get("Elem_UID");
            return existing.len() > 0 ? existing : null;
        }
        local uid = ::Elemental.storeNextUID();
        if (uid == null) return null;
        f.set("Elem_UID", uid);
        if (!f.has("Elem_UID") || ("" + f.get("Elem_UID")) != uid) return null;
        return uid;
    }
    catch(e) {
        ::logWarning("Elemental store: item UID assignment failed: " + e);
        return null;
    }
};

// Wipe ALL elemental flags from an item (except the "already rolled" markers).
// Called from item.onDeserialize: on load the game first runs ::new()
// → create() → randomizeValues(), i.e. it RE-ROLLS the element, and only then
// reads the saved data. Without this wipe the "ghost" roll stayed on the
// item — hence elemental properties flickering after every load.
::Elemental.storeClearItemData <- function( _item )
{
    local f = ::Elemental.storeGetFlags(_item);
    if (f == null) return;
    local hadW = false, hadG = false;
    try { hadW = f.has("Elem_WeaponRolled"); hadG = f.has("Elem_GearRolled"); } catch(e) {}
    foreach (k in ::Elemental.StoreKeysInt) { try { if (f.has(k)) f.remove(k); } catch(e) {} }
    foreach (k in ::Elemental.StoreKeysStr) { try { if (f.has(k)) f.remove(k); } catch(e) {} }
    try { if (f.has("Elem_UID")) f.remove("Elem_UID"); } catch(e) {}
    // Keep the markers: a repeated randomizeValues() call must not roll again.
    if (hadW) f.set("Elem_WeaponRolled", 1);
    if (hadG) f.set("Elem_GearRolled", 1);
};

// Write an item's elemental record into World.Flags under its UID.
// The UID is considered live only when every current field has been written.
// Remove the previous record first so deleted Flags cannot survive a new save.
::Elemental.storeWriteItem <- function( _item, _uid )
{
    local f = ::Elemental.storeGetFlags(_item);
    if (f == null || _uid == null || _uid.len() == 0) return false;

    if (!::Elemental.storeRemoveUID(_uid)) {
        ::logWarning("Elemental store: could not clear previous record for UID " + _uid);
        return false;
    }
    try {
        foreach (k in ::Elemental.StoreKeysInt)
            if (f.has(k)) ::World.Flags.set(::Elemental.storeKey(_uid, k), f.getAsInt(k));
        foreach (k in ::Elemental.StoreKeysStr)
            if (f.has(k)) ::World.Flags.set(::Elemental.storeKey(_uid, k), "" + f.get(k));
    }
    catch(e) {
        // Never leave a partial world record behind. The item serializer will
        // use its inline v2 representation when this UID is not in StoreLive.
        ::Elemental.storeRemoveUID(_uid);
        ::logWarning("Elemental store: incomplete record for UID " + _uid + ": " + e);
        return false;
    }
    return true;
};

// Remove a UID's record from World.Flags (to prune dead ones).
::Elemental.storeRemoveUID <- function( _uid )
{
    local ok = true;
    foreach (k in ::Elemental.StoreKeysInt) {
        local kk = ::Elemental.storeKey(_uid, k);
        try { if (::World.Flags.has(kk)) ::World.Flags.remove(kk); } catch(e) { ok = false; }
    }
    foreach (k in ::Elemental.StoreKeysStr) {
        local kk = ::Elemental.storeKey(_uid, k);
        try { if (::World.Flags.has(kk)) ::World.Flags.remove(kk); } catch(e) { ok = false; }
    }
    return ok;
};

// Restore a record as a small transaction. Read every persisted field first,
// then apply and verify them. If any operation fails, roll the item flags back
// to their pre-restore values and do not attach the UID.
// Returns true only when at least one field and the UID were restored.
::Elemental.storeAttachToItem <- function( _item, _uid )
{
    if (_uid == null || _uid.len() == 0 || ::World == null || !("Flags" in ::World) || ::World.Flags == null) return false;
    local f = ::Elemental.storeEnsureFlags(_item);
    if (f == null) return false;

    local values = {};
    local old = {};
    local touched = [];
    local count = 0;

    // Read phase: no item mutation until the complete world record is readable.
    try {
        foreach (k in ::Elemental.StoreKeysInt) {
            local kk = ::Elemental.storeKey(_uid, k);
            if (::World.Flags.has(kk)) { values[k] <- { isInt = true, value = ::World.Flags.getAsInt(kk) }; count++; }
        }
        foreach (k in ::Elemental.StoreKeysStr) {
            local kk = ::Elemental.storeKey(_uid, k);
            if (::World.Flags.has(kk)) { values[k] <- { isInt = false, value = "" + ::World.Flags.get(kk) }; count++; }
        }
    }
    catch(e) {
        ::logWarning("Elemental store: could not read complete record for UID " + _uid + ": " + e);
        return false;
    }
    if (count == 0) return false;

    // Snapshot old item values so a failed apply can be rolled back.
    try {
        foreach (k, entry in values) {
            local had = f.has(k);
            old[k] <- { had = had, value = had ? (entry.isInt ? f.getAsInt(k) : f.get(k)) : null };
        }
    }
    catch(e) {
        ::logWarning("Elemental store: could not snapshot item flags for UID " + _uid + ": " + e);
        return false;
    }

    try {
        foreach (k, entry in values) {
            f.set(k, entry.value);
            touched.push(k);
            if (!f.has(k)) throw "item flag missing after restore: " + k;
            if (entry.isInt) {
                if (f.getAsInt(k) != entry.value) throw "item integer flag verification failed: " + k;
            }
            else if (("" + f.get(k)) != entry.value) throw "item string flag verification failed: " + k;
        }
        f.set("Elem_UID", _uid);
        if (!f.has("Elem_UID") || ("" + f.get("Elem_UID")) != _uid)
            throw "item UID verification failed";
        return true;
    }
    catch(e) {
        // Best-effort rollback of every field already touched.
        foreach (k in touched) {
            try {
                if (old[k].had) f.set(k, old[k].value);
                else if (f.has(k)) f.remove(k);
            } catch(rollbackError) {}
        }
        try { if (f.has("Elem_UID")) f.remove("Elem_UID"); } catch(uidRollbackError) {}
        ::logWarning("Elemental store: restore transaction failed for UID " + _uid + ": " + e);
        return false;
    }
}
// Iterate every item the player owns (equipped + brothers' bags, then the stash).
::Elemental.storeForEachOwnedItem <- function( _cb )
{
    try {
        local bros = ::World.getPlayerRoster().getAll();
        foreach (bro in bros) {
            if (bro == null) continue;
            local items = null; try { items = bro.getItems(); } catch(e) {}
            if (items == null) continue;
            local list = null; try { list = items.getAllItems(); } catch(e) {}
            if (list == null) {
                list = [];
                try {
                    local mh = items.getItemAtSlot(::Const.ItemSlot.Mainhand); if (mh != null) list.push(mh);
                    local oh = items.getItemAtSlot(::Const.ItemSlot.Offhand);  if (oh != null) list.push(oh);
                } catch(e) {}
            }
            foreach (it in list) if (it != null) { try { _cb(it); } catch(e) {} }
        }
    } catch(e) { ::logWarning("Elemental store: roster scan error: " + e); }

    try {
        local stash = ::World.Assets.getStash().getItems();
        foreach (it in stash) if (it != null) { try { _cb(it); } catch(e) {} }
    } catch(e) { ::logWarning("Elemental store: stash scan error: " + e); }
};

// Manual splitter (split() is not used in this codebase).
::Elemental.storeSplit <- function( _s, _sep )
{
    local out = [];
    if (_s == null || _s.len() == 0) return out;
    local start = 0;
    local idx = _s.find(_sep, start);
    while (idx != null) {
        out.push(_s.slice(start, idx));
        start = idx + _sep.len();
        idx = _s.find(_sep, start);
    }
    out.push(_s.slice(start));
    return out;
};

// SAVE: build the Store from the player's items, prune dead UIDs.
// Called in world_state.onSerialize BEFORE __original — so UIDs get written into
// item.m.Flags in time (item.onSerialize writes them) and the records land in
// ::World.Flags (serialized by the same __original).
::Elemental.storeRefresh <- function()
{
    if (::World == null || !("Flags" in ::World) || ::World.Flags == null) return;

    // Until the new list is committed, item serializers must use inline v2 data.
    // This prevents a failed STORE_LIST write from producing v3 handles whose
    // backing records are not guaranteed to be reachable after loading.
    ::Elemental.StoreLive = null;

    local oldList = "";
    try { if (::World.Flags.has(::Elemental.STORE_LIST)) oldList = "" + ::World.Flags.get(::Elemental.STORE_LIST); }
    catch(e) { ::logWarning("Elemental store: could not read previous UID list: " + e); }

    local live = {};
    ::Elemental.storeForEachOwnedItem(function( _it ) {
        if (!::Elemental.storeItemHasData(_it)) return;   // only items with real elemental data
        local uid = ::Elemental.storeAssignUID(_it);
        if (uid == null) return;
        if (::Elemental.storeWriteItem(_it, uid)) live[uid] <- true;
        else ::Elemental.storeRemoveUID(uid);
    });

    // Prune UIDs no longer owned.
    foreach (uid in ::Elemental.storeSplit(oldList, ",")) {
        if (uid.len() > 0 && !(uid in live)) ::Elemental.storeRemoveUID(uid);
    }

    // New list of live UIDs.
    local buf = "";
    foreach (uid, _ in live) { if (buf.len() > 0) buf += ","; buf += uid; }
    try {
        ::World.Flags.set(::Elemental.STORE_LIST, buf);
        if (!::World.Flags.has(::Elemental.STORE_LIST)
            || ("" + ::World.Flags.get(::Elemental.STORE_LIST)) != buf) {
            ::logWarning("Elemental store: UID list write verification failed; using inline item data.");
            return;
        }
    }
    catch(e) {
        ::logWarning("Elemental store: UID list write failed; using inline item data: " + e);
        return;
    }

    ::Elemental.StoreLive = live;
};

// LOAD: resolve deferred item/UID pairs after World.Flags has been restored.
// Count only complete transactional restores; report failures rather than
// silently treating a non-null item as successfully recovered.
::Elemental.storeResolvePending <- function()
{
    if (::Elemental.StorePending == null) { ::Elemental.StorePending <- []; return; }
    local n = 0;
    local failed = 0;
    foreach (p in ::Elemental.StorePending) {
        try {
            if (p.item != null && ::Elemental.storeAttachToItem(p.item, p.uid)) n++;
            else failed++;
        }
        catch(e) {
            failed++;
            ::logWarning("Elemental store: pending restore threw an exception: " + e);
        }
    }
    ::Elemental.StorePending = [];
    if (n > 0) ::logInfo("Elemental store: re-attached elemental items after load: " + n);
    if (failed > 0) ::logWarning("Elemental store: failed to restore " + failed + " pending elemental item(s).");
}
::logInfo("Elemental Reforged: world-level elemental store installed.");
