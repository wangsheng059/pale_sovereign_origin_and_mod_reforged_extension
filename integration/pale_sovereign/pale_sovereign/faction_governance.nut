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
    if (typeof role != "string" || !(role in defs) || !C.isOwnedByPlayer(_town)) return defs.none;
    return defs[role];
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
    death_forge = ["死亡骑士军工",8,[["misc/pale_jade_item",1]]],
    sky_altar = ["骸骨飞行骑兵总坛",10,[["misc/gryphon_feathers_item",1]], [["misc/pale_jade_item",1]]],
    eagle_altar = ["葬鹰远征坛",8,[["misc/eagle_feathers_item",1]], [["misc/ash_vulture_feathers_item",1]]],
    salt_works = ["沙海炼金工坊",7,[["trade/salt_item",2],["tools/fire_bomb_item",1],["misc/serpent_skin_item",1]]],
    bat = ["蝠群骸巢",6,[["misc/vampiric_bat_membrane_item",1],["misc/wyvern_scales_item",1]]],
    spider = ["蛛群骸窟",6,[["misc/spider_silk_item",3],["misc/poison_gland_item",1]]],
    wolf = ["狼群骸原",6,[["misc/werewolf_pelt_item",3],["loot/rf_hollenhund_bones_item",1]]]
};
F.workshopOutput <- function( town,key,today )
{
    if (!S.isActive() || town==null || !S.conquestSpec(town).Capital || !(key in this.Upgrades)) return false;
    local f=town.getFlags(), row=this.Upgrades[key];
    if (f.get("ConquestUpgrade")!=key || today<f.getAsInt("FH_NextWorkshop")) return false;
    // One cycle, even when the game catches up after an encounter. Never reroll a pending delivery.
    local batch=f.getAsInt("FH_WorkshopBatch");
    local goods=row[2+(batch%(row.len()-2))];
    f.set("FH_NextWorkshop",today+row[1]);
    f.set("FH_WorkshopBatch",batch+1);
    foreach (part in goods) S.pendingItem(part[0],part[1]);
    this.sendUndeadPatrol(town,key);
    return true;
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
    f.set("FH_WorkshopBatch",0);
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
        if (spec.Capital && F.Enabled && "capitalDay" in F) F.capitalDay(town,today);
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
        F.workshopOutput(town,key,today);
    }
};
