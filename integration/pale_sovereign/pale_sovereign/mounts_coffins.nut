// Pale Sovereign Cavalry System (§4.9, §4.7, §4.5 unified undead daily embalming):
// Lich King "Tomb King's Steed" (冢王归鞍), 72-prototype undead pet coffin mounting,
// lossless ×0.60 durability scaling via M.rescale, twin-soul/transfer/loss single-UID conservation,
// cross-origin §4.7 captured native mounts, and unified §4.5 daily undead embalming.
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

local C = {
    Scale = 0.60,
    BattleStates = {},    // coffinKey -> { Dur, ArmorVal, Dismounted, Destroyed, ChargeRound, WheelUntil }
    PendingLoss = {},     // mount UID -> { Record, InBattle }
    CapturedUIDs = {},    // enemy mount UID captured into a coffin during this battle (suppresses loot drop)

    // §4.9 Tomb King's Steed: 5 exact vanilla loot treasure groups (never confuse silverware vs silver_bowl).
    // Never modifies S.ShackleMaterials.
    LichSteedOfferings = [
        { Key = "ancient_gold_coins", ID = "misc.ancient_gold_coins", Script = "scripts/items/loot/ancient_gold_coins_item", Name = "古代金币", Count = 1, RefValue = 875 },
        { Key = "golden_chalice",     ID = "misc.golden_chalice",     Script = "scripts/items/loot/golden_chalice_item",     Name = "金色圣杯", Count = 1, RefValue = 980 },
        { Key = "silverware",         ID = "misc.silverware",         Script = "scripts/items/loot/silverware_item",         Name = "银器",     Count = 2, RefValue = 700 },
        { Key = "silver_bowl",        ID = "misc.silver_bowl",        Script = "scripts/items/loot/silver_bowl_item",        Name = "银碗",     Count = 2, RefValue = 980 },
        { Key = "signet_ring",        ID = "misc.signet_ring",        Script = "scripts/items/loot/signet_ring_item",        Name = "纹章戒指", Count = 3, RefValue = 735 }
    ],

    // Allowed undead mount families & tier bounds [minTier, maxTier] per rider group (§4.9).
    FamilyRules = {
        regular     = { horse = [1, 2], wolf = [1, 2], camel = [1, 2], serpent = [2, 2], hellhound = [3, 3] },
        heavy_elite = { horse = [1, 3], wolf = [1, 2], camel = [1, 2], serpent = [2, 3], hellhound = [3, 3] },
        priest      = { horse = [1, 2], camel = [1, 2], serpent = [2, 2] },
        mummy       = { horse = [1, 2], camel = [1, 2], serpent = [2, 3] },
        vampire     = { horse = [1, 2], hellhound = [3, 3] },
        orc_boar    = { boar = [2, 3] },
        goblin      = { wolf = [1, 2], spider = [1, 2], hellhound = [3, 3] },
        lich        = { horse = [2, 4], serpent = [2, 3] }
    },

    // Exact 72 undead pet prototypes from necromancy_companions/necro_pets.nut (43 riders + 9 saddleable + 20 foot-only).
    PrototypeRules = {
        // --- 43 Rider Prototypes ---
        // Regular humanoids (24)
        zombie                           = { Role = "rider", Group = "regular",     Category = "undead" },
        zombie_yeoman                    = { Role = "rider", Group = "regular",     Category = "undead" },
        zombie_player                    = { Role = "rider", Group = "regular",     Category = "undead" },
        zombie_nomad                     = { Role = "rider", Group = "regular",     Category = "undead" },
        zombie_treasure_hunter           = { Role = "rider", Group = "regular",     Category = "undead" },
        skeleton_light                   = { Role = "rider", Group = "regular",     Category = "undead" },
        skeleton_medium                  = { Role = "rider", Group = "regular",     Category = "undead" },
        skeleton_medium_polearm          = { Role = "rider", Group = "regular",     Category = "undead" },
        skeleton_heavy                   = { Role = "rider", Group = "regular",     Category = "undead" },
        skeleton_heavy_polearm           = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_skeleton_decanus              = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_skeleton_heavy_elite          = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_skeleton_medium_elite         = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_skeleton_medium_elite_polearm = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_draugr_thrall                 = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_draugr_warrior                = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_draugr_huskarl                = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_draugr_hero                   = { Role = "rider", Group = "regular",     Category = "undead" },
        rf_draugr_shaman                 = { Role = "rider", Group = "regular",     Category = "undead" },
        rr_skeleton_ancient              = { Role = "rider", Group = "regular",     Category = "undead" },
        rr_skeleton_warrior              = { Role = "rider", Group = "regular",     Category = "undead" },
        rr_skeleton_archer               = { Role = "rider", Group = "regular",     Category = "undead" },
        rr_skeleton_berserker            = { Role = "rider", Group = "regular",     Category = "undead" },
        rr_skeleton_ash                  = { Role = "rider", Group = "regular",     Category = "undead" },
        // Heavy elites (7)
        zombie_knight                    = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        rf_zombie_hero                   = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        rf_skeleton_centurion            = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        rf_skeleton_legatus              = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        rr_skeleton_skullwarrior         = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        rr_skeleton_executioner          = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        rr_skeleton_chief                = { Role = "rider", Group = "heavy_elite", Category = "undead" },
        // Ancient priest (1)
        skeleton_priest                  = { Role = "rider", Group = "priest",      Category = "undead" },
        // Tomb mummy champion (1)
        bp_mummy_champion                = { Role = "rider", Group = "mummy",       Category = "undead" },
        // Necrosavant / Vampire Lord (2; vampire with verified black_pyramid_mummy origin uses mummy group)
        vampire                          = { Role = "rider", Group = "vampire",     Category = "undead" },
        rf_vampire_lord                  = { Role = "rider", Group = "vampire",     Category = "undead" },
        // Orc & Zombie Orc Warriors / Warlords (4; includes non-undead Category == "orc")
        orc_warrior                      = { Role = "rider", Group = "orc_boar",    Category = "orc" },
        orc_warlord                      = { Role = "rider", Group = "orc_boar",    Category = "orc" },
        rf_zombie_orc_warrior            = { Role = "rider", Group = "orc_boar",    Category = "undead" },
        rf_zombie_orc_warlord            = { Role = "rider", Group = "orc_boar",    Category = "undead" },
        // Undead Goblins (4; non-undead Category == "goblin")
        goblin_fighter                   = { Role = "rider", Group = "goblin",      Category = "goblin" },
        goblin_ambusher                  = { Role = "rider", Group = "goblin",      Category = "goblin" },
        goblin_leader                    = { Role = "rider", Group = "goblin",      Category = "goblin" },
        goblin_shaman                    = { Role = "rider", Group = "goblin",      Category = "goblin" },

        // --- 9 Saddleable Beast/Undead Prototypes (§4.8, incl. serpent; cannot be mounted as riders) ---
        wolf                             = { Role = "mount", Group = "", Category = "beast",  Reason = "亡灵狼可上鞍当坐骑，自身不再配骑" },
        direwolf                         = { Role = "mount", Group = "", Category = "beast",  Reason = "亡灵恐狼可上鞍当坐骑，自身不再配骑" },
        direwolf_high                    = { Role = "mount", Group = "", Category = "beast",  Reason = "狂暴亡灵恐狼可上鞍当坐骑，自身不再配骑" },
        bp_direwolf_champion             = { Role = "mount", Group = "", Category = "beast",  Reason = "亡灵恐狼冠军可上鞍当坐骑，自身不再配骑" },
        hyena                            = { Role = "mount", Group = "", Category = "beast",  Reason = "亡灵鬣狗可上鞍当坐骑，自身不再配骑" },
        hyena_high                       = { Role = "mount", Group = "", Category = "beast",  Reason = "狂暴亡灵鬣狗可上鞍当坐骑，自身不再配骑" },
        spider                           = { Role = "mount", Group = "", Category = "beast",  Reason = "亡灵蛛魔可上鞍当坐骑，自身不再配骑" },
        rf_hollenhund                    = { Role = "mount", Group = "", Category = "undead", Reason = "受缚地狱犬可上鞍当坐骑，自身不再配骑" },

        // --- 20 Foot-Only / Disallowed Prototypes ---
        orc_young                        = { Role = "none",  Group = "", Category = "orc",    Reason = "兽人青年保留步战，不开放配骑" },
        orc_berserker                    = { Role = "none",  Group = "", Category = "orc",    Reason = "兽人狂战士保留步战，不开放配骑" },
        rf_zombie_orc_young              = { Role = "none",  Group = "", Category = "undead", Reason = "僵尸兽人青年保留步战，不开放配骑" },
        rf_zombie_orc_berserker          = { Role = "none",  Group = "", Category = "undead", Reason = "僵尸兽人狂战士保留步战，不开放配骑" },
        lesser_flesh_golem               = { Role = "none",  Group = "", Category = "undead", Reason = "血肉魔像负重与体型不适合现有坐骑" },
        lesser_flesh_golem_unarmed       = { Role = "none",  Group = "", Category = "undead", Reason = "血肉魔像负重与体型不适合现有坐骑" },
        greater_flesh_golem              = { Role = "none",  Group = "", Category = "undead", Reason = "大型血肉魔像负重与体型不适合现有坐骑" },
        alp                              = { Role = "none",  Group = "", Category = "beast",  Reason = "梦魇保留原种族行为，不开放配骑或上鞍" },
        ghoul                            = { Role = "none",  Group = "", Category = "beast",  Reason = "食尸鬼保留原种族行为，不开放配骑或上鞍" },
        ghoul_medium                     = { Role = "none",  Group = "", Category = "beast",  Reason = "食尸鬼保留原种族行为，不开放配骑或上鞍" },
        ghoul_high                       = { Role = "none",  Group = "", Category = "beast",  Reason = "食尸鬼保留原种族行为，不开放配骑或上鞍" },
        serpent                          = { Role = "mount", Group = "", Category = "beast",  Reason = "亡灵大蛇可上鞍当坐骑，自身不再配骑" },
        schrat                           = { Role = "none",  Group = "", Category = "beast",  Reason = "古树人保留原种族行为，不开放配骑或上鞍" },
        unhold                           = { Role = "none",  Group = "", Category = "beast",  Reason = "巨魔不叠加新坐骑，也不可作为坐骑" },
        unhold_armored                   = { Role = "none",  Group = "", Category = "beast",  Reason = "巨魔不叠加新坐骑，也不可作为坐骑" },
        unhold_bog                       = { Role = "none",  Group = "", Category = "beast",  Reason = "巨魔不叠加新坐骑，也不可作为坐骑" },
        unhold_frost                     = { Role = "none",  Group = "", Category = "beast",  Reason = "巨魔不叠加新坐骑，也不可作为坐骑" },
        unhold_frost_armored             = { Role = "none",  Group = "", Category = "beast",  Reason = "巨魔不叠加新坐骑，也不可作为坐骑" },
        wardog                           = { Role = "none",  Group = "", Category = "beast",  Reason = "亡灵战犬体型过小，不可配骑或上鞍" },
        warhound                         = { Role = "none",  Group = "", Category = "beast",  Reason = "亡灵猎犬体型过小，不可配骑或上鞍" },
        goblin_wolfrider                 = { Role = "none",  Group = "", Category = "goblin", Reason = "地精狼骑死灵不叠加第二匹坐骑" }
    }
};
M.Coffins <- C;

// ───────────────────────── Internal Helpers ─────────────────────────
local unwrap = function( _obj )
{
    if (_obj == null || ::MSU.isNull(_obj))
        return null;
    return _obj instanceof ::WeakTableRef ? _obj.get() : _obj;
};

local isInCombat = function()
{
    return ("Tactical" in ::getroottable()) && ::Tactical != null && ::Tactical.isActive();
};

local isPaleActive = function()
{
    return "isActive" in S && S.isActive();
};

local currentDay = function()
{
    try
    {
        if (("World" in ::getroottable()) && ::World != null)
            return ::World.getTime().Days;
    }
    catch (e) {}
    return 0;
};

local countStashEmptySlots = function()
{
    local stash = ::World.Assets.getStash();
    local empty = 0;
    foreach (it in stash.getItems())
        if (it == null)
            ++empty;
    return empty;
};

local isItemFavorite = function( _item )
{
    if (_item == null)
        return false;
    try { return _item.isFavorite() == true; } catch (e) {}
    try { return _item.m.IsFavorite == true; } catch (e) {}
    return false;
};

// Direct try-read for inherited BB .m.PaleID (never use `in` on inherited BB .m tables).
local getPaleID = function( _item )
{
    if (_item == null)
        return 0;
    try
    {
        local pid = _item.m.PaleID;
        return pid == null ? 0 : pid.tointeger();
    }
    catch (e) { return 0; }
};

local coffinCodec = M.makeFieldCodec({ ["%"] = "25", [";"] = "3B", [":"] = "3A", ["\n"] = "0A", ["\r"] = "0D" });
local esc = coffinCodec.Encode, unesc = coffinCodec.Decode;

local packData = function( _data )
{
    local keys = [];
    foreach (k, _ in _data)
        keys.push(k);
    keys.sort();
    local out = "";
    foreach (k in keys)
    {
        local v = _data[k], val = null;
        switch (typeof v)
        {
            case "integer": val = "i" + v; break;
            case "bool":    val = v ? "b1" : "b0"; break;
            case "string":  val = "s" + esc(v); break;
        }
        if (val != null)
            out += (out == "" ? "" : ";") + esc(k) + ":" + val;
    }
    return out;
};

local defaultData = function()
{
    return {
        Mode = "none",          // "none" | "self" | "native" | "lich"
        Rides = true,           // false = foot toggle keeping mount bound
        SelfRec = "",           // packed transferable undead mount record
        NativeRec = "",         // packed locked captured original mount (§4.7)
        NativeArmorRec = "",    // packed parked locked native armor when swapped out
        LichRec = "",           // packed locked Tomb King's Steed (§4.9)
        UnlockBase = false,     // paid 1 shackle chain once
        UnlockTier3 = false,    // paid 1 ancient soul jade once
        BrokenLock = false,     // destroyed in battle (<50% recovery lock per §4.7)
        LostSettled = false     // guard against double settlement on permanent coffin loss
    };
};

local unpackData = function( _text )
{
    local data = defaultData();
    if (typeof _text != "string" || _text == "")
        return data;
    local start = 0;
    while (start <= _text.len())
    {
        local stop = _text.find(";", start);
        if (stop == null)
            stop = _text.len();
        local part = _text.slice(start, stop);
        local colon = part.find(":");
        if (colon != null && colon + 1 < part.len())
        {
            local k = unesc(part.slice(0, colon));
            local kind = part.slice(colon + 1, colon + 2);
            local raw = part.slice(colon + 2);
            if (k in data)
            {
                try
                {
                    if (kind == "i" && typeof data[k] == "integer") data[k] = raw.tointeger();
                    else if (kind == "b" && typeof data[k] == "bool") data[k] = (raw == "1");
                    else if (kind == "s" && typeof data[k] == "string") data[k] = unesc(raw);
                }
                catch (e) {}
            }
        }
        start = stop + 1;
    }
    return data;
};

// ───────────────────────── Coffin Identification & Storage ─────────────────────────
// Recognizes ALL 72 necro_pets (undead, goblin, orc, beast) — never restricted to S.isCoffin (Category == "undead").
C.isMountableCoffinItem <- function( _item )
{
    return M.Pets.isUndeadPetItem(_item);
};

C.isLichCoffin <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null || !isPaleActive() || !("isLich" in S))
        return false;
    try { return S.isLich(_item); } catch (e) { return false; }
};

C.isUnpromotedStarter <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null || !isPaleActive() || !("get" in S))
        return false;
    try
    {
        local starterID = S.get("StarterID");
        local pid = getPaleID(_item);
        if (starterID <= 0 || pid != starterID)
            return false;
        return !this.isLichCoffin(_item);
    }
    catch (e) { return false; }
};

C.getCoffinKey <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return "";
    if (isPaleActive())
    {
        local pid = getPaleID(_item);
        if (pid > 0)
            return "p:" + pid;
    }
    return "m:" + M.Pets.ensurePetUID(_item);
};

C.getCoffinOrigin <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return "";
    local shortName = M.Pets.getPetShort(_item);
    if (shortName == "bp_mummy_champion")
        return "bp_mummy_champion";
    return M.Pets.getPetMetaField(_item, "orig", "");
};

C.readData <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return defaultData();
    local raw = null;
    if (isPaleActive() && ("World" in ::getroottable()) && ::World != null && ("Flags" in ::World) && ::World.Flags != null)
    {
        local pid = getPaleID(_item);
        if (pid > 0)
        {
            local stored = ::World.Flags.get("Pale.Pet." + pid + ".MountData");
            if (typeof stored == "string" && stored != "")
                raw = stored;
        }
    }
    if (raw == null)
    {
        local metaRaw = M.Pets.getPetMetaField(_item, "cm", "");
        if (metaRaw != "")
            raw = metaRaw;
    }
    local data = unpackData(raw);
    // Compatibility bridge for mounts_raise.nut fallback storage (item.m.PaleCoffinMount).
    if (data.NativeRec == "" && data.SelfRec == "" && data.LichRec == "")
    {
        local legacy = null;
        try { legacy = _item.m.PaleCoffinMount; } catch (e) { legacy = null; }
        if (typeof legacy == "string" && legacy != "")
        {
            local rec = M.unpack(legacy);
            if (rec != null && M.isKnown(rec))
            {
                rec = this.normalizeToFullScale(rec);
                rec.Locked <- true;
                rec.Source = "native";
                rec.FactoryGiven = true;
                if (rec.Armor != "" && !("ArmorLocked" in rec))
                    rec.ArmorLocked <- true;
                data.NativeRec = M.pack(rec);
                data.Mode = "native";
                data.Rides = rec.Rides;
            }
        }
    }
    return data;
};

C.writeData <- function( _item, _data )
{
    _item = unwrap(_item);
    if (_item == null || _data == null)
        return;
    local packed = packData(_data);
    if (isPaleActive() && ("petID" in S) && ("World" in ::getroottable()) && ::World != null && ("Flags" in ::World) && ::World.Flags != null)
    {
        local pid = S.petID(_item);
        ::World.Flags.set("Pale.Pet." + pid + ".MountData", packed);
        // Clear any cross-origin meta mirror so PaleID remains the single source of truth.
        M.Pets.setPetMetaField(_item, "cm", "");
    }
    else
    {
        M.Pets.setPetMetaField(_item, "cm", packed);
    }
};

// ───────────────────────── Scaling Math (Lossless ×0.60 via M.rescale) ─────────────────────────
C.scaledDurMax <- function( _mountID, rec=null )
{
    if (!(_mountID in M.Mounts))
        return 0;
    return ::Math.max(1, M.floor((rec==null?M.Mounts[_mountID].Durability:M.getMaxDurability(rec)) * this.Scale).tointeger());
};

// Convert any mount record (full scale, Iron Hooves boosted, or already ×0.60 PetScaled) cleanly to full base scale.
C.normalizeToFullScale <- function( _record )
{
    if (_record == null || !M.isKnown(_record))
        return _record;
    local rec = M.cloneRecord(_record);
    local fullMax = M.getMaxDurability(rec);
    local scaledMax = this.scaledDurMax(rec.Mount,rec);
    local oldMax = rec.DurMax.tointeger();
    if (oldMax <= 0)
        oldMax = fullMax;
    local wasScaled = ("PetScaled" in rec && rec.PetScaled) || (oldMax == scaledMax && scaledMax != fullMax);
    if (oldMax != fullMax || wasScaled)
    {
        local cur = rec.Dur.tointeger();
        rec.Dur = cur <= 0 ? 0 : M.rescale(cur, oldMax, fullMax).tointeger();
        rec.DurMax = fullMax;
    }
    else
    {
        rec.Dur = ::Math.max(0, ::Math.min(fullMax, rec.Dur.tointeger())).tointeger();
        rec.DurMax = fullMax;
    }
    if ("PetScaled" in rec)
        delete rec.PetScaled;
    rec.ArmorVal = rec.ArmorVal.tointeger();
    return rec;
};

// Returns both ×0.60 battle/display durability and stored full-scale durability.
// Example: 35/50 -> { Dur = 21, DurMax = 30, RawDur = 35, RawDurMax = 50 }.
C.getScaledDurability <- function( _record )
{
    if (_record == null || !M.isKnown(_record))
        return { Dur = 0, DurMax = 0, RawDur = 0, RawDurMax = 0 };
    local full = this.normalizeToFullScale(_record);
    local sMax = this.scaledDurMax(full.Mount,full);
    local sDur = full.Dur <= 0 ? 0 : M.rescale(full.Dur, full.DurMax, sMax).tointeger();
    return {
        Dur = sDur,
        DurMax = sMax,
        RawDur = full.Dur.tointeger(),
        RawDurMax = full.DurMax.tointeger()
    };
};

C.getActiveRecord <- function( _data )
{
    if (_data == null)
        return null;
    local raw = "";
    if (_data.Mode == "self") raw = _data.SelfRec;
    else if (_data.Mode == "native") raw = _data.NativeRec;
    else if (_data.Mode == "lich") raw = _data.LichRec;
    return raw != "" ? M.unpack(raw) : null;
};

C.hasAnyMount <- function( _item )
{
    local data = this.readData(_item);
    return data.SelfRec != "" || data.NativeRec != "" || data.LichRec != "";
};

C.hasNativeMount <- function( _item )
{
    local data = this.readData(_item);
    return data.NativeRec != "";
};

// ───────────────────────── Collect All Company Coffins (Includes Goblin / Orc) ─────────────────────────
// Maintenance only needs the item references. Both consumers must use the
// same traversal and priority when a companion appears under several roles.
local collectCoffins = function( _includeTombs, _itemsOnly )
{
    local out = [], seen = {};
    if (!M.Pets.hasNecroPet())
        return out;

    local pushUnique = function( _item, _role, _roleKey, _owner )
    {
        _item = unwrap(_item);
        if (_item == null || _item in seen || !C.isMountableCoffinItem(_item)) return;
        // MSU.isEqual compares the unwrapped tables by identity.
        seen[_item] <- true;
        if (_itemsOnly)
        {
            out.push(_item);
            return;
        }
        local defs = ::BGP.NecroPet.TypeDefs, kind = _item.getType();
        local def = kind in defs && defs[kind] != null ? defs[kind] : {};
        local shortName = "Short" in def ? def.Short : "";
        local cat = "Category" in def ? def.Category : "undead";
        local pid = getPaleID(_item);
        out.push({
            Item = _item,
            ID = pid,
            Key = C.getCoffinKey(_item),
            Role = _role,
            RoleKey = _roleKey,
            Owner = _owner,
            Short = shortName == null ? "" : shortName,
            Category = cat,
            Origin = shortName == "bp_mummy_champion" ? shortName : M.Pets.getPetMetaField(_item, "orig", ""),
            IsLich = C.isLichCoffin(_item),
            IsStarterUnpromoted = C.isUnpromotedStarter(_item)
        });
    };

    if (isPaleActive())
    {
        try
        {
            local main = S.mainPet();
            if (main != null)
            {
                if ("upgradeLich" in S)
                    S.upgradeLich(main);
                pushUnique(main, "勇士", "main", S.chief());
            }
        }
        catch (e) {}
        try
        {
            local res = S.reservePet();
            if (res != null)
            {
                if ("upgradeLich" in S)
                    S.upgradeLich(res);
                pushUnique(res, "已登记候补", "reserve", null);
            }
        }
        catch (e) {}
    }

    try
    {
        local roster = ::World.getPlayerRoster();
        if (roster != null)
        {
            foreach (bro in roster.getAll())
            {
                if (bro == null || ::MSU.isNull(bro))
                    continue;
                local items = bro.getItems();
                if (items == null)
                    continue;
                local acc = items.getItemAtSlot(::Const.ItemSlot.Accessory);
                if (acc != null)
                    pushUnique(acc, _itemsOnly ? "" : bro.getName() + " 佩戴", "bro", bro);
                foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    if (bi != null)
                        pushUnique(bi, _itemsOnly ? "" : bro.getName() + " 背包", "bro_bag", bro);
            }
        }
    }
    catch (e) {}

    try
    {
        foreach (it in ::World.Assets.getStash().getItems())
            if (it != null)
                pushUnique(it, "战团仓库", "stash", null);
    }
    catch (e) {}

    if (_includeTombs && isPaleActive() && "castles" in S && "castleHas" in S && "castleTombs" in S)
    {
        try
        {
            foreach (town in S.castles())
            {
                if (!S.castleHas(town, "pale_mausoleum"))
                    continue;
                foreach (it in S.castleTombs(town))
                    if (it != null)
                        pushUnique(it, _itemsOnly ? "" : town.getName() + " 陵寝", "tomb", null);
            }
        }
        catch (e) {}
    }

    return out;
};

C.collectAllCoffins <- function( _includeTombs = false )
{
    return collectCoffins(_includeTombs, false);
};

C.collectCoffinItems <- function( _includeTombs = false )
{
    return collectCoffins(_includeTombs, true);
};

// ───────────────────────── Prototype Rules & Armor Weight (§4.9) ─────────────────────────
C.getCoffinPrototype <- function( _item )
{
    _item = unwrap(_item);
    local out = {
        Short = "", Category = "", Role = "none", Group = "", AllowedFamilies = {},
        IsLich = false, IsStarterUnpromoted = false, Origin = "", Reason = "不是有效的亡灵宠物棺椁"
    };
    if (!this.isMountableCoffinItem(_item))
        return out;
    local shortName = M.Pets.getPetShort(_item);
    if (shortName == null)
        return out;
    out.Short = shortName;
    try { out.Category = ::BGP.NecroPet.TypeDefs[_item.getType()].Category; } catch (e) {}
    out.Origin = this.getCoffinOrigin(_item);
    out.IsLich = this.isLichCoffin(_item);
    out.IsStarterUnpromoted = this.isUnpromotedStarter(_item);

    // Identity overrides take precedence over generic skeleton tables (§4.9).
    if (out.IsLich)
    {
        out.Role = "rider";
        out.Group = "lich";
        out.AllowedFamilies = this.FamilyRules.lich;
        out.Reason = "";
        return out;
    }
    if (out.IsStarterUnpromoted)
    {
        out.Role = "none";
        out.Group = "starter_guard";
        out.Reason = "荒坟守卫晋升为尸妖王（10 胜 + 2 枚古代魂玉）后才可配骑";
        return out;
    }
    // Regular black_pyramid_mummy mapped to vampire uses the mummy horse/camel table; never guessed by name/sprite.
    if (shortName == "vampire" && out.Origin == "black_pyramid_mummy")
    {
        out.Role = "rider";
        out.Group = "mummy";
        out.AllowedFamilies = this.FamilyRules.mummy;
        out.Reason = "";
        return out;
    }
    if (shortName in this.PrototypeRules)
    {
        local rule = this.PrototypeRules[shortName];
        out.Role = rule.Role;
        out.Group = rule.Group;
        out.AllowedFamilies = rule.Group != "" && rule.Group in this.FamilyRules ? this.FamilyRules[rule.Group] : {};
        out.Reason = "Reason" in rule ? rule.Reason : "";
        return out;
    }
    out.Reason = "未知的亡灵宠物原型（" + shortName + "）";
    return out;
};

// Computes coffin Head + Body armor fatigue weight from BGP_Gear + Soul Furnace Named armor/helmet + Gilded shells.
// Missing legacy gear on non-beast coffins returns Unknown = true (never blindly allowed as 0 for light mounts).
C.getCoffinWeight <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return { Weight = 0, Unknown = true };

    local headItem = null;
    local bodyItem = null;
    local extraItems = [];
    local rawGear = null;
    try { rawGear = _item.m.BGP_Gear; } catch (e) { rawGear = null; }

    // Per necro_ac.nut: BGP_Gear == null means legacy unrecorded pet; "" means recorded empty gear.
    local unknown = (rawGear == null);
    if (typeof rawGear == "string" && rawGear != "")
    {
        foreach (entry in ::split(rawGear, ";"))
        {
            if (entry.len() < 3 || entry.slice(0, 2) != "S:")
                continue;
            local it = null;
            try { it = ::new(entry.slice(2)); } catch (e) { it = null; }
            if (it == null)
                continue;
            local st = -1;
            try { st = it.getSlotType(); } catch (e) { st = -1; }
            if (st == ::Const.ItemSlot.Head) headItem = it;
            else if (st == ::Const.ItemSlot.Body) bodyItem = it;
            else extraItems.push(it);
        }
    }

    // Overlay Soul Furnace named Helmet / Armor stored in World.Flags (mirrors pet_inspector.nut).
    local pid = getPaleID(_item);
    if (pid > 0 && isPaleActive() && "petKey" in S && ("World" in ::getroottable()) && ::World != null && ("Flags" in ::World) && ::World.Flags != null)
    {
        local flags = ::World.Flags;
        local prefix = "Pale." + S.petKey(pid, "");
        foreach (pair in [["Helmet", "head"], ["Armor", "body"]])
        {
            local script = flags.get(prefix + "Named" + pair[0]);
            if (typeof script != "string" || script.len() == 0)
                continue;
            local named = null;
            try
            {
                named = ::new(script);
                local kf = prefix + "Named" + pair[0] + ".StaminaModifier";
                if (flags.has(kf))
                    named.m.StaminaModifier = flags.getAsInt(kf);
            }
            catch (e) { named = null; }
            if (named != null)
            {
                if (pair[1] == "head") headItem = named;
                else bodyItem = named;
            }
        }
        if ("petGet" in S && S.petGet(_item, "Gilded") != 0)
        {
            if (headItem == null)
                try { headItem = ::new(S.ItemDir + "helmets/pale_gilded_skull"); } catch (e) {}
            if (bodyItem == null)
                try { bodyItem = ::new(S.ItemDir + "armor/pale_gilded_bones"); } catch (e) {}
        }
    }
    if (unknown && headItem != null && bodyItem != null)
        unknown = false;

    local weight = 0;
    foreach (piece in [headItem, bodyItem])
    {
        if (piece == null)
            continue;
        local stam = 0;
        try { stam = piece.getStaminaModifier(); }
        catch (e) { try { stam = piece.m.StaminaModifier; } catch (e2) { stam = 0; } }
        if (stam < 0)
            weight -= stam;
    }
    local loadWeight = weight;
    foreach (piece in extraItems)
    {
        if (piece == null)
            continue;
        local stam = 0;
        try { stam = piece.getStaminaModifier(); }
        catch (e) { try { stam = piece.m.StaminaModifier; } catch (e2) { stam = 0; } }
        if (stam < 0)
            loadWeight -= stam;
    }
    return { Weight = weight.tointeger(), LoadWeight = loadWeight.tointeger(), Unknown = unknown };
};

// ───────────────────────── Tomb King's Steed: 冢王归鞍 (§4.9) ─────────────────────────
C.findLichCoffin <- function()
{
    if (!isPaleActive())
        return null;
    foreach (it in this.collectCoffinItems(true))
    {
        if (this.isLichCoffin(it))
            return it;
    }
    return null;
};

C.hasLichSteed <- function( _coffin = null )
{
    if (!isPaleActive())
        return false;
    if ("get" in S && S.get("LichSteedClaimed") != 0)
        return true;
    local coffin = _coffin == null ? this.findLichCoffin() : unwrap(_coffin);
    if (coffin == null)
        return false;
    if ("petGet" in S && getPaleID(coffin) > 0 && S.petGet(coffin, "LichSteedClaimed") != 0)
        return true;
    local data = this.readData(coffin);
    return data.LichRec != "";
};

C.canRecallLichSteed <- function( _coffin = null )
{
    local out = { OK = false, Reason = "", Coffin = null };
    if (!isPaleActive())
    {
        out.Reason = "冢王归鞍仅在亡灵主宰起源开放";
        return out;
    }
    if (isInCombat())
    {
        out.Reason = "战斗中不能举行冢王归鞍";
        return out;
    }
    local coffin = _coffin == null ? this.findLichCoffin() : unwrap(_coffin);
    if (coffin == null || !this.isLichCoffin(coffin))
    {
        out.Reason = "尚未拥有已晋升的尸妖王（需荒坟守卫 10 胜 + 2 枚古代魂玉晋升）";
        return out;
    }
    out.Coffin = coffin;
    if (this.hasLichSteed(coffin))
    {
        out.Reason = "冢王旧骑已经牵回，不可重复领取";
        return out;
    }
    out.OK = true;
    return out;
};

C.getLichSteedOptions <- function()
{
    local out = [];
    local stashItems = [];
    try { stashItems = ::World.Assets.getStash().getItems(); } catch (e) { stashItems = []; }
    foreach (offer in this.LichSteedOfferings)
    {
        local normal = 0, fav = 0;
        foreach (it in stashItems)
        {
            if (it == null)
                continue;
            local id = "";
            try { id = it.getID(); } catch (e) { id = ""; }
            // Strict exact ID match: misc.silverware != misc.silver_bowl; never counts crowns.
            if (id != offer.ID)
                continue;
            if (isItemFavorite(it))
                ++fav;
            else
                ++normal;
        }
        local total = normal + fav;
        local canNoFav = normal >= offer.Count;
        local canAny = total >= offer.Count;
        out.push({
            Key = offer.Key,
            ID = offer.ID,
            Name = offer.Name,
            Need = offer.Count,
            RefValue = offer.RefValue,
            HaveNormal = normal,
            HaveFavorite = fav,
            HaveTotal = total,
            CanPayWithoutFavorites = canNoFav,
            CanPay = canAny,
            NeedsFavoriteConfirm = !canNoFav && canAny
        });
    }
    return out;
};

C.claimLichSteed <- function( _coffin, _offeringKey, _includeFavorites = false )
{
    local check = this.canRecallLichSteed(_coffin);
    if (!check.OK)
        return { OK = false, Reason = check.Reason, Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };
    local coffin = check.Coffin;

    local offer = null;
    foreach (o in this.LichSteedOfferings)
    {
        if (o.Key == _offeringKey || o.ID == _offeringKey)
        {
            offer = o;
            break;
        }
    }
    if (offer == null)
        return { OK = false, Reason = "无效的随葬品选项", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };

    if (!("bone_warhorse" in M.Mounts))
        return { OK = false, Reason = "骸骨战马数据尚未载入", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };

    local stash = ::World.Assets.getStash();
    local normalItems = [];
    local favItems = [];
    foreach (it in stash.getItems())
    {
        if (it == null)
            continue;
        local id = "";
        try { id = it.getID(); } catch (e) { id = ""; }
        if (id != offer.ID)
            continue;
        if (isItemFavorite(it))
            favItems.push(it);
        else
            normalItems.push(it);
    }

    local chosen = [];
    foreach (it in normalItems)
    {
        chosen.push(it);
        if (chosen.len() >= offer.Count)
            break;
    }
    if (chosen.len() < offer.Count)
    {
        if (!_includeFavorites)
        {
            if (normalItems.len() + favItems.len() >= offer.Count)
                return { OK = false, Reason = "所选" + offer.Name + "包含已收藏物品，需明确勾选确认消耗收藏品", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };
            return { OK = false, Reason = offer.Name + "不足（持有 " + (normalItems.len() + favItems.len()) + " / 需要 " + offer.Count + "）", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };
        }
        foreach (it in favItems)
        {
            chosen.push(it);
            if (chosen.len() >= offer.Count)
                break;
        }
    }
    if (chosen.len() < offer.Count)
        return { OK = false, Reason = offer.Name + "不足（持有 " + chosen.len() + " / 需要 " + offer.Count + "）", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };

    // Atomic deduction + rollback on any failure.
    local taken = [];
    local rollbackTaken = function()
    {
        foreach (it in taken)
            stash.add(it);
    };
    foreach (it in chosen)
    {
        if (stash.remove(it) == null)
        {
            rollbackTaken();
            return { OK = false, Reason = "随葬品数量已变动，未能完成扣除", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };
        }
        taken.push(it);
    }

    local prevData = this.readData(coffin);
    local prevGear = null;
    try { prevGear = coffin.m.BGP_Gear; } catch (ePG) { prevGear = null; }
    local data = unpackData(packData(prevData));
    local steed = null;
    local parked = false;
    try
    {
        // Full 50 base durability -> scales to 50 * 0.60 = 30 durability; no factory armor; locked to Lich coffin.
        steed = M.newRecord("bone_warhorse", {
            FactoryGiven = true,
            Source = "lich_steed",
            Locked = true,
            ArmorLocked = false,
            Rides = true
        });
        data.LichRec = M.pack(steed);
        if (data.Mode == "self" && data.SelfRec != "")
        {
            // Lich already rides a self-owned mount: park Lich Steed cleanly inside the coffin (§4.9).
            parked = true;
        }
        else
        {
            data.Mode = "lich";
            data.Rides = true;
            data.BrokenLock = false;
            parked = false;
        }
        this.writeData(coffin, data);
        // Automatically grant Heavy Lance in Mainhand and demote the previous 1H weapon (Fighting Spear) to Bag
        // across BOTH Champion and Scourge routes.
        if ("setCoffinWeapons" in S)
            S.setCoffinWeapons(coffin, "scripts/items/weapons/pale_heavy_lance", true, "scripts/items/weapons/fighting_spear");
        else
            coffin.m.BGP_Gear = "S:scripts/items/weapons/pale_heavy_lance;S:scripts/items/shields/ancient/coffin_shield;S:scripts/items/armor/ancient/ancient_double_layer_mail;S:scripts/items/helmets/ancient/ancient_legionary_helmet;B:scripts/items/weapons/fighting_spear";
        try { coffin.updateCompanion(); } catch (eUC) {}
        if ("petSet" in S)
            S.petSet(coffin, "LichSteedClaimed", 1);
        if ("set" in S)
            S.set("LichSteedClaimed", 1);
    }
    catch (e)
    {
        this.writeData(coffin, prevData);
        try { coffin.m.BGP_Gear = prevGear; } catch (eRG) {}
        rollbackTaken();
        ::logError("[亡灵主宰·骑兵] 冢王归鞍落盘失败，已回滚：" + e);
        return { OK = false, Reason = "冢王归鞍发生异常，已回滚随葬品", Parked = false, Record = null, ScaledDur = 0, ScaledDurMax = 0, GrantedLance = false };
    }

    local scaled = this.getScaledDurability(steed);
    return {
        OK = true,
        Reason = "",
        Parked = parked,
        Record = steed,
        ScaledDur = scaled.Dur,
        ScaledDurMax = scaled.DurMax,
        GrantedLance = true
    };
};

// ───────────────────────── Coffin Mount Eligibility & Summary ─────────────────────────
C.checkCoffinMount <- function( _coffin, _mountRecord )
{
    _coffin = unwrap(_coffin);
    local out = { OK = false, Reason = "", Fee = { Chain = 0, Jade = 0 }, Weight = 0, WeightUnknown = false, ScaledDur = 0, ScaledDurMax = 0 };
    if (isInCombat())
    {
        out.Reason = "战斗中不能配骑或换骑";
        return out;
    }
    if (!this.isMountableCoffinItem(_coffin))
    {
        out.Reason = "不是有效的亡灵宠物棺椁";
        return out;
    }
    local proto = this.getCoffinPrototype(_coffin);
    if (proto.Role != "rider")
    {
        out.Reason = proto.Reason != "" ? proto.Reason : "该宠物不可作为骑手配骑";
        return out;
    }
    local data = this.readData(_coffin);
    if (data.NativeRec != "")
    {
        out.Reason = "收服原骑已锁定于本棺椁，仅可切换步战或恢复原骑";
        return out;
    }
    if (_mountRecord == null || !M.isKnown(_mountRecord))
    {
        out.Reason = "坐骑数据无效或未载入";
        return out;
    }
    // Strict anti-nesting: pet-sourced mounts cannot be equipped onto another pet coffin (§4.9).
    if (M.Pets.isPetMountRecord(_mountRecord) || _mountRecord.Source == "pet")
    {
        out.Reason = "不能把由宠物上鞍得到的坐骑再配给棺椁（禁止棺椁嵌套）";
        return out;
    }
    if ("Locked" in _mountRecord && _mountRecord.Locked)
    {
        out.Reason = "该坐骑为专属锁定坐骑，不可流转配给其他棺椁";
        return out;
    }
    local def = M.Mounts[_mountRecord.Mount];
    if (!def.Undead)
    {
        out.Reason = "亡灵宠物棺椁只能配备亡灵坐骑";
        return out;
    }
    if (_mountRecord.Wreck || _mountRecord.Dur <= 0)
    {
        out.Reason = "残骸坐骑需先修复后才能配骑";
        return out;
    }
    if (_mountRecord.Dur * 2 < _mountRecord.DurMax)
    {
        out.Reason = "坐骑当前耐久不足 50%，需先修补后再配骑";
        return out;
    }
    if (!(def.Family in proto.AllowedFamilies))
    {
        out.Reason = "该棺椁原型不可骑乘「" + M.Families[def.Family].Name + "」种类的坐骑";
        return out;
    }
    local tierBounds = proto.AllowedFamilies[def.Family];
    if (def.Tier < tierBounds[0] || def.Tier > tierBounds[1])
    {
        out.Reason = "该棺椁原型仅允许 " + tierBounds[0] + "–" + tierBounds[1] + " 阶" + M.Families[def.Family].Name + "（当前为 " + def.Tier + " 阶）";
        return out;
    }

    local wInfo = this.getCoffinWeight(_coffin);
    out.Weight = wInfo.Weight;
    out.WeightUnknown = wInfo.Unknown;
    local fam = M.Families[def.Family];
    if (M.getEffectiveMountProps(def.ID).LimitWeight)
    {
        if (wInfo.Unknown)
        {
            out.Reason = "旧档棺椁尚未记录装备，需先出战一次确认甲重（≤ " + M.WeightLimit + "）后再配" + fam.Name;
            return out;
        }
        if (wInfo.Weight > M.WeightLimit)
        {
            out.Reason = "甲重 " + wInfo.Weight + " / " + M.WeightLimit + "，" + fam.Name + "驮不动";
            return out;
        }
    }

    // Unlock fees: Lich King is free; regular coffins pay 1 chain once + 1 jade once for tier 3.
    local needChain = 0, needJade = 0;
    if (!proto.IsLich)
    {
        if (!data.UnlockBase)
            needChain = 1;
        if (def.Tier >= 3 && !data.UnlockTier3)
            needJade = 1;
    }
    out.Fee = { Chain = needChain, Jade = needJade };
    if (needChain > 0 || needJade > 0)
    {
        if (!isPaleActive())
        {
            out.Reason = "缚魂配骑仪式仅在亡灵主宰起源开放";
            return out;
        }
        if (needChain > 0 && S.countItems("misc.pale_chain") < needChain)
        {
            out.Reason = "缚魂锁链不足（首次配骑需要 " + needChain + " 条）";
            return out;
        }
        if (needJade > 0 && S.countItems("misc.pale_jade") < needJade)
        {
            out.Reason = "古代魂玉不足（首次解锁三阶坐骑需要 " + needJade + " 枚）";
            return out;
        }
    }

    local scaled = this.getScaledDurability(_mountRecord);
    out.ScaledDur = scaled.Dur;
    out.ScaledDurMax = scaled.DurMax;
    out.OK = true;
    return out;
};

C.getMountSummary <- function( _coffin )
{
    _coffin = unwrap(_coffin);
    local data = this.readData(_coffin);
    local proto = this.getCoffinPrototype(_coffin);
    local wInfo = this.getCoffinWeight(_coffin);
    local active = this.getActiveRecord(data);
    local scaled = active != null ? this.getScaledDurability(active) : { Dur = 0, DurMax = 0, RawDur = 0, RawDurMax = 0 };
    local lichRec = data.LichRec != "" ? M.unpack(data.LichRec) : null;
    local lichScaled = lichRec != null ? this.getScaledDurability(lichRec) : null;
    local nativeArmor = data.NativeArmorRec != "" ? M.unpackArmor(data.NativeArmorRec) : null;

    local armorDef = active != null && active.Armor in M.Armors ? M.Armors[active.Armor] : null;
    local armorLocked = active != null && ("ArmorLocked" in active) && active.ArmorLocked;

    local coffinName = "";
    try { if (_coffin != null) coffinName = "" + _coffin.m.Name; } catch (e) {}

    return {
        Key = this.getCoffinKey(_coffin),
        Name = coffinName,
        Prototype = proto,
        Weight = wInfo.Weight,
        LoadWeight = "LoadWeight" in wInfo ? wInfo.LoadWeight : wInfo.Weight,
        WeightUnknown = wInfo.Unknown,
        Mode = data.Mode,
        Rides = data.Rides,
        BrokenLock = data.BrokenLock,
        UnlockBase = data.UnlockBase,
        UnlockTier3 = data.UnlockTier3,
        ActiveRecord = active,
        ScaledDur = scaled.Dur,
        ScaledDurMax = scaled.DurMax,
        RawDur = scaled.RawDur,
        RawDurMax = scaled.RawDurMax,
        MountLocked = (data.Mode == "lich" || data.Mode == "native"),
        ArmorID = active != null ? active.Armor : "",
        ArmorName = armorDef != null ? armorDef.Name : "",
        ArmorVal = active != null ? active.ArmorVal : 0,
        ArmorMax = armorDef != null ? armorDef.Armor : 0,
        ArmorLocked = armorLocked,
        HasLichSteed = lichRec != null,
        LichSteedParked = lichRec != null && data.Mode != "lich",
        LichSteedRecord = lichRec,
        LichSteedScaled = lichScaled,
        HasNativeArmorParked = nativeArmor != null,
        ParkedNativeArmor = nativeArmor,
        CanRecallLichSteed = proto.IsLich && this.canRecallLichSteed(_coffin).OK
    };
};

// ───────────────────────── Atomic Coffin Mount & Armor Actions ─────────────────────────
// Explicit battle-capture commit: only called once capture/tame succeeds (never in fillFromEntity!).
C.confirmBattleCapture <- function( _uid )
{
    if (typeof _uid == "string" && _uid != "")
        this.CapturedUIDs[_uid] <- true;
};

C.setNativeMount <- function( _item, _record, _commitBattleCapture = false )
{
    _item = unwrap(_item);
    if (_item == null || _record == null || !M.isKnown(_record))
        return false;
    local rec = this.normalizeToFullScale(_record);
    rec.Locked <- true;
    rec.Source = "native";
    rec.FactoryGiven = true;
    rec.Rides = true;
    if (rec.Armor != "")
        rec.ArmorLocked <- true;
    else
        rec.ArmorLocked <- false;

    local data = this.readData(_item);
    data.NativeRec = M.pack(rec);
    data.Mode = "native";
    data.Rides = true;
    data.BrokenLock = (rec.Dur <= 0);
    data.LostSettled = false;
    this.writeData(_item, data);
    if (_commitBattleCapture && rec.UID != "")
        this.confirmBattleCapture(rec.UID);
    return true;
};

// Unified alias for @raise-worker / external callers.
C.getMountRecord <- function( _item )
{
    return this.getActiveRecord(this.readData(_item));
};

C.setMountRecord <- function( _item, _record )
{
    if (_record == null)
        return false;
    if (_record.Source == "native" || ("Locked" in _record && _record.Locked))
        return this.setNativeMount(_item, _record);
    local rec = this.normalizeToFullScale(_record);
    local data = this.readData(_item);
    data.SelfRec = M.pack(rec);
    data.Mode = "self";
    data.Rides = rec.Rides;
    data.BrokenLock = (rec.Dur <= 0);
    data.LostSettled = false;
    this.writeData(_item, data);
    return true;
};

C.equipMount <- function( _coffin, _mountItemOrRecord, _options = null )
{
    _coffin = unwrap(_coffin);
    local fromRecord = _options != null && "FromRecord" in _options && _options.FromRecord;
    local moveArmor = _options != null && "MoveArmor" in _options && _options.MoveArmor;
    local mountItem = fromRecord ? null : unwrap(_mountItemOrRecord);
    local mountRec = fromRecord ? _mountItemOrRecord : (mountItem != null ? mountItem.getRecord() : null);

    local check = this.checkCoffinMount(_coffin, mountRec);
    if (!check.OK)
        return { OK = false, Reason = check.Reason, Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };

    local stash = ::World.Assets.getStash();
    if (!fromRecord && stash.getItems().find(mountItem) == null)
        return { OK = false, Reason = "该坐骑已不在仓库中", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };

    local prevData = this.readData(_coffin);
    local data = unpackData(packData(prevData));
    local oldSelf = data.SelfRec != "" ? M.unpack(data.SelfRec) : null;
    if (oldSelf != null && (oldSelf.Dur <= 0 || (data.Mode == "self" && data.BrokenLock && oldSelf.Dur * 2 < oldSelf.DurMax)))
        return { OK = false, Reason = "当前自备坐骑处于坠马恢复锁，需防腐修复至最大耐久 50% 以上后再更换", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };
    local oldActive = this.getActiveRecord(data);

    // Optional self-owned armor transfer onto new mount (§4.10).
    local transferArmor = null;
    local displacedNewArmor = null;
    if (moveArmor && oldActive != null && oldActive.Armor != "" && !("ArmorLocked" in oldActive && oldActive.ArmorLocked))
    {
        if (M.checkArmor(mountRec.Mount, oldActive.Armor) != null)
            return { OK = false, Reason = "原坐骑的鞍甲不适配新坐骑，无法移装", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };
        transferArmor = M.takeArmor(oldActive);
        if (mountRec.Armor != "")
            displacedNewArmor = { NeedSlot = true };
    }

    // Calculate net stash space needed (removing mountItem frees 1 slot; removing chains/jades also frees slots).
    local freedSlots = (fromRecord ? 0 : 1) + check.Fee.Chain + check.Fee.Jade;
    local returnedSlots = (oldSelf != null ? 1 : 0) + (displacedNewArmor != null ? 1 : 0);
    local netNeed = ::Math.max(0, returnedSlots - freedSlots);
    if (netNeed > countStashEmptySlots())
        return { OK = false, Reason = "仓库空位不足（换下坐骑与鞍甲需要额外 " + netNeed + " 格空位）", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };

    // Atomic deduction of chains, jades, and stash mount item.
    local takenChains = [], takenJades = [];
    local removedMountItem = false;
    local rollback = function()
    {
        foreach (it in takenChains) stash.add(it);
        foreach (it in takenJades) stash.add(it);
        if (removedMountItem && mountItem != null) stash.add(mountItem);
        C.writeData(_coffin, prevData);
    };

    if (check.Fee.Chain > 0)
    {
        foreach (it in stash.getItems())
        {
            if (it != null && it.getID() == "misc.pale_chain")
            {
                takenChains.push(it);
                if (takenChains.len() >= check.Fee.Chain) break;
            }
        }
        if (takenChains.len() < check.Fee.Chain)
            return { OK = false, Reason = "缚魂锁链不足", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };
        foreach (it in takenChains) stash.remove(it);
    }
    if (check.Fee.Jade > 0)
    {
        foreach (it in stash.getItems())
        {
            if (it != null && it.getID() == "misc.pale_jade")
            {
                takenJades.push(it);
                if (takenJades.len() >= check.Fee.Jade) break;
            }
        }
        if (takenJades.len() < check.Fee.Jade)
        {
            rollback();
            return { OK = false, Reason = "古代魂玉不足", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };
        }
        foreach (it in takenJades) stash.remove(it);
    }
    if (!fromRecord)
    {
        if (stash.remove(mountItem) == null)
        {
            rollback();
            return { OK = false, Reason = "无法从仓库取出坐骑", Record = null, ScaledDur = 0, ScaledDurMax = 0, Paid = null, ReturnedMount = null };
        }
        removedMountItem = true;
    }

    local newRec = this.normalizeToFullScale(mountRec);
    newRec.Locked <- false;
    newRec.ArmorLocked <- false;
    newRec.Rides = true;

    // Apply optional armor transfer cleanly.
    local displacedArmorRec = null;
    if (transferArmor != null)
    {
        if (newRec.Armor != "")
            displacedArmorRec = M.takeArmor(newRec);
        M.putArmor(newRec, transferArmor);
        if (data.Mode == "lich" && data.LichRec != "")
            data.LichRec = M.pack(oldActive);
        else if (data.Mode == "self")
            oldSelf = oldActive;
    }

    M.rememberRider(newRec);
    data.SelfRec = M.pack(newRec);
    data.Mode = "self";
    data.Rides = true;
    data.BrokenLock = false;
    data.LostSettled = false;
    local proto = this.getCoffinPrototype(_coffin);
    if (!proto.IsLich)
    {
        data.UnlockBase = true;
        if (M.Mounts[newRec.Mount].Tier >= 3)
            data.UnlockTier3 = true;
    }
    this.writeData(_coffin, data);

    if (oldSelf != null)
        M.storeRecord(oldSelf, false);
    if (displacedArmorRec != null)
        M.storeRecord(displacedArmorRec, true);

    local scaled = this.getScaledDurability(newRec);
    return {
        OK = true,
        Reason = "",
        Record = newRec,
        ScaledDur = scaled.Dur,
        ScaledDurMax = scaled.DurMax,
        Paid = { Chain = takenChains.len(), Jade = takenJades.len() },
        ReturnedMount = oldSelf
    };
};

C.unequipMount <- function( _coffin, _options = null )
{
    _coffin = unwrap(_coffin);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能卸下坐骑", ReturnedRecord = null };
    if (!this.isMountableCoffinItem(_coffin))
        return { OK = false, Reason = "不是有效的棺椁", ReturnedRecord = null };

    local data = this.readData(_coffin);
    if (data.Mode == "none")
        return { OK = false, Reason = "该棺椁当前没有配骑", ReturnedRecord = null };

    // Locked Lich Steed or Native Mount: park in coffin, NEVER transfer to stash (§4.7 / §4.9 / §4.10).
    if (data.Mode == "lich" || data.Mode == "native")
        return this.parkMount(_coffin);

    local selfRec = data.SelfRec != "" ? M.unpack(data.SelfRec) : null;
    if (selfRec == null)
    {
        data.Mode = "none";
        data.SelfRec = "";
        this.writeData(_coffin, data);
        return { OK = true, Reason = "", ReturnedRecord = null };
    }

    if (selfRec.Dur <= 0 || (data.BrokenLock && selfRec.Dur * 2 < selfRec.DurMax))
        return { OK = false, Reason = "坐骑处于坠马恢复锁，需防腐修复至最大耐久 50% 以上才能卸下", ReturnedRecord = null };

    local allowPending = _options != null && "AllowPending" in _options && _options.AllowPending;
    if (!allowPending && !::World.Assets.getStash().hasEmptySlot())
        return { OK = false, Reason = "仓库已满，无法退回坐骑", ReturnedRecord = null };

    local restored = this.normalizeToFullScale(selfRec);
    if ("Locked" in restored) delete restored.Locked;
    if ("ArmorLocked" in restored) delete restored.ArmorLocked;

    data.SelfRec = "";
    data.Mode = "none";
    data.Rides = false;
    data.BrokenLock = false;
    this.writeData(_coffin, data);
    M.storeRecord(restored, false);

    return { OK = true, Reason = "", ReturnedRecord = restored };
};

C.parkMount <- function( _coffin )
{
    _coffin = unwrap(_coffin);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能寄存坐骑", ReturnedRecord = null };
    if (!this.isMountableCoffinItem(_coffin))
        return { OK = false, Reason = "不是有效的棺椁", ReturnedRecord = null };
    local data = this.readData(_coffin);
    if (data.Mode == "lich")
    {
        data.Mode = "none";
        data.Rides = false;
        this.writeData(_coffin, data);
        return { OK = true, Reason = "", ReturnedRecord = null };
    }
    if (data.Mode == "native")
    {
        data.Rides = false;
        this.writeData(_coffin, data);
        return { OK = true, Reason = "", ReturnedRecord = null };
    }
    return { OK = false, Reason = "当前坐骑不是可寄存的原骑或冢王旧骑", ReturnedRecord = null };
};

C.activateLichSteed <- function( _coffin, _returnSelfToStash = true )
{
    _coffin = unwrap(_coffin);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能切换坐骑" };
    if (!this.isLichCoffin(_coffin))
        return { OK = false, Reason = "只有尸妖王才能启用冢王旧骑" };
    local data = this.readData(_coffin);
    if (data.LichRec == "")
        return { OK = false, Reason = "尚未牵回冢王旧骑" };
    local steed = M.unpack(data.LichRec);
    if (steed == null || steed.Dur * 2 < steed.DurMax)
        return { OK = false, Reason = "冢王旧骑耐久不足 50%，需先防腐恢复后再启用" };

    local returnedSelf = null;
    if (data.Mode == "self" && data.SelfRec != "" && _returnSelfToStash)
    {
        local curSelf = M.unpack(data.SelfRec);
        if (curSelf != null && (curSelf.Dur <= 0 || (data.BrokenLock && curSelf.Dur * 2 < curSelf.DurMax)))
            return { OK = false, Reason = "当前自备坐骑处于坠马恢复锁，需防腐修复至最大耐久 50% 以上后再切回冢王旧骑" };
        if (!::World.Assets.getStash().hasEmptySlot())
            return { OK = false, Reason = "仓库已满，无法退回当前自备坐骑" };
        returnedSelf = this.normalizeToFullScale(curSelf);
        if ("Locked" in returnedSelf) delete returnedSelf.Locked;
        if ("ArmorLocked" in returnedSelf) delete returnedSelf.ArmorLocked;
        data.SelfRec = "";
    }
    data.Mode = "lich";
    data.Rides = true;
    data.BrokenLock = false;
    this.writeData(_coffin, data);
    if (returnedSelf != null)
        M.storeRecord(returnedSelf, false);
    return { OK = true, Reason = "", ReturnedMount = returnedSelf };
};

C.setRiding <- function( _coffin, _rides )
{
    _coffin = unwrap(_coffin);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能切换步战与骑乘" };
    if (!this.isMountableCoffinItem(_coffin))
        return { OK = false, Reason = "不是有效的棺椁" };
    local data = this.readData(_coffin);
    local active = this.getActiveRecord(data);
    if (active == null)
        return { OK = false, Reason = "该棺椁当前没有激活的坐骑" };
    if (_rides)
    {
        if (active.Wreck || active.Dur <= 0)
            return { OK = false, Reason = "坐骑当前受损归零，需先防腐修复至 50% 以上" };
        if (data.BrokenLock)
        {
            if (active.Dur * 2 < active.DurMax)
                return { OK = false, Reason = "坐骑处于坠马恢复锁，需防腐修复至最大耐久 50% 以上才能恢复骑乘" };
            data.BrokenLock = false;
        }
        // Re-check weight for weight-limited families.
        local fam = M.Families[M.Mounts[active.Mount].Family];
        if (M.getEffectiveMountProps(active.Mount).LimitWeight)
        {
            local wInfo = this.getCoffinWeight(_coffin);
            if (wInfo.Unknown || wInfo.Weight > M.WeightLimit)
                return { OK = false, Reason = "甲重超限（上限 " + M.WeightLimit + "），无法恢复骑乘" + fam.Name };
        }
    }
    data.Rides = _rides == true;
    this.writeData(_coffin, data);
    return { OK = true, Reason = "" };
};

local resolveTargetSlotKey = function( _data, _targetSlot )
{
    if (_targetSlot == "lich") return "LichRec";
    if (_targetSlot == "native") return "NativeRec";
    if (_targetSlot == "self") return "SelfRec";
    if (_data.Mode == "lich") return "LichRec";
    if (_data.Mode == "native") return "NativeRec";
    if (_data.Mode == "self") return "SelfRec";
    return null;
};

C.equipArmor <- function( _coffin, _armorItem, _targetSlot = "active" )
{
    _coffin = unwrap(_coffin);
    _armorItem = unwrap(_armorItem);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能更换鞍甲", ReturnedArmor = null, ParkedNativeArmor = null };
    if (!this.isMountableCoffinItem(_coffin) || _armorItem == null)
        return { OK = false, Reason = "未选中有效的棺椁或鞍甲", ReturnedArmor = null, ParkedNativeArmor = null };
    local stash = ::World.Assets.getStash();
    if (stash.getItems().find(_armorItem) == null)
        return { OK = false, Reason = "该鞍甲已不在仓库中", ReturnedArmor = null, ParkedNativeArmor = null };
    local armorRec = null;
    try { armorRec = _armorItem.getRecord(); } catch (e) { armorRec = null; }
    if (armorRec == null)
        return { OK = false, Reason = "鞍甲记录无效", ReturnedArmor = null, ParkedNativeArmor = null };

    local data = this.readData(_coffin);
    local key = resolveTargetSlotKey(data, _targetSlot);
    if (key == null || data[key] == "")
        return { OK = false, Reason = "该棺椁当前没有可装配鞍甲的坐骑", ReturnedArmor = null, ParkedNativeArmor = null };
    local rec = M.unpack(data[key]);
    local reason = M.checkArmor(rec.Mount, armorRec.Armor);
    if (reason != null)
        return { OK = false, Reason = reason, ReturnedArmor = null, ParkedNativeArmor = null };

    local wasLockedArmor = ("ArmorLocked" in rec) && rec.ArmorLocked;
    local prevArmor = rec.Armor != "" ? M.takeArmor(rec) : null;
    if (stash.remove(_armorItem) == null)
        return { OK = false, Reason = "无法从仓库取出鞍甲", ReturnedArmor = null, ParkedNativeArmor = null };

    M.putArmor(rec, armorRec);
    rec.ArmorLocked <- false;
    local returnedArmor = null;
    local parkedNative = null;
    if (prevArmor != null)
    {
        if (wasLockedArmor)
        {
            data.NativeArmorRec = M.pack(prevArmor);
            parkedNative = prevArmor;
        }
        else
        {
            M.storeRecord(prevArmor, true);
            returnedArmor = prevArmor;
        }
    }
    data[key] = M.pack(rec);
    this.writeData(_coffin, data);
    return { OK = true, Reason = "", ReturnedArmor = returnedArmor, ParkedNativeArmor = parkedNative };
};

C.unequipArmor <- function( _coffin, _targetSlot = "active" )
{
    _coffin = unwrap(_coffin);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能卸下鞍甲", ReturnedArmor = null, ParkedNativeArmor = null };
    if (!this.isMountableCoffinItem(_coffin))
        return { OK = false, Reason = "不是有效的棺椁", ReturnedArmor = null, ParkedNativeArmor = null };
    local data = this.readData(_coffin);
    local key = resolveTargetSlotKey(data, _targetSlot);
    if (key == null || data[key] == "")
        return { OK = false, Reason = "该棺椁当前没有坐骑", ReturnedArmor = null, ParkedNativeArmor = null };
    local rec = M.unpack(data[key]);
    if (rec == null || rec.Armor == "")
        return { OK = false, Reason = "当前坐骑没有装备鞍甲", ReturnedArmor = null, ParkedNativeArmor = null };

    local wasLockedArmor = ("ArmorLocked" in rec) && rec.ArmorLocked;
    if (!wasLockedArmor && !::World.Assets.getStash().hasEmptySlot())
        return { OK = false, Reason = "仓库已满，无法退回鞍甲", ReturnedArmor = null, ParkedNativeArmor = null };

    local armor = M.takeArmor(rec);
    rec.ArmorLocked <- false;
    local returnedArmor = null, parkedNative = null;
    if (wasLockedArmor)
    {
        data.NativeArmorRec = M.pack(armor);
        parkedNative = armor;
    }
    else
    {
        M.storeRecord(armor, true);
        returnedArmor = armor;
    }
    data[key] = M.pack(rec);
    this.writeData(_coffin, data);
    return { OK = true, Reason = "", ReturnedArmor = returnedArmor, ParkedNativeArmor = parkedNative };
};

C.restoreNativeArmor <- function( _coffin )
{
    _coffin = unwrap(_coffin);
    if (isInCombat())
        return { OK = false, Reason = "战斗中不能恢复随附甲", ReturnedArmor = null };
    if (!this.isMountableCoffinItem(_coffin))
        return { OK = false, Reason = "不是有效的棺椁", ReturnedArmor = null };
    local data = this.readData(_coffin);
    if (data.NativeRec == "" || data.NativeArmorRec == "")
        return { OK = false, Reason = "该棺椁没有寄存的收服随附甲", ReturnedArmor = null };
    local rec = M.unpack(data.NativeRec);
    local nativeArmor = M.unpackArmor(data.NativeArmorRec);
    if (rec == null || nativeArmor == null)
        return { OK = false, Reason = "随附甲数据损坏", ReturnedArmor = null };
    if (rec.Armor != "" && !("ArmorLocked" in rec && rec.ArmorLocked) && !::World.Assets.getStash().hasEmptySlot())
        return { OK = false, Reason = "仓库已满，无法退回当前自备鞍甲", ReturnedArmor = null };

    local returnedArmor = null;
    if (rec.Armor != "")
        returnedArmor = M.takeArmor(rec);
    M.putArmor(rec, nativeArmor);
    rec.ArmorLocked <- true;
    data.NativeRec = M.pack(rec);
    data.NativeArmorRec = "";
    this.writeData(_coffin, data);
    if (returnedArmor != null)
        M.storeRecord(returnedArmor, true);
    return { OK = true, Reason = "", ReturnedArmor = returnedArmor };
};

// ───────────────────────── Combat Deployment, Scaling & Writeback (§4.7, §4.9) ─────────────────────────
local applyCoffinScaleToState = function( _state )
{
    if (_state == null || !("CoffinScale" in _state) || _state.CoffinScale <= 0.0 || _state.CoffinScale >= 1.0)
        return;
    local sMax = "DeployedScaledMax" in _state ? _state.DeployedScaledMax.tointeger() : C.scaledDurMax(_state.Record.Mount,_state.Record);
    if (_state.Record.DurMax == sMax)
        return;
    local sDur = "DeployedScaledDur" in _state ? _state.DeployedScaledDur.tointeger() : M.rescale(_state.Record.Dur, _state.Record.DurMax, sMax).tointeger();
    _state.Record.DurMax = sMax;
    _state.Record.Dur = ::Math.max(0, ::Math.min(sMax, sDur)).tointeger();
};

// Override M.attach's refreshDurabilityMax cleanly right inside rider.attached (single ×0.60 scaling!).
M.on("rider.attached", function( _context )
{
    if (_context != null && "State" in _context && _context.State != null && "IsCoffinPet" in _context.State && _context.State.IsCoffinPet)
        applyCoffinScaleToState(_context.State);
});

// Immediately persist coffin mount durability and BrokenLock on mid-battle dismount (destroyed or pulled).
M.on("rider.dismounted", function( _context )
{
    if (_context != null && "State" in _context && _context.State != null && "IsCoffinPet" in _context.State && _context.State.IsCoffinPet && "Actor" in _context)
        C.syncBackFromEntity(_context.Actor, "dismount");
});

mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        __original();
        local state = this.getRide();
        if (state != null && "IsCoffinPet" in state && state.IsCoffinPet)
            applyCoffinScaleToState(state);
    };
});

C.attachCoffinMount <- function( _entity, _petItem )
{
    _entity = unwrap(_entity);
    _petItem = unwrap(_petItem);
    if (_entity == null || _petItem == null || !this.isMountableCoffinItem(_petItem))
        return null;

    // Propagate regular mummy origin flag onto spawned entity.
    local orig = this.getCoffinOrigin(_petItem);
    if (orig != "")
    {
        try { _entity.getFlags().set("PaleMummyOrigin", orig); } catch (e) {}
    }

    // Guard revival reuses pet scaling. Keep the assigned saddle for normal deployments.
    if (_petItem.m.BGP_GuardDown) return null;
    local data = this.readData(_petItem);
    local rec = this.getActiveRecord(data);
    if (rec == null || !data.Rides || data.BrokenLock || rec.Wreck || rec.Dur <= 0 || !M.isKnown(rec))
        return null;

    // Pre-combat real-equipment weight re-verification (§3.6 / §4.9: overweight fights on foot).
    local fam = M.Families[M.Mounts[rec.Mount].Family];
    if (M.getEffectiveMountProps(rec.Mount).LimitWeight && M.getWeight(_entity) > M.WeightLimit)
    {
        M.log(_entity, "的护甲过重（" + M.getWeight(_entity) + " / " + M.WeightLimit + "），本场改以步战出阵");
        return null;
    }

    local coffinKey = this.getCoffinKey(_petItem);
    local bs = coffinKey in this.BattleStates ? this.BattleStates[coffinKey] : null;
    // Leash + re-unleash in the same battle: if already dismounted/destroyed, stay on foot; never heal or reset cooldowns.
    if (bs != null && (bs.Dismounted || bs.Destroyed || bs.Dur <= 0))
        return null;

    local full = this.normalizeToFullScale(rec);
    local scaled = this.getScaledDurability(full);
    local battleRec = M.cloneRecord(full);
    local startDur = bs != null ? ::Math.min(scaled.DurMax, bs.Dur.tointeger()) : scaled.Dur;
    if (bs != null)
        battleRec.ArmorVal = ::Math.max(0, bs.ArmorVal.tointeger());
    battleRec.DurMax = scaled.DurMax;
    battleRec.Dur = startDur;

    local opts = {
        IsCoffinPet = true,
        CoffinScale = this.Scale,
        CoffinKey = coffinKey,
        CoffinItemRef = ::MSU.asWeakTableRef(_petItem),
        DeployedRawDur = full.Dur.tointeger(),
        DeployedRawMax = full.DurMax.tointeger(),
        DeployedScaledDur = startDur,
        DeployedScaledMax = scaled.DurMax
    };
    local state = M.attach(_entity, battleRec, opts);
    if (state != null)
    {
        if (bs != null)
        {
            state.ChargeRound = bs.ChargeRound;
            state.WheelUntil = bs.WheelUntil;
        }
        if (coffinKey != "")
        {
            this.BattleStates[coffinKey] <- {
                Dur = state.Record.Dur.tointeger(),
                ArmorVal = state.Record.ArmorVal.tointeger(),
                Dismounted = false,
                Destroyed = false,
                ChargeRound = state.ChargeRound,
                WheelUntil = state.WheelUntil
            };
        }
        try { _entity.getSkills().update(); } catch (e) {}
    }
    return state;
};

C.syncBackFromEntity <- function( _entity, _reason = "sync" )
{
    _entity = unwrap(_entity);
    if (_entity == null)
        return false;
    local state = M.getState(_entity);
    if (state == null || !("IsCoffinPet" in state) || !state.IsCoffinPet)
        return false;

    local coffinKey = "CoffinKey" in state ? state.CoffinKey : "";
    local item = ("CoffinItemRef" in state) ? unwrap(state.CoffinItemRef) : null;
    if (item == null)
    {
        try { item = unwrap(_entity.m.Item); } catch (e) { item = null; }
    }

    local curDur = ::Math.max(0, state.Record.Dur.tointeger());
    local curArmor = ::Math.max(0, state.Record.ArmorVal.tointeger());
    local dismounted = state.Dismounted || state.Destroyed || curDur <= 0;

    if (coffinKey != "")
    {
        this.BattleStates[coffinKey] <- {
            Dur = curDur,
            ArmorVal = curArmor,
            Dismounted = dismounted || _reason == "death_kept",
            Destroyed = state.Destroyed || curDur <= 0,
            ChargeRound = state.ChargeRound,
            WheelUntil = state.WheelUntil
        };
    }

    if (item == null || !this.isMountableCoffinItem(item))
        return false;
    local data = this.readData(item);
    local slotKey = resolveTargetSlotKey(data, "active");
    if (slotKey == null || data[slotKey] == "")
        return false;
    local rec = M.unpack(data[slotKey]);
    if (rec == null)
        return false;

    // Zero-drift writeback: if battle durability unchanged from deployed value, keep exact stored RawDur!
    local depScaled = "DeployedScaledDur" in state ? state.DeployedScaledDur.tointeger() : -1;
    local depScaledMax = "DeployedScaledMax" in state ? state.DeployedScaledMax.tointeger() : this.scaledDurMax(rec.Mount,rec);
    local depRawMax = "DeployedRawMax" in state ? state.DeployedRawMax.tointeger() : rec.DurMax.tointeger();
    if (curDur <= 0)
    {
        rec.Dur = 0;
        data.BrokenLock = true;
    }
    else if (curDur == depScaled && ("DeployedRawDur" in state))
    {
        rec.Dur = state.DeployedRawDur.tointeger();
    }
    else
    {
        rec.Dur = M.rescale(curDur, depScaledMax, depRawMax).tointeger();
    }
    rec.DurMax = depRawMax;
    rec.ArmorVal = curArmor;

    // Pulled dismount at <50% keeps remaining durability and locks re-mounting until repaired to >=50% (§4.7).
    if (state.Dismounted && rec.Dur * 2 < rec.DurMax)
        data.BrokenLock = true;

    if (state.Record.UID==rec.UID) M.copyCareer(state.Record,rec);
    data[slotKey] = M.pack(rec);
    this.writeData(item, data);
    return true;
};

// §4.9 permanent coffin loss: locked native/lich mounts & locked native armor vanish without loot;
// player-supplied armor on locked mounts is returned ONCE; self-owned mount settles ONCE via §5.5 at gatherLoot.
C.onCoffinPermanentlyLost <- function( _petItem, _entity = null )
{
    _petItem = unwrap(_petItem);
    _entity = unwrap(_entity);
    local out = { Settled = false, SelfMountQueued = false, ReturnedArmor = null };
    if (_petItem == null || !this.isMountableCoffinItem(_petItem))
        return out;

    // Capture pre-sync battle deployment status before syncBackFromEntity updates BrokenLock.
    local coffinKey = this.getCoffinKey(_petItem);
    local preData = this.readData(_petItem);
    local preState = _entity != null ? M.getState(_entity) : null;
    local deployedThisBattle = (coffinKey != "" && coffinKey in this.BattleStates)
        || (preState != null && ("IsCoffinPet" in preState) && preState.IsCoffinPet);
    local mountedAtDeath = preState != null && preState.Riding && !preState.Dismounted && !preState.Destroyed;

    if (_entity != null)
        this.syncBackFromEntity(_entity, "death_lost");

    local data = this.readData(_petItem);
    if (data.LostSettled)
        return out;
    data.LostSettled = true;

    local wasSelfInBattle = (preData.Mode == "self") && deployedThisBattle;

    // 1. Return any player-supplied (non-locked) armor mounted on Lich Steed or Native Mount ONCE.
    foreach (lockedKey in ["LichRec", "NativeRec"])
    {
        if (data[lockedKey] == "")
            continue;
        local lRec = M.unpack(data[lockedKey]);
        if (lRec != null && lRec.Armor != "" && !("ArmorLocked" in lRec && lRec.ArmorLocked))
        {
            local armor = M.takeArmor(lRec);
            if (armor != null)
            {
                M.storeRecord(armor, true);
                out.ReturnedArmor = armor;
            }
        }
        data[lockedKey] = "";
    }
    // Locked native armor parked in coffin vanishes with the coffin.
    data.NativeArmorRec = "";

    // 2. Self-owned mount settles ONCE via §5.5 (victory vs defeat resolved at gatherLoot, or immediately if outside combat).
    if (data.SelfRec != "")
    {
        local selfRec = this.normalizeToFullScale(M.unpack(data.SelfRec));
        data.SelfRec = "";
        if (selfRec != null && M.isKnown(selfRec))
        {
            if ("Locked" in selfRec) delete selfRec.Locked;
            if ("ArmorLocked" in selfRec) delete selfRec.ArmorLocked;
            if (isInCombat() && M.Battle != null && !M.Battle.IsSettled)
            {
                if (!(selfRec.UID in this.PendingLoss) && !(selfRec.UID in M.Battle.Settled))
                {
                    this.PendingLoss[selfRec.UID] <- { Record = selfRec, InBattle = wasSelfInBattle, MountedAtDeath = mountedAtDeath };
                    out.SelfMountQueued = true;
                }
            }
            else
            {
                M.storeRecord(selfRec, false);
                out.SelfMountQueued = true;
            }
        }
    }

    data.Mode = "none";
    data.Rides = false;
    data.BrokenLock = false;
    this.writeData(_petItem, data);
    out.Settled = true;
    return out;
};

C.settlePendingLosses <- function( _victory )
{
    if (this.PendingLoss.len() == 0)
        return;
    foreach (uid, item in this.PendingLoss)
    {
        if (M.Battle != null && uid in M.Battle.Settled)
            continue;
        local entry = {
            UID = uid, Side = "ours", Record = item.Record, State = null, OwnerID = 0,
            Champion = false, RiderDead = true,
            MountedAtDeath = ("MountedAtDeath" in item ? item.MountedAtDeath : item.InBattle),
            InBattle = item.InBattle
        };
        local outcome = M.decideOutcome(entry, _victory, false);
        M.emit("settle.before", { Entry = entry, Victory = _victory, Owner = null, Outcome = outcome });
        if (M.Battle != null)
            M.Battle.Settled[uid] <- outcome.Result;
        M.applyOutcome(entry, outcome, null, function( _x ) {});
        M.emit("settle.outcome", { Entry = entry, Victory = _victory, Owner = null, Outcome = outcome });
    }
    this.PendingLoss = {};
};

// Capture native enemy mount during tame / bind (read-only copy; never suppresses loot before capture succeeds!).
C.captureNativeMount <- function( _petItem, _sourceEntity )
{
    _petItem = unwrap(_petItem);
    _sourceEntity = unwrap(_sourceEntity);
    if (_petItem == null || _sourceEntity == null || !this.isMountableCoffinItem(_petItem))
        return false;
    if (this.hasNativeMount(_petItem))
        return true;
    local state = M.getState(_sourceEntity);
    if (state == null || !state.Riding || state.Temporary || state.Rider == "spectral")
        return false;
    try { local f = _sourceEntity.getFlags(); if (f.has("PaleTempMount") || f.has("PaleTempMounted")) return false; } catch (e) {}
    if (state.Record == null || state.Record.Dur <= 0 || !M.isKnown(state.Record))
        return false;
    return this.setNativeMount(_petItem, M.cloneRecord(state.Record), false);
};

// Align Lance vs 1H backup weapon on coffin pet unleash:
// - Mounted: move an intact Bag Lance into Mainhand if Mainhand is a 1H non-lance weapon (e.g. Champion 1H Named Weapon kept as backup).
// - On foot (Rides=false or BrokenLock): move an intact Bag 1H backup weapon into Mainhand so foot Lich King does not burn 4 AP on Turn 1.
C.syncCoffinLanceLoadout <- function( _entity, _mounted )
{
    _entity = unwrap(_entity);
    if (_entity == null)
        return false;
    local items = _entity.getItems();
    if (items == null)
        return false;
    local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
    local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
    if (main == null || main == -1 || bag == null || bag.len() == 0)
        return false;

    local swapTarget = null;
    if (_mounted)
    {
        if (M.isLance(main) || !main.isItemType(::Const.Items.ItemType.MeleeWeapon) || main.isItemType(::Const.Items.ItemType.TwoHanded))
            return false;
        foreach (it in bag)
        {
            if (it != null && it != -1 && M.isLance(it) && it.getCondition() > 0)
            {
                swapTarget = it;
                break;
            }
        }
    }
    else
    {
        if (!M.isLance(main))
            return false;
        local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
        local hasShield = off != null && off != -1 && off.isItemType(::Const.Items.ItemType.Shield);
        foreach (it in bag)
        {
            if (it != null && it != -1 && it.isItemType(::Const.Items.ItemType.MeleeWeapon) && !M.isLance(it) && it.getCondition() > 0)
            {
                if (hasShield && it.isItemType(::Const.Items.ItemType.TwoHanded))
                    continue;
                swapTarget = it;
                break;
            }
        }
    }
    if (swapTarget == null)
        return false;

    local cond = swapTarget.getCondition();
    items.unequip(main);
    items.removeFromBag(swapTarget);
    items.equip(swapTarget);
    swapTarget.setCondition(cond);
    if (items.hasEmptySlot(::Const.ItemSlot.Bag))
        items.addToBag(main);
    M.refreshMountFatigue(_entity);
    try { _entity.getSkills().update(); } catch (e) {}
    return true;
};

// ───────────────────────── Hooks: Pet Capture, Unleash, Leash, Death, Battle Settlement ─────────────────────────
if ("BGP" in ::getroottable() && ::BGP != null && "NecroPet" in ::BGP && ::BGP.NecroPet != null)
{
    if ("fillFromEntity" in ::BGP.NecroPet)
    {
        local origFillCoffin = ::BGP.NecroPet.fillFromEntity;
        ::BGP.NecroPet.fillFromEntity = function( _item, _e )
        {
            origFillCoffin.call(this, _item, _e);
            try { C.captureNativeMount(_item, _e); }
            catch (e) { ::logError("[亡灵主宰·骑兵] 收服原骑资料复制失败：" + e); }
        };
    }

    // Runs AFTER hooks.nut's applyScaling so non-main pets, goblin/orc pets, and non-Pale campaigns all mount cleanly.
    if ("applyScaling" in ::BGP.NecroPet)
    {
        local origScaleCoffin = ::BGP.NecroPet.applyScaling;
        ::BGP.NecroPet.applyScaling = function( _entity )
        {
            origScaleCoffin.call(this, _entity);
            try
            {
                local item = unwrap(_entity.m.Item);
                if (item != null && C.isMountableCoffinItem(item))
                {
                    local mounted = C.attachCoffinMount(_entity, item) != null;
                    C.syncCoffinLanceLoadout(_entity, mounted);
                }
            }
            catch (e) { ::logError("[亡灵主宰·骑兵] 棺椁宠物挂载坐骑失败：" + e); }
        };
    }

    // Runs BEFORE releaseItem nulls _e.m.Item and BEFORE chain_ops.nut swaps in twin.
    if ("releaseItem" in ::BGP.NecroPet)
    {
        local origReleaseCoffin = ::BGP.NecroPet.releaseItem;
        ::BGP.NecroPet.releaseItem = function( _e )
        {
            local item = null;
            local kept = false;
            try
            {
                item = unwrap(_e.m.Item);
                if (item != null && C.isMountableCoffinItem(item))
                {
                    try { kept = ::BGP.Champion.shouldKeepPet(_e); } catch (e2) { kept = false; }
                    if (kept)
                        C.syncBackFromEntity(_e, "death_kept");
                    else
                        C.onCoffinPermanentlyLost(item, _e);
                }
            }
            catch (e) { ::logError("[亡灵主宰·骑兵] 棺椁宠物阵亡坐骑结算失败：" + e); }
            return origReleaseCoffin.call(this, _e);
        };
    }
}

// Sync back mount state when a pet is leashed mid-combat.
if (::Hooks.hasMod("mod_AC"))
{
    mod.hook("scripts/companions/onequip/companions_leash", function(q)
    {
        q.onUse = @(__original) function( _user, _targetTile )
        {
            try
            {
                local entity = _targetTile != null ? _targetTile.getEntity() : null;
                if (entity != null)
                    C.syncBackFromEntity(entity, "leash");
            }
            catch (e) { ::logError("[亡灵主宰·骑兵] 收回宠物同步坐骑失败：" + e); }
            return __original(_user, _targetTile);
        };
    });

    // Sync back surviving deployed pets when combat finishes (before setEntity(null)).
    mod.rawHookTree("scripts/items/accessory/accessory", function(p)
    {
        if (!p.rawin("onCombatFinished") || !p.rawin("serializeCompanionName") || p.rawin("PaleCoffinFinHooked"))
            return;
        p.PaleCoffinFinHooked <- true;
        local origFin = p.onCombatFinished;
        p.onCombatFinished <- function()
        {
            try
            {
                local ent = null;
                try { ent = this.m.Entity; } catch (e0) { ent = null; }
                if (ent != null && C.isMountableCoffinItem(this))
                    C.syncBackFromEntity(ent, "combat_end");
            }
            catch (e) { ::logError("[亡灵主宰·骑兵] 战后同步棺椁坐骑失败：" + e); }
            return origFin.call(this);
        };
    });
}

// Prevent duplicate enemy loot drop for mounts captured into coffins (§4.7).
M.on("settle.before", function( _context )
{
    if (_context != null && "Entry" in _context && _context.Entry != null && _context.Entry.UID in C.CapturedUIDs)
    {
        _context.Outcome.Result = "none";
        _context.Outcome.DropArmor = false;
    }
});

mod.hook("scripts/states/tactical_state", function(q)
{
    q.onInit = @(__original) function()
    {
        C.BattleStates = {};
        C.PendingLoss = {};
        C.CapturedUIDs = {};
        return __original();
    };

    q.gatherLoot = @(__original) function()
    {
        __original();
        if (this.isScenarioMode() || !("Assets" in ::World) || ::World.Assets == null)
            return;
        local result = ::Tactical.Entities.getCombatResult();
        local victory = result == ::Const.Tactical.CombatResult.EnemyDestroyed || result == ::Const.Tactical.CombatResult.EnemyRetreated;
        if (victory && !("FH" in S && "inContest" in S.FH && S.FH.inContest())) C.creditMountVictories();
        try { C.settlePendingLosses(victory); }
        catch (e) { ::logError("[亡灵主宰·骑兵] 棺椁自备坐骑战后结算失败：" + e); }
    };
});

mod.hook("scripts/states/world_state", function(q)
{
    q.onCombatFinished = @(__original) function()
    {
        C.BattleStates = {};
        C.PendingLoss = {};
        C.CapturedUIDs = {};
        return __original();
    };
});

// ───────────────────────── Unified Daily Undead Embalming (§4.5) ─────────────────────────
// Shared candidate queue and ratio function for permanent undead brothers + ALL undead mounts + attached bone-repair armor.
// Note: Embalmer follower Lv 3 == Rank 2 in the 6-level/3-rank retinue curve (company.nut:172, followers.nut:95, context.md:205).
C.creditMountVictories <- function()
{
    if (M.Battle==null || "CoffinWins" in M.Battle || this.BattleStates.len()==0) return;
    M.Battle.CoffinWins <- true;
    foreach (item in this.collectCoffinItems())
    {
        local key=this.getCoffinKey(item);
        if (!(key in this.BattleStates)) continue;
        local deploy=this.BattleStates[key];
        if (deploy.Dismounted || deploy.Destroyed || deploy.Dur<=0) continue;
        local data=this.readData(item), slot=resolveTargetSlotKey(data,"active");
        if (slot==null || data[slot]=="") continue;
        local rec=M.unpack(data[slot]);
        if (!M.isKnown(rec) || !(rec.UID in M.Battle.Ledger)) continue;
        local entry=M.Battle.Ledger[rec.UID], st=entry.State;
        if (st==null || !("IsCoffinPet" in st) || !st.IsCoffinPet || st.CoffinKey!=key || entry.RiderDead ||
            st.Destroyed || st.Dismounted || st.Record.Dur<=0 || rec.Dur<=0 || rec.Wreck) continue;
        M.copyCareer(st.Record,rec);
        if (M.Traits.win(rec))
        {
            M.Traits.logVeteran(item.getName(),rec);
            local scaled=this.scaledDurMax(rec.Mount,rec);
            st.Record.Dur=M.rescale(st.Record.Dur,st.Record.DurMax,scaled).tointeger();
            st.Record.DurMax=scaled;
            st.Record.Traits=rec.Traits;
            st.DeployedRawDur=M.rescale(st.DeployedRawDur,st.DeployedRawMax,rec.DurMax).tointeger();
            st.DeployedRawMax=rec.DurMax;
            st.DeployedScaledDur=M.rescale(st.DeployedScaledDur,st.DeployedScaledMax,scaled).tointeger();
            st.DeployedScaledMax=scaled;
        }
        M.copyCareer(rec,st.Record);
        st.Record.Victories=rec.Victories;
        data[slot]=M.pack(rec);
        this.writeData(item,data);
    }
};

C.getUndeadRepairRatio <- function()
{
    local baseRatio = ("ambitionDone" in S && S.ambitionDone("ranks_of_dead")) ? 0.35 : 0.30;
    local embBonus = (("followerLevel" in S && S.followerLevel("embalmer") >= 3)
        || ("followerRank" in S && S.followerRank("embalmer") >= 2)) ? 0.10 : 0.0;
    return baseRatio + embBonus;
};

C.repairAllUndead <- function( _free = false, _today = null )
{
    local summary = { BrothersHealed = 0, MountsHealed = 0, ArmorsHealed = 0, CorpsesSpent = 0, QueueLen = 0 };
    if (!isPaleActive())
        return summary;

    local day = _today == null ? currentDay() : _today;
    local ratio = this.getUndeadRepairRatio();
    local queue = [], discounts = M.careDiscounts(_free);
    local cared = M.Pets.getCareTodaySet(day);
    local seenUID = {};

    // 1. Injured permanent undead brothers (Priority = 0, TieOrder = 0 — beats mounts on equal ratio).
    if ("undead" in S)
    {
        foreach (bro in S.undead())
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive())
                continue;
            local curHP = bro.getHitpoints();
            local maxHP = bro.getHitpointsMax();
            if (maxHP > 0 && curHP < maxHP)
            {
                queue.push({
                    Kind = "bro",
                    Priority = 0,
                    TieOrder = 0,
                    Ratio = curHP * 1.0 / maxHP,
                    Bro = bro
                });
            }
        }
    }

    // Helper to enqueue one undead mount record (deduplicated strictly by UID across roster, stash, and coffins).
    local considerMount = function( _rec, _allowFromZero, _saveFn )
    {
        if (_rec == null || !M.isKnown(_rec) || _rec.Wreck)
            return;
        if (!M.Mounts[_rec.Mount].Undead)
            return;
        if (!_allowFromZero && _rec.Dur <= 0)
            return;
        if (_rec.UID in seenUID)
            return;
        seenUID[_rec.UID] <- true;

        local petCared = ("PetUID" in _rec && _rec.PetUID != "" && (_rec.PetUID in cared));
        local mountNeeds = _rec.Dur < _rec.DurMax && _rec.CareDay != day && !(_rec.UID in cared) && !petCared;
        local armorMax = 0;
        local armorNeeds = false;
        if (M.Pets.isBoneRepairActive(_rec))
        {
            armorMax = M.Armors[_rec.Armor].Armor.tointeger();
            local aUID = _rec.ArmorUID != "" ? _rec.ArmorUID : (_rec.UID + ":armor");
            armorNeeds = _rec.ArmorVal < armorMax && _rec.ArmorCareDay != day && !(aUID in cared);
        }
        if (!mountNeeds && !armorNeeds)
            return;

        // Priority 0: durability damaged (with or without armor damage); Priority 1: armor-only damaged.
        local prio = mountNeeds ? 0 : 1;
        local pct = mountNeeds
            ? (_rec.DurMax > 0 ? (_rec.Dur * 1.0 / _rec.DurMax) : 1.0)
            : (armorMax > 0 ? (_rec.ArmorVal * 1.0 / armorMax) : 1.0);

        queue.push({
            Kind = "mount",
            Priority = prio,
            TieOrder = 1,
            Ratio = pct,
            Record = _rec,
            MountNeeds = mountNeeds,
            ArmorNeeds = armorNeeds,
            ArmorMax = armorMax,
            SaveFn = _saveFn
        });
    };

    // 2. Roster bound undead mounts (riding or foot, including saddled undead pets).
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local rec = M.getBoundRecord(bro);
            if (rec == null)
                continue;
            local targetBro = bro;
            considerMount(rec, false, function( _updated )
            {
                M.updateBoundRecord(targetBro, _updated);
            });
        }
    }
    catch (e) {}

    // 3. Stash undead mount items (including saddled undead pets in stash).
    try
    {
        foreach (it in ::World.Assets.getStash().getItems())
        {
            if (it == null || it.getID() != M.MountItemID)
                continue;
            local rec = it.getRecord();
            if (rec == null)
                continue;
            local targetItem = it;
            considerMount(rec, false, function( _updated )
            {
                targetItem.setRecord(_updated);
            });
        }
    }
    catch (e) {}

    // 4. All coffin undead mounts (active AND parked SelfRec / NativeRec / LichRec; may repair from 0 per §4.5/§4.7).
    try
    {
        foreach (item in this.collectCoffinItems(true))
        {
            local coffinItem = item;
            local data = this.readData(coffinItem);
            foreach (slotKey in ["SelfRec", "NativeRec", "LichRec"])
            {
                if (data[slotKey] == "")
                    continue;
                local rec = M.unpack(data[slotKey]);
                if (rec == null)
                    continue;
                local targetSlotKey = slotKey;
                considerMount(rec, true, function( _updated )
                {
                    local latest = C.readData(coffinItem);
                    latest[targetSlotKey] = M.pack(_updated);
                    if (latest.BrokenLock && targetSlotKey == resolveTargetSlotKey(latest, "active") && _updated.Dur * 2 >= _updated.DurMax)
                        latest.BrokenLock = false;
                    C.writeData(coffinItem, latest);
                });
            }
        }
    }
    catch (e) {}

    summary.QueueLen = queue.len();
    queue.sort(function( a, b )
    {
        if (a.Priority != b.Priority) return a.Priority <=> b.Priority;
        if (a.Ratio != b.Ratio) return a.Ratio <=> b.Ratio;
        return a.TieOrder <=> b.TieOrder;
    });

    local emb6 = S.isActive() && S.followerLevel("embalmer") >= 6;
    foreach (cand in queue)
    {
        if (!_free && !M.payForDailyCare(summary, discounts[cand.Kind]))
            break;

        if (cand.Kind == "bro")
        {
            local bro = cand.Bro;
            local bonus = bro.getSkills().hasSkill("trait.pale_embalmed") ? 0.06 : 0.0;
            bro.setHitpoints(::Math.minf(bro.getHitpointsMax(), bro.getHitpoints() + bro.getHitpointsMax() * (ratio + bonus)));
            ++summary.BrothersHealed;
        }
        else
        {
            local rec = cand.Record;
            if (cand.MountNeeds)
            {
                local gain = ::Math.max(1, M.floor(rec.DurMax * M.Traits.healRatio(rec,ratio)).tointeger());
                rec.Dur = ::Math.min(rec.DurMax, rec.Dur + gain).tointeger();
                rec.CareDay = day;
                M.Pets.markCaredToday(rec.UID, day);
                if ("PetUID" in rec && rec.PetUID != "")
                    M.Pets.markCaredToday(rec.PetUID, day);
                if (M.Pets.isPetMountRecord(rec))
                    M.Pets.syncPetMountWounds(rec);
                ++summary.MountsHealed;
            }
            if (cand.ArmorNeeds)
            {
                // Embalmer Lv 6 adds +25% saddle armor repair alongside undead mount daily maintenance.
                local aRatio = ratio + (emb6 ? 0.25 : 0.0);
                local aGain = ::Math.max(1, M.floor(cand.ArmorMax * aRatio).tointeger());
                rec.ArmorVal = ::Math.min(cand.ArmorMax, rec.ArmorVal + aGain).tointeger();
                rec.ArmorCareDay = day;
                local aUID = rec.ArmorUID != "" ? rec.ArmorUID : (rec.UID + ":armor");
                M.Pets.markCaredToday(aUID, day);
                ++summary.ArmorsHealed;
            }
            else if (emb6 && cand.MountNeeds && rec.Armor != "" && rec.Armor in M.Armors)
            {
                // Piggyback +25% saddle armor repair onto non-bone barding worn by an undead mount during daily repair.
                local aMax = M.Armors[rec.Armor].Armor.tointeger();
                local aUID = rec.ArmorUID != "" ? rec.ArmorUID : (rec.UID + ":armor");
                if (aMax > 0 && rec.ArmorVal < aMax && rec.ArmorCareDay != day && !(aUID in cared))
                {
                    local aGain = ::Math.max(1, M.floor(aMax * 0.25).tointeger());
                    rec.ArmorVal = ::Math.min(aMax, rec.ArmorVal + aGain).tointeger();
                    rec.ArmorCareDay = day;
                    M.Pets.markCaredToday(aUID, day);
                    ++summary.ArmorsHealed;
                }
            }
            cand.SaveFn(rec);
        }
    }

    // Piggyback bone-repair weapons (e.g. Nether-Iron Lance) carried by undead / soulbound brothers on daily preservation.
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive())
                continue;
            local isU = ("isUndeadBrother" in S && S.isUndeadBrother(bro)) || M.getRiderKind(bro) == "undead";
            if (!isU)
                continue;
            local items = bro.getItems();
            if (items == null)
                continue;
            foreach (it in items.getAllItems())
            {
                if (it == null || it == -1)
                    continue;
                local boneWep = false;
                try { boneWep = it.m.IsPaleBoneRepairWeapon == true; } catch (eBW) { boneWep = false; }
                if (!boneWep)
                    continue;
                local cMax = it.getConditionMax();
                local cCur = it.getCondition();
                if (cMax > 0 && cCur < cMax)
                {
                    local wGain = ::Math.max(1, M.floor(cMax * ratio).tointeger());
                    it.setCondition(::Math.minf(cMax, cCur + wGain));
                }
            }
        }
    }
    catch (eBWAll) {}

    // Also expire 3-day carrion records cleanly during Pale Sovereign daily rollover.
    try { M.expireCarrion(); } catch (e) { ::logError("[亡灵主宰·骑兵] 每日待收殓过期清理失败：" + e); }
    return summary;
};

// Replace company.nut::repairUndead with unified brothers + mounts + bone-repair armor queue.
if ("repairUndead" in S)
{
    S.repairUndead = function( _free = false )
    {
        return C.repairAllUndead(_free);
    };
}
