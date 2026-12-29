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
    goblin_necropolis = definition("暗夜骸蝠巢都", 2, true, ["bat", "spider", "wolf"]),
    frost_necropolis = definition("极北骨帐",2,true,["mammoth_bones","frost_wings"]),
    orc_necropolis = definition("冥骸铁垒",2,true,["rock_pit","dragon_bones","blood_furnace"]),
    black_monolith_necropolis = definition("永夜黑石冥都",2,true,["imperial_foundry","nether_dragon"])
};
S.conquestSpec = function( _town )
{
    local defs = this.ConquestSpecs;
    if (!this.isActive() || _town == null || ::MSU.isNull(_town)) return defs.none;
    local f = _town.getFlags(), role = f.get("ConquestRole");
    if (f.get("IsPlayerBase") == true) return defs.none;
    if (role=="frost_necropolis" || role=="orc_necropolis" || role=="black_monolith_necropolis")
    {
        if (!F.Enabled || !("Frontiers" in F) || f.get("FH_Controlled")!=true) return defs.none;
        local h=F.of(_town);
        if (h==null || !(h.Kind in F.Frontiers) || F.Frontiers[h.Kind][6]!=role || h.Route!="necropolis" || h.Destroyed
            || h.Owner!=_town.getFaction() || h.Owner!=::Const.Faction.Player) return defs.none;
        return defs[role];
    }
    if (role == "goblin_necropolis")
        return f.get("FH_Kind") == "court" && f.get("FH_Controlled") == true ? defs.goblin_necropolis : defs.none;
    if (typeof role != "string" || !(role in defs) || !C.isOwnedByPlayer(_town)) return defs.none;
    return defs[role];
};
S.conquestMode = function( _town ) { return this.conquestSpec(_town).Mode; };
S.governedSites <- function()
{
    local sites=[], seen={};
    local add=function(s)
    {
        if (s==null || ::MSU.isNull(s) || !s.isAlive() || s.getID() in seen || !S.conquestSpec(s).Governed) return;
        seen[s.getID()] <- true;
        sites.push(s);
    };
    foreach (town in C.getOwnedSettlements()) add(town);
    if (F.Enabled && "hubs" in F) foreach (h in F.hubs()) if (F.isLocation(h)) add(F.site(h));
    sites.sort(function(a,b)
    {
        local x=a.getFlags().getAsInt("FH_Converted"), y=b.getFlags().getAsInt("FH_Converted");
        return x==y?a.getID()<=>b.getID():x<=>y;
    });
    return sites;
};
S.capitalSlots <- function(sites=null)
{
    if (sites==null) sites=this.governedSites();
    local slots={};
    foreach (town in sites)
    {
        if (!this.conquestSpec(town).Capital) continue;
        local key=town.getFlags().get("ConquestRole")=="orc_necropolis"?"orc":"site."+town.getID();
        if (!(key in slots)) slots[key] <- town;
    }
    return slots;
};
F.slotCapacity <- function(n)
{
    local bonus=0;
    foreach (index,value in [60,40,25,15,10]) if (index<n) bonus+=value;
    return bonus;
};
S.conquestReserveBonus = function()
{
    local sites=this.governedSites(), bonus=F.slotCapacity(this.capitalSlots(sites).len());
    foreach (town in sites) if (!this.conquestSpec(town).Capital) bonus+=this.conquestTownReserveBonus(town);
    return bonus+(this.get("FH.ImperialThrone")>0?40:0);
};
S.hasCapitalUpgrade <- function( _branch )
{
    if (!F.Enabled || !this.isActive()) return false;
    foreach (town in this.capitalSlots()) if (town.getFlags().get("ConquestUpgrade")==_branch) return true;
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
    mammoth_bones=["骸象铸骨场",8,[["misc/mammoth_tusk",1],["misc/mammoth_hide",1]],[["misc/mammoth_tusk",1],["misc/pale_jade_item",1]]],
    frost_wings=["寒翼冻原祭坛",8,[["misc/frost_eagle_plumes_item",2],["misc/fh_oil_ice",1]]],
    rock_pit=["岩魔锻骨坑",8,[["misc/rock_unhold_core",1],["misc/orc_black_iron_ingot",1]]],
    dragon_bones=["飞龙骸骨巢",8,[["misc/wyvern_scales_item",1],["misc/fh_oil_acid",1]]],
    blood_furnace=["狂战血肉炉",8,[["misc/orc_black_iron_ingot",1],["accessory/berserker_mushrooms_item",1]]],
    imperial_foundry=["古帝黑石铸甲殿",8,[["misc/ancient_obelisk_shard",2]]],
    nether_dragon=["冥渊骸龙祭坛",8,[["misc/ancient_obelisk_shard",1],["misc/pale_jade_item",1]]],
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
    foreach (part in goods) S.pendingItem(part[0].find("misc/fh_oil_")==0 && !::Elemental.enabled()?"misc/poison_gland_item":part[0],part[1]);
    this.sendUndeadPatrol(town,key);
    return true;
};
F.setUpgrade <- function( _town, _key )
{
    local spec = S.conquestSpec(_town), f = _town.getFlags();
    if (!spec.Capital || spec.Upgrades.find(_key) == null || f.get("ConquestUpgrade") == _key) return false;
    if (spec==S.ConquestSpecs.orc_necropolis)
    {
        local allowed={orc_bloodfang="rock_pit",orc_mirefang="dragon_bones",orc_skullsplitter="blood_furnace"};
        if (!(f.get("FH_Kind") in allowed) || allowed[f.get("FH_Kind")]!=_key) return false;
    }
    if (f.has("ConquestUpgrade") && f.get("ConquestUpgrade")!="")
    {
        if (spec!=S.ConquestSpecs.goblin_necropolis && spec!=S.ConquestSpecs.frost_necropolis && spec!=S.ConquestSpecs.black_monolith_necropolis || !S.changeReserve(-20)) return false;
    }
    f.set("ConquestUpgrade", _key);
    if (!f.has("FH_WorkshopBatch")) f.set("FH_WorkshopBatch",0);
    f.set("FH_NextWorkshop", ::World.getTime().Days + this.Upgrades[_key][1]);
    return true;
};
S.conquestDay = function()
{
    if ("refreshAllConquestContracts" in S) S.refreshAllConquestContracts(false);
    local today = ::World.getTime().Days;
    local sites=S.governedSites(), flags=::World.Flags;
    foreach (key,town in S.capitalSlots(sites))
    {
        local slot="FH.Production."+key;
        if (flags.has(slot) && flags.getAsInt(slot)>=today) continue;
        flags.set(slot,today);
        S.changeReserve(4);
        if (S.oath()==S.Oath.Scourge && flags.getAsInt("FH.CapitalJadeDay")!=today && ::Math.rand(1,100)<=10)
        {
            flags.set("FH.CapitalJadeDay",today);
            S.pendingItem("misc/pale_jade_item");
        }
    }
    foreach (town in sites)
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
        if (!spec.Capital)
        {
            S.changeReserve(4);
            if (S.oath()==S.Oath.Scourge && ::Math.rand(1,100)<=10) S.pendingItem("misc/pale_jade_item");
        }
        local key = f.get("ConquestUpgrade");
        if (!spec.Capital || typeof key != "string" || !(key in F.Upgrades)) continue;
        F.workshopOutput(town,key,today);
    }
};
