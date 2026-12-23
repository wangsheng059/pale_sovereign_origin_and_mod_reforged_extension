// Pale Sovereign Cavalry UI Backend (§4.10 Mount Prep Panel & §3.8 Tactical Charge Preview / Threat Tooltip).
// Universal hooks (tactical charge preview, landing selector, enemy cavalry threat tooltip, and UI bridges)
// are NOT gated by ::PaleSovereign.isActive() so all campaign origins receive full cavalry UI support.
// Only the Pale Sovereign camp entry page ("x_mounts_prep") is registered when S.addPage is present.
local S = ::PaleSovereign;
local M = S.Mounts;
local mod = S.Mod;

local U = {
    Version = 1,
    TxEpoch = 1,
    PageSize = 9,
    ChargeHover = {
        Active = false,
        ActorID = 0,
        SkillID = "",
        TargetTileID = -1,
        PlanIndex = 0,
        LandingID = null,
        HudHovered = false
    }
};
M.UI <- U;

// ---------------------------------------------------------------------------
// 1. Safe General Helpers (WeakTableRef / Inherited Fields / Resource Queries)
// ---------------------------------------------------------------------------

U.unwrap <- function( _obj )
{
    if (_obj == null || ::MSU.isNull(_obj))
        return null;
    return _obj instanceof ::WeakTableRef ? _obj.get() : _obj;
};

U.isInCombat <- function()
{
    try
    {
        return ("Tactical" in ::getroottable()) && ::Tactical != null && ::Tactical.isActive();
    }
    catch (e)
    {
        return false;
    }
};

U.isPaleOrigin <- function()
{
    try
    {
        return ("isActive" in S) && S.isActive();
    }
    catch (e)
    {
        return false;
    }
};

U.safeStr <- function( _val, _fallback = "" )
{
    if (_val == null)
        return _fallback;
    return typeof _val == "string" ? _val : ("" + _val);
};

U.itemIconPath <- function( _rel )
{
    if (typeof _rel != "string" || _rel.len() == 0)
        return "";
    return "ui/items/" + _rel;
};

U.shortUID <- function( _uid )
{
    if (typeof _uid != "string" || _uid.len() == 0)
        return "";
    local dash = _uid.find("-");
    if (dash != null && dash > 0)
        return "#" + _uid.slice(0, dash);
    return "#" + (_uid.len() > 8 ? _uid.slice(0, 8) : _uid);
};

U.dirLabel <- function( _dir )
{
    local labels = ["正北", "东北", "东南", "正南", "西南", "西北"];
    if (_dir >= 0 && _dir < labels.len())
        return labels[_dir];
    return "侧翼";
};

U.terrainName <- function( _type )
{
    local t = ::Const.Tactical.TerrainType;
    if (_type == t.PavedGround) return "铺路";
    if (_type == t.FlatGround) return "平地";
    if (_type == t.RoughGround) return "崎岖地";
    if (_type == t.Sand) return "沙地";
    if (_type == t.Forest) return "林地";
    if (_type == t.Swamp) return "沼泽";
    if (_type == t.ShallowWater || _type == t.DeepWater) return "水域";
    if (_type == t.Impassable) return "障碍";
    return "地形";
};

U.countStashItemByID <- function( _itemID )
{
    local total = 0;
    try
    {
        local stash = ::World.Assets.getStash();
        if (stash == null)
            return 0;
        foreach (item in stash.getItems())
        {
            if (item == null)
                continue;
            local id = "";
            try { id = item.getID(); } catch (e) { id = ""; }
            if (id == _itemID)
                ++total;
        }
    }
    catch (e) {}
    return total;
};

U.getStashStats <- function()
{
    local out = { EmptySlots = 0, Capacity = 0, Used = 0 };
    try
    {
        local stash = ::World.Assets.getStash();
        if (stash != null)
        {
            out.EmptySlots = stash.getNumberOfEmptySlots();
            out.Capacity = stash.getCapacity();
            out.Used = out.Capacity - out.EmptySlots;
        }
    }
    catch (e) {}
    return out;
};

U.getResources <- function()
{
    local stashInfo = this.getStashStats();
    local isPale = this.isPaleOrigin();
    local oath = 0;
    local reserve = 0;
    local reserveCap = 0;
    if (isPale)
    {
        try { oath = ("oath" in S) ? S.oath() : 0; } catch (e) {}
        try { reserve = ("get" in S) ? S.get("Reserve") : 0; } catch (e) {}
        try { reserveCap = ("reserveLimit" in S) ? S.reserveLimit() : 60; } catch (e) {}
    }
    local money = 0;
    try { money = ::World.Assets.getMoney(); } catch (e) {}
    local pendingCount = 0;
    local carrionCount = 0;
    try { pendingCount = M.getPending().len(); } catch (e) {}
    try { carrionCount = M.getCarrion().len(); } catch (e) {}
    return {
        IsPaleOrigin = isPale,
        Oath = oath,
        Chains = this.countStashItemByID("misc.pale_chain"),
        Jade = this.countStashItemByID("misc.pale_jade"),
        Reserve = reserve,
        ReserveCap = reserveCap,
        Money = money,
        EmptySlots = stashInfo.EmptySlots,
        StashCap = stashInfo.Capacity,
        PendingCount = pendingCount,
        CarrionCount = carrionCount
    };
};

// Five exact Lich King grave-goods recall options from §4.9 (strictly separated by item ID).
U.getLichGraveGoodsOptions <- function()
{
    local specs = [
        { Key = "ancient_gold_coins", ItemID = "misc.ancient_gold_coins", Name = "古代金币", Need = 1, RefValue = 875 },
        { Key = "golden_chalice", ItemID = "misc.golden_chalice", Name = "金杯（金色圣杯 / 黄金餐杯）", Need = 1, RefValue = 980 },
        { Key = "silverware", ItemID = "misc.silverware", Name = "银器", Need = 2, RefValue = 700 },
        { Key = "silver_bowl", ItemID = "misc.silver_bowl", Name = "银碗（银质礼碗）", Need = 2, RefValue = 980 },
        { Key = "signet_ring", ItemID = "misc.signet_ring", Name = "纹章戒指", Need = 3, RefValue = 735 }
    ];
    local out = [];
    foreach (sp in specs)
    {
        local held = this.countStashItemByID(sp.ItemID);
        out.push({
            key = sp.Key,
            itemID = sp.ItemID,
            name = sp.Name,
            need = sp.Need,
            held = held,
            refValue = sp.RefValue,
            canPay = (held >= sp.Need)
        });
    }
    return out;
};

U.findBroByID <- function( _broID )
{
    if (_broID == null)
        return null;
    local targetID = typeof _broID == "integer" ? _broID : _broID.tointeger();
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro != null && !::MSU.isNull(bro) && bro.getID() == targetID)
                return bro;
        }
    }
    catch (e) {}
    return null;
};

// ---------------------------------------------------------------------------
// 2. Safe Adapter Layer for M.Coffins & M.Pets (@coffin-pet-worker)
// ---------------------------------------------------------------------------

U.hasCoffinModule <- function()
{
    return ("Coffins" in M) && M.Coffins != null;
};

U.hasPetModule <- function()
{
    return ("Pets" in M) && M.Pets != null;
};

U.collectAllCoffinItems <- function()
{
    // Prefer M.Coffins.collectAllCoffins (frozen #13 API) when available so goblin/orc undead coffins match §4.9.
    if (this.hasCoffinModule())
    {
        foreach (fnName in ["collectAllCoffins", "collectAll", "getAllCoffins", "listCoffins"])
        {
            if (fnName in M.Coffins && typeof M.Coffins[fnName] == "function")
            {
                try
                {
                    local res = fnName == "collectAllCoffins" ? M.Coffins[fnName](false) : M.Coffins[fnName]();
                    if (typeof res == "array")
                    {
                        local normalized = [];
                        local seenItems = [];
                        foreach (entry in res)
                        {
                            if (entry == null)
                                continue;
                            local it = (typeof entry == "table" && "Item" in entry) ? entry.Item : entry;
                            if (it == null)
                                continue;
                            local dup = false;
                            foreach (prev in seenItems)
                                if (::MSU.isEqual(prev, it)) { dup = true; break; }
                            if (dup)
                                continue;
                            seenItems.push(it);
                            local loc = (typeof entry == "table" && "Location" in entry) ? entry.Location : "";
                            local role = (typeof entry == "table" && "Role" in entry) ? entry.Role
                                : (loc == "main" ? "出战主勇士" : (loc == "reserve" ? "已登记候补" : (loc == "stash" ? "战团仓库" : "随队佩戴")));
                            local roleKey = (typeof entry == "table" && "RoleKey" in entry) ? entry.RoleKey : (loc != "" ? loc : "stash");
                            local holderID = 0;
                            if (typeof entry == "table" && "HolderBroID" in entry)
                                holderID = entry.HolderBroID;
                            else if (typeof entry == "table" && "Actor" in entry && entry.Actor != null)
                            {
                                local act = this.unwrap(entry.Actor);
                                if (act != null)
                                    try { holderID = act.getID(); } catch (e0) {}
                            }
                            else if (typeof entry == "table" && "Owner" in entry && entry.Owner != null)
                            {
                                local own = this.unwrap(entry.Owner);
                                if (own != null)
                                    try { holderID = own.getID(); } catch (e1) {}
                            }
                            normalized.push({ Item = it, Role = role, RoleKey = roleKey, HolderBroID = holderID });
                        }
                        // Also append living/beast saddleable companions from M.Pets if not already listed
                        if (this.hasPetModule() && "isCompanionItem" in M.Pets)
                        {
                            local appendCompanion = function( _item, _role, _roleKey, _holderBroID )
                            {
                                if (_item == null || !M.Pets.isCompanionItem(_item))
                                    return;
                                foreach (prev in seenItems)
                                    if (::MSU.isEqual(prev, _item))
                                        return;
                                seenItems.push(_item);
                                normalized.push({ Item = _item, Role = _role, RoleKey = _roleKey, HolderBroID = _holderBroID });
                            };
                            try
                            {
                                foreach (bro in ::World.getPlayerRoster().getAll())
                                {
                                    if (bro == null || ::MSU.isNull(bro)) continue;
                                    local acc = bro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                                    if (acc != null) appendCompanion(acc, bro.getName() + " 佩戴", "bro", bro.getID());
                                }
                                foreach (stItem in ::World.Assets.getStash().getItems())
                                    if (stItem != null) appendCompanion(stItem, "战团仓库", "stash", 0);
                            }
                            catch (ePet) {}
                        }
                        return normalized;
                    }
                }
                catch (e) { ::logWarning("[PaleSovereign][MountsUI] Coffins." + fnName + " failed: " + e); }
            }
        }
    }

    // Fallback scan across mentor accessory, all brothers' accessory/bag, and stash.
    // Uses BGP.NecroPet.isOwnItem (NOT only S.isCoffin) so orc/goblin undead coffins are included per §4.9.
    local out = [];
    local seen = [];
    local isOwnPetItem = function( _item )
    {
        if (_item == null)
            return false;
        try
        {
            if ("BGP" in ::getroottable() && "NecroPet" in ::BGP && ::BGP.NecroPet.isOwnItem(_item))
                return true;
        }
        catch (e) {}
        try
        {
            if ("isCoffin" in S && S.isCoffin(_item))
                return true;
        }
        catch (e2) {}
        // Also detect beast companion items when Accessories / Companions mod is active (direct try-read, no `in .m`).
        try
        {
            local _t = _item.getType();
            local _a = _item.m.Attributes;
            local _l = _item.m.Level;
            if (_t != null && _a != null && _l != null)
                return true;
        }
        catch (e3) {}
        return false;
    };

    local pushUnique = function( _item, _role, _roleKey, _holderBroID )
    {
        if (!isOwnPetItem(_item))
            return;
        foreach (prev in seen)
            if (::MSU.isEqual(prev, _item))
                return;
        seen.push(_item);
        out.push({ Item = _item, Role = _role, RoleKey = _roleKey, HolderBroID = _holderBroID });
    };

    try
    {
        local main = ("mainPet" in S) ? S.mainPet() : null;
        local chief = ("chief" in S) ? S.chief() : null;
        if (main != null)
            pushUnique(main, "出战主勇士", "main", chief != null ? chief.getID() : 0);
        local reserve = ("reservePet" in S) ? S.reservePet() : null;
        if (reserve != null)
            pushUnique(reserve, "已登记候补", "reserve", 0);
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
            local acc = null;
            try { acc = items.getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e1) { acc = null; }
            if (acc != null)
                pushUnique(acc, bro.getName() + " 佩戴", "bro", bro.getID());
            try
            {
                foreach (bagItem in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    if (bagItem != null)
                        pushUnique(bagItem, bro.getName() + " 背包", "bro_bag", bro.getID());
            }
            catch (e2) {}
        }
    }
    catch (e) {}

    try
    {
        foreach (item in ::World.Assets.getStash().getItems())
            if (item != null)
                pushUnique(item, "战团仓库", "stash", 0);
    }
    catch (e) {}

    return out;
};

U.coffinStableKey <- function( _item, _fallbackIdx )
{
    local pid = 0;
    try { pid = _item.m.PaleID; } catch (e) { pid = 0; }
    if (typeof pid == "integer" && pid > 0)
        return "pale:" + pid;
    local instID = "";
    try { instID = "" + _item.getInstanceID(); } catch (e) { instID = ""; }
    if (instID != "")
        return "inst:" + instID;
    return "idx:" + _fallbackIdx;
};

U.estimateCoffinWeight <- function( _item )
{
    if (this.hasCoffinModule())
    {
        if ("getCoffinWeight" in M.Coffins)
        {
            try
            {
                local w = M.Coffins.getCoffinWeight(_item);
                if (typeof w == "table" && "Weight" in w)
                    return w.Weight.tointeger();
                if (typeof w == "integer" || typeof w == "float")
                    return w.tointeger();
            }
            catch (e0) {}
        }
        if ("getWeight" in M.Coffins)
        {
            try { return M.Coffins.getWeight(_item).tointeger(); } catch (e1) {}
        }
    }
    local weight = 0;
    try
    {
        local rawGear = _item.m.BGP_Gear;
        if (typeof rawGear == "string" && rawGear.len() > 0)
        {
            foreach (entry in ::split(rawGear, ";"))
            {
                if (entry.len() < 3 || entry.slice(0, 2) != "S:")
                    continue;
                local script = entry.slice(2);
                local gearItem = null;
                try { gearItem = ::new(script); } catch (e1) { gearItem = null; }
                if (gearItem == null)
                    continue;
                local slot = -1;
                try { slot = gearItem.getSlotType(); } catch (e2) { slot = -1; }
                if (slot == ::Const.ItemSlot.Body || slot == ::Const.ItemSlot.Head)
                {
                    local modStam = 0;
                    try { modStam = gearItem.getStaminaModifier(); } catch (e3) { try { modStam = gearItem.m.StaminaModifier; } catch (e4) { modStam = 0; } }
                    if (modStam < 0)
                        weight -= modStam;
                }
            }
        }
    }
    catch (e) {}
    return weight.tointeger();
};

U.getCoffinSpeciesShort <- function( _item )
{
    try
    {
        local pt = _item.getType();
        if ("BGP" in ::getroottable() && "NecroPet" in ::BGP && pt in ::BGP.NecroPet.TypeDefs)
            return ::BGP.NecroPet.TypeDefs[pt].Short;
    }
    catch (e) {}
    return "";
};

U.getCoffinSpeciesName <- function( _item )
{
    try
    {
        local pt = _item.getType();
        if ("BGP" in ::getroottable() && "NecroPet" in ::BGP && pt in ::BGP.NecroPet.TypeDefs)
            return ::BGP.NecroPet.TypeDefs[pt].Name;
    }
    catch (e) {}
    return "亡灵宠物";
};

U.queryCoffinMountInfo <- function( _item, _fallbackIdx, _holderBroID = 0, _roleKey = "stash" )
{
    local key = this.coffinStableKey(_item, _fallbackIdx);
    local pid = 0;
    try { pid = _item.m.PaleID; } catch (e) { pid = 0; }
    local name = "亡灵棺椁";
    try { name = _item.m.Name; } catch (e) {}
    local level = 1;
    try { level = _item.m.Level; } catch (e) {}
    local wounds = 0;
    try { wounds = ::Math.round(_item.m.Wounds).tointeger(); } catch (e) {}
    local icon = "";
    try
    {
        local rawIcon = _item.getIcon();
        if (typeof rawIcon == "string" && rawIcon.len() > 0)
            icon = "ui/items/" + rawIcon;
    }
    catch (e) {}
    local isLich = false;
    try { isLich = ("isLich" in S) && S.isLich(_item); } catch (e) {}
    local speciesShort = this.getCoffinSpeciesShort(_item);
    local speciesName = this.getCoffinSpeciesName(_item);
    local weight = this.estimateCoffinWeight(_item);

    local info = {
        coffinKey = key,
        paleID = pid,
        name = name,
        speciesShort = speciesShort,
        speciesName = speciesName,
        level = level,
        wounds = wounds,
        icon = icon,
        isLich = isLich,
        weight = weight,
        coffinAPIReady = this.hasCoffinModule(),
        petAPIReady = this.hasPetModule(),
        canRide = false,
        rideBlockReason = "待棺椁配骑模块载入",
        allowedFamilies = [],
        maxTier = 0,
        needsChainUnlock = false,
        needsTier3Unlock = false,
        hasOriginalMount = false,
        originalMountLocked = false,
        hasLichSteed = false,
        lichRecallAvailable = false,
        lichRecallOptions = isLich ? this.getLichGraveGoodsOptions() : [],
        dismountLocked = false,
        boundRecord = null,
        parkedRecord = null,
        parkedArmor = null,
        rides = true,
        canSaddleAsMount = false,
        saddleInfo = null,
        saddleBlockReason = "",
        saddleTargetName = "",
        saddleCostText = ""
    };

    // Query M.Coffins (aligned with frozen #13 API: getMountSummary / getCoffinPrototype / canRecallLichSteed / getLichSteedOptions)
    if (this.hasCoffinModule())
    {
        try
        {
            if ("getMountSummary" in M.Coffins)
            {
                local sum = M.Coffins.getMountSummary(_item);
                if (typeof sum == "table")
                {
                    if ("ActiveRecord" in sum) info.boundRecord = sum.ActiveRecord;
                    else if ("BoundRecord" in sum) info.boundRecord = sum.BoundRecord;
                    else if ("Record" in sum) info.boundRecord = sum.Record;

                    if ("Weight" in sum && typeof sum.Weight == "integer") info.weight = sum.Weight;
                    if ("Prototype" in sum && typeof sum.Prototype == "table")
                    {
                        local proto = sum.Prototype;
                        info.canRide = ("Role" in proto && proto.Role == "rider");
                        info.rideBlockReason = info.canRide ? "" : (("Reason" in proto && typeof proto.Reason == "string") ? proto.Reason : "该原型不支持配骑");
                        if ("IsLich" in proto && proto.IsLich) info.isLich = true;
                        if ("AllowedFamilies" in proto && typeof proto.AllowedFamilies == "table")
                        {
                            local fArr = [];
                            local maxT = 0;
                            foreach (fk, bounds in proto.AllowedFamilies)
                            {
                                fArr.push(fk);
                                if (typeof bounds == "array" && bounds.len() >= 2 && bounds[1] > maxT)
                                    maxT = bounds[1];
                            }
                            info.allowedFamilies = fArr;
                            info.maxTier = maxT;
                        }
                    }
                    else
                    {
                        if ("CanRide" in sum) info.canRide = (sum.CanRide == true);
                        if ("Reason" in sum && typeof sum.Reason == "string") info.rideBlockReason = sum.Reason;
                    }

                    if ("UnlockBase" in sum) info.needsChainUnlock = (!info.isLich && sum.UnlockBase != true);
                    if ("UnlockTier3" in sum) info.needsTier3Unlock = (!info.isLich && sum.UnlockTier3 != true);
                    if ("MountLocked" in sum) info.originalMountLocked = (sum.MountLocked == true);
                    else if ("Locked" in sum) info.originalMountLocked = (sum.Locked == true);
                    if ("Mode" in sum && sum.Mode == "native") info.hasOriginalMount = true;
                    if ("HasLichSteed" in sum) info.hasLichSteed = (sum.HasLichSteed == true);
                    if ("LichSteedParked" in sum && sum.LichSteedParked && "LichSteedRecord" in sum)
                        info.parkedRecord = sum.LichSteedRecord;
                    else if ("ParkedRecord" in sum)
                        info.parkedRecord = sum.ParkedRecord;
                    if ("ParkedNativeArmor" in sum && sum.ParkedNativeArmor != null)
                        info.parkedArmor = sum.ParkedNativeArmor;
                    else if ("ParkedArmor" in sum)
                        info.parkedArmor = sum.ParkedArmor;
                    if ("BrokenLock" in sum) info.dismountLocked = (sum.BrokenLock == true);
                    else if ("DismountLocked" in sum) info.dismountLocked = (sum.DismountLocked == true);
                    if ("Rides" in sum) info.rides = (sum.Rides == true);
                    if ("CanRecallLichSteed" in sum) info.lichRecallAvailable = (sum.CanRecallLichSteed == true);
                }
            }
            else if ("describeCoffin" in M.Coffins)
            {
                local desc = M.Coffins.describeCoffin(_item);
                if (typeof desc == "table")
                    foreach (k, v in desc)
                        info[k] <- v;
            }
            else
            {
                if ("getRecord" in M.Coffins) info.boundRecord = M.Coffins.getRecord(_item);
                else if ("getMountRecord" in M.Coffins) info.boundRecord = M.Coffins.getMountRecord(_item);
                if ("getParkedRecord" in M.Coffins) info.parkedRecord = M.Coffins.getParkedRecord(_item);
                if ("getParkedArmor" in M.Coffins) info.parkedArmor = M.Coffins.getParkedArmor(_item);
            }

            if (isLich && "canRecallLichSteed" in M.Coffins)
            {
                local rCheck = M.Coffins.canRecallLichSteed(_item);
                if (typeof rCheck == "bool")
                    info.lichRecallAvailable = rCheck;
                else if (typeof rCheck == "table" && "OK" in rCheck)
                    info.lichRecallAvailable = (rCheck.OK == true);
            }
            if (isLich && "getLichSteedOptions" in M.Coffins)
            {
                local opts = M.Coffins.getLichSteedOptions();
                if (typeof opts == "array" && opts.len() > 0)
                {
                    local mapped = [];
                    foreach (o in opts)
                    {
                        if (typeof o != "table") continue;
                        local oKey = ("Key" in o) ? o.Key : (("key" in o) ? o.key : "");
                        local oID = ("ID" in o) ? o.ID : (("ItemID" in o) ? o.ItemID : (("itemID" in o) ? o.itemID : ""));
                        local oNeed = ("Need" in o) ? o.Need : (("Count" in o) ? o.Count : (("need" in o) ? o.need : 1));
                        local oHeld = ("HaveTotal" in o) ? o.HaveTotal : (("Held" in o) ? o.Held : (oID != "" ? this.countStashItemByID(oID) : 0));
                        local oNorm = ("HaveNormal" in o) ? o.HaveNormal : oHeld;
                        local oFav = ("HaveFavorite" in o) ? o.HaveFavorite : 0;
                        local oName = ("Name" in o) ? o.Name : (("Label" in o) ? o.Label : (("name" in o) ? o.name : oKey));
                        mapped.push({
                            key = oKey,
                            itemID = oID,
                            name = oName,
                            need = oNeed,
                            held = oHeld,
                            haveNormal = oNorm,
                            haveFavorite = oFav,
                            needsFavConfirm = ("NeedsFavoriteConfirm" in o) ? (o.NeedsFavoriteConfirm == true) : false,
                            canPay = ("CanPay" in o) ? (o.CanPay == true) : (oHeld >= oNeed)
                        });
                    }
                    if (mapped.len() > 0)
                        info.lichRecallOptions = mapped;
                }
            }
        }
        catch (e)
        {
            ::logWarning("[PaleSovereign][MountsUI] queryCoffinMountInfo failed: " + e);
        }
    }

    // Query M.Pets for §4.8 beast/undead pet saddling (frozen #13 API: getSaddleMapping / getSaddleCost / canSaddle)
    if (this.hasPetModule())
    {
        try
        {
            local mapping = ("getSaddleMapping" in M.Pets) ? M.Pets.getSaddleMapping(_item) : null;
            if (mapping != null && typeof mapping == "table" && "Eligible" in mapping && mapping.Eligible)
            {
                local targetDef = ("MountID" in mapping && mapping.MountID in M.Mounts) ? M.Mounts[mapping.MountID] : null;
                info.saddleTargetName = targetDef != null ? targetDef.Name : (("MountID" in mapping) ? mapping.MountID : "");
                local cost = ("getSaddleCost" in M.Pets) ? M.Pets.getSaddleCost(_item) : null;
                if (cost != null && typeof cost == "table")
                {
                    local parts = [];
                    if ("Money" in cost && cost.Money > 0) parts.push(cost.Money + " 克朗");
                    if ("Reserve" in cost && cost.Reserve > 0) parts.push(cost.Reserve + " 尸骸");
                    if ("Jade" in cost && cost.Jade > 0) parts.push(cost.Jade + " 魂玉");
                    info.saddleCostText = parts.len() > 0 ? this.joinArr(parts, " + ") : "免费（已付过同阶上鞍费）";
                }
                local holderBro = _holderBroID > 0 ? this.findBroByID(_holderBroID) : null;
                local fromStash = (_roleKey == "stash" || holderBro == null);
                local sr = M.Pets.canSaddle(holderBro, _item, fromStash ? { FromStash = true } : null);
                if (typeof sr == "table")
                {
                    info.canSaddleAsMount = ("OK" in sr) ? (sr.OK == true) : false;
                    info.saddleBlockReason = ("Reason" in sr) ? sr.Reason : "";
                    info.saddleInfo = {
                        ok = info.canSaddleAsMount,
                        reason = info.saddleBlockReason,
                        mountID = ("MountID" in sr) ? sr.MountID : "",
                        tier = ("Tier" in sr) ? sr.Tier : 0,
                        fromStash = fromStash
                    };
                }
            }
        }
        catch (e) {}
    }

    if (info.boundRecord != null)
        info.rides = ("Rides" in info.boundRecord) ? info.boundRecord.Rides : info.rides;

    return info;
};

U.joinArr <- function( _arr, _sep )
{
    local out = "";
    foreach (i, v in _arr)
        out += (i == 0 ? "" : _sep) + v;
    return out;
};

// ---------------------------------------------------------------------------
// 3. Pure Combat Stats & Skill Delta Preview Engine
// ---------------------------------------------------------------------------

U.formatRecordSummary <- function( _rec )
{
    if (_rec == null || !M.isKnown(_rec))
        return null;
    local def = M.Mounts[_rec.Mount];
    local fam = M.Families[def.Family];
    local armorDef = (_rec.Armor != "" && _rec.Armor in M.Armors) ? M.Armors[_rec.Armor] : null;
    return {
        uid = _rec.UID,
        shortUid = this.shortUID(_rec.UID),
        mountID = _rec.Mount,
        name = M.nameOf(_rec),
        baseName = def.Name,
        family = def.Family,
        familyName = fam.Name,
        tier = def.Tier,
        undead = def.Undead,
        consecrated = def.Consecrated,
        dur = _rec.Dur,
        durMax = _rec.DurMax,
        baseDurMax = def.Durability,
        rides = _rec.Rides,
        wreck = _rec.Wreck,
        source = _rec.Source,
        factoryGiven = _rec.FactoryGiven,
        icon = this.itemIconPath(def.Icon),
        value = def.Value + (armorDef != null ? armorDef.Value : 0),
        traits = clone def.TraitText,
        armorID = _rec.Armor,
        armorUID = _rec.ArmorUID,
        armorShortUid = this.shortUID(_rec.ArmorUID),
        armorName = armorDef != null ? armorDef.Name : "",
        armorClass = armorDef != null ? armorDef.Class : "",
        armorClassName = armorDef != null ? M.ArmorClasses[armorDef.Class].Name : "",
        armorVal = _rec.ArmorVal,
        armorMax = armorDef != null ? armorDef.Armor : 0,
        armorCondition = armorDef != null ? M.armorCondition(_rec.Armor, _rec.ArmorVal) : "",
        armorIcon = armorDef != null ? this.itemIconPath(armorDef.Icon) : "",
        armorBoneRepair = armorDef != null ? armorDef.BoneRepair : false,
        armorLocked = (("ArmorLocked" in _rec) && _rec.ArmorLocked)
            || ((_rec.Source == "native" || _rec.Source == "captured_original" || _rec.Source == "lich_steed") && (_rec.ArmorUID == "" || _rec.ArmorUID.find("locked_") == 0)),
        isPetOrigin = (this.hasPetModule() && "isPetMountRecord" in M.Pets) ? M.Pets.isPetMountRecord(_rec) : (_rec.Source == "pet")
    };
};

U.formatArmorSummary <- function( _armorRec )
{
    if (_armorRec == null || !(_armorRec.Armor in M.Armors))
        return null;
    local def = M.Armors[_armorRec.Armor];
    local famNames = [];
    foreach (fid in def.Families)
        if (fid in M.Families)
            famNames.push(M.Families[fid].Name);
    return {
        uid = _armorRec.UID,
        shortUid = this.shortUID(_armorRec.UID),
        armorID = _armorRec.Armor,
        name = def.Name,
        classKey = def.Class,
        className = M.ArmorClasses[def.Class].Name,
        families = clone def.Families,
        familyNames = famNames,
        minTier = def.MinTier,
        undeadOnly = def.UndeadOnly,
        consecrated = def.Consecrated,
        boneRepair = def.BoneRepair,
        val = _armorRec.Val,
        maxVal = def.Armor,
        condition = M.armorCondition(_armorRec.Armor, _armorRec.Val),
        icon = this.itemIconPath(def.Icon),
        value = def.Value,
        chargeFatigue = def.ChargeFatigue,
        chargeRange = def.ChargeRange,
        initiative = def.Initiative,
        traits = clone def.TraitText,
        source = _armorRec.Source
    };
};

// Pure preview of combat stats, mobility, tax, charge profile & skill changes for any rider + mount + armor + rides flag.
U.computeRidePreview <- function( _riderInfo, _mountRec, _armorRec, _rides )
{
    local weight = _riderInfo.weight;
    local twoHanded = _riderInfo.twoHanded;
    local hasCombat = _riderInfo.hasCombat;
    local hasArchery = _riderInfo.hasArchery;
    local hasTrample = _riderInfo.hasTrample;
    local hasWheel = _riderInfo.hasWheel;
    local hasHooves = _riderInfo.hasHooves;
    local isGhost = _riderInfo.isGhost;
    local isSpectral = _riderInfo.isSpectral;
    local isMentor = _riderInfo.kind == "mentor";
    local isCoffin = ("isCoffin" in _riderInfo) && _riderInfo.isCoffin;

    local footRestored = [
        "步行持矛/长柄拒马：无视敌骑乘触及，坐骑耐久损耗 ×1.35",
        "步行持矛被动迎刺：0 AP / 0 疲劳拦截冲锋，距离、阶值与冲速归零，重量减半",
        "步行持长柄截杀：对已冲锋骑兵命中 +10%",
        "恢复可用技能：「斩马」「矛墙」「疾跑」「暗夜飞行」「撕裂扑击」「幽冥穿行」",
        "取消骑乘远程防御 −10 与主/副手武器 +1 AP 骑乘税"
    ];

    if (_mountRec == null || !M.isKnown(_mountRec))
    {
        return {
            hasMount = false,
            riding = false,
            modeKey = "foot",
            modeLabel = "步战（未配坐骑）",
            modeReason = "未绑定坐骑，以步兵形态出战。",
            weight = weight,
            weightLimit = M.WeightLimit,
            weightOver = false,
            dur = 0,
            durMax = 0,
            share = 0,
            reachBonus = 0,
            rdefDelta = 0,
            mdefDelta = 0,
            initDelta = 0,
            staminaDelta = 0,
            fatRecDelta = 0,
            light = false,
            moveNote = "常规步行移动",
            taxNote = "无骑乘行动点税",
            chargeRange = 0,
            chargeAP = 0,
            chargeFatigue = 0,
            ramSteps = [],
            gainedSkills = [],
            disabledSkills = [],
            footRestored = footRestored,
            warnings = []
        };
    }

    local def = M.Mounts[_mountRec.Mount];
    local fam = M.Families[def.Family];
    local armorID = _armorRec != null ? _armorRec.Armor : _mountRec.Armor;
    local armorVal = _armorRec != null ? _armorRec.Val : _mountRec.ArmorVal;
    local armorDef = (armorID != "" && armorID in M.Armors) ? M.Armors[armorID] : null;
    local activeArmor = (armorDef != null && armorVal > 0) ? armorDef : null;

    local warnings = [];
    local canActuallyRide = _rides;
    if (_mountRec.Wreck || _mountRec.Dur <= 0)
    {
        canActuallyRide = false;
        warnings.push("坐骑处于残骸状态（耐久归零/未修复），修复前无法骑乘。");
    }
    local weightOver = fam.LimitWeight && weight > M.WeightLimit;
    if (weightOver)
    {
        canActuallyRide = false;
        warnings.push("甲重 " + weight + " / " + M.WeightLimit + " 超限，" + fam.Name + "无法驮负（出战将强制步行）。");
    }
    if (armorDef != null)
    {
        local armorErr = M.checkArmor(_mountRec.Mount, armorID);
        if (armorErr != null)
            warnings.push("鞍甲不合规：" + armorErr);
        else if (armorVal <= 0)
            warnings.push("鞍甲当前甲值 0（已失效）：不提供挡伤与专属特效，但中重甲代价与轻重骑判定仍保留。");
    }

    // Calculate projected durability max with Iron Hooves (+15%) or Coffin (60% scale)
    local projDurMax = isCoffin
        ? ::Math.max(1, M.floor(def.Durability * 0.6).tointeger())
        : M.maxDurabilityOf(_mountRec.Mount, hasHooves);
    local projDur = M.rescale(_mountRec.Dur, _mountRec.DurMax > 0 ? _mountRec.DurMax : def.Durability, projDurMax);

    local isLight = false;
    local modeReason = "";
    if (fam.Light == "always")
    {
        isLight = true;
        modeReason = fam.Name + "一律为轻骑兵（甲重 " + weight + " / " + M.WeightLimit + "）";
    }
    else if (fam.Light == "never")
    {
        isLight = false;
        modeReason = fam.Name + "一律为重骑兵";
    }
    else
    {
        isLight = (armorDef == null || armorDef.Class == "light") && weight <= M.WeightLimit;
        if (isLight)
            modeReason = "轻骑兵：甲重 " + weight + " / " + M.WeightLimit + "，且坐骑无甲或轻甲";
        else if (weight > M.WeightLimit)
            modeReason = "重骑兵：骑手甲重 " + weight + " 超过 " + M.WeightLimit;
        else
            modeReason = "重骑兵：披挂" + M.ArmorClasses[armorDef.Class].Name + "型鞍甲";
    }

    if (!canActuallyRide)
    {
        local reasonText = !_rides
            ? "已主动切换为步战：保留绑定与鞍甲，不占仓库空格，不提供骑乘加成或惩罚。"
            : (warnings.len() > 0 ? warnings[0] : "当前无法以骑乘形态出战。");
        return {
            hasMount = true,
            riding = false,
            modeKey = _mountRec.Wreck ? "wreck" : "foot_bound",
            modeLabel = _mountRec.Wreck ? "残骸（禁骑）" : (!_rides ? "步战（已绑定坐骑）" : "步行出战（骑乘受阻）"),
            modeReason = reasonText,
            weight = weight,
            weightLimit = M.WeightLimit,
            weightOver = weightOver,
            dur = projDur,
            durMax = projDurMax,
            share = 0,
            reachBonus = 0,
            rdefDelta = 0,
            mdefDelta = 0,
            initDelta = 0,
            staminaDelta = 0,
            fatRecDelta = 0,
            light = isLight,
            moveNote = "常规步行移动（已绑定 " + def.Name + "，保留于营地）",
            taxNote = "无骑乘行动点税",
            chargeRange = 0,
            chargeAP = 0,
            chargeFatigue = 0,
            ramSteps = [],
            gainedSkills = [],
            disabledSkills = [],
            footRestored = footRestored,
            warnings = warnings
        };
    }

    local riderType = isSpectral ? "spectral" : (isGhost ? "ghost" : "normal");
    local share = M.shareOf(def.Family, riderType);
    local fakeState = {
        Record = { Mount = _mountRec.Mount, Dur = projDur, DurMax = projDurMax, Armor = armorID, ArmorVal = armorVal },
        Mount = def,
        Family = fam
    };

    local chargeRange = M.chargeRange(fakeState);
    local cost = M.chargeCost(fakeState, twoHanded);
    local initDelta = fam.Initiative + (armorDef != null ? armorDef.Initiative : 0);
    local footInit = ("initiative" in _riderInfo && _riderInfo.initiative != null) ? _riderInfo.initiative : 0;
    // 冲速在付清冲锋疲劳后才算，预览同样扣掉
    local initRate = ("initiativeRate" in _riderInfo && _riderInfo.initiativeRate != null) ? _riderInfo.initiativeRate : 1.0;
    local projInit = footInit > 0 ? ::Math.max(0, footInit + initDelta - (cost != null ? cost.Fatigue * initRate : 0)) : 0;
    local ramSteps = [];
    if (fam.Charge != null && chargeRange >= 2)
    {
        for (local d = 2; d <= chargeRange; ++d)
        {
            local rOut = M.ram({
                Family = def.Family, Tier = def.Tier, Distance = d, WheelBonus = false,
                Turned = false, Startled = false, Hooves = hasHooves, Weight = weight,
                Braced = false, ExtraRam = def.ExtraRam, Initiative = projInit, PincerTier = 0
            });
            ramSteps.push({ dist = d, total = rOut.Total, dVal = rOut.Distance, tVal = rOut.Tier, wVal = rOut.Weight, sVal = rOut.Speed });
        }
    }

    local moveNote = "普通移动疲劳 −50%";
    if (isLight)
        moveNote += "；轻骑前 2 格各返还 1 AP（每格最低 1 AP）";
    if (def.Family == "spider")
        moveNote += "；平/林 2 AP/格、沼泽 3 AP/格、可跨 2 级高差";
    if (def.Family == "camel")
        moveNote += "；沙漠按平地消耗，2 格内惊马";
    if (isSpectral)
        moveNote += "；保留幽魂全地形穿行与跨 3 级高差";
    else if (isGhost)
        moveNote += "；骑实体坐骑期间暂停幽魂穿行，坠马恢复";

    local taxNote = "主/副手武器 +1 AP";
    if (isMentor)
        taxNote = "导师法杖全免税；其他主/副手武器 +1 AP";
    else if (hasCombat && (hasArchery || fam.RangedTaxFree))
        taxNote = "主手近战与远程均免税；副手武器/投网仍 +1 AP";
    else if (hasCombat)
        taxNote = "骑战免主手近战税；主手远程与副手仍 +1 AP";
    else if (fam.RangedTaxFree)
        taxNote = "蛛魔远程免税；主/副手近战与投网仍 +1 AP";
    else if (hasArchery)
        taxNote = "骑射免主手远程税；主/副手近战仍 +1 AP";

    local gained = ["被动「追猎」（每回合首击溃逃目标 +5% 命中）"];
    if (fam.Charge != null)
        gained.push("主动「骑兵冲锋」（每 3 回合一次，最远 " + chargeRange + " 格）");
    if (isSpectral && fam.Charge != null)
        gained.push("主动「灵体贯阵」（与实体冲锋共享冷却，可穿 2 敌）");
    if (def.Family == "wolf")
        gained.push("家族技能「撕咬」（3 AP / 10 疲劳，不吃触及）");
    else if (def.Family == "hyena")
        gained.push("家族技能「食腐」（3 AP，吞尸回复耐久）");
    else if (def.Family == "spider")
        gained.push("家族技能「吐网」（4 AP / 20 疲劳，3 格定身）");
    if (hasWheel)
        gained.push("特技技能「回马」（" + (isLight ? "3 AP / 15 疲劳" : "4 AP / 20 疲劳") + "，无借机脱离）");

    local disabled = ["「斩马」（仅步行可用）", "「矛墙」「剑圣冲锋」「疾跑」"];
    if (isGhost && !isSpectral)
        disabled.push("「幽冥穿行」与幽魂穿行地形表");
    disabled.push("「暗夜飞行」「撕裂扑击」");

    return {
        hasMount = true,
        riding = true,
        modeKey = isLight ? "light" : "heavy",
        modeLabel = isLight ? "轻骑兵" : "重骑兵",
        modeReason = modeReason,
        weight = weight,
        weightLimit = M.WeightLimit,
        weightOver = false,
        dur = projDur,
        durMax = projDurMax,
        share = share,
        reachBonus = fam.Reach,
        rdefDelta = -10,
        mdefDelta = hasCombat ? 3 : 0,
        initDelta = initDelta,
        staminaDelta = def.Tier * 10,
        fatRecDelta = def.Tier,
        light = isLight,
        moveNote = moveNote,
        taxNote = taxNote,
        chargeRange = chargeRange,
        chargeAP = cost != null ? cost.AP : 0,
        chargeFatigue = cost != null ? cost.Fatigue : 0,
        ramSteps = ramSteps,
        gainedSkills = gained,
        disabledSkills = disabled,
        footRestored = [],
        warnings = warnings
    };
};

// ---------------------------------------------------------------------------
// 4. Live Snapshot Builder for Camp Mount Prep UI
// ---------------------------------------------------------------------------

U.buildRiderInfoFromBro <- function( _bro )
{
    local weight = M.getWeight(_bro);
    local main = null;
    try { main = _bro.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand); } catch (e) { main = null; }
    local twoHanded = false;
    local weaponName = "空手";
    local isSpear = false;
    local isPolearm = false;
    if (main != null && main != -1)
    {
        try { weaponName = main.getName(); } catch (e) {}
        try { twoHanded = main.isItemType(::Const.Items.ItemType.TwoHanded); } catch (e) {}
        try { isSpear = M.isSpear(main); } catch (e) {}
        try { isPolearm = M.isPolearm(main); } catch (e) {}
    }
    local bgName = "";
    local isSpectral = false;
    try
    {
        local bg = _bro.getBackground();
        if (bg != null)
        {
            bgName = bg.getNameOnly();
            try { if (bg.m.PaleBranch == "spectral_knight") isSpectral = true; } catch (eBr) {}
            try { if (bg.getID() == "background.pale_spectral_knight") isSpectral = true; } catch (eBr2) {}
        }
    }
    catch (e) {}
    local portrait = "";
    try { portrait = _bro.getImagePath(); } catch (e) { portrait = ""; }
    local grip = M.Visuals.ReinHands.find(M.Visuals.reinHand(_bro));
    local footInit = 0;
    local initRate = 1.0;
    try
    {
        footInit = _bro.getInitiative();
        initRate = _bro.getCurrentProperties().FatigueToInitiativeRate;
        // 已上马的弟兄，主动值里含现骑坐骑的加成；先剥掉，免得预览时再加一次
        local ride = M.getState(_bro);
        if (ride != null && ride.Riding)
        {
            local rideArmor = M.getArmorDef(ride);
            footInit -= ride.Family.Initiative + (rideArmor == null ? 0 : rideArmor.Initiative);
        }
    }
    catch (e) { footInit = 0; }

    return {
        id = _bro.getID(),
        name = _bro.getName(),
        title = _bro.getTitle(),
        bgName = bgName,
        level = _bro.getLevel(),
        kind = M.getRiderKind(_bro),
        isGhost = M.isGhostRider(_bro),
        isSpectral = isSpectral,
        isCoffin = false,
        weight = weight,
        initiative = footInit,
        initiativeRate = initRate,
        portrait = portrait,
        reinHand = isSpectral || grip == null ? -1 : grip,
        weaponName = weaponName,
        twoHanded = twoHanded,
        isSpear = isSpear,
        isPolearm = isPolearm,
        hasCombat = M.hasPerk(_bro, "Combat"),
        hasArchery = M.hasPerk(_bro, "Archery"),
        hasTrample = M.hasPerk(_bro, "Trample"),
        hasWheel = M.hasPerk(_bro, "Wheel"),
        hasHooves = M.hasPerk(_bro, "Hooves")
    };
};

U.buildSnapshot <- function()
{
    local families = [];
    foreach (fid in ["horse", "wolf", "hyena", "boar", "camel", "spider", "hellhound"])
    {
        if (!(fid in M.Families))
            continue;
        local f = M.Families[fid];
        families.push({
            id = f.ID,
            name = f.Name,
            reach = f.Reach,
            share = f.Share,
            initiative = f.Initiative,
            light = f.Light,
            seatDrop = M.Visuals.SeatDrop[f.ID],
            limitWeight = f.LimitWeight,
            hasCharge = f.Charge != null
        });
    }

    local mountCatalog = {};
    foreach (mid, def in M.Mounts)
    {
        local fam = M.Families[def.Family];
        mountCatalog[mid] <- {
            id = mid,
            name = def.Name,
            family = def.Family,
            familyName = fam.Name,
            tier = def.Tier,
            undead = def.Undead,
            consecrated = def.Consecrated,
            durability = def.Durability,
            icon = this.itemIconPath(def.Icon),
            value = def.Value,
            traits = clone def.TraitText
        };
    }

    local armorCatalog = {};
    foreach (aid, def in M.Armors)
    {
        armorCatalog[aid] <- {
            id = aid,
            name = def.Name,
            classKey = def.Class,
            className = M.ArmorClasses[def.Class].Name,
            families = clone def.Families,
            minTier = def.MinTier,
            undeadOnly = def.UndeadOnly,
            consecrated = def.Consecrated,
            boneRepair = def.BoneRepair,
            armor = def.Armor,
            icon = this.itemIconPath(def.Icon),
            value = def.Value,
            chargeFatigue = def.ChargeFatigue,
            chargeRange = def.ChargeRange,
            initiative = def.Initiative,
            traits = clone def.TraitText
        };
    }

    // 1. Roster brothers
    local brothers = [];
    local candidates = [];
    local coffinRiders = [];
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local rInfo = this.buildRiderInfoFromBro(bro);
            local boundRec = M.getBoundRecord(bro);
            local boundFmt = this.formatRecordSummary(boundRec);
            if (boundFmt != null) candidates.push(boundRec);
            local armorRec = (boundRec != null && boundRec.Armor != "")
                ? { Armor = boundRec.Armor, UID = boundRec.ArmorUID, Val = boundRec.ArmorVal, Variant = boundRec.ArmorVariant, CareDay = boundRec.ArmorCareDay, Source = "" }
                : null;
            local rideChecks = {};
            foreach (mid, _def in M.Mounts)
            {
                local chk = M.checkRide(bro, mid);
                rideChecks[mid] <- { ok = chk.OK, reason = chk.Reason };
            }
            rInfo.boundMount <- boundFmt;
            rInfo.rides <- boundRec != null ? boundRec.Rides : true;
            rInfo.rideChecks <- rideChecks;
            rInfo.preview <- this.computeRidePreview(rInfo, boundRec, armorRec, rInfo.rides);
            brothers.push(rInfo);
        }
    }
    catch (e) { ::logError("[PaleSovereign][MountsUI] buildSnapshot brothers failed: " + e); }

    // 2. Coffins & Pets
    local coffins = [];
    try
    {
        local rawCoffins = this.collectAllCoffinItems();
        foreach (idx, entry in rawCoffins)
        {
            local item = entry.Item;
            local holderID = ("HolderBroID" in entry) ? entry.HolderBroID : 0;
            local cInfo = this.queryCoffinMountInfo(item, idx, holderID, entry.RoleKey);
            cInfo.role <- entry.Role;
            cInfo.roleKey <- entry.RoleKey;
            cInfo.holderBroID <- holderID;
            cInfo.boundMount <- this.formatRecordSummary(cInfo.boundRecord);
            cInfo.parkedMount <- this.formatRecordSummary(cInfo.parkedRecord);
            cInfo.parkedArmorFmt <- this.formatArmorSummary(cInfo.parkedArmor);

            local riderProxy = {
                kind = "undead",
                weight = cInfo.weight,
                twoHanded = false,
                hasCombat = false,
                hasArchery = false,
                hasTrample = false,
                hasWheel = false,
                hasHooves = false,
                isGhost = false,
                isSpectral = false,
                isCoffin = true
            };
            local cArmorRec = (cInfo.boundRecord != null && cInfo.boundRecord.Armor != "")
                ? { Armor = cInfo.boundRecord.Armor, UID = cInfo.boundRecord.ArmorUID, Val = cInfo.boundRecord.ArmorVal, Variant = cInfo.boundRecord.ArmorVariant, CareDay = cInfo.boundRecord.ArmorCareDay, Source = "" }
                : null;
            cInfo.preview <- this.computeRidePreview(riderProxy, cInfo.boundRecord, cArmorRec, cInfo.rides);
            // Strip raw record tables before JSON serialization if any nested non-scalar keys exist
            delete cInfo.boundRecord;
            delete cInfo.parkedRecord;
            delete cInfo.parkedArmor;
            coffins.push(cInfo);
            if (cInfo.canRide && cInfo.coffinAPIReady)
                coffinRiders.push({ Item = item, Info = cInfo });
        }
    }
    catch (e) { ::logError("[PaleSovereign][MountsUI] buildSnapshot coffins failed: " + e); }

    // 3. Stash Mounts & Saddle Armors
    local stashMounts = [];
    local stashArmors = [];
    try
    {
        local stash = ::World.Assets.getStash();
        if (stash != null)
        {
            local items = stash.getItems();
            for (local i = 0; i < items.len(); ++i)
            {
                local item = items[i];
                if (item == null)
                    continue;
                local id = "";
                try { id = item.getID(); } catch (e) { id = ""; }
                if (id == M.MountItemID)
                {
                    local rec = null;
                    try { rec = item.getRecord(); } catch (e) { rec = null; }
                    local fmt = this.formatRecordSummary(rec);
                    if (fmt != null)
                    {
                        fmt.stashIdx <- i;
                        fmt.canUnsaddle <- fmt.isPetOrigin && this.hasPetModule();
                        stashMounts.push(fmt);
                        candidates.push(rec);
                    }
                }
                else if (id == M.ArmorItemID)
                {
                    local arec = null;
                    try { arec = item.getRecord(); } catch (e) { arec = null; }
                    local afmt = this.formatArmorSummary(arec);
                    if (afmt != null)
                    {
                        afmt.stashIdx <- i;
                        stashArmors.push(afmt);
                    }
                }
            }
        }
    }
    catch (e) { ::logError("[PaleSovereign][MountsUI] buildSnapshot stash failed: " + e); }

    // Ask the same read-only validator used at Apply. Pet origin, recovery,
    // tier, weight and unlock costs can differ even within one family.
    foreach (pair in coffinRiders)
    {
        local checks = {};
        foreach (rec in candidates)
        {
            local chk = M.Coffins.checkCoffinMount(pair.Item, rec);
            checks[rec.UID] <- { ok = chk.OK, reason = chk.Reason };
        }
        pair.Info.rideChecks <- checks;
    }

    // 4. Pending (full stash overflow) & Carrion (3-day burial queue)
    local pendingOut = [];
    try
    {
        foreach (p in M.getPending())
        {
            if (p.IsArmor)
            {
                local af = this.formatArmorSummary(p.Record);
                if (af != null)
                    pendingOut.push({ isArmor = true, uid = af.uid, shortUid = af.shortUid, name = af.name, summary = "鞍甲 " + af.val + " / " + af.maxVal + "（" + af.condition + "）", icon = af.icon });
            }
            else
            {
                local mf = this.formatRecordSummary(p.Record);
                if (mf != null)
                    pendingOut.push({ isArmor = false, uid = mf.uid, shortUid = mf.shortUid, name = mf.name, summary = mf.familyName + " " + mf.tier + "阶 · 耐久 " + mf.dur + "/" + mf.durMax + (mf.armorName != "" ? (" · 携甲：" + mf.armorName) : ""), icon = mf.icon });
            }
        }
    }
    catch (e) {}

    local carrionOut = [];
    try
    {
        local today = 0;
        try { today = ::World.getTime().Days; } catch (e0) { today = 0; }
        foreach (c in M.getCarrion())
        {
            local mf = this.formatRecordSummary(c.Record);
            if (mf != null)
            {
                local daysLeft = ::Math.max(0, c.Expires - today);
                carrionOut.push({
                    uid = mf.uid,
                    shortUid = mf.shortUid,
                    mountID = mf.mountID,
                    name = mf.baseName,
                    familyName = mf.familyName,
                    tier = mf.tier,
                    expiresDay = c.Expires,
                    daysLeft = daysLeft,
                    icon = mf.icon
                });
            }
        }
    }
    catch (e) {}

    return {
        epoch = this.TxEpoch,
        inCombat = this.isInCombat(),
        pageSize = this.PageSize,
        resources = this.getResources(),
        families = families,
        mountCatalog = mountCatalog,
        armorCatalog = armorCatalog,
        brothers = brothers,
        coffins = coffins,
        stashMounts = stashMounts,
        stashArmors = stashArmors,
        pending = pendingOut,
        carrion = carrionOut,
        hasCoffinAPI = this.hasCoffinModule(),
        hasPetAPI = this.hasPetModule()
    };
};

// ---------------------------------------------------------------------------
// 5. Transactional Draft Engine (Zero-Side-Effect Preview + Atomic Apply/Rollback)
// ---------------------------------------------------------------------------

// Programmatic draft helpers (usable by tests and UI alike).
U.createDraft <- function()
{
    return {
        Epoch = this.TxEpoch,
        Bros = {},
        Coffins = {},
        StashMounts = {},
        Cancelled = false,
        Committed = false
    };
};

U.draftSetBro <- function( _draft, _broID, _spec )
{
    if (_draft == null || _draft.Cancelled || _draft.Committed)
        return false;
    _draft.Bros["" + _broID] <- {
        BroID = typeof _broID == "integer" ? _broID : _broID.tointeger(),
        MountUID = ("MountUID" in _spec && _spec.MountUID != null) ? ("" + _spec.MountUID) : "",
        Rides = ("Rides" in _spec) ? (_spec.Rides == true) : true,
        ArmorUID = ("ArmorUID" in _spec && _spec.ArmorUID != null) ? ("" + _spec.ArmorUID) : "",
        KeepOldArmorOnOldMount = ("KeepOldArmorOnOldMount" in _spec) ? (_spec.KeepOldArmorOnOldMount == true) : true
    };
    return true;
};

U.draftSetStashMount <- function( _draft, _mountUID, _armorUID )
{
    if (_draft == null || _draft.Cancelled || _draft.Committed)
        return false;
    _draft.StashMounts["" + _mountUID] <- {
        MountUID = "" + _mountUID,
        ArmorUID = _armorUID != null ? ("" + _armorUID) : ""
    };
    return true;
};

U.draftSetCoffin <- function( _draft, _coffinKey, _spec )
{
    if (_draft == null || _draft.Cancelled || _draft.Committed)
        return false;
    _draft.Coffins["" + _coffinKey] <- _spec;
    return true;
};

U.cancelDraft <- function( _draft )
{
    if (_draft == null)
        return true;
    _draft.Bros.clear();
    _draft.Coffins.clear();
    _draft.StashMounts.clear();
    _draft.Cancelled = true;
    return true;
};

U.draftToPayload <- function( _draft )
{
    local brosArr = [];
    foreach (_, v in _draft.Bros)
        brosArr.push(v);
    local cofArr = [];
    foreach (k, v in _draft.Coffins)
    {
        local copy = clone v;
        if (!("CoffinKey" in copy))
            copy.CoffinKey <- k;
        cofArr.push(copy);
    }
    local stArr = [];
    foreach (_, v in _draft.StashMounts)
        stArr.push(v);
    return {
        Epoch = _draft.Epoch,
        Bros = brosArr,
        Coffins = cofArr,
        StashMounts = stArr
    };
};

// Normalize incoming JS or Squirrel payload into canonical tables.
U.normalizeTxPayload <- function( _payload )
{
    local out = {
        HasEpoch = false,
        Epoch = 0,
        Bros = [],
        Coffins = [],
        StashMounts = []
    };
    if (_payload == null || typeof _payload != "table")
        return out;
    if ("Epoch" in _payload && _payload.Epoch != null)
    {
        out.HasEpoch = true;
        out.Epoch = typeof _payload.Epoch == "integer" ? _payload.Epoch : _payload.Epoch.tointeger();
    }
    else if ("epoch" in _payload && _payload.epoch != null)
    {
        out.HasEpoch = true;
        out.Epoch = typeof _payload.epoch == "integer" ? _payload.epoch : _payload.epoch.tointeger();
    }

    local rawBros = ("Bros" in _payload) ? _payload.Bros : (("bros" in _payload) ? _payload.bros : []);
    if (typeof rawBros == "array")
    {
        foreach (b in rawBros)
        {
            if (b == null || typeof b != "table") continue;
            local bid = ("BroID" in b) ? b.BroID : (("broId" in b) ? b.broId : null);
            if (bid == null) continue;
            out.Bros.push({
                BroID = typeof bid == "integer" ? bid : bid.tointeger(),
                MountUID = this.safeStr(("MountUID" in b) ? b.MountUID : (("mountUid" in b) ? b.mountUid : ""), ""),
                Rides = ("Rides" in b) ? (b.Rides == true) : (("rides" in b) ? (b.rides == true) : true),
                ArmorUID = this.safeStr(("ArmorUID" in b) ? b.ArmorUID : (("armorUid" in b) ? b.armorUid : ""), ""),
                KeepOldArmorOnOldMount = ("KeepOldArmorOnOldMount" in b) ? (b.KeepOldArmorOnOldMount == true)
                    : (("keepOldArmorOnOldMount" in b) ? (b.keepOldArmorOnOldMount == true) : true)
            });
        }
    }

    local rawStash = ("StashMounts" in _payload) ? _payload.StashMounts : (("stashMounts" in _payload) ? _payload.stashMounts : []);
    if (typeof rawStash == "array")
    {
        foreach (sm in rawStash)
        {
            if (sm == null || typeof sm != "table") continue;
            local muid = this.safeStr(("MountUID" in sm) ? sm.MountUID : (("mountUid" in sm) ? sm.mountUid : ""), "");
            if (muid == "") continue;
            out.StashMounts.push({
                MountUID = muid,
                ArmorUID = this.safeStr(("ArmorUID" in sm) ? sm.ArmorUID : (("armorUid" in sm) ? sm.armorUid : ""), "")
            });
        }
    }

    local rawCoffins = ("Coffins" in _payload) ? _payload.Coffins : (("coffins" in _payload) ? _payload.coffins : []);
    if (typeof rawCoffins == "array")
    {
        foreach (cf in rawCoffins)
        {
            if (cf == null || typeof cf != "table") continue;
            out.Coffins.push(cf);
        }
    }
    return out;
};

// Inspect live ground truth (roster brothers, stash mounts, stash armors, coffins) without mutating anything.
U.scanLiveInventory <- function()
{
    local live = {
        Bros = {},          // broID -> { Bro, BoundRec (clone or null) }
        MountsByUID = {},   // uid -> { Record (clone), Loc ("bro"/"stash"), OwnerBroID, StashItem }
        ArmorsByUID = {},   // uid -> { Record (clone), Loc ("mount"/"stash"), HostMountUID, StashItem }
        CoffinsByKey = {},  // coffinKey -> { Item, Info }
        EmptySlots = 0
    };

    try
    {
        local stash = ::World.Assets.getStash();
        if (stash != null)
        {
            live.EmptySlots = stash.getNumberOfEmptySlots();
            foreach (item in stash.getItems())
            {
                if (item == null) continue;
                local id = "";
                try { id = item.getID(); } catch (e) { id = ""; }
                if (id == M.MountItemID)
                {
                    local rec = null;
                    try { rec = item.getRecord(); } catch (e) { rec = null; }
                    if (rec != null && rec.UID != "" && !(rec.UID in live.MountsByUID))
                    {
                        local cRec = M.cloneRecord(rec);
                        live.MountsByUID[cRec.UID] <- { Record = cRec, Loc = "stash", OwnerBroID = 0, StashItem = item };
                        if (cRec.Armor != "" && cRec.ArmorUID != "" && !(cRec.ArmorUID in live.ArmorsByUID))
                        {
                            local aRec = { V = M.SchemaVersion, UID = cRec.ArmorUID, Armor = cRec.Armor, Val = cRec.ArmorVal, Variant = cRec.ArmorVariant, CareDay = cRec.ArmorCareDay, Source = "" };
                            live.ArmorsByUID[aRec.UID] <- { Record = aRec, Loc = "mount", HostMountUID = cRec.UID, StashItem = null };
                        }
                    }
                }
                else if (id == M.ArmorItemID)
                {
                    local arec = null;
                    try { arec = item.getRecord(); } catch (e) { arec = null; }
                    if (arec != null && arec.UID != "" && !(arec.UID in live.ArmorsByUID))
                    {
                        local cArmor = M.cloneRecord(arec);
                        live.ArmorsByUID[cArmor.UID] <- { Record = cArmor, Loc = "stash", HostMountUID = "", StashItem = item };
                    }
                }
            }
        }
    }
    catch (e) {}

    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro)) continue;
            local bid = bro.getID();
            local bound = M.getBoundRecord(bro);
            live.Bros[bid] <- { Bro = bro, BoundRec = bound };
            if (bound != null && bound.UID != "" && !(bound.UID in live.MountsByUID))
            {
                local cRec = M.cloneRecord(bound);
                live.MountsByUID[cRec.UID] <- { Record = cRec, Loc = "bro", OwnerBroID = bid, StashItem = null };
                if (cRec.Armor != "" && cRec.ArmorUID != "" && !(cRec.ArmorUID in live.ArmorsByUID))
                {
                    local aRec = { V = M.SchemaVersion, UID = cRec.ArmorUID, Armor = cRec.Armor, Val = cRec.ArmorVal, Variant = cRec.ArmorVariant, CareDay = cRec.ArmorCareDay, Source = "" };
                    live.ArmorsByUID[aRec.UID] <- { Record = aRec, Loc = "mount", HostMountUID = cRec.UID, StashItem = null };
                }
            }
        }
    }
    catch (e) {}

    try
    {
        local rawCoffins = this.collectAllCoffinItems();
        foreach (idx, entry in rawCoffins)
        {
            local hID = ("HolderBroID" in entry) ? entry.HolderBroID : 0;
            local cInfo = this.queryCoffinMountInfo(entry.Item, idx, hID, entry.RoleKey);
            live.CoffinsByKey[cInfo.coffinKey] <- { Item = entry.Item, Info = cInfo, RoleKey = entry.RoleKey, HolderBroID = hID };
        }
    }
    catch (e) {}

    return live;
};

// Pure read-only validation & dry-run plan for a transaction payload.
// Guarantees strict UID uniqueness & conservation, rule compliance, and net stash slot calculation.
U.validateTransaction <- function( _payload )
{
    local tx = this.normalizeTxPayload(_payload);
    local result = {
        OK = false,
        Errors = [],
        Warnings = [],
        ChangeCount = 0,
        NetStashDelta = 0,
        EmptySlotsBefore = 0,
        EmptySlotsAfter = 0,
        Cost = { Chains = 0, Jade = 0, Money = 0 },
        BroPlans = {},
        StashMountPlans = {},
        CoffinPlans = [],
        PlanDetails = null
    };

    if (this.isInCombat())
    {
        result.Errors.push("战斗中禁止更换坐骑、切换步战或装卸鞍甲。");
        return result;
    }

    if (tx.HasEpoch && tx.Epoch != this.TxEpoch)
    {
        result.Errors.push("整备数据已过时或已提交，请刷新后再试（防止重复提交）。");
        return result;
    }

    local live = this.scanLiveInventory();
    result.EmptySlotsBefore = live.EmptySlots;

    // Track final target ownership of every mount UID and armor UID across brothers & stash mounts.
    // Start from current live state, then apply requested edits onto the simulation table.
    local simBroMount = {};   // broID -> mountUID ("" = none)
    local simBroRides = {};   // broID -> bool
    local simMountArmor = {}; // mountUID -> armorUID ("" = none)
    local touchedBros = {};
    local touchedMounts = {};
    local explicitArmorClaims = {}; // armorUID -> targetMountUID (claimed explicitly by this tx)

    foreach (bid, bEntry in live.Bros)
    {
        simBroMount[bid] <- (bEntry.BoundRec != null) ? bEntry.BoundRec.UID : "";
        simBroRides[bid] <- (bEntry.BoundRec != null) ? bEntry.BoundRec.Rides : true;
    }
    foreach (muid, mEntry in live.MountsByUID)
    {
        simMountArmor[muid] <- mEntry.Record.ArmorUID;
    }

    local claimArmorForMount = function( _armorUID, _targetMountUID, _actorLabel )
    {
        if (_armorUID == "")
            return true;
        if (_armorUID in explicitArmorClaims && explicitArmorClaims[_armorUID] != _targetMountUID)
        {
            result.Errors.push(_actorLabel + " 鞍甲唯一标识冲突（" + U.shortUID(_armorUID) + "）：同一件鞍甲不能分配给两匹坐骑！");
            return false;
        }
        explicitArmorClaims[_armorUID] <- _targetMountUID;
        // Detach from any previous untouched host mount so cross-mount armor moves stay strictly conserved.
        foreach (otherMUID, curAUID in simMountArmor)
        {
            if (otherMUID != _targetMountUID && curAUID == _armorUID)
            {
                simMountArmor[otherMUID] = "";
                touchedMounts[otherMUID] <- true;
                if (otherMUID in live.MountsByUID && live.MountsByUID[otherMUID].Loc == "bro")
                    touchedBros[live.MountsByUID[otherMUID].OwnerBroID] <- true;
            }
        }
        return true;
    };

    // Validate duplicate bro targets in payload
    local seenBroPayload = {};
    foreach (bEdit in tx.Bros)
    {
        local bid = bEdit.BroID;
        if (bid in seenBroPayload)
        {
            result.Errors.push("同一兄弟在本次提交中出现重复指令（ID " + bid + "）。");
            continue;
        }
        seenBroPayload[bid] <- true;

        if (!(bid in live.Bros))
        {
            result.Errors.push("目标兄弟已不在当前名册中（ID " + bid + "）。");
            continue;
        }

        local bro = live.Bros[bid].Bro;
        local oldMountUID = simBroMount[bid];
        local newMountUID = bEdit.MountUID;
        local newRides = bEdit.Rides;
        local newArmorUID = bEdit.ArmorUID;

        if (newMountUID != "" && !(newMountUID in live.MountsByUID))
        {
            result.Errors.push(bro.getName() + "：所选坐骑已不存在于仓库或名册中（" + this.shortUID(newMountUID) + "）。");
            continue;
        }

        if (newMountUID != "")
        {
            local mRec = live.MountsByUID[newMountUID].Record;
            if (!M.isKnown(mRec))
            {
                result.Errors.push(bro.getName() + "：该坐骑数据未载入，无法绑定。");
                continue;
            }
            if (mRec.Wreck || mRec.Dur <= 0)
            {
                result.Errors.push(bro.getName() + "：" + M.nameOf(mRec) + " 为残骸或耐久归零，修复前不能绑定或骑乘。");
                continue;
            }
            local chk = M.checkRide(bro, mRec.Mount);
            if (!chk.OK)
            {
                result.Errors.push(bro.getName() + " 无法骑乘 " + M.nameOf(mRec) + "：" + chk.Reason);
                continue;
            }
        }

        // Handle armor on old mount vs new mount
        if (oldMountUID != "" && oldMountUID != newMountUID)
        {
            // If player chose to move old mount's armor onto new mount, detach it from old mount in simulation.
            if (!bEdit.KeepOldArmorOnOldMount && newMountUID != "" && newArmorUID == live.MountsByUID[oldMountUID].Record.ArmorUID && newArmorUID != "")
            {
                simMountArmor[oldMountUID] = "";
                touchedMounts[oldMountUID] <- true;
            }
        }

        if (newMountUID != "")
        {
            if (newArmorUID != "")
            {
                if (!(newArmorUID in live.ArmorsByUID))
                {
                    result.Errors.push(bro.getName() + "：所选鞍甲已不存在（" + this.shortUID(newArmorUID) + "）。");
                    continue;
                }
                local mRec2 = live.MountsByUID[newMountUID].Record;
                local aRec2 = live.ArmorsByUID[newArmorUID].Record;
                local armorErr = M.checkArmor(mRec2.Mount, aRec2.Armor);
                if (armorErr != null)
                {
                    result.Errors.push(bro.getName() + " 鞍甲不适配：" + armorErr);
                    continue;
                }
                if (!claimArmorForMount(newArmorUID, newMountUID, bro.getName()))
                    continue;
            }
            if (simMountArmor[newMountUID] != newArmorUID)
            {
                simMountArmor[newMountUID] = newArmorUID;
                touchedMounts[newMountUID] <- true;
            }
        }

        if (oldMountUID != newMountUID || simBroRides[bid] != newRides
            || (newMountUID != "" && live.MountsByUID[newMountUID].Record.ArmorUID != newArmorUID))
        {
            ++result.ChangeCount;
            touchedBros[bid] <- true;
        }
        simBroMount[bid] = newMountUID;
        simBroRides[bid] = newRides;
        result.BroPlans[bid] <- {
            BroID = bid,
            BroName = bro.getName(),
            OldMountUID = oldMountUID,
            NewMountUID = newMountUID,
            NewRides = newRides,
            NewArmorUID = newArmorUID
        };
    }

    // Validate stash mount armor edits
    local seenStashPayload = {};
    foreach (sEdit in tx.StashMounts)
    {
        local muid = sEdit.MountUID;
        if (muid in seenStashPayload)
        {
            result.Errors.push("仓库坐骑存在重复指令（" + this.shortUID(muid) + "）。");
            continue;
        }
        seenStashPayload[muid] <- true;

        if (!(muid in live.MountsByUID))
        {
            result.Errors.push("仓库坐骑已不存在（" + this.shortUID(muid) + "）。");
            continue;
        }
        local mInfo = live.MountsByUID[muid];
        if (mInfo.Loc != "stash")
        {
            result.Errors.push("坐骑 " + M.nameOf(mInfo.Record) + " 已绑定在名册兄弟身上，不能按仓库坐骑修改。");
            continue;
        }
        local newArmorUID = sEdit.ArmorUID;
        if (newArmorUID != "")
        {
            if (!(newArmorUID in live.ArmorsByUID))
            {
                result.Errors.push("所选鞍甲已不存在（" + this.shortUID(newArmorUID) + "）。");
                continue;
            }
            local aRec = live.ArmorsByUID[newArmorUID].Record;
            local armorErr = M.checkArmor(mInfo.Record.Mount, aRec.Armor);
            if (armorErr != null)
            {
                result.Errors.push(M.nameOf(mInfo.Record) + " 鞍甲不适配：" + armorErr);
                continue;
            }
            if (!claimArmorForMount(newArmorUID, muid, M.nameOf(mInfo.Record)))
                continue;
        }
        if (simMountArmor[muid] != newArmorUID)
        {
            simMountArmor[muid] = newArmorUID;
            touchedMounts[muid] <- true;
            ++result.ChangeCount;
        }
        result.StashMountPlans[muid] <- { MountUID = muid, NewArmorUID = newArmorUID };
    }

    // Validate coffin edits (delegated safely to M.Coffins when present)
    local coffinClaimedMountUIDs = {};
    local coffinClaimedArmorUIDs = {};
    local coffinStashDelta = 0;
    foreach (cEdit in tx.Coffins)
    {
        local cKey = this.safeStr(("CoffinKey" in cEdit) ? cEdit.CoffinKey : (("coffinKey" in cEdit) ? cEdit.coffinKey : ""), "");
        if (cKey == "" || !(cKey in live.CoffinsByKey))
        {
            result.Errors.push("所选棺椁已不存在或位置已变化。");
            continue;
        }
        if (!this.hasCoffinModule())
        {
            result.Errors.push("棺椁配骑后端模块尚未载入，暂无法提交棺椁变更。");
            continue;
        }
        local cObj = live.CoffinsByKey[cKey];
        local cMountUID = this.safeStr(("MountUID" in cEdit) ? cEdit.MountUID : (("mountUid" in cEdit) ? cEdit.mountUid : ""), "");
        local cArmorUID = this.safeStr(("ArmorUID" in cEdit) ? cEdit.ArmorUID : (("armorUid" in cEdit) ? cEdit.armorUid : ""), "");
        if (cMountUID != "")
        {
            if (cMountUID in coffinClaimedMountUIDs)
                result.Errors.push("同一坐骑不能同时分配给两口棺椁（" + this.shortUID(cMountUID) + "）。");
            coffinClaimedMountUIDs[cMountUID] <- cKey;
        }
        if (cArmorUID != "")
        {
            if (cArmorUID in coffinClaimedArmorUIDs)
                result.Errors.push("同一鞍甲不能同时分配给两口棺椁（" + this.shortUID(cArmorUID) + "）。");
            coffinClaimedArmorUIDs[cArmorUID] <- cKey;
        }
        if ("validateEdit" in M.Coffins)
        {
            try
            {
                local vRes = M.Coffins.validateEdit(cObj.Item, cEdit);
                if (typeof vRes == "table" && "OK" in vRes && !vRes.OK)
                {
                    result.Errors.push(cObj.Info.name + "：" + (("Reason" in vRes) ? vRes.Reason : "棺椁配骑校验失败"));
                    continue;
                }
                if (typeof vRes == "table")
                {
                    if ("Chains" in vRes) result.Cost.Chains += vRes.Chains;
                    if ("Jade" in vRes) result.Cost.Jade += vRes.Jade;
                    if ("Money" in vRes) result.Cost.Money += vRes.Money;
                    if ("StashDelta" in vRes) coffinStashDelta += vRes.StashDelta;
                }
            }
            catch (e)
            {
                result.Errors.push(cObj.Info.name + " 校验异常：" + e);
                continue;
            }
        }
        else
        {
            local cAct = this.safeStr(("Action" in cEdit) ? cEdit.Action : (("action" in cEdit) ? cEdit.action : ""), "");
            local cSum = ("getMountSummary" in M.Coffins) ? M.Coffins.getMountSummary(cObj.Item) : null;
            local curMode = (cSum != null && "Mode" in cSum) ? cSum.Mode : "";
            local curActive = (cSum != null && "ActiveRecord" in cSum) ? cSum.ActiveRecord : cObj.Info.boundRecord;
            local curArmorLocked = (cSum != null && "ArmorLocked" in cSum) ? (cSum.ArmorLocked == true) : false;
            local curBroken = (cSum != null && "BrokenLock" in cSum) ? (cSum.BrokenLock == true) : false;

            if (cAct == "unequip")
            {
                if (curMode == "self" && curActive != null)
                {
                    if (curActive.Dur <= 0 || (curBroken && curActive.Dur * 2 < curActive.DurMax))
                    {
                        result.Errors.push(cObj.Info.name + "：自备坐骑处于坠马恢复锁，需防腐修复至最大耐久 50% 以上才能卸下。");
                        continue;
                    }
                    coffinStashDelta += 1;
                }
            }
            else if (cAct == "activate_lich")
            {
                if (curMode == "self" && curActive != null)
                {
                    if (curActive.Dur <= 0 || (curBroken && curActive.Dur * 2 < curActive.DurMax))
                    {
                        result.Errors.push(cObj.Info.name + "：当前自备坐骑处于坠马恢复锁，需修复至 50% 以上后再切换冢王旧骑。");
                        continue;
                    }
                    coffinStashDelta += 1;
                }
            }
            else if (cAct == "unequip_armor")
            {
                if (curActive != null && curActive.Armor != "" && !curArmorLocked)
                    coffinStashDelta += 1;
            }
            else if (cMountUID != "")
            {
                if (!(cMountUID in live.MountsByUID))
                {
                    result.Errors.push(cObj.Info.name + "：所选坐骑已不存在（" + this.shortUID(cMountUID) + "）。");
                    continue;
                }
                local cmRec = live.MountsByUID[cMountUID].Record;
                if ("checkCoffinMount" in M.Coffins)
                {
                    local chkC = M.Coffins.checkCoffinMount(cObj.Item, cmRec);
                    if (typeof chkC == "table" && "OK" in chkC && !chkC.OK)
                    {
                        result.Errors.push(cObj.Info.name + "：" + (("Reason" in chkC) ? chkC.Reason : "该坐骑不符合棺椁配骑要求"));
                        continue;
                    }
                    if (typeof chkC == "table")
                    {
                        if ("Fee" in chkC && typeof chkC.Fee == "table")
                        {
                            if ("Chain" in chkC.Fee)
                            {
                                result.Cost.Chains += chkC.Fee.Chain;
                                coffinStashDelta -= chkC.Fee.Chain;
                            }
                            if ("Jade" in chkC.Fee)
                            {
                                result.Cost.Jade += chkC.Fee.Jade;
                                coffinStashDelta -= chkC.Fee.Jade;
                            }
                        }
                        if ("Chains" in chkC) { result.Cost.Chains += chkC.Chains; coffinStashDelta -= chkC.Chains; }
                        if ("Jade" in chkC) { result.Cost.Jade += chkC.Jade; coffinStashDelta -= chkC.Jade; }
                        if ("Money" in chkC) result.Cost.Money += chkC.Money;
                    }
                }
                // Replacing an existing self-owned mount in the coffin returns that old self-mount to stash (+1 slot).
                local hasOldSelf = false;
                if ("readData" in M.Coffins)
                {
                    try
                    {
                        local cData = M.Coffins.readData(cObj.Item);
                        if (cData != null && "SelfRec" in cData && cData.SelfRec != "")
                            hasOldSelf = true;
                    }
                    catch (eRD) {}
                }
                else if (curMode == "self" && curActive != null)
                    hasOldSelf = true;
                if (hasOldSelf)
                    coffinStashDelta += 1;

                if (cArmorUID != "")
                {
                    if (!(cArmorUID in live.ArmorsByUID))
                    {
                        result.Errors.push(cObj.Info.name + "：所选鞍甲已不存在（" + this.shortUID(cArmorUID) + "）。");
                        continue;
                    }
                    local caErr = M.checkArmor(cmRec.Mount, live.ArmorsByUID[cArmorUID].Record.Armor);
                    if (caErr != null)
                    {
                        result.Errors.push(cObj.Info.name + " 鞍甲不适配：" + caErr);
                        continue;
                    }
                    if (cmRec.Armor != "")
                        coffinStashDelta += 1;
                }
            }
            else if (cArmorUID != "")
            {
                if (!(cArmorUID in live.ArmorsByUID))
                {
                    result.Errors.push(cObj.Info.name + "：所选鞍甲已不存在（" + this.shortUID(cArmorUID) + "）。");
                    continue;
                }
                if (curActive != null)
                {
                    local caErr2 = M.checkArmor(curActive.Mount, live.ArmorsByUID[cArmorUID].Record.Armor);
                    if (caErr2 != null)
                    {
                        result.Errors.push(cObj.Info.name + " 鞍甲不适配：" + caErr2);
                        continue;
                    }
                    if (curActive.Armor != "" && !curArmorLocked)
                        coffinStashDelta += 1;
                }
            }
        }
        ++result.ChangeCount;
        result.CoffinPlans.push({ CoffinKey = cKey, Item = cObj.Item, Edit = cEdit });
    }

    // Check resource sufficiency for coffin unlocks
    if (result.Cost.Chains > this.countStashItemByID("misc.pale_chain"))
        result.Errors.push("缚魂锁链不足（需要 " + result.Cost.Chains + " 条）。");
    if (result.Cost.Jade > this.countStashItemByID("misc.pale_jade"))
        result.Errors.push("古代魂玉不足（需要 " + result.Cost.Jade + " 枚）。");
    local moneyNow = 0;
    try { moneyNow = ::World.Assets.getMoney(); } catch (e) {}
    if (result.Cost.Money > moneyNow)
        result.Errors.push("克朗不足（需要 " + result.Cost.Money + "）。");

    // STRICT UID UNIQUENESS CHECK:
    // 1) No MountUID may be assigned to two brothers (or a brother + a coffin).
    local mountHolders = {};
    foreach (bid, muid in simBroMount)
    {
        if (muid == "") continue;
        if (muid in mountHolders)
            result.Errors.push("坐骑唯一标识冲突（" + this.shortUID(muid) + "）：同一匹坐骑不能分配给两名骑手！");
        else
            mountHolders[muid] <- "bro:" + bid;
        if (muid in coffinClaimedMountUIDs)
            result.Errors.push("坐骑唯一标识冲突（" + this.shortUID(muid) + "）：不能同时分配给兄弟与棺椁！");
    }

    // 2) No ArmorUID may be assigned to two mounts (or a mount + a coffin).
    local armorHolders = {};
    foreach (muid, auid in simMountArmor)
    {
        if (auid == "") continue;
        if (auid in armorHolders)
            result.Errors.push("鞍甲唯一标识冲突（" + this.shortUID(auid) + "）：同一件鞍甲不能装在两匹坐骑上！");
        else
            armorHolders[auid] <- "mount:" + muid;
        if (auid in coffinClaimedArmorUIDs)
        {
            local sameCoffinHost = (muid in coffinClaimedMountUIDs) && (coffinClaimedMountUIDs[muid] == coffinClaimedArmorUIDs[auid]);
            if (!sameCoffinHost)
                result.Errors.push("鞍甲唯一标识冲突（" + this.shortUID(auid) + "）：不能同时分配给坐骑与棺椁！");
        }
    }

    // 3) Compute exact stash slot delta!
    // Count mounts entering/leaving stash and loose armors entering/leaving stash.
    local mountsRemovedFromStash = 0;
    local mountsReturnedToStash = 0;
    foreach (muid, mEntry in live.MountsByUID)
    {
        local wasInStash = (mEntry.Loc == "stash");
        local nowBound = (muid in mountHolders) || (muid in coffinClaimedMountUIDs);
        if (wasInStash && nowBound)
            ++mountsRemovedFromStash;
        else if (!wasInStash && !nowBound)
            ++mountsReturnedToStash;
    }

    local armorsRemovedFromStash = 0;
    local armorsReturnedToStash = 0;
    foreach (auid, aEntry in live.ArmorsByUID)
    {
        local wasInStash = (aEntry.Loc == "stash");
        local nowOnMount = (auid in armorHolders) || (auid in coffinClaimedArmorUIDs);
        if (wasInStash && nowOnMount)
            ++armorsRemovedFromStash;
        else if (!wasInStash && !nowOnMount)
            ++armorsReturnedToStash;
    }

    local netAddedToStash = (mountsReturnedToStash - mountsRemovedFromStash) + (armorsReturnedToStash - armorsRemovedFromStash) + coffinStashDelta;
    result.NetStashDelta = netAddedToStash;
    result.EmptySlotsAfter = live.EmptySlots - netAddedToStash;

    if (result.EmptySlotsAfter < 0)
        result.Errors.push("仓库空位不足：本次变更需净增 " + netAddedToStash + " 格，当前仅有 " + live.EmptySlots + " 个空位。");

    result.OK = (result.Errors.len() == 0);
    result.PlanDetails = {
        Live = live,
        SimBroMount = simBroMount,
        SimBroRides = simBroRides,
        SimMountArmor = simMountArmor,
        MountHolders = mountHolders,
        ArmorHolders = armorHolders,
        CoffinClaimedMountUIDs = coffinClaimedMountUIDs,
        CoffinClaimedArmorUIDs = coffinClaimedArmorUIDs,
        TouchedBros = touchedBros,
        TouchedMounts = touchedMounts
    };
    return result;
};

U.computeBroDraftPreview <- function( _broID, _mountUID, _armorUID, _rides )
{
    local bro = this.findBroByID(_broID);
    if (bro == null)
        return null;
    local rInfo = this.buildRiderInfoFromBro(bro);
    local live = this.scanLiveInventory();
    local mRec = (_mountUID != "" && _mountUID in live.MountsByUID) ? M.cloneRecord(live.MountsByUID[_mountUID].Record) : null;
    local aRec = (_armorUID != "" && _armorUID in live.ArmorsByUID) ? M.cloneRecord(live.ArmorsByUID[_armorUID].Record) : null;
    if (mRec != null && _armorUID == "")
    {
        mRec.Armor = "";
        mRec.ArmorUID = "";
        mRec.ArmorVal = 0;
    }
    return this.computeRidePreview(rInfo, mRec, aRec, _rides == true);
};

U.previewDraft <- function( _draftOrPayload )
{
    local payload = (_draftOrPayload != null && typeof _draftOrPayload == "table" && "Cancelled" in _draftOrPayload)
        ? this.draftToPayload(_draftOrPayload)
        : _draftOrPayload;
    local v = this.validateTransaction(payload);
    return {
        ok = v.OK,
        errors = v.Errors,
        warnings = v.Warnings,
        changeCount = v.ChangeCount,
        netStashDelta = v.NetStashDelta,
        emptySlotsBefore = v.EmptySlotsBefore,
        emptySlotsAfter = v.EmptySlotsAfter,
        cost = { chains = v.Cost.Chains, jade = v.Cost.Jade, money = v.Cost.Money }
    };
};

// Atomic backend commit: re-validates live inventory, moves all mounts & armors through a strict
// UID conservation pool, rolls back completely on any unexpected error, and increments TxEpoch.
U.applyTransaction <- function( _payload )
{
    local v = this.validateTransaction(_payload);
    if (!v.OK)
    {
        return {
            ok = false,
            epoch = this.TxEpoch,
            errors = v.Errors,
            error = v.Errors.len() > 0 ? v.Errors[0] : "校验未通过，未作任何改动。"
        };
    }

    if (v.ChangeCount == 0)
    {
        return {
            ok = true,
            epoch = this.TxEpoch,
            applied = 0,
            message = "未检测到变更。",
            snapshot = this.buildSnapshot()
        };
    }

    local pd = v.PlanDetails;
    local live = pd.Live;
    local stash = ::World.Assets.getStash();

    // Backup pre-commit live state for atomic rollback on exception (brothers, stash snapshot, pending flag, & coffins).
    local backupBroFlags = {};
    foreach (bid, bEntry in live.Bros)
    {
        local raw = bEntry.Bro.getFlags().get(M.RecordFlag);
        backupBroFlags[bid] <- (typeof raw == "string") ? raw : null;
    }
    local backupStashItems = [];
    foreach (stIt in stash.getItems())
        if (stIt != null)
            backupStashItems.push(stIt);
    local backupPendingFlag = null;
    try
    {
        local rawP = ::World.Flags.get(M.PendingFlag);
        if (typeof rawP == "string")
            backupPendingFlag = rawP;
    }
    catch (ePF) {}
    local backupCoffinStates = [];
    foreach (cp in v.CoffinPlans)
    {
        local prevData = null;
        if (this.hasCoffinModule() && "readData" in M.Coffins)
        {
            try { prevData = M.Coffins.readData(cp.Item); } catch (eCD) { prevData = null; }
        }
        local prevMeta = null;
        try { prevMeta = cp.Item.m.PalePetMeta; } catch (ePM) { prevMeta = null; }
        local prevLegacy = null;
        try { prevLegacy = cp.Item.m.PaleCoffinMount; } catch (ePL) { prevLegacy = null; }
        backupCoffinStates.push({ Item = cp.Item, PrevData = prevData, PrevMeta = prevMeta, PrevLegacy = prevLegacy });
    }
    local removedStashItems = [];
    local addedStashItems = [];
    local mutatedStashMountRecords = []; // { Item, OldPacked }

    // Advance epoch immediately to block any re-entrant / double-click replay.
    local prevEpoch = this.TxEpoch;
    this.TxEpoch += 1;

    try
    {
        // Step 1: Extract every mount and armor into a conservation pool keyed by UID.
        local mountPool = {}; // uid -> cloned record (stripped of armor; armor reattached in Step 2)
        local armorPool = {}; // uid -> cloned armor record

        foreach (muid, mEntry in live.MountsByUID)
        {
            local rec = M.cloneRecord(mEntry.Record);
            if (rec.Armor != "" && rec.ArmorUID != "")
            {
                local aRec = M.takeArmor(rec);
                if (aRec != null && !(aRec.UID in armorPool))
                    armorPool[aRec.UID] <- aRec;
            }
            mountPool[muid] <- rec;
        }
        foreach (auid, aEntry in live.ArmorsByUID)
        {
            if (!(auid in armorPool))
                armorPool[auid] <- M.cloneRecord(aEntry.Record);
        }

        // Step 2: Reattach each mount's final planned armor from armorPool (each armor UID used at most once!).
        local placedArmors = {};
        foreach (muid, targetArmorUID in pd.SimMountArmor)
        {
            if (targetArmorUID == "")
                continue;
            if (!(muid in mountPool) || !(targetArmorUID in armorPool))
                throw "conservation mismatch attaching armor " + targetArmorUID + " to mount " + muid;
            if (targetArmorUID in placedArmors)
                throw "duplicate armor UID detected: " + targetArmorUID;
            if (!M.putArmor(mountPool[muid], armorPool[targetArmorUID]))
                throw "putArmor failed for " + targetArmorUID + " on " + muid;
            placedArmors[targetArmorUID] <- true;
        }

        // Step 3: Remove stash mounts & stash armors that are leaving stash (or whose bound/loose status changed).
        foreach (muid, mEntry in live.MountsByUID)
        {
            local nowBoundToBro = (muid in pd.MountHolders);
            if (mEntry.Loc == "stash" && nowBoundToBro && mEntry.StashItem != null)
            {
                if (!stash.remove(mEntry.StashItem))
                    throw "failed to remove mount item from stash: " + muid;
                removedStashItems.push(mEntry.StashItem);
            }
        }
        foreach (auid, aEntry in live.ArmorsByUID)
        {
            local nowOnMount = (auid in pd.ArmorHolders);
            if (aEntry.Loc == "stash" && nowOnMount && aEntry.StashItem != null)
            {
                if (!stash.remove(aEntry.StashItem))
                    throw "failed to remove armor item from stash: " + auid;
                removedStashItems.push(aEntry.StashItem);
            }
        }

        // Step 4: Update stash mounts that remained in stash (e.g. armor put/swapped/stripped on stash mount).
        foreach (muid, mEntry in live.MountsByUID)
        {
            if (mEntry.Loc == "stash" && !(muid in pd.MountHolders) && (muid in pd.TouchedMounts) && mEntry.StashItem != null)
            {
                local oldRec = mEntry.StashItem.getRecord();
                mutatedStashMountRecords.push({ Item = mEntry.StashItem, OldPacked = M.pack(oldRec) });
                mEntry.StashItem.setRecord(mountPool[muid]);
            }
        }

        // Step 5: Unbind brothers whose mount changed/removed, then apply new bindings / rides / armors.
        foreach (bid, _flag in pd.TouchedBros)
        {
            local bro = live.Bros[bid].Bro;
            local oldUID = live.Bros[bid].BoundRec != null ? live.Bros[bid].BoundRec.UID : "";
            local newUID = pd.SimBroMount[bid];
            if (oldUID != "" && oldUID != newUID)
                M.unbind(bro);
        }
        foreach (bid, _flag in pd.TouchedBros)
        {
            local bro = live.Bros[bid].Bro;
            local oldUID = live.Bros[bid].BoundRec != null ? live.Bros[bid].BoundRec.UID : "";
            local newUID = pd.SimBroMount[bid];
            local newRides = pd.SimBroRides[bid];
            if (newUID == "")
                continue;
            local rec = mountPool[newUID];
            rec.Rides = newRides;
            if (oldUID == newUID)
            {
                M.saveRecord(bro, rec);
                M.syncRider(bro);
            }
            else
            {
                // Rescale durability for new rider cleanly when binding
                if (!M.bind(bro, rec))
                    throw "M.bind failed for " + bro.getName() + " mount " + newUID;
                M.setRiding(bro, newRides);
            }
        }

        // Step 6: Prepare handoff pools for coffins, and stage brother-unbound mounts & stripped armors.
        // Rescale Hooves-boosted durability back to base durability whenever leaving a brother.
        local coffinHandoffMounts = {};
        local coffinHandoffArmors = {}; // auid -> cloned armor record
        local pendingReturnMounts = [];
        local pendingReturnArmors = [];
        foreach (muid, mEntry in live.MountsByUID)
        {
            if (mEntry.Loc != "stash" && !(muid in pd.MountHolders))
            {
                local rec = mountPool[muid];
                rec.Rides = true;
                if (M.isKnown(rec))
                {
                    local baseMax = M.maxDurabilityOf(rec.Mount, false);
                    if (rec.DurMax != baseMax)
                    {
                        rec.Dur = M.rescale(rec.Dur, rec.DurMax, baseMax);
                        rec.DurMax = baseMax;
                    }
                }
                if (muid in pd.CoffinClaimedMountUIDs)
                    coffinHandoffMounts[muid] <- rec;
                else
                    pendingReturnMounts.push(rec);
            }
        }
        foreach (auid, aEntry in live.ArmorsByUID)
        {
            if (aEntry.Loc != "stash" && !(auid in pd.ArmorHolders))
            {
                if (auid in pd.CoffinClaimedArmorUIDs)
                    coffinHandoffArmors[auid] <- M.cloneRecord(armorPool[auid]);
                else
                    pendingReturnArmors.push(armorPool[auid]);
            }
        }

        // Step 7a: Apply coffin edits BEFORE pushing brother returns into stash so stash has max temporary headroom.
        // Supports both applyEdit and frozen #13 individual APIs, passing FromRecord=true for direct mount handoffs
        // and staging handoff armors cleanly into stash (or zero-headroom atomic writeData fallback).
        local findStashItemByUID = function( _itemID, _uid )
        {
            foreach (stIt in stash.getItems())
            {
                if (stIt == null) continue;
                local sid = "";
                try { sid = stIt.getID(); } catch (e0) { sid = ""; }
                if (sid != _itemID) continue;
                local sRec = null;
                try { sRec = stIt.getRecord(); } catch (e1) { sRec = null; }
                if (sRec != null && "UID" in sRec && sRec.UID == _uid)
                    return stIt;
            }
            return null;
        };
        foreach (cp in v.CoffinPlans)
        {
            if (!this.hasCoffinModule())
                continue;
            if ("applyEdit" in M.Coffins)
            {
                local cRes = M.Coffins.applyEdit(cp.Item, cp.Edit);
                if (typeof cRes == "table" && "OK" in cRes && !cRes.OK)
                    throw ("Reason" in cRes ? cRes.Reason : "棺椁配骑应用失败");
                continue;
            }
            local ed = cp.Edit;
            local act = this.safeStr(("Action" in ed) ? ed.Action : (("action" in ed) ? ed.action : ""), "");
            local cRes2 = null;
            if (act == "unequip" && "unequipMount" in M.Coffins)
                cRes2 = M.Coffins.unequipMount(cp.Item, ed);
            else if (act == "park" && "parkMount" in M.Coffins)
                cRes2 = M.Coffins.parkMount(cp.Item);
            else if (act == "activate_lich" && "activateLichSteed" in M.Coffins)
                cRes2 = M.Coffins.activateLichSteed(cp.Item);
            else if (act == "restore_native_armor" && "restoreNativeArmor" in M.Coffins)
                cRes2 = M.Coffins.restoreNativeArmor(cp.Item);
            else if (act == "unequip_armor" && "unequipArmor" in M.Coffins)
                cRes2 = M.Coffins.unequipArmor(cp.Item, ("Slot" in ed) ? ed.Slot : "active");
            else
            {
                local cMUID = this.safeStr(("MountUID" in ed) ? ed.MountUID : (("mountUid" in ed) ? ed.mountUid : ""), "");
                local cAUID = this.safeStr(("ArmorUID" in ed) ? ed.ArmorUID : (("armorUid" in ed) ? ed.armorUid : ""), "");
                local hasRides = ("Rides" in ed) || ("rides" in ed);
                local cRides = ("Rides" in ed) ? (ed.Rides == true) : (("rides" in ed) ? (ed.rides == true) : true);
                local targetSlot = ("Slot" in ed) ? ed.Slot : "active";
                if (cMUID != "" && "equipMount" in M.Coffins)
                {
                    if (cMUID in coffinHandoffMounts)
                    {
                        local eqOpts = clone ed;
                        eqOpts.FromRecord <- true;
                        cRes2 = M.Coffins.equipMount(cp.Item, coffinHandoffMounts[cMUID], eqOpts);
                    }
                    else
                    {
                        local srcItem = findStashItemByUID(M.MountItemID, cMUID);
                        if (srcItem == null)
                            throw "未找到棺椁目标坐骑：" + cMUID;
                        cRes2 = M.Coffins.equipMount(cp.Item, srcItem, ed);
                    }
                    if (typeof cRes2 == "table" && "OK" in cRes2 && !cRes2.OK)
                        throw ("Reason" in cRes2 ? cRes2.Reason : "棺椁装备坐骑失败");
                }
                if (hasRides && "setRiding" in M.Coffins)
                {
                    cRes2 = M.Coffins.setRiding(cp.Item, cRides);
                    if (typeof cRes2 == "table" && "OK" in cRes2 && !cRes2.OK)
                        throw ("Reason" in cRes2 ? cRes2.Reason : "棺椁步骑切换失败");
                }
                if (cAUID != "" && "equipArmor" in M.Coffins)
                {
                    local alreadyOnHandoff = (cMUID != "" && cMUID in coffinHandoffMounts && coffinHandoffMounts[cMUID].ArmorUID == cAUID);
                    if (alreadyOnHandoff)
                    {
                        cRes2 = { OK = true, Reason = "" };
                    }
                    else if (cAUID in coffinHandoffArmors)
                    {
                        local aRecHandoff = coffinHandoffArmors[cAUID];
                        local stagedItem = M.makeArmorItem(aRecHandoff);
                        if (stash.add(stagedItem) != null)
                        {
                            cRes2 = M.Coffins.equipArmor(cp.Item, stagedItem, targetSlot);
                            if (typeof cRes2 == "table" && "OK" in cRes2 && !cRes2.OK)
                            {
                                try { stash.remove(stagedItem); } catch (eRm) {}
                                throw ("Reason" in cRes2 ? cRes2.Reason : "棺椁装备鞍甲失败");
                            }
                        }
                        else
                        {
                            // Stash temporarily has 0 free slots during direct bro->coffin armor handoff (net delta == 0):
                            // apply atomically via M.Coffins.readData / writeData using identical semantics.
                            local cData = M.Coffins.readData(cp.Item);
                            local slotKey = targetSlot == "lich" ? "LichRec"
                                : (targetSlot == "native" ? "NativeRec"
                                : (targetSlot == "self" ? "SelfRec"
                                : (cData.Mode == "lich" ? "LichRec" : (cData.Mode == "native" ? "NativeRec" : (cData.Mode == "self" ? "SelfRec" : null)))));
                            if (slotKey == null || cData[slotKey] == "")
                                throw "该棺椁当前没有可装配鞍甲的坐骑";
                            local hostRec = M.unpack(cData[slotKey]);
                            local aErr = M.checkArmor(hostRec.Mount, aRecHandoff.Armor);
                            if (aErr != null)
                                throw aErr;
                            local wasLockedA = ("ArmorLocked" in hostRec) && hostRec.ArmorLocked;
                            local prevA = hostRec.Armor != "" ? M.takeArmor(hostRec) : null;
                            if (!M.putArmor(hostRec, aRecHandoff))
                                throw "棺椁鞍甲写入失败";
                            hostRec.ArmorLocked <- false;
                            if (prevA != null)
                            {
                                if (wasLockedA)
                                    cData.NativeArmorRec = M.pack(prevA);
                                else
                                    pendingReturnArmors.push(prevA);
                            }
                            cData[slotKey] = M.pack(hostRec);
                            M.Coffins.writeData(cp.Item, cData);
                            cRes2 = { OK = true, Reason = "" };
                        }
                    }
                    else
                    {
                        local aObj = findStashItemByUID(M.ArmorItemID, cAUID);
                        if (aObj == null)
                            throw "未找到棺椁目标鞍甲：" + cAUID;
                        cRes2 = M.Coffins.equipArmor(cp.Item, aObj, targetSlot);
                    }
                    if (typeof cRes2 == "table" && "OK" in cRes2 && !cRes2.OK)
                        throw ("Reason" in cRes2 ? cRes2.Reason : "棺椁装备鞍甲失败");
                }
            }
            if (typeof cRes2 == "table" && "OK" in cRes2 && !cRes2.OK)
                throw ("Reason" in cRes2 ? cRes2.Reason : "棺椁配骑应用失败");
        }

        // Step 7b: Return remaining unallocated brother mounts & stripped armors to stash.
        foreach (retMRec in pendingReturnMounts)
        {
            local newItem = M.makeMountItem(retMRec);
            if (stash.add(newItem) == null)
                throw "stash full while returning mount " + retMRec.UID;
            addedStashItems.push(newItem);
        }
        foreach (retARec in pendingReturnArmors)
        {
            local newArmorItem = M.makeArmorItem(retARec);
            if (stash.add(newArmorItem) == null)
                throw "stash full while returning armor " + retARec.UID;
            addedStashItems.push(newArmorItem);
        }

        M.syncRoster();
        try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (eTop) {}
        try { ::Sound.play("sounds/inventory/wardog_inventory_01.wav", ::Const.Sound.Volume.Inventory); } catch (eSnd) {}

        return {
            ok = true,
            epoch = this.TxEpoch,
            applied = v.ChangeCount,
            message = "坐骑整备已应用（" + v.ChangeCount + " 项变更）。",
            snapshot = this.buildSnapshot()
        };
    }
    catch (e)
    {
        ::logError("[PaleSovereign][MountsUI] applyTransaction failed, rolling back: " + e);
        // 1. Restore planned coffin states (including unlock flags, parked records & metadata)
        foreach (bc in backupCoffinStates)
        {
            try
            {
                if (bc.PrevData != null && this.hasCoffinModule() && "writeData" in M.Coffins)
                    M.Coffins.writeData(bc.Item, bc.PrevData);
                else
                {
                    if (bc.PrevMeta != null)
                        try { bc.Item.m.PalePetMeta = bc.PrevMeta; } catch (eM1) { bc.Item.m.PalePetMeta <- bc.PrevMeta; }
                    if (bc.PrevLegacy != null)
                        try { bc.Item.m.PaleCoffinMount = bc.PrevLegacy; } catch (eL1) { bc.Item.m.PaleCoffinMount <- bc.PrevLegacy; }
                }
            }
            catch (eC0) {}
        }
        // 2. Restore exact pre-commit stash inventory (undoes chains/jades/mounts/armors consumed or added by Steps 3..7)
        try
        {
            local curList = clone stash.getItems();
            foreach (curIt in curList)
            {
                if (curIt == null) continue;
                local existedBefore = false;
                foreach (origIt in backupStashItems)
                    if (::MSU.isEqual(curIt, origIt)) { existedBefore = true; break; }
                if (!existedBefore)
                    try { stash.remove(curIt); } catch (eRm1) {}
            }
            foreach (origIt in backupStashItems)
            {
                local presentNow = false;
                foreach (curIt2 in stash.getItems())
                    if (curIt2 != null && ::MSU.isEqual(curIt2, origIt)) { presentNow = true; break; }
                if (!presentNow)
                    try { stash.add(origIt); } catch (eAd1) {}
            }
        }
        catch (eSt)
        {
            foreach (ai in addedStashItems)
                try { stash.remove(ai); } catch (e1) {}
            foreach (ri in removedStashItems)
                try { stash.add(ri); } catch (e2) {}
        }
        // 3. Restore mutated stash mount records
        foreach (mr in mutatedStashMountRecords)
            try { mr.Item.setRecord(M.unpack(mr.OldPacked)); } catch (e3) {}
        // 4. Restore Pending flag in case a coffin sub-call pushed to Pending
        try
        {
            if (backupPendingFlag == null)
                ::World.Flags.remove(M.PendingFlag);
            else
                ::World.Flags.set(M.PendingFlag, backupPendingFlag);
        }
        catch (ePfR) {}
        // 5. Restore brother flags & resync
        foreach (bid, savedRaw in backupBroFlags)
        {
            try
            {
                local bro = live.Bros[bid].Bro;
                if (savedRaw == null)
                    bro.getFlags().remove(M.RecordFlag);
                else
                    bro.getFlags().set(M.RecordFlag, savedRaw);
            }
            catch (e4) {}
        }
        try { M.syncRoster(); } catch (e5) {}
        this.TxEpoch = prevEpoch;
        return {
            ok = false,
            epoch = this.TxEpoch,
            errors = ["应用失败，已完整回滚：" + e],
            error = "应用失败，已完整回滚：" + e
        };
    }
};

U.commitDraft <- function( _draft )
{
    if (_draft == null || _draft.Cancelled || _draft.Committed)
        return { ok = false, error = "草稿已取消或已提交。" };
    local res = this.applyTransaction(this.draftToPayload(_draft));
    if (res.ok)
        _draft.Committed = true;
    return res;
};

// ---------------------------------------------------------------------------
// 6. Immediate Contextual Actions (Pending Claim / Lich Recall / Pet Saddle / Carrion)
// ---------------------------------------------------------------------------

U.claimPendingAction <- function()
{
    if (this.isInCombat())
        return { ok = false, error = "战斗中不能领取待领物品。" };
    local claimed = M.claimPending();
    local remaining = M.getPending().len();
    this.TxEpoch += 1;
    try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (e) {}
    return {
        ok = claimed > 0,
        claimed = claimed,
        remaining = remaining,
        epoch = this.TxEpoch,
        message = claimed > 0
            ? ("已领取 " + claimed + " 件待领物品" + (remaining > 0 ? ("，仍有 " + remaining + " 件因满仓留待领取。") : "。"))
            : "仓库已满或无待领物品，请先腾出空位。",
        snapshot = this.buildSnapshot()
    };
};

U.lichRecallAction <- function( _coffinKey, _groupKey, _includeFavorites = false )
{
    if (this.isInCombat())
        return { ok = false, error = "战斗中不能举行冢王归鞍仪式。" };
    if (!this.hasCoffinModule())
        return { ok = false, error = "棺椁模块尚未载入，暂无法执行冢王归鞍。" };
    local live = this.scanLiveInventory();
    if (!(_coffinKey in live.CoffinsByKey))
        return { ok = false, error = "未找到目标尸妖王棺椁。" };
    local item = live.CoffinsByKey[_coffinKey].Item;
    local fn = ("claimLichSteed" in M.Coffins) ? M.Coffins.claimLichSteed
        : (("recallLichSteed" in M.Coffins) ? M.Coffins.recallLichSteed
        : (("doLichRecall" in M.Coffins) ? M.Coffins.doLichRecall : null));
    if (fn == null)
        return { ok = false, error = "棺椁模块未暴露冢王归鞍接口。" };
    local res = null;
    try
    {
        res = ("claimLichSteed" in M.Coffins)
            ? M.Coffins.claimLichSteed(item, _groupKey, _includeFavorites == true)
            : fn.call(M.Coffins, item, _groupKey);
    }
    catch (e) { return { ok = false, error = "冢王归鞍异常：" + e }; }
    this.TxEpoch += 1;
    try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (e2) {}
    local ok = typeof res == "bool" ? res : (typeof res == "table" && "OK" in res ? res.OK : false);
    local reason = typeof res == "table" && "Reason" in res && res.Reason != "" ? res.Reason : "";
    local msg = typeof res == "table" && "Message" in res && res.Message != "" ? res.Message
        : (ok ? "冢王旧骑已应召归鞍！" : (reason != "" ? reason : "随葬品不足或已召回旧骑。"));
    return { ok = ok, epoch = this.TxEpoch, message = msg, snapshot = this.buildSnapshot() };
};

U.saddlePetAction <- function( _coffinKey, _broID )
{
    if (this.isInCombat())
        return { ok = false, error = "战斗中不能执行宠物上鞍。" };
    if (!this.hasPetModule())
        return { ok = false, error = "宠物上鞍模块尚未载入。" };
    local live = this.scanLiveInventory();
    if (!(_coffinKey in live.CoffinsByKey))
        return { ok = false, error = "未找到目标宠物。" };
    local cEntry = live.CoffinsByKey[_coffinKey];
    local item = cEntry.Item;
    local bro = _broID != null ? this.findBroByID(_broID) : (cEntry.HolderBroID > 0 ? this.findBroByID(cEntry.HolderBroID) : null);
    local fromStash = (cEntry.RoleKey == "stash" || bro == null);
    local fn = ("saddle" in M.Pets) ? M.Pets.saddle
        : (("saddlePet" in M.Pets) ? M.Pets.saddlePet : null);
    if (fn == null)
        return { ok = false, error = "宠物上鞍接口不可用。" };
    local res = null;
    try { res = fn.call(M.Pets, bro, item, fromStash ? { FromStash = true } : null); }
    catch (e) { return { ok = false, error = "宠物上鞍异常：" + e }; }
    this.TxEpoch += 1;
    try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (e2) {}
    local ok = typeof res == "bool" ? res : (typeof res == "table" && "OK" in res ? res.OK : false);
    local reason = typeof res == "table" && "Reason" in res && res.Reason != "" ? res.Reason : "";
    local msg = typeof res == "table" && "Message" in res && res.Message != "" ? res.Message
        : (ok ? "宠物已成功上鞍！" : (reason != "" ? reason : "未能上鞍，请检查资格与费用。"));
    return { ok = ok, epoch = this.TxEpoch, message = msg, snapshot = this.buildSnapshot() };
};

U.unsaddlePetAction <- function( _mountUID, _broID )
{
    if (this.isInCombat())
        return { ok = false, error = "战斗中不能执行解鞍。" };
    if (!this.hasPetModule())
        return { ok = false, error = "宠物解鞍模块尚未载入。" };
    local bro = this.findBroByID(_broID);
    local res = null;
    try
    {
        if (bro != null && M.getBoundRecord(bro) != null && (_mountUID == "" || M.getBoundRecord(bro).UID == _mountUID))
        {
            res = M.Pets.unsaddle(bro);
        }
        else if (_mountUID != "" && "unsaddleStashItem" in M.Pets)
        {
            local targetItem = null;
            foreach (it in ::World.Assets.getStash().getItems())
            {
                if (it == null || it.getID() != M.MountItemID) continue;
                local rec = null;
                try { rec = it.getRecord(); } catch (e0) { rec = null; }
                if (rec != null && rec.UID == _mountUID) { targetItem = it; break; }
            }
            if (targetItem == null)
                return { ok = false, error = "仓库中未找到目标宠物坐骑。" };
            res = M.Pets.unsaddleStashItem(targetItem, bro);
        }
        else
        {
            return { ok = false, error = "未指定有效的解鞍目标。" };
        }
    }
    catch (e) { return { ok = false, error = "宠物解鞍异常：" + e }; }
    this.TxEpoch += 1;
    try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (e2) {}
    local ok = typeof res == "bool" ? res : (typeof res == "table" && "OK" in res ? res.OK : false);
    local reason = typeof res == "table" && "Reason" in res && res.Reason != "" ? res.Reason : "";
    local msg = typeof res == "table" && "Message" in res && res.Message != "" ? res.Message
        : (ok ? "坐骑已解鞍还原为宠物！" : (reason != "" ? reason : "无法解鞍，请检查宠物携带上限与空位。"));
    return { ok = ok, epoch = this.TxEpoch, message = msg, snapshot = this.buildSnapshot() };
};

U.resolveCarrionAction <- function( _uid, _choice )
{
    if (this.isInCombat())
        return { ok = false, error = "战斗中不能处理待收殓遗骸。" };
    if (_choice != "bury" && _choice != "abandon")
        return { ok = false, error = "未知收殓操作。" };

    // Always delegate to M.Content.buryCarrion / abandonCarrion so costs, wreck creation, and reserve conversion run cleanly.
    // NEVER call bare M.resolveCarrion(_uid, "bury"), which would delete the carrion entry without creating a wreck!
    local hasContent = ("Content" in M) && M.Content != null;
    if (_choice == "bury")
    {
        if (!hasContent || !("buryCarrion" in M.Content))
            return { ok = false, error = "收殓模块（M.Content.buryCarrion）尚未载入，未作任何改动。" };
    }
    else
    {
        if (!hasContent || !("abandonCarrion" in M.Content))
            return { ok = false, error = "收殓折算模块（M.Content.abandonCarrion）尚未载入，未作任何改动。" };
    }

    local existsBefore = false;
    foreach (c in M.getCarrion())
        if (c.Record.UID == _uid) { existsBefore = true; break; }
    if (!existsBefore)
        return { ok = false, error = "该待收殓记录已过期或已被处理。", snapshot = this.buildSnapshot() };

    local msg = "";
    try
    {
        msg = _choice == "bury" ? M.Content.buryCarrion(_uid) : M.Content.abandonCarrion(_uid);
    }
    catch (e)
    {
        return { ok = false, error = "收殓处理异常：" + e };
    }

    local stillExists = false;
    foreach (c2 in M.getCarrion())
        if (c2.Record.UID == _uid) { stillExists = true; break; }
    local ok = !stillExists;
    if (ok)
        this.TxEpoch += 1;
    try { if (::World.State != null) ::World.State.updateTopbarAssets(); } catch (e2) {}
    return {
        ok = ok,
        epoch = this.TxEpoch,
        message = msg,
        error = ok ? "" : (msg != "" ? msg : "未能完成收殓处理。"),
        snapshot = this.buildSnapshot()
    };
};

// ---------------------------------------------------------------------------
// 7. Tactical Charge Preview, Candidate Landing Cycling & Enemy Threat Tooltip
//    (Universal across ALL campaigns — zero ::PaleSovereign.isActive() gating!)
// ---------------------------------------------------------------------------

// Deduplicate M.planCharge results by Landing.ID, keeping the highest-scoring route per landing
// so skill.m.PreferredLanding = landingID maps 1-to-1 to the exact plan executed by skill.getPlan().
U.collectUniqueLandingPlans <- function( _plans )
{
    local out = [];
    local seen = {};
    foreach (p in _plans)
    {
        if (p == null || p.Landing == null)
            continue;
        local lid = p.Landing.ID;
        if (lid in seen)
            continue;
        seen[lid] <- true;
        out.push(p);
    }
    return out;
};

U.describeBraceStatus <- function( _target, _charger )
{
    if (_target == null || !M.isBracing(_target) || !M.isSpear(M.getMainhandMelee(_target)))
        return { status = "none", label = "无持矛迎刺" };
    if (!_target.isPlacedOnMap())
        return { status = "none", label = "无持矛迎刺" };
    local tid = _target.getID();
    if (tid in M.Battle.BraceRounds && M.Battle.BraceRounds[tid] == ::Time.getRound())
        return { status = "spent", label = "本轮已发动过迎刺（不可再次迎刺）" };
    if (_target.getCurrentProperties().IsStunned || _target.getMoraleState() == ::Const.MoraleState.Fleeing)
        return { status = "disabled", label = "目标受控/溃逃，无法迎刺" };
    local tile = _target.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i)) continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor || ::Math.abs(next.Level - tile.Level) > 1) continue;
        local other = next.getEntity();
        if (other.getID() != _charger.getID() && other.isAlive() && !other.isDying() && !other.isAlliedWith(_target))
            return { status = "pinned", label = "目标已被友军贴身牵制，迎刺失效" };
    }
    if (M.getBraceSkill(_target) == null)
        return { status = "disabled", label = "目标无可用近战穿刺技能，无法迎刺" };
    return { status = "available", label = "警戒：持矛目标未被贴身，将触发被动迎刺！" };
};

U.inspectPathHazards <- function( _actor, _plan )
{
    local hazards = [];
    local steps = [];
    local origin = _actor.getTile();
    local prevTile = origin;
    local allies = _actor.getAlliedFactions();
    local rules = M.getState(_actor).Family.Charge;
    local lastIdx = _plan.Path.len() - 1;
    local retreatTile = origin;

    for (local i = 0; i < _plan.Path.len(); ++i)
    {
        local tile = _plan.Path[i];
        local isLanding = (i == lastIdx);
        local isTurn = (_plan.Turned && i == _plan.TurnAt);
        local hasZoc = !isLanding && tile.getZoneOfControlCountOtherThan(allies) > 0;
        local hasTileEffect = false;
        local effectName = "";
        try
        {
            if (tile.Properties != null && tile.Properties.Effect != null)
            {
                local eff = tile.Properties.Effect;
                local etype = ("Type" in eff) ? eff.Type : "";
                if (etype != "" && etype != "smoke")
                {
                    hasTileEffect = true;
                    effectName = etype;
                    local hLabel = "第 " + (i + 1) + " 格存在危险地形效果（" + etype + "）";
                    if (hazards.find(hLabel) == null)
                        hazards.push(hLabel);
                }
            }
        }
        catch (e) {}

        if (tile.Type == ::Const.Tactical.TerrainType.Swamp)
            hazards.push("穿行沼泽地形");
        else if (tile.Type == ::Const.Tactical.TerrainType.Forest)
            hazards.push("穿行林地地形");

        if (::Math.abs(tile.Level - prevTile.Level) > 0)
            hazards.push("第 " + (i + 1) + " 格存在高差起伏");

        if (!isLanding && tile.IsEmpty)
            retreatTile = tile;

        local kind = "clear";
        if (isLanding && (_plan.Hazard > 0 || _plan.Brace))
            kind = "danger";
        else if (hasTileEffect)
            kind = "danger";
        else if (hasZoc && !rules.IgnoreZoneOfControl)
            kind = "zoc";
        else if (isTurn)
            kind = "turn";

        steps.push({
            idx = i + 1,
            tileID = tile.ID,
            terrain = this.terrainName(tile.Type),
            level = tile.Level,
            isTurn = isTurn,
            hasZoc = hasZoc && !rules.IgnoreZoneOfControl,
            hasEffect = hasTileEffect,
            effectName = effectName,
            isLanding = isLanding,
            kind = kind
        });
        prevTile = tile;
    }

    // Collect visible enemy names causing ZoC / spearwall without leaking hidden units.
    local hazardSources = [];
    if (_plan.Hazard > 0)
    {
        for (local d = 0; d < 6; ++d)
        {
            if (!_plan.Landing.hasNextTile(d)) continue;
            local nt = _plan.Landing.getNextTile(d);
            if (!nt.IsOccupiedByActor) continue;
            local ent = nt.getEntity();
            if (!ent.isAlliedWith(_actor) && (!(_actor.isPlayerControlled() && ent.isHiddenToPlayer())) && ent.getSkills().hasSkill("effects.spearwall"))
                hazardSources.push(ent.getName());
        }
    }

    return {
        steps = steps,
        hazards = hazards,
        hazardSources = hazardSources,
        retreatTileID = retreatTile != null ? retreatTile.ID : -1
    };
};

// Pure read-only charge preview builder (zero RNG, zero state mutation, zero fog-of-war leaks).
// Never call planChargePush from the HUD: it can add fatigue or dismount.
// Only report a stop when all alternative exits are visibly blocked.
U.visiblePushStop <- function( _actor, _target, _landing, _count )
{
    if (_count <= 0 || M.hasPhysicalMount(_target)) return false;
    local props = _target.getCurrentProperties();
    if (props.IsRooted || props.IsImmuneToKnockBackAndGrab) return false;
    local tile = _target.getTile(), dir = _landing.getDirectionTo(tile);
    for (local i = 0; i < _count; ++i)
    {
        local exitTile = null;
        foreach (offset in (_count == 1 ? [0, 5, 1] : [0]))
        {
            local way = (dir + offset) % 6;
            if (!tile.hasNextTile(way)) continue;
            local next = tile.getNextTile(way);
            if (_actor.isPlayerControlled() && (!next.IsVisibleForPlayer || (next.IsOccupiedByActor && next.getEntity().isHiddenToPlayer())))
                return false;
            if ((next.IsEmpty || next.ID == _actor.getTile().ID) && next.Level - tile.Level <= 1)
            {
                exitTile = next;
                break;
            }
        }
        if (exitTile == null) return true;
        tile = exitTile;
    }
    return false;
};

U.buildChargePreview <- function( _actor, _targetTile, _skill = null )
{
    local actor = this.unwrap(_actor);
    if (actor == null || _targetTile == null || !_targetTile.IsOccupiedByActor)
        return null;
    local state = M.getState(actor);
    if (state == null || !state.Riding || state.Family.Charge == null)
        return null;
    local target = _targetTile.getEntity();
    if (target == null || !target.isAlive() || target.isAlliedWith(actor))
        return null;
    if (actor.isPlayerControlled() && (target.isHiddenToPlayer() || !_targetTile.IsVisibleForPlayer))
        return null;

    local chargeSkill = _skill != null ? _skill : actor.getSkills().getSkillByID(M.ChargeID);
    local isSpectralPhase = false;
    if (chargeSkill != null)
    {
        try { if (chargeSkill.m.SpectralPhase) isSpectralPhase = true; } catch (eSp) {}
        try { if (chargeSkill.getID() == "actives.pale_spectral_charge") isSpectralPhase = true; } catch (eSp2) {}
    }
    local block = (isSpectralPhase && "Content" in M && M.Content != null && "getSpectralChargeBlock" in M.Content)
        ? M.Content.getSpectralChargeBlock(actor)
        : M.getChargeBlock(actor);
    local rawPlans = chargeSkill != null ? chargeSkill.getPlans(_targetTile) : M.planCharge(actor, _targetTile);
    local uniquePlans = this.collectUniqueLandingPlans(rawPlans);

    if (uniquePlans.len() == 0)
    {
        return {
            valid = false,
            isSpectralPhase = isSpectralPhase,
            skillName = isSpectralPhase ? "灵体贯阵" : "骑兵冲锋",
            actorId = actor.getID(),
            actorName = actor.getName(),
            targetId = target.getID(),
            targetName = target.getName(),
            targetTileId = _targetTile.ID,
            mountName = state.Mount.Name,
            familyName = state.Family.Name,
            blockReason = block != null ? block : "无合法冲锋路径或落点（距离/地形/障碍/控制区受阻）",
            planCount = 0,
            activeIndex = -1,
            plans = []
        };
    }

    local prefLanding = null;
    if (chargeSkill != null)
    {
        try { prefLanding = chargeSkill.m.PreferredLanding; } catch (ePl) { prefLanding = null; }
    }
    local activeIdx = 0;
    if (prefLanding != null)
    {
        for (local k = 0; k < uniquePlans.len(); ++k)
        {
            if (uniquePlans[k].Landing.ID == prefLanding)
            {
                activeIdx = k;
                break;
            }
        }
    }

    local attack = M.getChargeAttack(actor);
    local attackInfo = attack != null ? M.describeAttack(attack, actor) : null;
    local weaponName = (attackInfo != null && attackInfo.Weapon != null) ? attackInfo.Weapon.getName() : "主手武器";
    local attackName = attack != null ? attack.getName() : "主攻击";
    local twoHanded = (attackInfo != null && attackInfo.Weapon != null && attackInfo.Weapon.isItemType(::Const.Items.ItemType.TwoHanded));
    local cost = M.chargeCost(state, twoHanded);
    local wheelBonus = M.hasWheelBonus(state);
    local braceInfo = this.describeBraceStatus(target, actor);
    local targetMounted = M.isMounted(target);
    local targetCavalry = M.isCavalry(target);
    local targetState = targetMounted ? M.getState(target) : null;
    local antiCavMult = (targetCavalry && attackInfo != null && attackInfo.Melee)
        ? M.antiCavalryMult(attackInfo.Spear || attackInfo.Polearm, true, attackInfo.Piercing, attackInfo.Long)
        : 1.0;
    local antiCavBonusPct = antiCavMult > 1.0 ? ::Math.round((antiCavMult - 1.0) * 100.0).tointeger() : 0;
    local spearHitBonus = (targetCavalry && attackInfo != null && attackInfo.Melee && attackInfo.Spear && attackInfo.Piercing) ? 5 : 0;
    local huntBonus = (!state.Turn.HuntUsed && target.getMoraleState() == ::Const.MoraleState.Fleeing) ? 5 : 0;
    local hasTrample = M.hasPerk(actor, "Trample");
    local hasCombat = M.hasPerk(actor, "Combat");
    local hasHooves = M.hasPerk(actor, "Hooves");
    local rules = state.Family.Charge;
    local tier = state.Mount.Tier;
    local armorDmgBonusPct = (rules != null && rules.ArmorDamageMult > 1.0) ? ::Math.round((rules.ArmorDamageMult - 1.0) * 100.0).tointeger() : 0;

    // Pure read-only base weapon damage estimation from current properties (no RNG, no state mutation)
    local curProps = actor.getCurrentProperties();
    local baseWeaponMin = curProps != null ? curProps.DamageRegularMin : 0;
    local baseWeaponMax = curProps != null ? curProps.DamageRegularMax : 0;
    if (baseWeaponMin <= 0 && baseWeaponMax <= 0 && attackInfo != null && attackInfo.Weapon != null)
    {
        try { baseWeaponMin = attackInfo.Weapon.m.RegularDamage; } catch (eW1) {}
        try { baseWeaponMax = attackInfo.Weapon.m.RegularDamageMax; } catch (eW2) {}
    }
    local baseRegMult = curProps != null ? curProps.DamageRegularMult : 1.0;
    local baseTotMult = curProps != null ? curProps.DamageTotalMult : 1.0;

    local plansOut = [];
    for (local idx = 0; idx < uniquePlans.len(); ++idx)
    {
        local p = uniquePlans[idx];
        local pEstHitChance = M.getChargeWeaponHitchance(actor, target, p);
        local hInfo = this.inspectPathHazards(actor, p);
        local hostilesAtLanding = M.countHostilesAround(actor, p.Landing);
        local bogAtLanding = M.bog(state.Family.Reach, hostilesAtLanding, state.Mount.BogTolerance, hasCombat);
        local ignoreReach = (attack != null) && M.ignoresMountReach(attack, actor, target);
        local appliedReach = ignoreReach ? 0 : (bogAtLanding.Reach - (p.Startled && bogAtLanding.Reach > 0 ? 1 : 0));
        if (appliedReach < 0) appliedReach = 0;

        local dirFromTarget = _targetTile.getDirectionTo(p.Landing);
        local landingDirLabel = this.dirLabel(dirFromTarget);
        local turnDowngrade = !isSpectralPhase && p.Turned && rules.TurnDowngrades;
        local trampleRange = (!isSpectralPhase && hasTrample && p.Distance >= rules.TrampleMin) ? M.TrampleDamage[tier] : null;
        local ramObj = ("Ram" in p && p.Ram != null) ? p.Ram : { Distance = 0, Tier = 0, Weight = 0, Speed = 0, BaseTotal = 0, PincerTier = 0, PincerBonus = 0, Total = 0 };
        local bracedObj = ("Braced" in p && p.Braced != null) ? p.Braced : { Distance = 0, Tier = 0, Weight = 0, Speed = 0, BaseTotal = 0, PincerTier = 0, PincerBonus = 0, Total = 0 };
        local pTier = ("PincerTier" in p) ? p.PincerTier : (p.Pincer ? 1 : 0);
        local pInfo = M.getPincerBonus(pTier, target, attack);
        local pRamPct = (!isSpectralPhase && pTier == 2) ? 50 : ((!isSpectralPhase && pTier == 1) ? 25 : 0);
        local pMorale = pTier > 0 ? (hasHooves ? pInfo.MoraleHooves : pInfo.Morale) : 0;
        local pStartled = ("Startled" in p) ? p.Startled : false;
        local pZones = ("Zones" in p) ? p.Zones : 0;
        local pPassed = ("PassedEnemies" in p && typeof p.PassedEnemies == "array") ? p.PassedEnemies.len() : 0;
        local pPassDmg = ("PassDamage" in p) ? p.PassDamage : 0;
        local pWeaponBonus = ("WeaponBonus" in p) ? p.WeaponBonus : 0;
        local pSoulImpact = ("SoulImpact" in p) ? p.SoulImpact : 0;

        local planAddDmg = isSpectralPhase ? pWeaponBonus : 0;
        local planTotMult = baseTotMult * (antiCavMult > 1.0 ? antiCavMult : 1.0);
        local estWeaponDmgMin = ::Math.floor((baseWeaponMin + planAddDmg) * baseRegMult * planTotMult).tointeger();
        local estWeaponDmgMax = ::Math.floor((baseWeaponMax + planAddDmg) * baseRegMult * planTotMult).tointeger();
        if (estWeaponDmgMin < 0) estWeaponDmgMin = 0;
        if (estWeaponDmgMax < estWeaponDmgMin) estWeaponDmgMax = estWeaponDmgMin;

        local riskTier = "clear";
        local riskLabel = "畅通";
        if (p.Hazard > 0 || p.Brace)
        {
            riskTier = "danger";
            riskLabel = p.Hazard > 0 ? ("矛墙×" + p.Hazard) : "警戒迎刺";
        }
        else if (pZones > 0 || pStartled || turnDowngrade || hInfo.hazards.len() > 0 || bogAtLanding.Level >= 2)
        {
            riskTier = "caution";
            riskLabel = pZones > 0 ? ("经控区×" + pZones) : (pStartled ? "惊马减半" : (turnDowngrade ? "转向降档" : "风险落点"));
        }

        // Check if Ram alone could dismount a mounted target (for §3.4 two-phase post-ram re-evaluation notice)
        local mayDismountOnRam = false;
        if (!isSpectralPhase && targetMounted && targetState != null && ramObj.Total > 0)
        {
            local sharePct = M.shareOf(targetState.Family.ID, targetState.Rider);
            local estShare = M.floor(ramObj.Total * sharePct * 0.01);
            if (estShare >= targetState.Record.Dur)
                mayDismountOnRam = true;
        }

        local hitEffects = [];
        if (rules.Stagger) hitEffects.push("踉跄");
        if (rules.Push == 1) hitEffects.push("击退 1 格");
        if (rules.Push == 2) hitEffects.push("击退 2 格（撞停击晕）");
        if (rules.Bleed) hitEffects.push("流血 " + M.WolfBleed[tier] + "/回合×2");
        if (rules.Chill) hitEffects.push("墓森骨寒");
        if (rules.ArmorDamageMult > 1.0) hitEffects.push("破甲 +30%");

        plansOut.push({
            index = idx,
            landingId = p.Landing.ID,
            landingLabel = landingDirLabel + "侧",
            attackDirection = p.Landing.getDirectionTo(_targetTile),
            pushStop = !isSpectralPhase && this.visiblePushStop(actor, target, p.Landing, rules.Push),
            pushDismount = !isSpectralPhase && rules.Push > 0 && targetMounted && M.hasPhysicalMount(target) && !target.getCurrentProperties().IsRooted,
            inflictsBleed = !isSpectralPhase && rules.Bleed && !target.getCurrentProperties().IsImmuneToBleeding,
            distance = p.Distance,
            wheelBonus = wheelBonus,
            turned = p.Turned,
            turnAt = p.TurnAt,
            turnDowngrade = turnDowngrade,
            startled = pStartled,
            zones = pZones,
            hazard = p.Hazard,
            hazardSources = hInfo.hazardSources,
            retreatTileId = hInfo.retreatTileID,
            brace = p.Brace,
            braceStatus = braceInfo.status,
            braceLabel = braceInfo.label,
            pincer = p.Pincer,
            pincerTier = pTier,
            pincerLabel = pInfo.Label,
            pincerHitBonus = pInfo.Hit,
            pincerRamPct = pRamPct,
            pincerShieldPct = pInfo.ShieldIgnorePct,
            pincerShieldBypass = pInfo.ShieldBypass,
            pincerMorale = pMorale,
            huntBonus = huntBonus,
            ram = {
                distance = ramObj.Distance, tier = ramObj.Tier, weight = ramObj.Weight,
                speed = ("Speed" in ramObj) ? ramObj.Speed : 0,
                baseTotal = ("BaseTotal" in ramObj) ? ramObj.BaseTotal : ramObj.Total,
                pincerBonus = ("PincerBonus" in ramObj) ? ramObj.PincerBonus : 0,
                total = ramObj.Total
            },
            bracedRam = {
                distance = bracedObj.Distance, tier = bracedObj.Tier, weight = bracedObj.Weight,
                speed = ("Speed" in bracedObj) ? bracedObj.Speed : 0,
                total = bracedObj.Total
            },
            estHitChance = pEstHitChance,
            estWeaponDmgMin = estWeaponDmgMin,
            estWeaponDmgMax = estWeaponDmgMax,
            spectralPassed = pPassed,
            spectralPassDmg = pPassDmg,
            spectralWeaponBonus = pWeaponBonus,
            spectralSoulImpact = pSoulImpact,
            landingHostiles = hostilesAtLanding,
            bogLevel = bogAtLanding.Level,
            bogDefense = bogAtLanding.Defense,
            appliedReach = appliedReach,
            ignoreReach = ignoreReach,
            trampleMin = trampleRange != null ? trampleRange[0] : 0,
            trampleMax = trampleRange != null ? trampleRange[1] : 0,
            hitEffects = hitEffects,
            steps = hInfo.steps,
            terrainHazards = hInfo.hazards,
            riskTier = riskTier,
            riskLabel = riskLabel,
            mayDismountOnRam = mayDismountOnRam,
            score = p.Score
        });
    }

    local activePlanOut = plansOut[activeIdx];

    return {
        valid = true,
        isSpectralPhase = isSpectralPhase,
        skillName = isSpectralPhase ? "灵体贯阵" : "骑兵冲锋",
        actorId = actor.getID(),
        actorName = actor.getName(),
        targetId = target.getID(),
        targetName = target.getName(),
        targetTileId = _targetTile.ID,
        mountName = state.Mount.Name,
        familyName = state.Family.Name,
        mountTier = tier,
        weaponName = weaponName,
        attackName = attackName,
        estHitChance = activePlanOut.estHitChance,
        estWeaponDmgMin = activePlanOut.estWeaponDmgMin,
        estWeaponDmgMax = activePlanOut.estWeaponDmgMax,
        antiCavMult = antiCavMult,
        antiCavBonusPct = antiCavBonusPct,
        armorDmgBonusPct = armorDmgBonusPct,
        spearHitBonus = spearHitBonus,
        targetMounted = targetMounted,
        targetMountName = targetState != null && targetState.Mount != null ? targetState.Mount.Name : "",
        targetMountDur = targetState != null ? targetState.Record.Dur : 0,
        targetMountDurMax = targetState != null ? targetState.Record.DurMax : 0,
        targetArmorVal = targetState != null ? targetState.Record.ArmorVal : 0,
        targetArmorMax = (targetState != null && targetState.Record.Armor != null && targetState.Record.Armor in M.Armors) ? M.Armors[targetState.Record.Armor].Armor : 0,
        costAP = cost != null ? cost.AP : 5,
        costFatigue = cost != null ? cost.Fatigue : 25,
        planCount = plansOut.len(),
        activeIndex = activeIdx,
        active = activePlanOut,
        plans = plansOut
    };
};

U.pushChargePreviewToJS <- function( _preview )
{
    try
    {
        if (!this.isInCombat() || ::Tactical.State == null || ::Tactical.State.m.TacticalScreen == null)
            return;
        local handle = ::Tactical.State.m.TacticalScreen.m.JSHandle;
        if (handle == null)
            return;
        if (_preview == null)
            handle.asyncCall("paleChargePreviewHide", null);
        else
            handle.asyncCall("paleChargePreview", _preview);
    }
    catch (e) {}
};

U.highlightChargePlan <- function( _actor, _activePlan, _allPlans )
{
    if (_activePlan == null)
        return;
    try
    {
        local hl = ::Tactical.getHighlighter();
        if (hl == null)
            return;
        local icon = ::Const.Tactical.Settings.AreaOfEffectIcon;
        // Highlight alternative candidate landings first so the active path stays prominent.
        if (typeof _allPlans == "array" && _allPlans.len() > 1)
        {
            foreach (p in _allPlans)
            {
                if (p == null || p.Landing == null || p.Landing.ID == _activePlan.Landing.ID)
                    continue;
                hl.addOverlayIcon(icon, p.Landing, p.Landing.Pos.X, p.Landing.Pos.Y);
            }
        }
        foreach (tile in _activePlan.Path)
            hl.addOverlayIcon(icon, tile, tile.Pos.X, tile.Pos.Y);
    }
    catch (e) {}
};

U.clearChargeHover <- function( _notifyJS = true, _resetPreferred = false )
{
    if (_resetPreferred && this.ChargeHover.ActorID != 0)
    {
        try
        {
            local act = ::Tactical.getEntityByID(this.ChargeHover.ActorID);
            if (act != null && !::MSU.isNull(act))
            {
                local idsToClear = [M.ChargeID, "actives.pale_spectral_charge"];
                if (this.ChargeHover.SkillID != "" && idsToClear.find(this.ChargeHover.SkillID) == null)
                    idsToClear.push(this.ChargeHover.SkillID);
                foreach (cid in idsToClear)
                {
                    local sk = act.getSkills().getSkillByID(cid);
                    if (sk != null)
                        try { sk.m.PreferredLanding = null; } catch (ePl) {}
                }
            }
        }
        catch (e) {}
    }
    local wasActive = this.ChargeHover.Active;
    this.ChargeHover.Active = false;
    this.ChargeHover.ActorID = 0;
    this.ChargeHover.SkillID = "";
    this.ChargeHover.TargetTileID = -1;
    this.ChargeHover.PlanIndex = 0;
    this.ChargeHover.LandingID = null;
    this.ChargeHover.HudHovered = false;
    if (_notifyJS && wasActive)
        this.pushChargePreviewToJS(null);
};

// Cycle or directly select a candidate landing and write back to skill.m.PreferredLanding.
U.applyLandingChoice <- function( _actor, _targetTile, _targetLandingID, _delta )
{
    local actor = this.unwrap(_actor);
    if (actor == null || _targetTile == null)
        return null;
    local skillID = this.ChargeHover.SkillID != "" ? this.ChargeHover.SkillID : M.ChargeID;
    local skill = actor.getSkills().getSkillByID(skillID);
    if (skill == null)
        skill = actor.getSkills().getSkillByID(M.ChargeID);
    if (skill == null)
        return null;
    local uniquePlans = this.collectUniqueLandingPlans(skill.getPlans(_targetTile));
    if (uniquePlans.len() == 0)
        return null;

    local curIdx = 0;
    if (skill.m.PreferredLanding != null)
    {
        for (local i = 0; i < uniquePlans.len(); ++i)
            if (uniquePlans[i].Landing.ID == skill.m.PreferredLanding)
            {
                curIdx = i;
                break;
            }
    }

    local nextIdx = curIdx;
    if (_targetLandingID != null)
    {
        for (local j = 0; j < uniquePlans.len(); ++j)
            if (uniquePlans[j].Landing.ID == _targetLandingID)
            {
                nextIdx = j;
                break;
            }
    }
    else if (_delta != 0)
    {
        nextIdx = (curIdx + _delta) % uniquePlans.len();
        if (nextIdx < 0)
            nextIdx += uniquePlans.len();
    }

    local chosen = uniquePlans[nextIdx];
    skill.m.PreferredLanding = chosen.Landing.ID;

    this.ChargeHover.Active = true;
    this.ChargeHover.ActorID = actor.getID();
    this.ChargeHover.SkillID = skill.getID();
    this.ChargeHover.TargetTileID = _targetTile.ID;
    this.ChargeHover.PlanIndex = nextIdx;
    this.ChargeHover.LandingID = chosen.Landing.ID;

    try
    {
        local hl = ::Tactical.getHighlighter();
        if (hl != null)
            hl.clearOverlayIcons();
    }
    catch (e) {}
    this.highlightChargePlan(actor, chosen, uniquePlans);

    local preview = this.buildChargePreview(actor, _targetTile, skill);
    this.pushChargePreviewToJS(preview);
    try { ::Tooltip.reload(); } catch (eTt) {}
    return preview;
};

U.resolveHoverContext <- function()
{
    if (!this.isInCombat() || ::Tactical.TurnSequenceBar == null)
        return null;
    local actor = this.unwrap(::Tactical.TurnSequenceBar.getActiveEntity());
    if (actor == null || !actor.isAlive() || !actor.isPlayerControlled())
        return null;
    local tile = null;
    try { tile = ::Tactical.State.getLastTileHovered(); } catch (e) { tile = null; }
    if ((tile == null || !tile.IsOccupiedByActor) && this.ChargeHover.TargetTileID >= 0)
    {
        try
        {
            local size = ::Tactical.getMapSize();
            for (local x = 0; x < size.X && tile == null; ++x)
                for (local y = 0; y < size.Y; ++y)
                {
                    local cand = ::Tactical.getTileSquare(x, y);
                    if (cand != null && cand.ID == this.ChargeHover.TargetTileID)
                    {
                        tile = cand;
                        break;
                    }
                }
        }
        catch (e2) {}
    }
    if (tile == null || !tile.IsOccupiedByActor)
        return null;
    return { Actor = actor, Tile = tile };
};

U.cycleChargeLanding <- function( _delta = 1 )
{
    local ctx = this.resolveHoverContext();
    if (ctx == null)
        return null;
    return this.applyLandingChoice(ctx.Actor, ctx.Tile, null, _delta);
};

U.selectChargeLanding <- function( _landingTileID )
{
    local ctx = this.resolveHoverContext();
    if (ctx == null || _landingTileID == null)
        return null;
    local lid = typeof _landingTileID == "integer" ? _landingTileID : _landingTileID.tointeger();
    return this.applyLandingChoice(ctx.Actor, ctx.Tile, lid, 0);
};

// Pure read-only threat breakdown when hovering a visible enemy cavalry unit (§3.8 & §3.9).
U.buildEnemyThreatTooltip <- function( _actor )
{
    local out = [];
    local actor = this.unwrap(_actor);
    if (actor == null || !actor.isPlacedOnMap() || !actor.isAlive() || actor.isDying())
        return out;
    if (actor.isAlliedWithPlayer() || actor.isHiddenToPlayer() || !actor.isDiscovered())
        return out;
    if (!M.isMounted(actor))
        return out;

    local state = M.getState(actor);
    if (state == null)
        return out;
    local rec = state.Record;
    local fam = state.Family;
    local armorDef = M.getArmorDef(state);
    local isLight = M.isLight(actor);

    local mountLine = "坐骑：" + state.Mount.Name + "（" + state.Mount.Tier + "阶" + fam.Name + " · " + (isLight ? "轻骑" : "重骑") + "）耐久 " + rec.Dur + " / " + rec.DurMax;
    if (armorDef != null)
        mountLine += "｜鞍甲 " + armorDef.Name + " " + rec.ArmorVal + "/" + armorDef.Armor + "（" + M.armorCondition(rec.Armor, rec.ArmorVal) + "）";
    out.push({ id = 91, type = "text", icon = "ui/icons/health.png", text = mountLine });

    // Charge status, range, pass-zones, and current vs move-then-charge threat range
    if (fam.Charge != null)
    {
        local cd = M.chargeCooldownLeft(state);
        local maxRange = M.chargeRange(state);
        local passZones = fam.Charge.IgnoreZoneOfControl ? 99 : (fam.Charge.PassZones + state.Mount.PassZones + (M.hasPerk(actor, "Hooves") ? 1 : 0));
        local cdText = cd <= 0 ? ::MSU.Text.colorNegative("冲锋就绪") : ("冲锋冷却（还需 " + cd + " 回合）");
        local passText = fam.Charge.IgnoreZoneOfControl ? "无视控制区与矛墙" : (passZones > 0 ? ("可穿 " + passZones + " 格控制区") : "不可穿控制区");
        local threatNote = "";
        local engaged = actor.getTile().hasZoneOfControlOtherThan(actor.getAlliedFactions());
        if (cd <= 0 && !actor.getCurrentProperties().IsRooted && !actor.getCurrentProperties().IsStunned)
        {
            local main = M.getMainhandMelee(actor);
            local twoH = main != null && main.isItemType(::Const.Items.ItemType.TwoHanded);
            local cost = M.chargeCost(state, twoH);
            local apMax = actor.getActionPointsMax();
            local moveAP = ::Math.max(0, apMax - (cost != null ? cost.AP : 5));
            local extraSteps = isLight ? (moveAP >= 2 ? 2 + (moveAP - 2) / 2 : moveAP) : (moveAP / 2);
            local directThreat = engaged ? 0 : (maxRange + 1);
            local moveThreat = engaged ? 0 : (maxRange + 1 + extraSteps);
            threatNote = engaged
                ? "（已接战，当前不可直接冲锋）"
                : ("｜直冲威胁 " + directThreat + " 格 / 先走再冲潜在 " + moveThreat + " 格");
        }
        out.push({ id = 92, type = "text", icon = "ui/icons/action_points.png", text = cdText + " · 最远 " + maxRange + " 格 · " + passText + threatNote });
    }
    else
    {
        out.push({ id = 92, type = "text", icon = "ui/icons/special.png", text = fam.Name + "无冲锋，擅复杂地形机动与吐网控场" });
    }

    // Horsemanship perks list
    local perks = [];
    if (M.hasPerk(actor, "Combat")) perks.push("骑战");
    if (M.hasPerk(actor, "Archery")) perks.push("骑射");
    if (M.hasPerk(actor, "Trample")) perks.push("践踏");
    if (M.hasPerk(actor, "Wheel")) perks.push("回马");
    if (M.hasPerk(actor, "Hooves")) perks.push("铁蹄冲阵");
    if (perks.len() > 0)
    {
        local pStr = "";
        foreach (i, pn in perks)
            pStr += (i == 0 ? "" : "、") + pn;
        out.push({ id = 93, type = "text", icon = "ui/icons/special.png", text = "敌方骑术特技：" + pStr });
    }

    // Rooted / Netted break-free preview (§3.9)
    if (actor.getCurrentProperties().IsRooted)
    {
        local netSkill = actor.getSkills().getSkillByID("effects.net");
        local pen = 0;
        if (netSkill != null)
        {
            try { if (netSkill.m.IsReinforced) pen = 15; } catch (e2) {}
        }
        local bfChance = ::Math.max(5, ::Math.min(95, actor.getCurrentProperties().getMeleeSkill() - 10 - pen));
        out.push({ id = 94, type = "text", icon = "ui/tooltips/warning.png", text = "已被定身（禁冲锋/回马，触及 ×0.5；预估挣脱率约 " + bfChance + "%）" });
    }

    return out;
};

// ---------------------------------------------------------------------------
// 8. Hooks: Charge Skill, Actor Tooltip, Tactical State, TacticalScreen & WorldEventScreen
// ---------------------------------------------------------------------------

mod.hook("scripts/skills/actives/pale_mounted_charge", function(q)
{
    // Right-side enemy tooltip keeps only the clean hitchance line; full charge breakdown lives in left .pale-charge-hud.
    q.getHitFactors = @(__original) function( _targetTile )
    {
        return [];
    };

    q.onTargetSelected = @(__original) function( _targetTile )
    {
        try
        {
            if (_targetTile == null || !_targetTile.IsOccupiedByActor)
                return __original(_targetTile);
            local actor = this.getContainer().getActor();
            if (U.ChargeHover.TargetTileID != _targetTile.ID || U.ChargeHover.ActorID != actor.getID())
                this.m.PreferredLanding = null;
            local uniquePlans = U.collectUniqueLandingPlans(this.getPlans(_targetTile));
            local activePlan = this.getPlan(_targetTile);
            if (activePlan == null)
                return __original(_targetTile);

            U.highlightChargePlan(actor, activePlan, uniquePlans);

            local activeIdx = 0;
            for (local i = 0; i < uniquePlans.len(); ++i)
                if (uniquePlans[i].Landing.ID == activePlan.Landing.ID)
                {
                    activeIdx = i;
                    break;
                }
            U.ChargeHover.Active = true;
            U.ChargeHover.ActorID = actor.getID();
            U.ChargeHover.SkillID = this.getID();
            U.ChargeHover.TargetTileID = _targetTile.ID;
            U.ChargeHover.PlanIndex = activeIdx;
            U.ChargeHover.LandingID = activePlan.Landing.ID;

            local preview = U.buildChargePreview(actor, _targetTile, this);
            U.pushChargePreviewToJS(preview);
        }
        catch (e)
        {
            ::logWarning("[PaleSovereign][MountsUI] onTargetSelected hook error: " + e);
            return __original(_targetTile);
        }
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        U.clearChargeHover(true, false);
        return __original(_user, _targetTile);
    };
});

// Strip ModMaxiTooltips attack_info_tooltip (maxi-damage-tooltip) and duplicate hit factors on charge skills,
// keeping only the single clean "XX% 几率命中" header line on the right enemy tooltip.
U.installMaxiTooltipPatch <- function()
{
    try
    {
        if (!("ModMaxiTooltips" in ::getroottable()) || !("TacticalTooltip" in ::ModMaxiTooltips) || !("hitChanceTooltip" in ::ModMaxiTooltips.TacticalTooltip))
            return;
        local tt = ::ModMaxiTooltips.TacticalTooltip;
        if ("_paleChargeHitWrapped" in tt && tt._paleChargeHitWrapped)
            return;
        local origHitChance = tt.hitChanceTooltip;
        tt.hitChanceTooltip = function( _entity, _skill )
        {
            local ret = origHitChance.call(this, _entity, _skill);
            if (_skill != null && !::MSU.isNull(_skill))
            {
                local sid = "";
                try { sid = _skill.getID(); } catch (eId) { sid = ""; }
                if ((sid == M.ChargeID || sid == "actives.pale_spectral_charge") && typeof ret == "array")
                {
                    foreach (entry in ret)
                    {
                        if (typeof entry == "table" && (("id" in entry && entry.id == 10) || ("type" in entry && entry.type == "headerText")))
                            entry.children <- [];
                    }
                }
            }
            return ret;
        };
        tt._paleChargeHitWrapped <- true;
    }
    catch (e)
    {
        ::logWarning("[PaleSovereign][MountsUI] installMaxiTooltipPatch error: " + e);
    }
};

mod.hook("scripts/states/tactical_state", function(q)
{
    q.onInit = @(__original) function()
    {
        U.installMaxiTooltipPatch();
        U.clearChargeHover(false, false);
        return __original();
    };

    q.onBattleEnded = @(__original) function( ... )
    {
        U.clearChargeHover(true, false);
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };

    q.executeEntityTravel = @(__original) function( ... )
    {
        U.clearChargeHover(true, true);
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };

    q.executeEntitySkill = @(__original) function( ... )
    {
        U.clearChargeHover(true, false);
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };

    q.onUpdate = @(__original) function()
    {
        local ret = __original();
        if (U.ChargeHover.Active)
        {
            try
            {
                local stateNow = this.getCurrentActionState();
                local activeEnt = ::Tactical.TurnSequenceBar != null ? U.unwrap(::Tactical.TurnSequenceBar.getActiveEntity()) : null;
                local selID = "";
                try
                {
                    local rawSel = this.m.SelectedSkillID;
                    if (typeof rawSel == "string")
                        selID = rawSel;
                }
                catch (eSel) {}
                local wrongSkill = (selID != "" && selID != M.ChargeID && selID != "actives.pale_spectral_charge");
                local wrongActor = (activeEnt == null || activeEnt.getID() != U.ChargeHover.ActorID);
                if (stateNow != ::Const.Tactical.ActionState.SkillSelected || wrongSkill || wrongActor)
                {
                    U.clearChargeHover(true, true);
                }
            }
            catch (e) { U.clearChargeHover(true, false); }
        }
        return ret;
    };
});

mod.hook("scripts/ui/screens/tactical/tactical_screen", function(q)
{
    q.onPaleChargeCycleLanding <- function( _delta = 1 )
    {
        try
        {
            local d = typeof _delta == "integer" ? _delta : (_delta != null ? _delta.tointeger() : 1);
            return U.cycleChargeLanding(d == 0 ? 1 : d);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleChargeCycleLanding: " + e);
            return null;
        }
    };

    q.onPaleChargeSelectLanding <- function( _landingTileID )
    {
        try
        {
            return U.selectChargeLanding(_landingTileID);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleChargeSelectLanding: " + e);
            return null;
        }
    };

    q.onPaleChargeGetPreview <- function( _arg = null )
    {
        try
        {
            local ctx = U.resolveHoverContext();
            if (ctx == null)
                return null;
            return U.buildChargePreview(ctx.Actor, ctx.Tile);
        }
        catch (e) { return null; }
    };

    q.onPaleChargeClearHover <- function( _arg = null )
    {
        try { U.clearChargeHover(true, true); } catch (e) {}
        return true;
    };

    q.onPaleChargeHudHover <- function( _flag )
    {
        try { U.ChargeHover.HudHovered = (_flag == true); } catch (e) {}
        return true;
    };
});

mod.hook("scripts/ui/screens/world/world_event_screen", function(q)
{
    q.onPaleMountsGetState <- function( _arg = null )
    {
        try { return U.buildSnapshot(); }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsGetState: " + e);
            return { epoch = U.TxEpoch, error = "" + e, brothers = [], coffins = [], stashMounts = [], stashArmors = [], pending = [], carrion = [] };
        }
    };

    q.onPaleMountsPreview <- function( _payload )
    {
        try { return U.previewDraft(_payload); }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsPreview: " + e);
            return { ok = false, errors = ["预览异常：" + e], warnings = [] };
        }
    };

    q.onPaleMountsBroPreview <- function( _data )
    {
        try
        {
            if (_data == null || typeof _data != "table")
                return null;
            local bid = ("broId" in _data) ? _data.broId : null;
            local muid = U.safeStr(("mountUid" in _data) ? _data.mountUid : "", "");
            local auid = U.safeStr(("armorUid" in _data) ? _data.armorUid : "", "");
            local rides = ("rides" in _data) ? (_data.rides == true) : true;
            return U.computeBroDraftPreview(bid, muid, auid, rides);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsBroPreview: " + e);
            return null;
        }
    };

    q.onPaleMountsApply <- function( _payload )
    {
        try { return U.applyTransaction(_payload); }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsApply: " + e);
            return { ok = false, epoch = U.TxEpoch, errors = ["应用异常：" + e], error = "应用异常：" + e };
        }
    };

    q.onPaleMountsClaimPending <- function( _arg = null )
    {
        try { return U.claimPendingAction(); }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsClaimPending: " + e);
            return { ok = false, error = "领取异常：" + e };
        }
    };

    q.onPaleMountsLichRecall <- function( _data )
    {
        try
        {
            local cKey = (_data != null && "coffinKey" in _data) ? _data.coffinKey : "";
            local gKey = (_data != null && "groupKey" in _data) ? _data.groupKey : "";
            local incFav = (_data != null && "includeFavorites" in _data) ? (_data.includeFavorites == true) : false;
            return U.lichRecallAction(cKey, gKey, incFav);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsLichRecall: " + e);
            return { ok = false, error = "冢王归鞍异常：" + e };
        }
    };

    q.onPaleMountsSaddlePet <- function( _data )
    {
        try
        {
            local cKey = (_data != null && "coffinKey" in _data) ? _data.coffinKey : "";
            local bID = (_data != null && "broId" in _data) ? _data.broId : null;
            return U.saddlePetAction(cKey, bID);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsSaddlePet: " + e);
            return { ok = false, error = "宠物上鞍异常：" + e };
        }
    };

    q.onPaleMountsUnsaddlePet <- function( _data )
    {
        try
        {
            local mUID = (_data != null && "mountUid" in _data) ? _data.mountUid : "";
            local bID = (_data != null && "broId" in _data) ? _data.broId : null;
            return U.unsaddlePetAction(mUID, bID);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsUnsaddlePet: " + e);
            return { ok = false, error = "宠物解鞍异常：" + e };
        }
    };

    q.onPaleMountsCarrionResolve <- function( _data )
    {
        try
        {
            local uid = (_data != null && "uid" in _data) ? _data.uid : "";
            local ch = (_data != null && "choice" in _data) ? _data.choice : "";
            return U.resolveCarrionAction(uid, ch);
        }
        catch (e)
        {
            ::logError("[PaleSovereign][MountsUI] onPaleMountsCarrionResolve: " + e);
            return { ok = false, error = "收殓处理异常：" + e };
        }
    };
});

// ---------------------------------------------------------------------------
// 9. Pale Sovereign Camp Page Registration (x_mounts_prep via S.addPage)
// ---------------------------------------------------------------------------

U.renderCampPage <- function( _event, _screen )
{
    local oath = 0;
    try { oath = ("oath" in S) ? S.oath() : 0; } catch (e) { oath = 0; }
    S.LastPageHint = "MOUNTS:prep:" + oath;
    _screen.Text = "正在开启亡者营地「坐骑整备」面板：统一调配名册坐骑、亡灵棺椁配骑、仓库坐骑鞍甲、步战切换与满仓待领取。";
    return "mounts_prep";
};

U.registerCampPage <- function()
{
    if ("addPage" in S && (!("ExtraPages" in S) || !("x_mounts_prep" in S.ExtraPages)))
    {
        S.addPage("x_mounts_prep", "坐骑整备", "mounts_prep", function( _event, _screen )
        {
            try
            {
                return U.renderCampPage(_event, _screen);
            }
            catch (e)
            {
                ::logError("[PaleSovereign][MountsUI] x_mounts_prep render error: " + e);
                _screen.Text = "坐骑整备面板初始化异常：" + e;
                return "mounts_prep";
            }
        }, "@camp");
    }
};

U.registerCampPage();
U.installMaxiTooltipPatch();
