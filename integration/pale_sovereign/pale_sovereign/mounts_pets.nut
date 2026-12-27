// Pale Sovereign Cavalry System (§4.8, §4.5 living care, §4.6 tool repair, §3.6 weight guard):
// Pet saddling / unsaddling, lossless wound-durability mapping, light-mount weight > 30 enforcement,
// mummy origin preservation, and universal all-campaign world maintenance.
// IMPORTANT: Must remain open to ALL campaigns — never wrap global logic in ::PaleSovereign.isActive().
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

local P = {
    MetaTag = "\npale_mmeta=",
    LivingCareDayFlag = "PaleMount.LastLivingDay",
    CareLedgerFlag = "PaleMount.CareToday",
    SaddleFees = {
        Living = {
            [1] = { Money = 50, Reserve = 0, Jade = 0 },
            [2] = { Money = 200, Reserve = 0, Jade = 0 },
            [3] = { Money = 600, Reserve = 0, Jade = 0 }
        },
        Undead = {
            [1] = { Money = 350, Reserve = 2, Jade = 0 },
            [2] = { Money = 750, Reserve = 3, Jade = 0 },
            [3] = { Money = 1200, Reserve = 6, Jade = 0 },
            [4] = { Money = 2000, Reserve = 12, Jade = 1 }
        }
    },
    SaddleStepUpLevel = 7,
    // §4.8 complete 14-row mapping (16 TypeList keys including Dreadwolf & both Hollenhund variants).
    // Champion or Level >= 7 upgrades by at most +1 tier (non-stacking).
    SaddleRules = {
        Warwolf                  = { Base = "dire_mount_wolf",       Upgraded = "tamed_direwolf",        Undead = false, Label = "战狼" },
        Direwolf                 = { Base = "tamed_direwolf",        Upgraded = "frenzied_direwolf",     Undead = false, Label = "恐狼" },
        DirewolfFrenzied         = { Base = "frenzied_direwolf",     Upgraded = "frenzied_direwolf",     Undead = false, Label = "狂暴恐狼" },
        Dreadwolf                = { Base = "frenzied_direwolf",     Upgraded = "frenzied_direwolf",     Undead = false, Label = "恐惧战狼" },
        Hyena                    = { Base = "tamed_hyena",           Upgraded = "frenzied_hyena",        Undead = false, Label = "鬣狗" },
        HyenaFrenzied            = { Base = "frenzied_hyena",        Upgraded = "frenzied_hyena",        Undead = false, Label = "狂暴鬣狗" },
        Spider                   = { Base = "spider",                Upgraded = "venomfang_spider",      Undead = false, Label = "蛛魔" },
        Snake                    = { Base = "serpent_mount",         Upgraded = "serpent_mount",         Undead = false, Label = "大蛇" },
        BGP_wolf                 = { Base = "rotten_wolf",           Upgraded = "undead_direwolf",       Undead = true,  Label = "亡灵狼" },
        BGP_direwolf             = { Base = "undead_direwolf",       Upgraded = "frenzied_hellwolf",     Undead = true,  Label = "亡灵恐狼" },
        BGP_direwolf_high        = { Base = "frenzied_hellwolf",     Upgraded = "hellwolf_king",         Undead = true,  Label = "亡灵恐狼（狂暴）" },
        BGP_bp_direwolf_champion = { Base = "hellwolf_king",         Upgraded = "hellwolf_king",         Undead = true,  Label = "亡灵恐狼冠军" },
        BGP_hyena                = { Base = "rotten_hyena",          Upgraded = "frenzied_rotten_hyena", Undead = true,  Label = "亡灵鬣狗" },
        BGP_hyena_high           = { Base = "frenzied_rotten_hyena", Upgraded = "frenzied_rotten_hyena", Undead = true,  Label = "亡灵鬣狗（狂暴）" },
        BGP_spider               = { Base = "undead_spider",         Upgraded = "undead_spider",         Undead = true,  Label = "亡灵蛛魔" },
        BGP_serpent              = { Base = "necroserpent",          Upgraded = "gilded_necroserpent",   Undead = true,  Label = "亡灵大蛇" },
        Hollenhund               = { Base = "hellhound",             Upgraded = "hellhound",             Undead = true,  Label = "地狱犬" },
        BGP_rf_hollenhund        = { Base = "hellhound",             Upgraded = "hellhound",             Undead = true,  Label = "受缚地狱犬" }
    },
    AttrKeys = ["Hitpoints", "Stamina", "Bravery", "Initiative", "MeleeSkill", "RangedSkill", "MeleeDefense", "RangedDefense"]
};
M.Pets <- P;

// ───────────────────────── Common Safe Helpers ─────────────────────────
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

local currentWorldHours = function()
{
    try
    {
        if (("World" in ::getroottable()) && ::World != null)
        {
            local t = ::World.getTime();
            return t.Days * 24 + t.Hours;
        }
    }
    catch (e) {}
    return 0;
};

local isPaleActive = function()
{
    return "isActive" in S && S.isActive();
};

local metaEscape = function( _text )
{
    local out = "";
    for (local i = 0; i < _text.len(); ++i)
    {
        local c = _text.slice(i, i + 1);
        if (c == "%") out += "%25";
        else if (c == "|") out += "%7C";
        else if (c == "=") out += "%3D";
        else if (c == "\n") out += "%0A";
        else if (c == "\r") out += "%0D";
        else out += c;
    }
    return out;
};

local metaUnescape = function( _text )
{
    local out = "";
    for (local i = 0; i < _text.len(); ++i)
    {
        local c = _text.slice(i, i + 1);
        if (c == "%" && i + 3 <= _text.len())
        {
            local code = _text.slice(i + 1, i + 3);
            if (code == "25") out += "%";
            else if (code == "7C") out += "|";
            else if (code == "3D") out += "=";
            else if (code == "0A") out += "\n";
            else if (code == "0D") out += "\r";
            else out += "%" + code;
            i += 2;
        }
        else out += c;
    }
    return out;
};

// ───────────────────────── AC / NecroPet Guards ─────────────────────────
P.hasAC <- function()
{
    if (!("Const" in ::getroottable()) || ::Const == null || !("Companions" in ::Const) || ::Const.Companions == null)
        return false;
    return ("TypeList" in ::Const.Companions) && ("Library" in ::Const.Companions) && ::Const.Companions.Library.len() > 0;
};

P.hasNecroPet <- function()
{
    if (!this.hasAC())
        return false;
    return ("BGP" in ::getroottable()) && ::BGP != null && ("HasAC" in ::BGP) && ::BGP.HasAC
        && ("NecroPet" in ::BGP) && ::BGP.NecroPet != null && ("TypeDefs" in ::BGP.NecroPet);
};

P.isCompanionItem <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null || !this.hasAC())
        return false;
    try
    {
        local setFn = _item.setType;
        local t = _item.getType();
        return setFn != null && t != null && typeof t == "integer" && t >= 0 && t < ::Const.Companions.Library.len();
    }
    catch (e) { return false; }
};

P.isUndeadPetItem <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null || !this.hasNecroPet())
        return false;
    try { return ::BGP.NecroPet.isOwnItem(_item); } catch (e) { return false; }
};

P.getPetShort <- function( _item )
{
    _item = unwrap(_item);
    if (!this.isUndeadPetItem(_item))
        return null;
    try
    {
        local t = _item.getType();
        if (t in ::BGP.NecroPet.TypeDefs)
            return ::BGP.NecroPet.TypeDefs[t].Short;
    }
    catch (e) {}
    return null;
};

P.getPetTypeKey <- function( _item )
{
    _item = unwrap(_item);
    if (!this.isCompanionItem(_item))
        return null;
    local shortName = this.getPetShort(_item);
    if (shortName != null)
        return "BGP_" + shortName;
    local t = null;
    try { t = _item.getType(); } catch (e) { return null; }
    foreach (k, v in ::Const.Companions.TypeList)
    {
        if (v == t)
            return k;
    }
    return null;
};

P.resolveTypeByKey <- function( _key, _fallbackType = -1 )
{
    if (!this.hasAC())
        return -1;
    if (typeof _key == "string" && _key != "" && _key in ::Const.Companions.TypeList)
        return ::Const.Companions.TypeList[_key];
    if (typeof _fallbackType == "integer" && _fallbackType >= 0 && _fallbackType < ::Const.Companions.Library.len())
        return _fallbackType;
    return -1;
};

P.isChampionPet <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return false;
    if (this.getPetMetaField(_item, "ch", "0") == "1")
        return true;
    if (this.getPetMetaField(_item, "orig", "") == "bp_mummy_champion")
        return true;
    try
    {
        local quirks = _item.m.Quirks;
        if (quirks != null)
        {
            foreach (q in quirks)
            {
                if (typeof q == "string" && q.find("scripts/companions/quirks/ac_ph_champion") == 0)
                    return true;
            }
        }
    }
    catch (e) {}
    local shortName = this.getPetShort(_item);
    if (shortName == "bp_direwolf_champion" || shortName == "bp_mummy_champion")
        return true;
    try
    {
        local pid = _item.m.PaleID;
        if (pid != null && pid != 0 && "petGet" in S && S.petGet(_item, "ChampionRacial") != 0)
            return true;
    }
    catch (e) {}
    return false;
};

// ───────────────────────── Persistent Pet Metadata (\npale_mmeta=) ─────────────────────────
// Stored in accessory serializeCompanionName stream without touching Type or Quirks.
P.parseMeta <- function( _text )
{
    local out = {};
    if (typeof _text != "string" || _text == "")
        return out;
    local start = 0;
    while (start <= _text.len())
    {
        local stop = _text.find("|", start);
        if (stop == null)
            stop = _text.len();
        local part = _text.slice(start, stop);
        local eq = part.find("=");
        if (eq != null && eq > 0)
        {
            local k = metaUnescape(part.slice(0, eq));
            local v = metaUnescape(part.slice(eq + 1));
            out[k] <- v;
        }
        start = stop + 1;
    }
    return out;
};

P.packMeta <- function( _tbl )
{
    if (_tbl == null)
        return "";
    local keys = [];
    foreach (k, v in _tbl)
        keys.push(k);
    keys.sort();
    local out = "";
    foreach (k in keys)
    {
        local v = _tbl[k];
        if (v == null || v == "")
            continue;
        out += (out == "" ? "" : "|") + metaEscape("" + k) + "=" + metaEscape("" + v);
    }
    return out;
};

P.getPetMeta <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return {};
    local raw = "";
    try { raw = _item.m.PalePetMeta; } catch (e) { raw = ""; }
    return typeof raw == "string" && raw != "" ? this.parseMeta(raw) : {};
};

P.setPetMeta <- function( _item, _tbl )
{
    _item = unwrap(_item);
    if (_item == null)
        return;
    local packed = this.packMeta(_tbl);
    try { _item.m.PalePetMeta = packed; }
    catch (e) { try { _item.m.PalePetMeta <- packed; } catch (e2) {} }
};

P.getPetMetaField <- function( _item, _key, _default = null )
{
    local meta = this.getPetMeta(_item);
    return _key in meta ? meta[_key] : _default;
};

P.setPetMetaField <- function( _item, _key, _value )
{
    local meta = this.getPetMeta(_item);
    if (_value == null || _value == "")
    {
        if (_key in meta)
            delete meta[_key];
    }
    else
    {
        meta[_key] <- "" + _value;
    }
    this.setPetMeta(_item, meta);
};

P.ensurePetUID <- function( _item )
{
    _item = unwrap(_item);
    if (_item == null)
        return "";
    local uid = this.getPetMetaField(_item, "uid", "");
    if (uid == "")
    {
        uid = M.newUID("p");
        this.setPetMetaField(_item, "uid", uid);
    }
    return uid;
};

// Serialize/deserialize \npale_mmeta= on all AC pet accessories across all campaigns.
mod.rawHookTree("scripts/items/accessory/accessory", function(p)
{
    if (!p.rawin("serializeCompanionName") || !p.rawin("deserializeCompanionName") || p.rawin("PalePetMetaHooked"))
        return;
    p.PalePetMetaHooked <- true;
    if (!p.m.rawin("PalePetMeta"))
        p.m.PalePetMeta <- "";

    local origSerialize = p.serializeCompanionName;
    p.serializeCompanionName <- function()
    {
        local raw = "";
        try { raw = this.m.PalePetMeta; } catch (e) { raw = ""; }
        if (typeof raw != "string" || raw == "")
            return origSerialize.call(this);
        local savedName = this.m.Name;
        this.m.Name = savedName + P.MetaTag + raw;
        local ret = null;
        try { ret = origSerialize.call(this); }
        catch (e)
        {
            this.m.Name = savedName;
            throw e;
        }
        this.m.Name = savedName;
        return ret;
    };

    local origDeserialize = p.deserializeCompanionName;
    p.deserializeCompanionName <- function( _cn )
    {
        origDeserialize.call(this, _cn);
        try
        {
            local cur = this.m.Name;
            if (typeof cur == "string")
            {
                local cut = cur.find(P.MetaTag);
                if (cut != null)
                {
                    this.m.PalePetMeta = cur.slice(cut + P.MetaTag.len());
                    this.m.Name = cur.slice(0, cut);
                }
            }
        }
        catch (e)
        {
            ::logError("[亡灵主宰·骑兵] 宠物元数据读档失败：" + e);
        }
    };
});

// ───────────────────────── Same-Day Care Ledger (All-Campaign Safe) ─────────────────────────
P.getCareTodaySet <- function( _today = null )
{
    local day = _today == null ? currentDay() : _today;
    local out = {};
    if (!("World" in ::getroottable()) || ::World == null || !("Flags" in ::World) || ::World.Flags == null)
        return out;
    local stored = ::World.Flags.get(this.CareLedgerFlag);
    if (typeof stored != "string" || stored == "")
        return out;
    local sep = stored.find(":");
    if (sep == null)
        return out;
    local savedDay = -1;
    try { savedDay = stored.slice(0, sep).tointeger(); } catch (e) { return out; }
    if (savedDay != day)
        return out;
    local body = stored.slice(sep + 1);
    if (body != "")
    {
        foreach (uid in ::split(body, ","))
            if (uid != "")
                out[uid] <- true;
    }
    return out;
};

P.wasCaredToday <- function( _uid, _today = null )
{
    if (_uid == null || _uid == "")
        return false;
    return _uid in this.getCareTodaySet(_today);
};

P.markCaredToday <- function( _uid, _today = null )
{
    if (_uid == null || _uid == "")
        return;
    if (!("World" in ::getroottable()) || ::World == null || !("Flags" in ::World) || ::World.Flags == null)
        return;
    local day = _today == null ? currentDay() : _today;
    local cared = this.getCareTodaySet(day);
    if (_uid in cared)
        return;
    cared[_uid] <- true;
    local list = "";
    foreach (k, _ in cared)
        list += (list == "" ? "" : ",") + k;
    ::World.Flags.set(this.CareLedgerFlag, day + ":" + list);
};

// ───────────────────────── Saddling Mapping, Fees & Limits (§4.8) ─────────────────────────
P.getSaddleMapping <- function( _item )
{
    _item = unwrap(_item);
    local out = {
        Eligible = false, Reason = "", Key = "", BaseMount = "", UpgradedMount = "",
        MountID = "", Tier = 0, IsUndead = false, IsChampion = false, Level = 1
    };
    if (!this.hasAC())
    {
        out.Reason = "未启用配件兄弟模组";
        return out;
    }
    if (!this.isCompanionItem(_item))
    {
        out.Reason = "不是可上鞍的宠物物品";
        return out;
    }
    local key = this.getPetTypeKey(_item);
    if (key == null || !(key in this.SaddleRules))
    {
        out.Key = key == null ? "" : key;
        if (this.isUndeadPetItem(_item))
            out.Reason = "该亡灵宠物不可作为坐骑上鞍（人形宠物请在棺椁页签配骑）";
        else
            out.Reason = "这种宠物的体型或习性不适合上鞍当坐骑";
        return out;
    }
    local rule = this.SaddleRules[key];
    local level = 1;
    try { level = _item.m.Level; } catch (e) { level = 1; }
    local isChamp = this.isChampionPet(_item);
    // Level 7 and Champion do not stack (+1 tier max).
    local stepLv = ("SaddleStepUpLevel" in this) ? this.SaddleStepUpLevel : 7;
    local mountID = (isChamp || level >= stepLv) ? rule.Upgraded : rule.Base;
    out.Key = key;
    out.BaseMount = rule.Base;
    out.UpgradedMount = rule.Upgraded;
    out.MountID = mountID;
    out.IsUndead = rule.Undead;
    out.IsChampion = isChamp;
    out.Level = level;
    if (!(mountID in M.Mounts))
    {
        out.Reason = "目标坐骑数据（" + mountID + "）尚未载入";
        return out;
    }
    out.Tier = M.Mounts[mountID].Tier;
    out.Eligible = true;
    return out;
};

P.getPaidTier <- function( _item )
{
    local raw = this.getPetMetaField(_item, "pt", "0");
    local v = 0;
    try { v = raw.tointeger(); } catch (e) { v = 0; }
    return ::Math.max(0, v);
};

P.getSaddleCost <- function( _item )
{
    local map = this.getSaddleMapping(_item);
    if (!map.Eligible)
        return { OK = false, Reason = map.Reason, MountID = "", Tier = 0, PaidTier = 0, IsUndead = false, Money = 0, Reserve = 0, Jade = 0 };
    local paidTier = this.getPaidTier(_item);
    local tier = map.Tier;
    local tableRef = map.IsUndead ? this.SaddleFees.Undead : this.SaddleFees.Living;
    if (!(tier in tableRef))
        return { OK = false, Reason = "缺少该阶级（" + tier + " 阶）的上鞍费用定义", MountID = map.MountID, Tier = tier, PaidTier = paidTier, IsUndead = map.IsUndead, Money = 0, Reserve = 0, Jade = 0 };
    local money = 0, reserve = 0, jade = 0;
    if (tier > paidTier)
    {
        local targetFee = tableRef[tier];
        local prevFee = paidTier > 0 && paidTier in tableRef ? tableRef[paidTier] : { Money = 0, Reserve = 0, Jade = 0 };
        money = ::Math.max(0, targetFee.Money - prevFee.Money);
        reserve = ::Math.max(0, targetFee.Reserve - prevFee.Reserve);
        jade = ::Math.max(0, targetFee.Jade - prevFee.Jade);
    }
    return {
        OK = true, Reason = "", MountID = map.MountID, Tier = tier, PaidTier = paidTier,
        IsUndead = map.IsUndead, Money = money, Reserve = reserve, Jade = jade
    };
};

P.getPetCap <- function( _type )
{
    if (!this.hasAC() || _type == null || _type < 0 || _type >= ::Const.Companions.Library.len())
        return 0;
    local def = ::Const.Companions.Library[_type];
    return "MaxPerCompany" in def ? def.MaxPerCompany : 99;
};

P.countCompanyPetsOfType <- function( _type )
{
    if (!this.hasAC() || _type == null || _type < 0)
        return 0;
    local TL = ::Const.Companions.TypeList;
    local isUnhold = ("Unhold" in TL && _type == TL.Unhold) || ("UnholdArmor" in TL && _type == TL.UnholdArmor);
    local matches = function( _it )
    {
        if (!P.isCompanionItem(_it))
            return false;
        local t = _it.getType();
        if (isUnhold)
            return ("Unhold" in TL && t == TL.Unhold) || ("UnholdArmor" in TL && t == TL.UnholdArmor);
        return t == _type;
    };
    local count = 0;
    local seen = [];
    local countOnce = function( _it )
    {
        _it = unwrap(_it);
        if (_it == null || !matches(_it))
            return;
        foreach (prev in seen)
            if (::MSU.isEqual(prev, _it))
                return;
        seen.push(_it);
        ++count;
    };
    try
    {
        foreach (it in ::World.Assets.getStash().getItems())
            countOnce(it);
    }
    catch (e) {}
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local items = bro.getItems();
            if (items == null)
                continue;
            countOnce(items.getItemAtSlot(::Const.ItemSlot.Accessory));
            foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                countOnce(bi);
        }
    }
    catch (e) {}
    return count;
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

// ───────────────────────── Pet Record Packing / Unpacking (Lossless Round-Trip) ─────────────────────────
P.isPetMountRecord <- function( _record )
{
    return _record != null && typeof _record == "table" && ("Source" in _record) && _record.Source == "pet" && ("PetType" in _record);
};

P.getPetSummary <- function( _record )
{
    if (!this.isPetMountRecord(_record))
        return null;
    local wBp = "PetWounds" in _record ? _record.PetWounds : 0;
    local wounds = ::Math.max(0, ::Math.min(99, ::Math.floor(wBp / 100.0 + 0.5001).tointeger()));
    return {
        PetUID = "PetUID" in _record ? _record.PetUID : "",
        Type = _record.PetType,
        TypeKey = "PetTypeKey" in _record ? _record.PetTypeKey : "",
        ItemScript = "PetScript" in _record ? _record.PetScript : "scripts/items/accessory/wardog_item",
        Name = "PetName" in _record ? _record.PetName : "宠物",
        Level = "PetLevel" in _record ? _record.PetLevel : 1,
        XP = "PetXP" in _record ? _record.PetXP : 0,
        Variant = "PetVar" in _record ? _record.PetVar : 1,
        Wounds = wounds,
        WoundsBP = wBp,
        PaidTier = "PetPaidTier" in _record ? _record.PetPaidTier : 0,
        IsUndead = "PetUndead" in _record ? _record.PetUndead : false,
        Origin = "PetOrig" in _record ? _record.PetOrig : ""
    };
};

// Keep exact PetWounds (basis points 0..10000) in lockstep with Dur/DurMax without rounding drift.
P.syncPetMountWounds <- function( _record )
{
    if (!this.isPetMountRecord(_record))
        return;
    local curDur = _record.Dur.tointeger();
    local curMax = _record.DurMax.tointeger();
    if (curMax <= 0)
        return;
    local syncDur = "PetSyncDur" in _record ? _record.PetSyncDur.tointeger() : -1;
    local syncMax = "PetSyncMax" in _record ? _record.PetSyncMax.tointeger() : -1;
    if (syncDur == curDur && syncMax == curMax)
        return;
    // If only max changed (e.g. Iron Hooves toggle), preserve exact PetWounds and only re-anchor Dur.
    if (syncDur >= 0 && syncMax > 0 && syncMax != curMax && curDur == M.rescale(syncDur, syncMax, curMax).tointeger())
    {
        _record.PetSyncDur = curDur;
        _record.PetSyncMax = curMax;
        return;
    }
    if (curDur <= 0)
        _record.PetWounds = 10000;
    else if (curDur >= curMax)
        _record.PetWounds = 0;
    else
    {
        local hpBp = M.rescale(curDur, curMax, 10000).tointeger();
        _record.PetWounds = ::Math.max(0, ::Math.min(9900, 10000 - hpBp)).tointeger();
    }
    _record.PetSyncDur = curDur;
    _record.PetSyncMax = curMax;
};

P.packPetItem <- function( _petItem, _mountID, _paidTier )
{
    _petItem = unwrap(_petItem);
    local def = M.Mounts[_mountID];
    local petUID = this.ensurePetUID(_petItem);
    local typeIdx = _petItem.getType().tointeger();
    local typeKey = this.getPetTypeKey(_petItem);
    if (typeKey == null)
        typeKey = "";
    local itemScript = "scripts/items/accessory/wardog_item";
    try
    {
        local sc = ::IO.scriptFilenameByHash(_petItem.ClassNameHash);
        if (typeof sc == "string" && sc != "")
            itemScript = sc;
    }
    catch (e) {}

    local rawWounds = 0;
    try { rawWounds = _petItem.m.Wounds; } catch (e) { rawWounds = 0; }
    local woundsBp = ::Math.max(0, ::Math.min(9900, ::Math.floor(rawWounds * 100.0 + 0.5001).tointeger()));
    local hpBp = 10000 - woundsBp;
    local isChamp = this.isChampionPet(_petItem);
    local durMax = M.maxDurabilityOf(_mountID, false, isChamp).tointeger();
    local dur = M.rescale(hpBp, 10000, durMax).tointeger();

    local attrParts = [];
    foreach (k in this.AttrKeys)
    {
        local val = 0;
        try { val = _petItem.m.Attributes[k].tointeger(); } catch (e) { val = 0; }
        attrParts.push("" + val);
    }
    local attrStr = "";
    foreach (i, s in attrParts)
        attrStr += (i == 0 ? "" : ",") + s;

    local quirkStr = "";
    try
    {
        local quirks = _petItem.m.Quirks;
        if (quirks != null)
        {
            foreach (i, q in quirks)
                if (typeof q == "string" && q != "")
                    quirkStr += (quirkStr == "" ? "" : ";") + q;
        }
    }
    catch (e) {}

    local gearStr = "__NULL__";
    try
    {
        local gearVal = _petItem.m.BGP_Gear;
        if (gearVal != null)
            gearStr = "" + gearVal;
    }
    catch (e) {}

    local paleID = 0;
    try
    {
        local pid = _petItem.m.PaleID;
        if (pid != null)
            paleID = pid.tointeger();
    }
    catch (e) { paleID = 0; }

    local prevCareDay = -1;
    try
    {
        local cdStr = this.getPetMetaField(_petItem, "cd", "-1");
        prevCareDay = cdStr.tointeger();
    }
    catch (e) { prevCareDay = -1; }

    local orig = this.getPetMetaField(_petItem, "orig", "");
    local prevMVarStr = this.getPetMetaField(_petItem, "mv", "");
    local prevSVarStr = this.getPetMetaField(_petItem, "sv", "");
    local level = 1, xp = 0, variant = 1, petName = "宠物";
    try { level = _petItem.m.Level.tointeger(); } catch (e) {}
    try { xp = _petItem.m.XP.tointeger(); } catch (e) {}
    try { variant = _petItem.m.Variant.tointeger(); } catch (e) {}
    try { petName = "" + _petItem.m.Name; } catch (e) {}

    // §4.8: Saddled pets NEVER generate factory armor (FactoryGiven = true).
    local opts = {
        Dur = dur,
        DurMax = durMax,
        Champ = isChamp,
        FactoryGiven = true,
        Source = "pet",
        CareDay = prevCareDay,
        PetUID = petUID,
        PetType = typeIdx,
        PetTypeKey = typeKey,
        PetScript = itemScript,
        PetName = petName,
        PetLevel = level,
        PetXP = xp,
        PetVar = variant,
        PetWounds = woundsBp,
        PetSyncDur = dur,
        PetSyncMax = durMax,
        PetPaidTier = _paidTier.tointeger(),
        PetAttrs = attrStr,
        PetQuirks = quirkStr,
        PetGear = gearStr,
        PetPaleID = paleID,
        PetOrig = orig,
        PetUndead = def.Undead,
        PetHealHour = currentWorldHours()
    };
    if (prevMVarStr != "")
        try { opts.Variant <- prevMVarStr.tointeger(); } catch (e) {}
    if (prevSVarStr != "")
        try { opts.SpectralVariant <- prevSVarStr.tointeger(); } catch (e) {}
    local rec = M.newRecord(_mountID, opts);
    return rec;
};

P.unpackPetItem <- function( _record )
{
    if (!this.isPetMountRecord(_record) || !this.hasAC())
        return null;
    this.syncPetMountWounds(_record);
    local typeKey = "PetTypeKey" in _record ? _record.PetTypeKey : "";
    local fallbackType = "PetType" in _record ? _record.PetType : -1;
    local typeIdx = this.resolveTypeByKey(typeKey, fallbackType);
    if (typeIdx < 0)
        return null;

    local scriptPath = "PetScript" in _record && _record.PetScript != "" ? _record.PetScript : "scripts/items/accessory/wardog_item";
    local item = null;
    try { item = ::new(scriptPath); } catch (e) { item = null; }
    if (item == null)
    {
        try { item = ::new("scripts/items/accessory/wardog_item"); } catch (e) { return null; }
    }
    item.setType(typeIdx);

    if ("PetName" in _record && _record.PetName != "")
        item.m.Name = _record.PetName;
    if ("PetLevel" in _record)
        item.m.Level = ::Math.max(1, _record.PetLevel.tointeger());
    if ("PetXP" in _record)
        item.m.XP = ::Math.max(0, _record.PetXP.tointeger());
    if ("PetVar" in _record)
        item.m.Variant = _record.PetVar.tointeger();

    local woundsBp = "PetWounds" in _record ? _record.PetWounds.tointeger() : 0;
    item.m.Wounds = ::Math.max(0, ::Math.min(99, ::Math.floor(woundsBp / 100.0 + 0.5001).tointeger()));

    if ("PetAttrs" in _record && typeof _record.PetAttrs == "string" && _record.PetAttrs != "")
    {
        local parts = ::split(_record.PetAttrs, ",");
        for (local i = 0; i < this.AttrKeys.len() && i < parts.len(); ++i)
        {
            try { item.m.Attributes[this.AttrKeys[i]] = parts[i].tointeger(); } catch (e) {}
        }
    }

    local quirks = [];
    if ("PetQuirks" in _record && typeof _record.PetQuirks == "string" && _record.PetQuirks != "")
    {
        foreach (q in ::split(_record.PetQuirks, ";"))
            if (q != "" && quirks.find(q) == null)
                quirks.push(q);
    }
    item.m.Quirks = quirks;

    if ("PetGear" in _record)
    {
        local g = _record.PetGear;
        try { item.m.BGP_Gear = (g == "__NULL__") ? null : g; }
        catch (e) { item.m.BGP_Gear <- (g == "__NULL__") ? null : g; }
    }
    if ("PetPaleID" in _record && _record.PetPaleID > 0)
    {
        try { item.m.PaleID = _record.PetPaleID.tointeger(); }
        catch (e) { item.m.PaleID <- _record.PetPaleID.tointeger(); }
    }

    local meta = {};
    if ("PetUID" in _record && _record.PetUID != "")
        meta.uid <- _record.PetUID;
    if ("PetPaidTier" in _record && _record.PetPaidTier > 0)
        meta.pt <- "" + _record.PetPaidTier.tointeger();
    if ("PetOrig" in _record && _record.PetOrig != "")
        meta.orig <- _record.PetOrig;
    if ("CareDay" in _record && _record.CareDay >= 0)
        meta.cd <- "" + _record.CareDay.tointeger();
    meta.mv <- "" + M.clampVariant(_record.Mount, _record.Variant);
    meta.sv <- "" + M.spectralVariantOf(_record);
    this.setPetMeta(item, meta);
    this.setPetMetaField(item, "ch", M.isChampRecord(_record) ? "1" : "");

    try { item.updateCompanion(); } catch (e) {}
    return item;
};

// Called on §5.2 bone-binding of a living pet mount: permanently strips pet origin so it cannot be unsaddled.
P.stripPetOrigin <- function( _record )
{
    if (!this.isPetMountRecord(_record))
        return false;
    foreach (k in ["PetUID", "PetType", "PetTypeKey", "PetScript", "PetName", "PetLevel", "PetXP", "PetVar",
        "PetWounds", "PetSyncDur", "PetSyncMax", "PetPaidTier", "PetAttrs", "PetQuirks", "PetGear",
        "PetPaleID", "PetOrig", "PetUndead", "PetHealHour"])
    {
        if (k in _record)
            delete _record[k];
    }
    _record.Source = "bound";
    return true;
};

M.on("carrion.resolved", function( _context )
{
    if (_context != null && "Choice" in _context && _context.Choice == "bury" && "Record" in _context)
        P.stripPetOrigin(_context.Record);
});

// ───────────────────────── Saddle / Unsaddle Operations (§4.8) ─────────────────────────
P.canSaddle <- function( _actor, _petItem, _options = null )
{
    _actor = unwrap(_actor);
    _petItem = unwrap(_petItem);
    local fromStash = _options != null && "FromStash" in _options && _options.FromStash;
    local out = { OK = false, Reason = "", MountID = "", Tier = 0, PaidTier = 0, Cost = null, Weight = 0, IsUndead = false };
    if (isInCombat())
    {
        out.Reason = "战斗中不能执行上鞍操作";
        return out;
    }
    if (!this.hasAC())
    {
        out.Reason = "未启用配件兄弟模组";
        return out;
    }
    if (_petItem == null)
    {
        out.Reason = "未选中宠物";
        return out;
    }
    // Strict anti-nesting: a coffin that already owns a mount cannot be saddled as a mount.
    if ("Coffins" in M && M.Coffins != null && "hasAnyMount" in M.Coffins && M.Coffins.hasAnyMount(_petItem))
    {
        out.Reason = "该棺椁已配骑，禁止棺椁嵌套上鞍";
        return out;
    }
    if (!fromStash)
    {
        if (_actor == null)
        {
            out.Reason = "未选中骑手";
            return out;
        }
        local acc = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
        if (acc == null || !::MSU.isEqual(acc, _petItem))
        {
            out.Reason = "宠物必须装备在该兄弟的饰品栏里";
            return out;
        }
    }
    else
    {
        if (::World.Assets.getStash().getItems().find(_petItem) == null)
        {
            out.Reason = "该宠物已不在仓库里";
            return out;
        }
    }

    local cost = this.getSaddleCost(_petItem);
    if (!cost.OK)
    {
        out.Reason = cost.Reason;
        return out;
    }
    out.MountID = cost.MountID;
    out.Tier = cost.Tier;
    out.PaidTier = cost.PaidTier;
    out.Cost = cost;
    out.IsUndead = cost.IsUndead;

    if (_actor != null)
    {
        if (M.getBoundRecord(_actor) != null)
        {
            out.Reason = "该角色已有绑定的坐骑，请先卸下";
            return out;
        }
        local check = M.checkRide(_actor, cost.MountID);
        out.Weight = check.Weight;
        if (!check.OK)
        {
            out.Reason = check.Reason;
            return out;
        }
    }
    else if (fromStash && countStashEmptySlots() < 0)
    {
        out.Reason = "仓库状态异常";
        return out;
    }

    if (cost.Money > 0 && ::World.Assets.getMoney() < cost.Money)
    {
        out.Reason = "克朗不足（需要 " + cost.Money + " 克朗）";
        return out;
    }
    if (cost.Reserve > 0)
    {
        if (!isPaleActive() || !("get" in S))
        {
            out.Reason = "亡灵宠物上鞍需要亡灵主宰的防腐尸骸";
            return out;
        }
        if (S.get("Reserve") < cost.Reserve)
        {
            out.Reason = "防腐尸骸不足（需要 " + cost.Reserve + " 点）";
            return out;
        }
    }
    if (cost.Jade > 0)
    {
        if (!isPaleActive() || !("countItems" in S))
        {
            out.Reason = "四阶亡灵宠物上鞍需要古代魂玉";
            return out;
        }
        if (S.countItems("misc.pale_jade") < cost.Jade)
        {
            out.Reason = "古代魂玉不足（需要 " + cost.Jade + " 枚）";
            return out;
        }
    }
    out.OK = true;
    return out;
};

P.saddle <- function( _actor, _petItem, _options = null )
{
    _actor = unwrap(_actor);
    _petItem = unwrap(_petItem);
    local fromStash = _options != null && "FromStash" in _options && _options.FromStash;
    local check = this.canSaddle(_actor, _petItem, _options);
    if (!check.OK)
        return { OK = false, Reason = check.Reason, Record = null, Paid = null };

    local cost = check.Cost;
    local paidMoney = 0, paidReserve = 0, takenJades = [];
    local stash = ::World.Assets.getStash();

    local rollback = function( _restorePet )
    {
        if (paidMoney > 0)
            ::World.Assets.addMoney(paidMoney);
        if (paidReserve > 0 && "changeReserve" in S)
            S.changeReserve(paidReserve);
        foreach (j in takenJades)
            stash.add(j);
        if (_restorePet)
        {
            if (fromStash)
                stash.add(_petItem);
            else if (_actor != null)
                _actor.getItems().equip(_petItem);
        }
    };

    // 1. Deduct resources atomically (capture exact jade items for lossless rollback).
    if (cost.Jade > 0)
    {
        foreach (it in stash.getItems())
        {
            if (it != null && it.getID() == "misc.pale_jade")
            {
                takenJades.push(it);
                if (takenJades.len() >= cost.Jade)
                    break;
            }
        }
        if (takenJades.len() < cost.Jade)
            return { OK = false, Reason = "古代魂玉不足", Record = null, Paid = null };
        foreach (j in takenJades)
            stash.remove(j);
    }
    if (cost.Reserve > 0)
    {
        if (!S.changeReserve(-cost.Reserve))
        {
            rollback(false);
            return { OK = false, Reason = "防腐尸骸不足", Record = null, Paid = null };
        }
        paidReserve = cost.Reserve;
    }
    if (cost.Money > 0)
    {
        ::World.Assets.addMoney(-cost.Money);
        paidMoney = cost.Money;
    }

    // 2. Pack pet data and remove accessory from its current holder.
    local newPaidTier = ::Math.max(cost.PaidTier, cost.Tier).tointeger();
    local rec = this.packPetItem(_petItem, cost.MountID, newPaidTier);
    local removed = false;
    try
    {
        if (fromStash)
            removed = stash.remove(_petItem) != null;
        else
            removed = _actor.getItems().unequip(_petItem);
    }
    catch (e) { removed = false; }
    if (!removed)
    {
        rollback(false);
        return { OK = false, Reason = "无法从当前槽位取下宠物", Record = null, Paid = null };
    }

    // 3. Bind to actor (or place in stash if _actor == null).
    local boundOK = false;
    if (_actor != null)
        boundOK = M.bind(_actor, rec);
    else
        boundOK = stash.add(M.makeMountItem(rec)) != null;

    if (!boundOK)
    {
        rollback(true);
        return { OK = false, Reason = "坐骑绑定失败，已回滚全部消耗", Record = null, Paid = null };
    }

    try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (e) {}

    return {
        OK = true,
        Reason = "",
        Record = rec,
        Paid = { Money = paidMoney, Reserve = paidReserve, Jade = takenJades.len() }
    };
};
P.saddlePet <- P.saddle;

P.canUnsaddleRecord <- function( _record, _actor = null, _fromStash = false )
{
    _actor = unwrap(_actor);
    local out = { OK = false, Reason = "", PetType = -1, Cap = 0, CurrentCount = 0, Dest = "stash", NeedSlots = 0, HasArmor = false };
    if (isInCombat())
    {
        out.Reason = "战斗中不能解鞍";
        return out;
    }
    if (!this.hasAC())
    {
        out.Reason = "未启用配件兄弟模组";
        return out;
    }
    if (!this.isPetMountRecord(_record))
    {
        out.Reason = "这匹坐骑不是由宠物上鞍转化而来";
        return out;
    }
    if (_record.Wreck || _record.Dur <= 0)
    {
        out.Reason = "残骸状态需先修复后才能解鞍";
        return out;
    }
    local typeKey = "PetTypeKey" in _record ? _record.PetTypeKey : "";
    local petType = this.resolveTypeByKey(typeKey, _record.PetType);
    if (petType < 0)
    {
        out.Reason = "原宠物种类未载入";
        return out;
    }
    local cap = this.getPetCap(petType);
    local curCount = this.countCompanyPetsOfType(petType);
    out.PetType = petType;
    out.Cap = cap;
    out.CurrentCount = curCount;
    if (curCount >= cap)
    {
        out.Reason = "同类宠物已达战团上限（" + curCount + " / " + cap + "），无法解鞍";
        return out;
    }
    local hasArmor = _record.Armor != "";
    out.HasArmor = hasArmor;
    local dest = "stash";
    if (_actor != null && _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory) == null)
        dest = "accessory";
    out.Dest = dest;
    // Net extra stash slots needed: removing the stash mount item frees 1 slot.
    local need = (dest == "stash" ? 1 : 0) + (hasArmor ? 1 : 0) - (_fromStash ? 1 : 0);
    if (need < 0)
        need = 0;
    out.NeedSlots = need;
    if (need > countStashEmptySlots())
    {
        out.Reason = "仓库空位不足（需要 " + need + " 格空位存放宠物或退回的鞍甲）";
        return out;
    }
    out.OK = true;
    return out;
};

P.canUnsaddle <- function( _actor, _options = null )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return { OK = false, Reason = "未选中骑手", PetType = -1, Cap = 0, CurrentCount = 0, Dest = "stash", NeedSlots = 0, HasArmor = false };
    local rec = M.getBoundRecord(_actor);
    if (rec == null)
        return { OK = false, Reason = "该角色当前没有坐骑", PetType = -1, Cap = 0, CurrentCount = 0, Dest = "stash", NeedSlots = 0, HasArmor = false };
    return this.canUnsaddleRecord(rec, _actor, false);
};

P.unsaddle <- function( _actor, _options = null )
{
    _actor = unwrap(_actor);
    local check = this.canUnsaddle(_actor, _options);
    if (!check.OK)
        return { OK = false, Reason = check.Reason, Item = null, Dest = "", ArmorReturned = null };
    local rec = M.getBoundRecord(_actor);
    local petItem = this.unpackPetItem(rec);
    if (petItem == null)
        return { OK = false, Reason = "宠物数据还原失败", Item = null, Dest = "", ArmorReturned = null };

    local stash = ::World.Assets.getStash();
    local origRec = M.cloneRecord(rec);
    local unbound = M.unbind(_actor);
    if (unbound == null)
        return { OK = false, Reason = "坐骑解绑失败", Item = null, Dest = "", ArmorReturned = null };

    local placed = false;
    local dest = check.Dest;
    if (dest == "accessory")
    {
        try { placed = _actor.getItems().equip(petItem); } catch (e) { placed = false; }
        if (!placed)
        {
            if (stash.hasEmptySlot())
            {
                dest = "stash";
                placed = stash.add(petItem) != null;
            }
        }
    }
    else
    {
        placed = stash.add(petItem) != null;
    }

    if (!placed)
    {
        M.bind(_actor, origRec);
        return { OK = false, Reason = "无法放置还原后的宠物，已回滚", Item = null, Dest = "", ArmorReturned = null };
    }

    local armorRec = M.takeArmor(unbound);
    if (armorRec != null)
        M.storeRecord(armorRec, true);

    return { OK = true, Reason = "", Item = petItem, Dest = dest, ArmorReturned = armorRec };
};

P.unsaddleStashItem <- function( _mountItem, _targetActor = null )
{
    _mountItem = unwrap(_mountItem);
    _targetActor = unwrap(_targetActor);
    if (_mountItem == null)
        return { OK = false, Reason = "未选中坐骑物品", Item = null, Dest = "", ArmorReturned = null };
    local stash = ::World.Assets.getStash();
    if (stash.getItems().find(_mountItem) == null)
        return { OK = false, Reason = "该坐骑物品已不在仓库里", Item = null, Dest = "", ArmorReturned = null };
    local rec = null;
    try { rec = _mountItem.getRecord(); } catch (e) { rec = null; }
    local check = this.canUnsaddleRecord(rec, _targetActor, true);
    if (!check.OK)
        return { OK = false, Reason = check.Reason, Item = null, Dest = "", ArmorReturned = null };

    local petItem = this.unpackPetItem(rec);
    if (petItem == null)
        return { OK = false, Reason = "宠物数据还原失败", Item = null, Dest = "", ArmorReturned = null };

    if (stash.remove(_mountItem) == null)
        return { OK = false, Reason = "无法从仓库取出该坐骑", Item = null, Dest = "", ArmorReturned = null };

    local placed = false;
    local dest = check.Dest;
    if (dest == "accessory" && _targetActor != null)
    {
        try { placed = _targetActor.getItems().equip(petItem); } catch (e) { placed = false; }
        if (!placed)
        {
            dest = "stash";
            placed = stash.add(petItem) != null;
        }
    }
    else
    {
        placed = stash.add(petItem) != null;
    }

    if (!placed)
    {
        stash.add(_mountItem);
        return { OK = false, Reason = "无法放置还原后的宠物，已回滚", Item = null, Dest = "", ArmorReturned = null };
    }

    local recCopy = M.cloneRecord(rec);
    local armorRec = M.takeArmor(recCopy);
    if (armorRec != null)
        M.storeRecord(armorRec, true);

    return { OK = true, Reason = "", Item = petItem, Dest = dest, ArmorReturned = armorRec };
};

P.listSaddleablePets <- function( _actor = null )
{
    _actor = unwrap(_actor);
    local out = [];
    if (!this.hasAC())
        return out;
    if (_actor != null)
    {
        local acc = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
        if (acc != null && this.isCompanionItem(acc))
        {
            local map = this.getSaddleMapping(acc);
            if (map.Eligible)
            {
                out.push({
                    Item = acc, Owner = _actor, Slot = "accessory",
                    Mapping = map, Cost = this.getSaddleCost(acc),
                    CanSaddle = this.canSaddle(_actor, acc)
                });
            }
        }
        return out;
    }
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local acc = bro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
            if (acc != null && this.isCompanionItem(acc))
            {
                local map = this.getSaddleMapping(acc);
                if (map.Eligible)
                {
                    out.push({
                        Item = acc, Owner = bro, Slot = "accessory",
                        Mapping = map, Cost = this.getSaddleCost(acc),
                        CanSaddle = this.canSaddle(bro, acc)
                    });
                }
            }
        }
    }
    catch (e) {}
    return out;
};

P.listUnsaddleableMounts <- function()
{
    local out = [];
    if (!this.hasAC())
        return out;
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local rec = M.getBoundRecord(bro);
            if (this.isPetMountRecord(rec))
            {
                out.push({
                    Source = "roster", Actor = bro, Item = null, Record = rec,
                    Summary = this.getPetSummary(rec), CanUnsaddle = this.canUnsaddle(bro)
                });
            }
        }
    }
    catch (e) {}
    try
    {
        foreach (it in ::World.Assets.getStash().getItems())
        {
            if (it == null || it.getID() != M.MountItemID)
                continue;
            local rec = it.getRecord();
            if (this.isPetMountRecord(rec))
            {
                out.push({
                    Source = "stash", Actor = null, Item = it, Record = rec,
                    Summary = this.getPetSummary(rec), CanUnsaddle = this.canUnsaddleRecord(rec, null, true)
                });
            }
        }
    }
    catch (e) {}
    return out;
};

// ───────────────────────── Mummy Origin Tracking (All-Campaign) ─────────────────────────
// Preserves regular black_pyramid_mummy vs confirmed champion mummy across death -> raise -> bind -> unleash.
if ("BGP" in ::getroottable() && ::BGP != null && "Necro" in ::BGP && ::BGP.Necro != null && "raise" in ::BGP.Necro)
{
    local origRaiseForMummy = ::BGP.Necro.raise;
    ::BGP.Necro.raise = function( _user, _tile )
    {
        local mummyOrigin = null;
        try
        {
            local corpse = ::BGP.Necro.getCorpse(_tile);
            local info = ::BGP.Necro.getInfo(corpse);
            if (info != null && "Script" in info && info.Script == "scripts/entity/tactical/enemies/black_pyramid_mummy")
                mummyOrigin = ("BPChampion" in info && info.BPChampion) ? "bp_mummy_champion" : "black_pyramid_mummy";
        }
        catch (e) { mummyOrigin = null; }
        local entity = origRaiseForMummy.call(this, _user, _tile);
        if (entity != null && mummyOrigin != null)
        {
            try { entity.getFlags().set("PaleMummyOrigin", mummyOrigin); } catch (e) {}
        }
        return entity;
    };
}

if ("BGP" in ::getroottable() && ::BGP != null && "NecroPet" in ::BGP && ::BGP.NecroPet != null && "fillFromEntity" in ::BGP.NecroPet)
{
    local origFillForMummy = ::BGP.NecroPet.fillFromEntity;
    ::BGP.NecroPet.fillFromEntity = function( _item, _e )
    {
        origFillForMummy.call(this, _item, _e);
        if (_item == null || _e == null)
            return;
        try
        {
            local script = null;
            try { script = ::IO.scriptFilenameByHash(_e.ClassNameHash); } catch (e) { script = null; }
            local flags = null;
            try { flags = _e.getFlags(); } catch (e) { flags = null; }
            if (script == "scripts/entity/tactical/enemies/black_pyramid_mummy")
            {
                if (flags != null && flags.has("isChampionMummy_confirmed"))
                    P.setPetMetaField(_item, "orig", "bp_mummy_champion");
                else
                    P.setPetMetaField(_item, "orig", "black_pyramid_mummy");
            }
            else if (flags != null && flags.has("PaleMummyOrigin"))
            {
                local orig = flags.get("PaleMummyOrigin");
                if (typeof orig == "string" && orig != "")
                    P.setPetMetaField(_item, "orig", orig);
            }
        }
        catch (e)
        {
            ::logError("[亡灵主宰·骑兵] 记录木乃伊来源失败：" + e);
        }
    };
}

// ───────────────────────── Light-Mount Weight > 30 Enforcement (§3.6, §8.1 #32) ─────────────────────────
P.getProjectedWeight <- function( _actor, _replaceSlot, _newItem )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return 0;
    local items = _actor.getItems();
    if (items == null)
        return 0;
    local weight = 0;
    foreach (slot in [::Const.ItemSlot.Body, ::Const.ItemSlot.Head])
    {
        local piece = (slot == _replaceSlot) ? _newItem : items.getItemAtSlot(slot);
        if (piece == null || typeof piece == "integer")
            continue;
        local stam = 0;
        try { stam = piece.getStaminaModifier(); }
        catch (e) { try { stam = piece.m.StaminaModifier; } catch (e2) { stam = 0; } }
        if (stam < 0)
            weight -= stam;
    }
    return weight.tointeger();
};

P.checkWeightChange <- function( _actor, _replaceSlot, _newItem )
{
    _actor = unwrap(_actor);
    local out = { OK = true, Reason = "", Weight = 0 };
    if (_actor == null || (_replaceSlot != ::Const.ItemSlot.Body && _replaceSlot != ::Const.ItemSlot.Head))
        return out;
    local rec = M.getBoundRecord(_actor);
    if (rec == null || !rec.Rides || rec.Wreck || rec.Dur <= 0 || !M.isKnown(rec))
        return out;
    local def = M.Mounts[rec.Mount];
    local fam = M.Families[def.Family];
    if (!fam.LimitWeight)
        return out;
    local w = this.getProjectedWeight(_actor, _replaceSlot, _newItem);
    out.Weight = w;
    if (w > M.WeightLimit)
    {
        out.OK = false;
        out.Reason = "甲重 " + w + " / " + M.WeightLimit + "，已骑乘" + fam.Name + "时不能换装超重护甲";
    }
    return out;
};

// Reject equipping overweight Body/Head armor out of combat while riding a weight-limited mount.
mod.hook("scripts/items/item_container", function(q)
{
    q.equip = @(__original) function( _item )
    {
        local isLoading = false;
        try { if ("BGP" in ::getroottable() && ::BGP != null && "NecroPet" in ::BGP) isLoading = ::BGP.NecroPet.IsLoading; } catch (e) {}
        if (!isLoading && !isInCombat() && _item != null && this.m.Actor != null && !::MSU.isNull(this.m.Actor))
        {
            local slot = -1;
            try { slot = _item.getSlotType(); } catch (e) { slot = -1; }
            if (slot == ::Const.ItemSlot.Body || slot == ::Const.ItemSlot.Head)
            {
                if (!P.checkWeightChange(this.m.Actor, slot, _item).OK)
                    return false;
            }
        }
        return __original(_item);
    };
});

// Reject attaching a body armor upgrade that would push a light-mount rider over weight 30.
mod.hook("scripts/items/armor_upgrades/armor_upgrade", function(q)
{
    q.onUse = @(__original) function( _actor, _item = null )
    {
        if (!isInCombat() && _actor != null && !::MSU.isNull(_actor))
        {
            local bodyArmor = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            local targetArmor = _item == null ? bodyArmor : _item;
            if (bodyArmor != null && targetArmor != null && ::MSU.isEqual(bodyArmor, targetArmor))
            {
                local rec = M.getBoundRecord(_actor);
                if (rec != null && rec.Rides && !rec.Wreck && rec.Dur > 0 && M.isKnown(rec) && M.Families[M.Mounts[rec.Mount].Family].LimitWeight)
                {
                    local baseStam = bodyArmor.m.StaminaModifier;
                    try
                    {
                        local upg = bodyArmor.m.Upgrade;
                        if (upg != null)
                            baseStam = upg.m.PreviousStamina;
                    }
                    catch (e) {}
                    local addFat = 0;
                    try { addFat = this.m.StaminaModifier; } catch (e) { addFat = 0; }
                    local newBodyStam = baseStam - addFat;
                    local newBodyW = newBodyStam < 0 ? -newBodyStam : 0;
                    local headArmor = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Head);
                    local headW = 0;
                    if (headArmor != null && typeof headArmor != "integer")
                    {
                        local hs = 0;
                        try { hs = headArmor.getStaminaModifier(); } catch (e) { hs = 0; }
                        if (hs < 0)
                            headW = -hs;
                    }
                    if ((newBodyW + headW).tointeger() > M.WeightLimit)
                        return false;
                }
            }
        }
        return __original(_actor, _item);
    };
});

// Pre-combat re-verification: any overweight rider is detached to fight on foot (bound record kept intact).
mod.hook("scripts/states/tactical_state", function(q)
{
    q.setStrategicProperties = @(__original) function( _properties )
    {
        try
        {
            if ("World" in ::getroottable() && ::World != null && ::World.getPlayerRoster() != null)
                M.syncRoster();
        }
        catch (e) { ::logError("[亡灵主宰·骑兵] 战前坐骑重验失败：" + e); }
        return __original(_properties);
    };
});

// ───────────────────────── Bone-Repair Classification & Tool Repair (§4.6) ─────────────────────────
// Bone-repair armor on a living mount (e.g. bone_plate_beast_armor / spider_carapace) uses normal tools, NOT undead embalming.
// Delegates to M.Content.isArmorBoneRepair when loaded, with BoneRepair / BoneRepairIfUndead fallback.
P.isBoneRepairActive <- function( _record )
{
    if (_record == null || !M.isKnown(_record) || !(_record.Armor in M.Armors))
        return false;
    if ("Content" in M && M.Content != null && "isArmorBoneRepair" in M.Content)
        return M.Content.isArmorBoneRepair(_record.Armor, _record.Mount);
    local def = M.Armors[_record.Armor];
    if (!M.Mounts[_record.Mount].Undead)
        return false;
    return def.BoneRepair || (("BoneRepairIfUndead" in def) && def.BoneRepairIfUndead);
};

// Repair non-bone attached saddle armors using vanilla ArmorParts ratio (0.067 tools / armor pt) & RepairSpeedMult.
P.hourlyPetAndArmorTick <- function( _hours = 1 )
{
    local out = { PetMountsHealed = 0, ArmorsRepaired = 0 };
    if (!("World" in ::getroottable()) || ::World == null || !("Assets" in ::World) || ::World.Assets == null)
        return out;
    if (_hours <= 0)
        return out;

    local assets = ::World.Assets;
    local nowHour = currentWorldHours();
    local seenPetUID = {};
    local seenArmorUID = {};

    local healLivingPetMount = function( _rec )
    {
        if (!P.isPetMountRecord(_rec) || _rec.Wreck || _rec.Dur <= 0 || !M.isKnown(_rec))
            return false;
        if (M.Mounts[_rec.Mount].Undead)
            return false;
        if (_rec.UID in seenPetUID)
            return false;
        seenPetUID[_rec.UID] <- true;
        P.syncPetMountWounds(_rec);
        local lastHour = "PetHealHour" in _rec ? _rec.PetHealHour.tointeger() : -1;
        if (lastHour == nowHour)
            return false;
        _rec.PetHealHour = nowHour;
        local wBp = "PetWounds" in _rec ? _rec.PetWounds.tointeger() : 0;
        if (wBp <= 0 && _rec.Dur >= _rec.DurMax)
            return false;
        local nextW = ::Math.max(0, wBp - 200 * _hours).tointeger();
        local nextDur = M.rescale(10000 - nextW, 10000, _rec.DurMax).tointeger();
        _rec.PetWounds = nextW;
        _rec.Dur = nextDur;
        _rec.PetSyncDur = nextDur;
        _rec.PetSyncMax = _rec.DurMax.tointeger();
        ++out.PetMountsHealed;
        return true;
    };

    local campMult = assets.isCamping() ? assets.m.CampingMult : 1.0;
    local perHour = ::Const.World.Assets.ArmorPerHour * campMult * assets.m.RepairSpeedMult * _hours;
    local costPerPt = assets.m.ArmorPartsPerArmor;

    local repairAttachedArmor = function( _rec )
    {
        if (_rec == null || _rec.Armor == "" || !(_rec.Armor in M.Armors) || P.isBoneRepairActive(_rec))
            return false;
        local aUID = _rec.ArmorUID != "" ? _rec.ArmorUID : (_rec.UID + ":armor");
        if (aUID in seenArmorUID)
            return false;
        seenArmorUID[aUID] <- true;
        local aMax = M.Armors[_rec.Armor].Armor.tointeger();
        local cur = _rec.ArmorVal.tointeger();
        if (cur >= aMax || assets.m.ArmorParts <= 0.0)
            return false;
        local missing = aMax - cur;
        local ratePts = ::Math.max(1, ::Math.floor(perHour + 0.001).tointeger());
        local affordPts = costPerPt > 0.0 ? ::Math.floor(assets.m.ArmorParts / costPerPt + 0.001).tointeger() : missing;
        local gained = ::Math.min(missing, ::Math.min(ratePts, affordPts)).tointeger();
        if (gained <= 0)
            return false;
        assets.m.ArmorParts = ::Math.maxf(0.0, assets.m.ArmorParts - gained * costPerPt);
        _rec.ArmorVal = ::Math.min(aMax, cur + gained).tointeger();
        ++out.ArmorsRepaired;
        return true;
    };

    // 1. Roster bound mounts
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local rec = M.getBoundRecord(bro);
            if (rec == null)
                continue;
            local changed = healLivingPetMount(rec);
            if (repairAttachedArmor(rec))
                changed = true;
            if (changed)
            {
                M.saveRecord(bro, rec);
                M.syncRider(bro);
            }
        }
    }
    catch (e) {}

    // 2. Stash mount items
    try
    {
        foreach (it in assets.getStash().getItems())
        {
            if (it == null || it.getID() != M.MountItemID)
                continue;
            local rec = it.getRecord();
            if (rec == null)
                continue;
            local changed = healLivingPetMount(rec);
            if (repairAttachedArmor(rec))
                changed = true;
            if (changed)
                it.setRecord(rec);
        }
    }
    catch (e) {}

    // 3. Coffin mounts (non-bone saddle armor repair only)
    if ("Coffins" in M && M.Coffins != null && "collectAllCoffins" in M.Coffins)
    {
        try
        {
            foreach (entry in M.Coffins.collectAllCoffins(true))
            {
                local data = M.Coffins.readData(entry.Item);
                local dirty = false;
                foreach (slotKey in ["SelfRec", "NativeRec", "LichRec"])
                {
                    if (data[slotKey] == "")
                        continue;
                    local rec = M.unpack(data[slotKey]);
                    if (rec != null && repairAttachedArmor(rec))
                    {
                        data[slotKey] = M.pack(rec);
                        dirty = true;
                    }
                }
                if (dirty)
                    M.Coffins.writeData(entry.Item, data);
            }
        }
        catch (e) {}
    }

    return out;
};

// §4.5 universal daily living mount natural recovery (+35%/day, excluding living pet mounts which use hourly 2%)
// + M.expireCarrion() for ALL campaigns.
P.dailyLivingMaintenance <- function( _today = null )
{
    local day = _today == null ? currentDay() : _today;
    local out = { Healed = 0, CarrionExpired = 0 };
    local seen = {};

    local healLiving = function( _rec )
    {
        if (_rec == null || !M.isKnown(_rec) || _rec.Wreck || _rec.Dur <= 0 || _rec.Dur >= _rec.DurMax)
            return false;
        if (M.Mounts[_rec.Mount].Undead || P.isPetMountRecord(_rec))
            return false;
        if (_rec.UID in seen)
            return false;
        seen[_rec.UID] <- true;
        if (_rec.CareDay == day || P.wasCaredToday(_rec.UID, day))
            return false;
        local gain = ::Math.max(1, M.floor(_rec.DurMax * 0.35).tointeger());
        _rec.Dur = ::Math.min(_rec.DurMax, _rec.Dur + gain).tointeger();
        _rec.CareDay = day;
        P.markCaredToday(_rec.UID, day);
        ++out.Healed;
        return true;
    };

    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local rec = M.getBoundRecord(bro);
            if (rec != null && healLiving(rec))
            {
                M.saveRecord(bro, rec);
                M.syncRider(bro);
            }
        }
    }
    catch (e) {}

    try
    {
        foreach (it in ::World.Assets.getStash().getItems())
        {
            if (it == null || it.getID() != M.MountItemID)
                continue;
            local rec = it.getRecord();
            if (rec != null && healLiving(rec))
                it.setRecord(rec);
        }
    }
    catch (e) {}

    local beforeCarrion = M.getCarrion().len();
    try { M.expireCarrion(); } catch (e) { ::logError("[亡灵主宰·骑兵] 清理过期待收殓失败：" + e); }
    out.CarrionExpired = ::Math.max(0, beforeCarrion - M.getCarrion().len());
    return out;
};

// All-campaign world clock hook (NOT gated by S.isActive()).
mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.update = @(__original) function( _worldState )
    {
        local hourChanged = ::World.getTime().Hours != this.m.LastHourUpdated && this.m.IsConsumingAssets;
        local today = currentDay();

        // Snapshot wounds of undead pet accessories already embalmed today so AC hourly heal cannot double-dip.
        local embalmedPetSnap = [];
        if (hourChanged && P.hasAC())
        {
            local snapItem = function( _it )
            {
                if (!P.isUndeadPetItem(_it))
                    return;
                local cdStr = P.getPetMetaField(_it, "cd", "-1");
                local cd = -1;
                try { cd = cdStr.tointeger(); } catch (e) { cd = -1; }
                local uid = P.getPetMetaField(_it, "uid", "");
                if (cd == today || (uid != "" && P.wasCaredToday(uid, today)))
                    embalmedPetSnap.push([_it, _it.m.Wounds]);
            };
            try
            {
                foreach (bro in ::World.getPlayerRoster().getAll())
                {
                    if (bro == null || ::MSU.isNull(bro))
                        continue;
                    local items = bro.getItems();
                    if (items == null)
                        continue;
                    snapItem(items.getItemAtSlot(::Const.ItemSlot.Accessory));
                    foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                        snapItem(bi);
                }
                foreach (it in ::World.Assets.getStash().getItems())
                    snapItem(it);
            }
            catch (e) {}
        }

        local ret = __original(_worldState);

        // Restore any same-day embalmed undead pet wounds if AC hourly tick decremented them.
        foreach (pair in embalmedPetSnap)
        {
            try { pair[0].m.Wounds = pair[1]; } catch (e) {}
        }

        if (hourChanged)
        {
            try { P.hourlyPetAndArmorTick(1); }
            catch (e) { ::logError("[亡灵主宰·骑兵] 小时坐骑维护失败：" + e); }
        }

        if (this.m.IsConsumingAssets && ("Flags" in ::World) && ::World.Flags != null)
        {
            local stored = ::World.Flags.get(P.LivingCareDayFlag);
            local lastDay = (typeof stored == "bool" || stored == null) ? -1 : stored.tointeger();
            if (lastDay < 0)
            {
                ::World.Flags.set(P.LivingCareDayFlag, today);
            }
            else if (today > lastDay && ::World.getTime().Hours >= 1)
            {
                ::World.Flags.set(P.LivingCareDayFlag, today);
                try { P.dailyLivingMaintenance(today); }
                catch (e) { ::logError("[亡灵主宰·骑兵] 每日活物坐骑维护失败：" + e); }
            }
        }
        return ret;
    };
});

// ───────────────────────── Mount Item Tooltip & EIMO Auto-Sell Protection ─────────────────────────
mod.hook("scripts/items/misc/pale_mount_item", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local rec = this.m.PaleMountRecord;
        if (P.isPetMountRecord(rec))
        {
            local sum = P.getPetSummary(rec);
            local champTag = M.isChampRecord(rec) ? "[color=#d8a848]★ 冠军[/color]·" : "";
            ret.push({
                id = 64,
                type = "text",
                icon = "ui/icons/special.png",
                text = "宠物来源：" + champTag + sum.Name + "（" + sum.Level + " 级，可解鞍还原；缚骨将永久失去等级与特质）"
            });
        }
        return ret;
    };
});

// Prevent EIMO auto-sell from ever selling pet-sourced mount items (guarded against missing method/load order).
if (::Hooks.hasMod("mod_EIMO") || ("EIMO" in ::Const))
{
    mod.hook("scripts/items/item", function(q)
    {
        if (!("isSetForSale" in q))
            return;
        q.isSetForSale = @(__original) function()
        {
            if (this.m.ID == M.MountItemID)
            {
                local rec = null;
                try { rec = this.m.PaleMountRecord; } catch (e) { rec = null; }
                if (P.isPetMountRecord(rec))
                    return false;
            }
            return __original();
        };
    });
}
