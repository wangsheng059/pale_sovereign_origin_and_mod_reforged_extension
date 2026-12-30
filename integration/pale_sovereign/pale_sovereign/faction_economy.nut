// All material amounts are quarter points. Crowns are whole coins.
local F = ::PaleSovereign.FH;
F.Pools <- {
    court = ["Stockpile", "", "BatBrood", "WolfPack", "SpiderBrood"],
    north = ["Armory", "Manpower", "WarhorsePool", "SkyAeriePool"],
    south = ["SpiceGold", "AlchemyPowder", "CamelSerpentPool", "EaglePool"],
    holy = ["Zeal", "SanctifiedArmory", "SanctumAerie"]
};
F.Seeds <- { court = [80,0,45,45,45], north = [65,65,50,40], south = [65,60,50,40], holy = [60,60,45] };
F.Mints <- { court = 1200, north = 2000, south = 2500, holy = 1500 };
F.Exchange <- { Armory = 10, SpiceGold = 15, AlchemyPowder = 8, Stockpile = 6, SanctifiedArmory = 8 };
F.RepairPrice <- {
    court = { Stockpile = 80 }, north = { Armory = 40, Manpower = 40 },
    south = { SpiceGold = 48, AlchemyPowder = 32 }, holy = { Zeal = 40, SanctifiedArmory = 40 }
};
F.Prices <- {
    court = {
        skirmisher = [2], sapper = [2], ambusher = [3], guerrilla = [3], rider = [3], bat_rider = [3],
        hunter = [4], spider = [4], overseer = [6], shaman = [6], champion = [3]
    },
    north = {
        foot = [2,2], squire = [2,2], bill = [2,3], crossbow = [2,3], heavy = [3,3], heavy_bill = [3,3],
        arbalest = [3,3], scout = [3,3], sergeant = [3,4], standard = [3,4], sword = [4,4], knight = [4,4],
        pegasus = [4,4], fencer = [4,4], paladin = [5,5], marshal = [5,5], herald = [5,5], gryphon = [6,5], champion = [2,2]
    },
    south = {
        slave = [1,0], aux = [1,0], conscript = [2,1], polearm = [2,1], officer = [4,2], serpent = [4,2],
        assassin = [4,3], eagle = [4,3], gunner = [3,5], engineer = [3,4], mortar = [6,12], camel = [3,1], champion = [2,1]
    },
    holy = {
        penitent = [2,1], monk = [3,2], priest = [4,2], hunter = [3,3], oath = [4,3], templar = [4,4],
        judge = [5,5], inquisitor = [6,4], aux = [2,2], champion = [2,2]
    }
};
F.BeastPrice <- {
    dire_mount_wolf = ["WolfPack",6], tamed_direwolf = ["WolfPack",8], frenzied_direwolf = ["WolfPack",14],
    spider = ["SpiderBrood",6], venomfang_spider = ["SpiderBrood",10], giant_spider = ["SpiderBrood",16],
    wild_giant_spider = ["SpiderBrood",20], cave_bat = ["BatBrood",8], sky_hunter_bat = ["BatBrood",12],
    vampire_bat = ["BatBrood",8], summon_bat = ["BatBrood",4],
    nag = ["WarhorsePool",6], warhorse = ["WarhorsePool",10], knight_warhorse = ["WarhorsePool",16],
    pegasus = ["SkyAeriePool",12], royal_pegasus = ["SkyAeriePool",16], tamed_gryphon = ["SkyAeriePool",20],
    royal_gryphon = ["SkyAeriePool",28], camel = ["CamelSerpentPool",6], war_camel = ["CamelSerpentPool",10],
    serpent_mount = ["CamelSerpentPool",14], carrion_vulture = ["EaglePool",8], desert_eagle = ["EaglePool",12],
    golden_eagle = ["EaglePool",18], sanctum_pegasus = ["SanctumAerie",16], sanctum_gryphon = ["SanctumAerie",28],
    sanctum_warhorse = ["SanctifiedArmory",12]
};
F.GoodsPrice <- {
    ground1 = [8,20], ground2 = [12,32], ground3 = [16,40], giant_spider = [20,48],
    air1 = [16,40], air2 = [16,40], air3 = [20,48], air4 = [20,60], light = [8,4], medium = [12,8],
    heavy = [20,12], shell = [20,16], wing4 = [24,16], lance = [12,0], heavy_lance = [20,0],
    named_lance = [32,0], blessed = [20,0]
};
F.AirPools <- ["SkyAeriePool","BatBrood","EaglePool","SanctumAerie"];
F.initAccounts <- function( h )
{
    h.Balance <- {};
    h.Floor <- {};
    h.Cap <- {};
    h.Reserved <- {};
    h.Flow <- {};
    h.Tails <- {};
    h.Holds <- {};
    h.LastMobilized <- -30;
    h.LastTotal <- -30;
    h.LastPurchase <- -10;
    h.LastProsperity <- -10;
    h.Plan <- null;
    h.ShopHistory <- [];
    h.LastEmergency <- 0;
    foreach (i, key in this.Pools[h.Kind])
    {
        if (key == "") continue;
        h.Balance[key] <- this.Seeds[h.Kind][i] * 4;
        h.Cap[key] <- ("FrontierCap" in this && h.Kind in this.FrontierCap) ? this.FrontierCap[h.Kind][key] : (key=="Stockpile" ? 800 : 400);
        h.Floor[key] <- i < 2 ? 60 : 40;
    }
    h.Balance.EmergencyRepairFund <- 0;
    h.Balance.StrategicCrowns <- this.Mints[h.Kind];
    h.Cap.EmergencyRepairFund <- 80;
    h.Cap.StrategicCrowns <- 10000;
    h.Floor.EmergencyRepairFund <- 0;
    h.Floor.StrategicCrowns <- 0;
    foreach (key, n in h.Balance)
    {
        h.Reserved[key] <- 0;
        h.Tails[key] <- 0;
        h.Flow[key] <- { Initial = n, Produced = 0, Delivered = 0, Refund = 0, Converted = 0,
            Spent = 0, Loaded = 0, Lost = 0, Overflow = 0, Withdrawn = 0 };
    }
};
F.reconcile <- function( h )
{
    foreach (k, f in h.Flow)
    {
        local computed = f.Initial + f.Produced + f.Delivered + f.Refund + f.Converted
            - f.Spent - f.Loaded - f.Lost - f.Overflow - f.Withdrawn;
        if (computed != h.Balance[k] || computed < h.Reserved[k] || h.Reserved[k] < 0 || computed > h.Cap[k]) return false;
        local held = 0;
        foreach (id, reservation in h.Holds) if (k in reservation.Cost) held += reservation.Cost[k];
        if (held != h.Reserved[k]) return false;
    }
    return true;
};
F.credit <- function( h, pool, n, source = "Produced", convert = true )
{
    if (typeof n != "integer" || n <= 0 || !(pool in h.Balance) || !(pool in h.Flow) || !(source in h.Flow[pool]) || h.Destroyed) return 0;
    local accepted = ::Math.min(n, h.Cap[pool] - h.Balance[pool]), overflow = n - accepted;
    h.Flow[pool][source] += n;
    h.Flow[pool].Overflow += overflow;
    h.Balance[pool] += accepted;
    if (!convert || overflow == 0 || source == "Refund" || source == "Converted" || pool == "StrategicCrowns" || pool == "EmergencyRepairFund") return accepted;
    local target = h.Kind == "holy" ? "SanctifiedArmory" : this.Pools[h.Kind][0];
    local quantity = overflow + h.Tails[pool];
    if ("FrontierCap" in this && h.Kind in this.FrontierCap)
    {
        if (pool in this.Exchange)
        {
            this.credit(h,"StrategicCrowns",(quantity / 4)*6,"Converted",false);
            h.Tails[pool]=quantity%4;
        }
        return accepted;
    }
    if (pool in this.Exchange)
    {
        quantity = overflow * this.Exchange[pool] + h.Tails[pool];
        this.credit(h, "StrategicCrowns", quantity / 4, "Converted", false);
        h.Tails[pool] = quantity % 4;
    }
    else if (pool == "Manpower")
    {
        if (quantity >= 40 && this.D.Day >= h.LastProsperity + 10)
        {
            local town = this.site(h);
            if (town != null)
            {
                town.getFlags().set("ConquestProsperity", ::Math.min(::Conquest.MaxProsperity, ::Conquest.getProsperity(town) + 1));
                h.LastProsperity = this.D.Day;
            }
        }
        h.Tails[pool] = quantity % 40;
    }
    else
    {
        this.credit(h, target, quantity / 2, "Converted", false);
        h.Tails[pool] = quantity % 2;
    }
    return accepted;
};
F.available <- function( h, key, home = false )
{
    if (!(key in h.Balance)) return 0;
    return ::Math.max(0, h.Balance[key] - h.Reserved[key] - (home ? 0 : h.Floor[key]));
};
F.plus <- function( dest, src )
{
    foreach (k, n in src) dest[k] <- (k in dest ? dest[k] : 0) + n;
    return dest;
};
F.beastPool <- function( h, key )
{
    if ("FrontierPrices" in this && h.Kind in this.FrontierPrices)
        return key in this.FrontierPrices[h.Kind] ? this.FrontierPrices[h.Kind][key][0] : null;
    if (!(key in this.BeastPrice)) return null;
    local pool = this.BeastPrice[key][0];
    if (pool == "WarhorsePool" && h.Kind == "south") pool = "CamelSerpentPool";
    return pool in h.Balance ? pool : null;
};
F.priceUnit <- function( h, role, beast = "", champion = false, bloodline = false, fixed = false )
{
    if (fixed) return { Cost = {}, PoolID = "", PaidAmount = 0 };
    local prices = this.Prices[h.Kind], pools = this.Pools[h.Kind], cost = {};
    if (!(role in prices)) return null;
    foreach (i, n in prices[role]) cost[pools[i]] <- n + (champion ? prices.champion[i] : 0);
    if (beast == "" && "IndependentPrice" in this && role in this.IndependentPrice) beast=this.IndependentPrice[role];
    if (beast == "") return { Cost = cost, PoolID = "", PaidAmount = 0 };
    local pool = this.beastPool(h, beast);
    if (pool == null) return null;
    local fee = "FrontierPrices" in this && h.Kind in this.FrontierPrices ? this.FrontierPrices[h.Kind][beast][1] : this.BeastPrice[beast][1];
    if (bloodline && !("IndependentPrice" in this && role in this.IndependentPrice) && beast != "wild_giant_spider" && beast != "vampire_bat" && beast != "summon_bat") fee = (3 * fee + 1) / 2;
    cost[pool] <- (pool in cost ? cost[pool] : 0) + fee;
    return { Cost = cost, PoolID = pool, PaidAmount = fee };
};
F.priceGood <- function( h, kind, pool )
{
    if (!(kind in this.GoodsPrice)) return null;
    local pair = this.GoodsPrice[kind], cost = {};
    cost[h.Kind == "holy" ? "SanctifiedArmory" : this.Pools[h.Kind][0]] <- pair[0];
    if (pair[1] > 0)
    {
        if (pool == null || !(pool in h.Balance) || this.Pools[h.Kind].find(pool) == null || this.Pools[h.Kind].find(pool) < 2) return null;
        cost[pool] <- pair[1];
    }
    return cost;
};
F.quote <- function( h, cost, home = false )
{
    if (h == null || h.Destroyed || cost == null || this.IsPreSim) return false;
    foreach (k, n in cost)
        if (!(k in h.Balance) || typeof n != "integer" || n < 0 || n > this.available(h, k, home)) return false;
    return true;
};
F.reserve <- function( h, id, cost, home = false )
{
    if (id in this.D.Receipts) return false;
    if (id in h.Holds)
    {
        local r = h.Holds[id];
        if (cost == null || r.Cost.len() != cost.len() || r.Epoch != h.Epoch || r.Owner != h.Owner) return false;
        foreach (k,n in cost) if (!(k in r.Cost) || n != r.Cost[k]) return false;
        return true;
    }
    if (!this.quote(h, cost, home)) return false;
    foreach (k,n in cost) h.Reserved[k] += n;
    h.Holds[id] <- { Cost = clone cost, Epoch = h.Epoch, Owner = h.Owner, Day = this.D.Day };
    return true;
};
F.cancel <- function( h, id )
{
    if (!(id in h.Holds)) return false;
    foreach (k,n in h.Holds[id].Cost) h.Reserved[k] -= n;
    delete h.Holds[id];
    return true;
};
F.commit <- function( h, id, actual = null, product = "", reason = "Spent" )
{
    if (id in this.D.Receipts)
    {
        local r = this.D.Receipts[id];
        return r.Hub == h.UID && r.Product == product ? r : null;
    }
    if (!(id in h.Holds)) return null;
    local order = h.Holds[id], cost = actual == null ? order.Cost : actual;
    local valid = !this.IsPreSim && !h.Destroyed && h.Epoch == order.Epoch && h.Owner == order.Owner;
    foreach (k,n in cost)
        if (!(k in order.Cost) || !(k in h.Flow) || !(reason in h.Flow[k]) || typeof n != "integer" || n < 0 || n > order.Cost[k] || h.Balance[k] < n) valid = false;
    this.cancel(h, id);
    if (!valid) return null;
    foreach (k,n in cost)
    {
        h.Balance[k] -= n;
        h.Flow[k][reason] += n;
    }
    local receipt = { Reason=reason, Hub = h.UID, Owner = h.Owner, Epoch = h.Epoch, Day = this.D.Day, Paid = clone cost, Product = product };
    this.D.Receipts[id] <- receipt;
    return receipt;
};
F.debit <- function( h, id, cost, home = false, reason = "Spent" )
{
    return this.reserve(h, id, cost, home) && this.commit(h, id, null, "", reason) != null;
};
F.refundMount <- function( u, dead = false )
{
    if (u.Allocation != "allocated") return false;
    local h = this.getHub(u.SourceHubUID);
    if (dead || h == null || h.Destroyed || h.Owner != u.SourceOwnerUID || h.Epoch != u.SourceEpoch)
    {
        u.Allocation = "lost";
        return false;
    }
    u.Allocation = "refunded";
    this.credit(h, u.PoolID, u.PaidAmount, "Refund", false);
    u.Mount = "";
    u.Armor = "";
    return true;
};
F.Tiers <- [0,2500,5000,8000];
F.Levy <- [0,800,1600,2800];
F.tier <- function( h, day, large, held = 0 )
{
    if (day <= 100 || h.Frozen || h.Destroyed || day - h.LastMobilized < 12) return 0;
    local coins = this.available(h, "StrategicCrowns") + held;
    local t = day > 200 && large && day - h.LastTotal >= 30 ? 3 : day > 150 ? 2 : 1;
    while (t > 0 && coins < this.Tiers[t]) --t;
    if (!large && h.Plan != null && day < h.Plan.Day && h.Plan.Day <= day + 30 && coins - this.Levy[t] < 8000) return 0;
    return t;
};
F.eligibleGood <- function( h, day, tier, key, special = false )
{
    if (tier < 3) return true;
    if (!special && tier >= 4 && day < 100) return false;
    local count = 0;
    foreach (r in h.ShopHistory)
    {
        if (tier >= 4 && r.Tier >= 4 && day - r.Day < 15) return false;
        if (key == "giant_spider" && r.Key == key && day - r.Day < 10) return false;
        if (day - r.Day < 7 && r.Tier >= 3) ++count;
    }
    return count < 2;
};
F.changeOwner <- function( h, tx )
{
    if (tx.OwnershipEpoch <= h.Epoch || tx.OldOwnerUID != h.Owner) return false;
    foreach (id, hold in clone h.Holds) this.cancel(h, id);
    local balance = h.Balance.StrategicCrowns;
    // The founder coming home does not empty its own treasury.
    if (!("Cause" in tx) || tx.Cause != "retake" && tx.Cause != "treaty")
        this.debit(h, "withdraw." + tx.TxID, { StrategicCrowns = balance - balance / 4 }, true, "Withdrawn");
    h.Epoch = tx.OwnershipEpoch;
    h.Owner = tx.NewOwnerUID;
    h.Frozen = h.Owner != h.Original;
    h.Plan = null;
    foreach (a in h.Children)
    {
        a.Job = null;
        local loc = this.entity(a.ID);
        if (loc != null)
        {
            loc.getFlags().remove("FH_RepairVoucher");
            if (this.isLocation(h)) loc.setFaction(h.Owner);
        }
    }
    if ("recallOrders" in this) this.recallOrders(h);
    return true;
};
