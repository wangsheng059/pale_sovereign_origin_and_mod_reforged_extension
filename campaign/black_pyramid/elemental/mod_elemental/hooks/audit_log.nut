// ============================================================
// Elemental Reforged — Elemental Weapon Audit (diagnostic, read-only)
//
// PURPOSE
//   Diagnoses the bug "after loading, a weapon loses its elemental property but
//   keeps its elemental name". The cause: the NAME and the PROPERTY are stored in
//   TWO DIFFERENT save channels:
//     • name  — this.m.Name, persisted by the named-weapon's own serialization
//               (always survives a load);
//     • damage — item.m.Flags (Elem_FireDmg / Elem_IceDmg / Elem_ThunderDmg,
//               Elem_*Min/Max, Elem_PrimaryType, Elem_BaseName,
//               Elem_WeaponRolled), persisted by a separate block in
//               hooks/item_serialize.nut, whose read is wrapped in try/catch and
//               SILENTLY skips the item on error.
//   If an item's block fails to read, the (elemental) name stays while the damage
//   flags vanish. Hence "some weapons fine, some not".
//
//   A broken item has already lost its flags, so the only sign it WAS elemental is
//   its NAME. The audit detects both cases:
//     • by flags  (working elemental weapons),
//     • by name   (matching the naming.nut prefix/suffix tables — this catches the
//                  broken ones).
//
//   CHANGES NOTHING. It only writes to the log (log.html). Runs automatically at
//   the end of a world load, and is available manually:
//       ::Elemental.auditElementalWeapons("manual");
// ============================================================

// ── Build (once) a flat list of elemental prefixes and suffixes from both
//    language tables — used to detect "elemental by name". ──
::Elemental.AuditNameTokens <- null;

::Elemental.buildAuditNameTokens <- function()
{
    if (::Elemental.AuditNameTokens != null) return ::Elemental.AuditNameTokens;

    local tokens = [];
    local tables = [];
    if ("NamesEN" in ::Elemental) tables.push(::Elemental.NamesEN);
    if ("NamesRU" in ::Elemental) tables.push(::Elemental.NamesRU);

    foreach (tbl in tables)
    {
        foreach (section in ["Prefix", "Suffix"])
        {
            if (!(section in tbl)) continue;
            foreach (elem, arr in tbl[section])
            {
                if (typeof(arr) != "array") continue;
                foreach (word in arr)
                {
                    // Suffixes like "of Flame" contain a space — compare as-is
                    // (substring within the full name).
                    if (word != null && word.len() > 0)
                        tokens.push(word);
                }
            }
        }
    }

    ::Elemental.AuditNameTokens = tokens;
    return tokens;
};

// ── Does the name look elemental (by the naming.nut tables)? ──
::Elemental.auditNameLooksElemental <- function( _name )
{
    if (_name == null || _name.len() == 0) return null;
    local tokens = ::Elemental.buildAuditNameTokens();
    foreach (tok in tokens)
    {
        if (_name.find(tok) != null) return tok;   // return the matched token for the log
    }
    return null;
};

// ── Get an item's Flags the same way flags_io does. ──
::Elemental.auditGetFlags <- function( _item )
{
    local f = null;
    try {
        if ("m" in _item && "Flags" in _item.m && _item.m.Flags != null)
            f = _item.m.Flags;
        else if ("getFlags" in _item)
            f = _item.getFlags();
    } catch(e) {}
    return f;
};

// ── Inspect one item; if it is elemental by flags OR by name, return a report
//    line with a verdict; otherwise null (ordinary weapon). ──
::Elemental.auditInspectItem <- function( _item, _where )
{
    if (_item == null) return null;

    // Weapons only
    try {
        if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return null;
    } catch(e) { return null; }

    local name = "?";
    try { name = _item.getName(); } catch(e) {}

    local id = "?";
    try { id = _item.getID(); } catch(e) {}

    local f = ::Elemental.auditGetFlags(_item);

    // Read elemental flags
    local fire = 0, ice = 0, thunder = 0, rolled = 0;
    local primary = null, secondary = null, baseName = null;
    if (f != null)
    {
        try {
            if (f.has("Elem_FireDmg"))    fire    = f.getAsInt("Elem_FireDmg");
            if (f.has("Elem_IceDmg"))     ice     = f.getAsInt("Elem_IceDmg");
            if (f.has("Elem_ThunderDmg")) thunder = f.getAsInt("Elem_ThunderDmg");
            if (f.has("Elem_WeaponRolled")) rolled = f.getAsInt("Elem_WeaponRolled");
            if (f.has("Elem_PrimaryType"))   primary   = "" + f.get("Elem_PrimaryType");
            if (f.has("Elem_SecondaryType")) secondary = "" + f.get("Elem_SecondaryType");
            if (f.has("Elem_BaseName"))      baseName  = "" + f.get("Elem_BaseName");
        } catch(e) {}
    }

    local hasDmg      = (fire > 0 || ice > 0 || thunder > 0);
    local hasElemFlag = hasDmg || primary != null || baseName != null
                        || (f != null && f.has("Elem_WeaponRolled") && rolled != 0
                            && (primary != null));   // rolled without a type = "rolled, no element" — not elemental
    local nameTok     = ::Elemental.auditNameLooksElemental(name);
    local nameElem    = (nameTok != null);

    // Not elemental by flags nor by name — skip.
    if (!hasElemFlag && !nameElem) return null;

    // Damage detail
    local dmgStr = "";
    if (f != null)
    {
        foreach (e in ["Fire", "Ice", "Thunder"])
        {
            local mn = f.has("Elem_" + e + "Min") ? f.getAsInt("Elem_" + e + "Min") : 0;
            local mx = f.has("Elem_" + e + "Max") ? f.getAsInt("Elem_" + e + "Max") : 0;
            local dmg = (e == "Fire") ? fire : (e == "Ice") ? ice : thunder;
            if (dmg > 0 || mn > 0 || mx > 0)
                dmgStr += e + "=" + mn + "-" + mx + "(avg " + dmg + ") ";
        }
    }
    if (dmgStr == "") dmgStr = "none";

    // Verdict
    local verdict;
    if (hasDmg)
        verdict = "OK";
    else if (nameElem && !hasElemFlag)
        verdict = "BROKEN — elemental name, elemental flags missing (lost on load)";
    else if (nameElem && primary != null && !hasDmg)
        verdict = "SUSPECT — element type present but zero damage";
    else if (!nameElem && hasElemFlag)
        verdict = "SUSPECT — elemental flags present but name not elemental";
    else
        verdict = "SUSPECT — incomplete data";

    local flagsPresent = (f != null) ? "yes" : "no";
    local rolledStr = (f != null && f.has("Elem_WeaponRolled")) ? ("" + rolled) : "no";

    return "[" + verdict + "] " + _where + " | \"" + name + "\""
        + " | id=" + id
        + " | Flags=" + flagsPresent
        + " | Rolled=" + rolledStr
        + " | Primary=" + (primary == null ? "no" : primary)
        + (secondary == null ? "" : ("/" + secondary))
        + " | BaseName=" + (baseName == null ? "no" : ("\"" + baseName + "\""))
        + " | Dmg: " + dmgStr
        + (nameTok == null ? "" : (" | name-match=\"" + nameTok + "\""));
};

// ── Main audit function ──
::Elemental.auditElementalWeapons <- function( _reason = "manual" )
{
    if (::World == null) { ::logInfo("Elemental AUDIT: ::World unavailable, skipping."); return; }

    ::logInfo("======================================================");
    ::logInfo("Elemental AUDIT (" + _reason + "): scanning elemental weapons…");

    local reports = [];
    local counts = { total = 0, ok = 0, broken = 0, suspect = 0 };

    local record = function( line )
    {
        if (line == null) return;
        reports.push(line);
        counts.total++;
        if      (line.find("[OK]") == 0)      counts.ok++;
        else if (line.find("[BROKEN") == 0)   counts.broken++;
        else                                  counts.suspect++;
    };

    // 1) Roster: equipped + bag of each brother
    try {
        local bros = ::World.getPlayerRoster().getAll();
        foreach (bro in bros)
        {
            if (bro == null) continue;
            local broName = "?";
            try { broName = bro.getName(); } catch(e) {}

            local items = null;
            try { items = bro.getItems(); } catch(e) {}
            if (items == null) continue;

            local list = null;
            try { list = items.getAllItems(); } catch(e) {}

            if (list == null)
            {
                // Fallback: at least both hands
                list = [];
                try {
                    local mh = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
                    if (mh != null) list.push(mh);
                    local oh = items.getItemAtSlot(::Const.ItemSlot.Offhand);
                    if (oh != null) list.push(oh);
                } catch(e) {}
            }

            foreach (it in list)
            {
                try { record(::Elemental.auditInspectItem(it, "BRO " + broName)); }
                catch(e) { ::logWarning("Elemental AUDIT: error on brother item " + broName + ": " + e); }
            }
        }
    } catch(e) { ::logWarning("Elemental AUDIT: roster scan error: " + e); }

    // 2) Company stash
    try {
        local stash = ::World.Assets.getStash().getItems();
        foreach (it in stash)
        {
            try { record(::Elemental.auditInspectItem(it, "STASH")); }
            catch(e) { ::logWarning("Elemental AUDIT: error on stash item: " + e); }
        }
    } catch(e) { ::logWarning("Elemental AUDIT: stash scan error: " + e); }

    // Output
    foreach (line in reports)
        ::logInfo("Elemental AUDIT " + line);

    ::logInfo("Elemental AUDIT TOTAL: elemental weapons found = " + counts.total
        + " | working (OK) = " + counts.ok
        + " | BROKEN = " + counts.broken
        + " | suspect = " + counts.suspect);
    if (counts.broken > 0)
        ::logInfo("Elemental AUDIT: BROKEN items have an elemental name but lost their damage flags — "
            + "their block in item_serialize.nut did not restore on load.");
    ::logInfo("======================================================");
};

// ── Auto-run DISABLED (commented out on request). The code and the manual call
//    ::Elemental.auditElementalWeapons("manual") are kept for future use.
//    To re-enable auto-run after a load, uncomment the block below.
/*
::Elemental.HooksMod.hook("scripts/states/world_state", function(q) {
    q.onDeserialize = @(__original) function(_in) {
        __original(_in);
        // Diagnostics must not affect loading — everything under try/catch.
        try { ::Elemental.auditElementalWeapons("after load"); }
        catch(e) { ::logWarning("Elemental AUDIT: auto-run error: " + e); }
    };
});
*/

::logInfo("Elemental Reforged: elemental weapon audit loaded (auto-run disabled; call ::Elemental.auditElementalWeapons()).");
