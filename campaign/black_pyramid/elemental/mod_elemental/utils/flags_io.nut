// ============================================================
// Elemental Reforged — Flags I/O Utilities
//
// All elemental data is stored in item.m.Flags (tag_collection)
// so it persists across saves without custom serialize/deserialize.
// ============================================================

// ── Weapon Elemental Data ────────────────────────────────────

// Write elemental modifiers to a weapon's Flags
::Elemental.setWeaponElementalData <- function( _item, _data )
{
    if (_item == null) return;

    // Get or create Flags
    local f = null;
    try {
        if ("m" in _item && "Flags" in _item.m && _item.m.Flags != null)
            f = _item.m.Flags;
        else if ("getFlags" in _item)
            f = _item.getFlags();
    } catch(e) {}

    if (f == null)
    {
        try {
            _item.m.Flags <- ::new("scripts/tools/tag_collection");
            f = _item.m.Flags;
        } catch(e) { return; }
    }

    // Get damage values
    local getVal = function(_key, _obj) {
        if (_key in _obj) return _obj[_key];
        if ("Damages" in _obj && _key in _obj.Damages) return _obj.Damages[_key];
        return 0;
    };

    f.set("Elem_FireDmg",    getVal("Fire", _data));
    f.set("Elem_IceDmg",     getVal("Ice", _data));
    f.set("Elem_ThunderDmg", getVal("Thunder", _data));
    f.set("Elem_DmgBonus",   ("Bonus" in _data ? _data.Bonus : 0));
    f.set("Elem_ThreshMult", ("ThresholdMult" in _data ? _data.ThresholdMult : 100));  // 80-140%, 100=neutral
    f.set("Elem_HighPool",   ("HighPoolBonus" in _data ? _data.HighPoolBonus : 0));

    // Color tag for tooltip title
    f.remove("Elem_Color");
    local fire = getVal("Fire", _data);
    local ice  = getVal("Ice", _data);
    local thunder = getVal("Thunder", _data);
    if (fire > 0)         f.set("Elem_Color", ::Const.ElementInfo["Fire"].Color);
    else if (ice > 0)     f.set("Elem_Color", ::Const.ElementInfo["Ice"].Color);
    else if (thunder > 0) f.set("Elem_Color", ::Const.ElementInfo["Thunder"].Color);
};

// Read elemental modifiers of a weapon.
//   1) OLD (locked) system: data in item Flags — read exactly as before.
//   2) v4 system: element encoded in the weapon name (core/elem_named.nut),
//      computed on the fly — nothing stored.
// Return also carries Min / Max (per element) and Color so readers
// (tooltip, damage) no longer touch Flags directly.
::Elemental.getWeaponElementalData <- function( _item )
{
    local ret = { Damages = {}, Min = {}, Max = {}, Color = null, Bonus = 0, ThresholdMult = 100, HighPoolBonus = 0 };
    if (_item == null) return ret;

    // Try multiple access methods for Flags
    local f = null;
    try {
        if ("m" in _item && "Flags" in _item.m && _item.m.Flags != null)
            f = _item.m.Flags;
        else if ("getFlags" in _item)
            f = _item.getFlags();
    } catch(e) {}

    if (f != null)
    {
        local fire    = f.has("Elem_FireDmg")    ? f.getAsInt("Elem_FireDmg")    : 0;
        local ice     = f.has("Elem_IceDmg")     ? f.getAsInt("Elem_IceDmg")     : 0;
        local thunder = f.has("Elem_ThunderDmg") ? f.getAsInt("Elem_ThunderDmg") : 0;

        if (fire > 0)    ret.Damages["Fire"]    <- fire;
        if (ice > 0)     ret.Damages["Ice"]     <- ice;
        if (thunder > 0) ret.Damages["Thunder"] <- thunder;

        if (ret.Damages.len() > 0)
        {
            foreach (k, v in ret.Damages)
            {
                ret.Min[k] <- f.has("Elem_" + k + "Min") ? f.getAsInt("Elem_" + k + "Min") : v;
                ret.Max[k] <- f.has("Elem_" + k + "Max") ? f.getAsInt("Elem_" + k + "Max") : v;
            }
            ret.Color         = f.has("Elem_Color")      ? f.get("Elem_Color")          : null;
            ret.Bonus         = f.has("Elem_DmgBonus")   ? f.getAsInt("Elem_DmgBonus")   : 0;
            ret.ThresholdMult = f.has("Elem_ThreshMult") ? f.getAsInt("Elem_ThreshMult") : 100;
            ret.HighPoolBonus = f.has("Elem_HighPool")   ? f.getAsInt("Elem_HighPool")   : 0;
            return ret;
        }
    }

    // v4: element from the name
    if ("getNamedElementData" in ::Elemental)
    {
        local n = null;
        try { n = ::Elemental.getNamedElementData(_item); } catch(e) {}
        if (n != null) return n;
    }

    return ret;
};

// ── Armor Elemental Data ─────────────────────────────────────

// Write elemental shield modifiers to armor/helmet Flags
::Elemental.setArmorElementalData <- function( _item, _data )
{
    if (_item == null) return;

    local f = null;
    try {
        if ("m" in _item && "Flags" in _item.m && _item.m.Flags != null)
            f = _item.m.Flags;
        else if ("getFlags" in _item)
            f = _item.getFlags();
    } catch(e) {}

    if (f == null)
    {
        try {
            _item.m.Flags <- ::new("scripts/tools/tag_collection");
            f = _item.m.Flags;
        } catch(e) { return; }
    }

    // Clear old data
    foreach (key in ["Elem_ShieldMax", "Elem_Shield", "Elem_Counter", "Elem_Absorb", "Elem_Blessing", "Elem_Color"])
        f.remove(key);

    if (_data == null) return;

    if ("ShieldMax" in _data && _data.ShieldMax > 0)
    {
        f.set("Elem_ShieldMax", _data.ShieldMax);
        f.set("Elem_Shield", (_data.ShieldMax * 100).tointeger()); // stored as int×100
        f.set("Elem_Color", "#4a1c62");
    }

    if ("Traits" in _data && typeof(_data.Traits) == "array")
    {
        foreach (trait in _data.Traits)
            f.set(trait, 1);
    }
};

// Read elemental shield data of armor/helmet.
//   1) OLD (locked) system: data in item Flags — read as before.
//   2) v4 system: shield encoded in the item name (core/elem_named.nut).
// Returns { ShieldMax, CurrentShield, Absorb, Type, Color, Traits, IsNamed }.
::Elemental.getArmorElementalData <- function( _item )
{
    local ret = { ShieldMax = 0, CurrentShield = 0.0, Absorb = 40, Type = null, Color = null, Traits = {}, IsNamed = false };
    if (_item == null) return ret;

    local f = null;
    try {
        if ("m" in _item && "Flags" in _item.m && _item.m.Flags != null)
            f = _item.m.Flags;
        else if ("getFlags" in _item)
            f = _item.getFlags();
    } catch(e) {}

    if (f != null && f.has("Elem_ShieldMax") && f.getAsInt("Elem_ShieldMax") > 0)
    {
        ret.ShieldMax = f.getAsInt("Elem_ShieldMax");
        if (f.has("Elem_Shield"))
            ret.CurrentShield = f.getAsInt("Elem_Shield") / 100.0;
        ret.Absorb = f.has("Elem_ShieldAbsorb") ? f.getAsInt("Elem_ShieldAbsorb") : 40;
        ret.Type   = f.has("Elem_ShieldType")   ? f.get("Elem_ShieldType")      : null;
        ret.Color  = f.has("Elem_Color")        ? f.get("Elem_Color")           : null;

        if (f.has("Elem_Counter"))  ret.Traits["Elem_Counter"]  <- true;
        if (f.has("Elem_Absorb"))   ret.Traits["Elem_Absorb"]   <- true;
        if (f.has("Elem_Blessing")) ret.Traits["Elem_Blessing"] <- true;
        return ret;
    }

    if ("getNamedArmorData" in ::Elemental)
    {
        local n = null;
        try { n = ::Elemental.getNamedArmorData(_item); } catch(e) {}
        if (n != null) return n;
    }

    return ret;
};

// Set the CURRENT shield value (old: Flags ×100; v4: instance member).
::Elemental.setArmorShieldCurrent <- function( _item, _value )
{
    if (_item == null) return;
    local d = ::Elemental.getArmorElementalData(_item);
    if (d.ShieldMax <= 0) return;
    local v = ::Math.maxf(0.0, ::Math.minf(_value.tofloat(), d.ShieldMax.tofloat()));

    if (d.IsNamed)
    {
        _item.m.Elem_ShieldCur <- v;
        return;
    }
    try {
        local f = ("m" in _item && "Flags" in _item.m && _item.m.Flags != null) ? _item.m.Flags : _item.getFlags();
        f.set("Elem_Shield", (v * 100).tointeger());
    } catch(e) {}
};

// Refill the shield to max (start of every battle).
::Elemental.refillArmorShield <- function( _item )
{
    local d = ::Elemental.getArmorElementalData(_item);
    if (d.ShieldMax > 0) ::Elemental.setArmorShieldCurrent(_item, d.ShieldMax);
};

// ── Helper: get shield max from item ─────────────────────────
::Elemental.getItemShieldMax <- function( _item )
{
    return ::Elemental.getArmorElementalData(_item).ShieldMax;
};

// ── Helper: check if actor's equipment has a specific trait ──
::Elemental.actorHasArmorTrait <- function( _actor, _flagName )
{
    if (_actor == null) return false;
    local items = _actor.getItems();
    if (items == null) return false;

    local body = items.getItemAtSlot(::Const.ItemSlot.Body);
    if (body != null)
    {
        try {
            local f = ("m" in body && "Flags" in body.m && body.m.Flags != null) ? body.m.Flags : (("getFlags" in body) ? body.getFlags() : null);
            if (f != null && f.has(_flagName)) return true;
        } catch(e) {}
    }

    local head = items.getItemAtSlot(::Const.ItemSlot.Head);
    if (head != null)
    {
        try {
            local f = ("m" in head && "Flags" in head.m && head.m.Flags != null) ? head.m.Flags : (("getFlags" in head) ? head.getFlags() : null);
            if (f != null && f.has(_flagName)) return true;
        } catch(e) {}
    }

    return false;
};

// ── Debug: log elemental data for an item ────────────────────
::Elemental.debugLogItem <- function( _item )
{
    if (_item == null) return;
    local wData = ::Elemental.getWeaponElementalData(_item);
    local aData = ::Elemental.getArmorElementalData(_item);
    local name = ("getName" in _item) ? _item.getName() : "unknown";

    local msg = "Elemental debug [" + name + "]: ";
    foreach (k, v in wData.Damages)
        msg += k + "=" + v + " ";
    if (wData.Bonus > 0)
        msg += "Bonus=" + wData.Bonus + "% ";
    if (aData.ShieldMax > 0)
        msg += "Shield=" + aData.CurrentShield + "/" + aData.ShieldMax + " ";
    foreach (k, _ in aData.Traits)
        msg += k + " ";

    ::logInfo(msg);
};
