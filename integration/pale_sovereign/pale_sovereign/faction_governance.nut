local S = ::PaleSovereign, F = S.FH, C = ::Conquest;
local definition = function( label, mode, capital = false, upgrades = null )
{
    return { Label = label, Mode = mode, Governed = mode > 0, Tax = mode == 1, Undead = mode == 2,
        Capital = capital, Upgrades = upgrades == null ? [] : upgrades };
};
S.ConquestSpecs <- {
    none = definition("", 0),
    ruled = definition("恐惧税统治", 1),
    undead_city = definition("亡者之城", 2),
    border_keep = definition("冥府边堡", 2, true, ["death_forge", "sky_altar"]),
    gilded_necropolis = definition("鎏金沙冢圣城", 2, true, ["eagle_altar", "salt_works"]),
    goblin_necropolis = definition("暗夜骸蝠巢都", 2, true, ["bat", "spider", "wolf"])
};
S.conquestSpec = function( _town )
{
    local defs = this.ConquestSpecs;
    if (!this.isActive() || _town == null || ::MSU.isNull(_town)) return defs.none;
    local f = _town.getFlags(), role = f.get("ConquestRole");
    if (f.get("IsPlayerBase") == true) return defs.none;
    if (role == "goblin_necropolis")
        return f.get("FH_Kind") == "court" && f.get("FH_Controlled") == true ? defs.goblin_necropolis : defs.none;
    if (!f.has("PaleConquestMode") && typeof role != "string") return defs.none;
    if (!C.isOwnedByPlayer(_town)) return defs.none;
    if (typeof role == "string" && role in defs) return defs[role];
    local mode = f.getAsInt("PaleConquestMode");
    return mode == 2 ? defs.undead_city : mode == 1 ? defs.ruled : defs.none;
};
S.conquestMode = function( _town ) { return this.conquestSpec(_town).Mode; };
S.governedSites <- function()
{
    local sites = C.getOwnedSettlements().filter(@(_, s) S.conquestSpec(s).Governed);
    if (F.Enabled && "getHub" in F)
    {
        local court = F.getHub("court");
        if (court != null)
        {
            local loc = F.site(court);
            if (loc != null && S.conquestSpec(loc).Capital) sites.push(loc);
        }
    }
    return sites;
};
S.conquestReserveBonus = function()
{
    local bonus = 0, rank = 0;
    foreach (town in this.governedSites())
    {
        if (this.conquestSpec(town).Capital) bonus += [60, 40, 25][::Math.min(2, rank++)];
        else bonus += this.conquestTownReserveBonus(town);
    }
    return bonus;
};
S.hasCapitalUpgrade <- function( _branch )
{
    if (!F.Enabled || !this.isActive()) return false;
    foreach (town in this.governedSites())
        if (this.conquestSpec(town).Capital && town.getFlags().get("ConquestUpgrade") == _branch) return true;
    return false;
};
S.capitalChoices <- function( _screen, _town )
{
    if (!F.Enabled) return;
    local kind = _town.getFlags().get("FH_Kind");
    local role = kind == "north" ? "border_keep" : kind == "south" ? "gilded_necropolis" : null;
    if (role == null) return;
    local expected = _town.getFlags().getAsInt("FH_Epoch");
    _screen.Options.push({
        Text = "改造为" + S.ConquestSpecs[role].Label + "，接管首都工坊",
        function getResult( _event )
        {
            if (_town.getFlags().getAsInt("FH_Epoch") != expected) return 0;
            local text = S.conquestChoose(_town, 2, role);
            if (text == null) return 0;
            _event.m.PaleConquestResult <- "旗帜落下，导师在城门内重新点燃魂火。" + S.ConquestSpecs[role].Label
                + "已落成，可在战区军情中选择专精。";
            return "PaleConquestResult";
        }
    });
};
F.Upgrades <- {
    death_forge = ["死亡骑士军工", 8, 1, "trade/copper_ingots_item"],
    sky_altar = ["骸骨飞行骑兵总坛", 10, 1, "loot/ancient_gold_coins_item"],
    eagle_altar = ["葬鹰远征坛", 8, 1, "loot/valuable_furs_item"],
    salt_works = ["沙海炼金工坊", 7, 2, "trade/salt_item"],
    bat = ["蝠群骸巢", 6, 1, "misc/vampire_dust_item"],
    spider = ["蛛群骸窟", 6, 3, "misc/spider_silk_item"],
    wolf = ["狼群骸原", 6, 3, "misc/werewolf_pelt_item"]
};
F.setUpgrade <- function( _town, _key )
{
    local spec = S.conquestSpec(_town), f = _town.getFlags();
    if (!spec.Capital || spec.Upgrades.find(_key) == null || f.get("ConquestUpgrade") == _key) return false;
    if (f.has("ConquestUpgrade"))
    {
        if (spec != S.ConquestSpecs.goblin_necropolis || !S.changeReserve(-20)) return false;
    }
    f.set("ConquestUpgrade", _key);
    f.set("FH_NextWorkshop", ::World.getTime().Days + this.Upgrades[_key][1]);
    return true;
};
S.conquestDay = function()
{
    if ("refreshAllConquestContracts" in S) S.refreshAllConquestContracts(false);
    local today = ::World.getTime().Days;
    foreach (town in S.governedSites())
    {
        local f = town.getFlags(), spec = S.conquestSpec(town);
        if (f.getAsInt("FH_GovernanceDay") == today) continue;
        local active = spec.Capital;
        if (!active)
            foreach (a in town.getActiveAttachedLocations())
                if (a.getTypeID() == "attached_location.pale_cemetery") { active = true; break; }
        if (!active) continue;
        f.set("FH_GovernanceDay", today);
        S.changeReserve(4);
        if (S.oath() == S.Oath.Scourge && ::Math.rand(1, 100) <= 10) S.pendingItem("misc/pale_jade_item");
        local key = f.get("ConquestUpgrade");
        if (!spec.Capital || typeof key != "string" || !(key in F.Upgrades)) continue;
        local r = F.Upgrades[key];
        if (today >= f.getAsInt("FH_NextWorkshop"))
        {
            f.set("FH_NextWorkshop", today + r[1]);
            for (local i = 0; i < r[2]; ++i) S.pendingItem(r[3]);
            if ("sendUndeadPatrol" in F) F.sendUndeadPatrol(town, key);
        }
    }
};
