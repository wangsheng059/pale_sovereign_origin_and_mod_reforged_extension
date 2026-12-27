// ============================================================
// FIX v3.1 (elemental properties flickering after load)
//
// CAUSE: named weapons/armor call randomizeValues() right inside create().
// When a save is loaded the game builds the item via ::new() → create() → a
// NEW elemental roll, and only then does onDeserialize() read the saved data.
// The name is then overwritten from the stream, but the freshly rolled
// Elem_* flags stayed on the item:
//   • an ordinary named weapon had a ~10% chance to turn "elemental";
//   • an elemental one got leftovers of the new roll mixed into its saved data;
//   • elemental weapons OUTSIDE the company (shops, loot) were not saved at
//     all and re-rolled after every load.
//
// FIX:
//   1. onDeserialize ALWAYS wipes the elemental flags left over from create()
//      first, and only then applies the saved data.
//   2. onSerialize: items in the Store (company/stash) write a UID (ver 3), all
//      other elemental items write an inline ver 2 block (a format the reader
//      already understands). The stream format is unchanged → old saves load.
// Result: an element is rolled exactly once — when the item really appears
// in the world.
// ============================================================

// ============================================================
// Elemental Reforged — Item Serialization  (v3, Option A)
//
// Elemental data is NO LONGER written into the item stream as a variable
// block. The item stream now carries only an opaque UID (one string); the
// data itself is persisted at world level in ::World.Flags (see elem_store.nut).
// This removes item-stream desync as a class of problem.
//
// BACKWARD COMPATIBILITY WITH OLD SAVES (critical — must not crash existing saves):
//   Item block format:
//     writeBool(any)                         // as before, on EVERY item
//     if any:
//        writeU8(ver)                        // 2 = old in-stream block, 3 = new UID handle
//        ver==2:  writeI32(MAGIC) + key/value pairs   (OLD format)
//        ver==3:  writeString(UID)                     (NEW format)
//   The discriminator — the version byte right after writeBool — is present in
//   both old saves (always 2) and new saves (3), at the same position. So the
//   new reader parses BOTH formats byte-for-byte symmetrically with the writer
//   and never shifts the stream. An old block (ver==2) is read into item.m.Flags
//   on load (migration); on the next save the data moves into the world Store and
//   the item stream carries only the UID (ver==3). Items without elemental data
//   write writeBool(false), as before.
// ============================================================

local ELEM_MAGIC     = 0x454C4D32;  // "ELM2" — magic of the old (ver==2) block
local ELEM_ITEM_VER  = 3;           // new format: UID handle

// ── World level: build the Store on save, hand it out on load ──
// storeRefresh() BEFORE __original: assigns UIDs into item.m.Flags (written by
// item.onSerialize below) and puts records into ::World.Flags (serialized by
// __original). storeResolvePending() AFTER __original: ::World.Flags is restored
// and StorePending is filled from item.onDeserialize — hand data back to items.
::Elemental.HooksMod.hook("scripts/states/world_state", function(q) {
    q.onSerialize = @(__original) function(_out) {
        try { ::Elemental.storeRefresh(); }
        catch(e) { ::logWarning("Elemental store: refresh error on save: " + e); }
        __original(_out);
    };
    q.onDeserialize = @(__original) function(_in) {
        __original(_in);
        try { ::Elemental.storeResolvePending(); }
        catch(e) { ::logWarning("Elemental store: resolve error on load: " + e); }
    };
});

// ── Item stream ──
::Elemental.HooksMod.hook("scripts/items/item", function(q) {

    q.onSerialize = @(__original) function(_out) {
        __original(_out);

        // Compute everything BEFORE writing: the block is written whole or not at all.
        local mode = 0;      // 0 = no element, 3 = UID handle, 2 = inline block
        local uid = null;
        local ints = [], strs = [];
        try {
            local f = ::Elemental.storeGetFlags(this);
            if (f != null && f.has("Elem_UID")) uid = "" + f.get("Elem_UID");

            local live = ::Elemental.StoreLive;
            if (uid != null && uid.len() > 0 && live != null && (uid in live)) {
                mode = 3;
            }
            else if (f != null && ::Elemental.storeItemHasData(this)) {
                foreach (k in ::Elemental.StoreKeysInt) if (f.has(k)) ints.push([k, f.getAsInt(k)]);
                foreach (k in ::Elemental.StoreKeysStr) if (f.has(k)) strs.push([k, "" + f.get(k)]);
                mode = 2;
            }
        } catch(e) { mode = 0; ::logWarning("Elemental: error preparing item block: " + e); }

        if (mode == 0) {
            _out.writeBool(false);
            return;
        }

        _out.writeBool(true);
        if (mode == 3) {
            _out.writeU8(ELEM_ITEM_VER); // 3
            _out.writeString(uid);
            return;
        }

        _out.writeU8(2);
        _out.writeI32(ELEM_MAGIC);
        _out.writeI32(ints.len());
        foreach (p in ints) { _out.writeString(p[0]); _out.writeI32(p[1]); }
        _out.writeI32(strs.len());
        foreach (p in strs) { _out.writeString(p[0]); _out.writeString(p[1]); }
    };

    q.onDeserialize = @(__original) function(_in) {
        __original(_in);

        // KEY STEP: remove the "ghost" roll made by create() during ::new().
        try { ::Elemental.storeClearItemData(this); }
        catch(e) { ::logWarning("Elemental: error clearing item flags: " + e); }

        // The presence flag is ALWAYS read — symmetric with the writer.
        local any = _in.readBool();
        if (!any) return;

        try {
            local ver = _in.readU8();

            if (ver == ELEM_ITEM_VER) {
                // UID: data is handed out by storeResolvePending() after the world is restored.
                local uid = _in.readString();
                if (::Elemental.StorePending == null) ::Elemental.StorePending <- [];
                ::Elemental.StorePending.push({ item = this, uid = uid });
            }
            else if (ver == 2) {
                // Inline block (items outside the company, and old saves).
                local magic = _in.readI32();
                if (magic != ELEM_MAGIC) {
                    ::logWarning("Elemental: inline item block — magic mismatch (" + magic + "), skipping.");
                    return;
                }
                local f = ::Elemental.storeEnsureFlags(this);

                local ni = _in.readI32();
                for (local i = 0; i < ni; i++) { local k = _in.readString(); local v = _in.readI32();    if (f != null) f.set(k, v); }

                local ns = _in.readI32();
                for (local i = 0; i < ns; i++) { local k = _in.readString(); local v = _in.readString(); if (f != null) f.set(k, v); }
            }
            else {
                ::logWarning("Elemental: unknown item block version (" + ver + "), skipping.");
            }
        }
        catch (e) {
            ::logWarning("Elemental: item block read error (" + e + ").");
        }
    };
});

::logInfo("Elemental Reforged: item serialization v3.1 (no re-roll on load) installed.");
