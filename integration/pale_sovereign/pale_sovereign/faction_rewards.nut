local S = ::PaleSovereign, F = S.FH, M = S.Mounts;
F.Physical <- {};
F.PendingPrizes <- {};
F.NextPrizeCheck <- 0.0;
F.Hooks.Rebind.push(function()
{
    F.PendingPrizes.clear();
    F.NextPrizeCheck=0.0;
    foreach (key,r in F.D.Rewards)
        if (r.Kind=="asset" && r.State=="reserved_pending" && r.Released) F.PendingPrizes[key] <- true;
});
F.HolyItems <- [
    "weapons/legendary/pale_crusader_dawnstar_sword", "armor/legendary/pale_crusader_eternal_plate", "helmets/legendary/pale_crusader_eternal_helm",
    "weapons/legendary/pale_crusader_radiant_scepter", "armor/legendary/pale_crusader_cardinal_vestment", "helmets/legendary/pale_crusader_cardinal_tiara",
    "weapons/legendary/pale_crusader_judgement_crossbow","armor/legendary/pale_crusader_judgement_coat","helmets/legendary/pale_crusader_judgement_hat"
];
F.CommonItems <- ["accessory/poison_item","misc/vampiric_bat_membrane_item","misc/werewolf_pelt_item","helmets/legendary/emperors_countenance","tools/reinforced_throwing_net","misc/spider_silk_item","misc/poison_gland_item",
    "loot/gemstones_item","loot/ornate_tome_item","loot/golden_chalice_item","loot/silver_bowl_item","loot/jeweled_crown_item","trade/spices_item",
    "armor_upgrades/metal_plating_upgrade","armor_upgrades/metal_pauldrons_upgrade","armor_upgrades/horn_plate_upgrade","armor_upgrades/light_padding_replacement_upgrade"];
foreach (d in F.BossData) F.CommonItems.push("weapons/legendary/pale_fh_" + d.Weapon);
F.CommonItems.extend(F.HolyItems);
foreach (path in F.CommonItems)
    if (S.SharedRewardItems.find(path) == null) S.SharedRewardItems.push(path);
F.writePhysical <- function( out )
{
    out.writeU16(this.Physical.len());
    foreach (uid,item in this.Physical)
    {
        out.writeString(uid);
        out.writeI32(item.ClassNameHash);
        item.onSerialize(out);
    }
};
F.readPhysical <- function( input )
{
    this.Physical.clear();
    local count = input.readU16();
    for (local i=0;i<count;++i)
    {
        local id = input.readString(), path = ::IO.scriptFilenameByHash(input.readI32());
        local item = ::new(path);
        item.onDeserialize(input);
        this.Physical[id] <- item;
    }
};
F.prize <- function( key, kind, path = "" )
{
    if (key in this.D.Rewards) return this.D.Rewards[key];
    local r = { RewardUID = this.next("reward"), Key = key, Kind = kind, State = "unclaimed", Day = this.D.Day, Path = path, Parts = [], Receipt = "" };
    this.D.Rewards[key] <- r;
    return r;
};
F.fixedPrize <- function( key, path, count = 1, exclusive = false )
{
    if (count <= 0 || exclusive && !S.isActive()) return false;
    local r = this.prize(key,"item",path);
    if (r.State != "unclaimed") return false;
    r.State = "reserved_pending";
    r.Count <- count;
    if (!exclusive && S.SharedRewardItems.find(path) == null) S.SharedRewardItems.push(path);
    S.pendingItem(path,count);
    r.State = "delivered";
    r.Receipt = "Reward." + path;
    return true;
};
F.holdItem <- function( key, items, release = true )
{
    local r = this.prize(key,"asset");
    if (r.State != "unclaimed" || items.len() == 0) return false;
    foreach (i,item in items)
    {
        if (item == null || ::MSU.isNull(item) || this.isCopy(item)) return false;
        if (item.getContainer() != null && !::MSU.isNull(item.getContainer())) return false;
    }
    foreach (i,item in items)
    {
        local uid = r.RewardUID + "." + i;
        this.Physical[uid] <- item;
        r.Parts.push({ UID = uid, State = "reserved_pending", ID = item.getID(), Index = i });
    }
    r.Released <- release;
    r.State = "reserved_pending";
    if (release) this.claimItems(r);
    return true;
};
F.claimItems <- function( r )
{
    if (r.State != "reserved_pending" || r.Kind != "asset" || !r.Released) return 0;
    this.PendingPrizes[r.Key] <- true;
    local stash = ::World.Assets.getStash(), n = 0;
    foreach (part in r.Parts)
    {
        if (part.State == "delivered") continue;
        if (stash == null || !stash.hasEmptySlot() || !(part.UID in this.Physical)) return n;
        local it = this.Physical[part.UID];
        stash.add(it);
        if (stash.getItems().find(it) == null) return n;
        delete this.Physical[part.UID];
        part.State = "delivered";
        ++n;
    }
    r.State = "delivered";
    delete this.PendingPrizes[r.Key];
    return n;
};
F.collectPrizes <- function()
{
    if (!this.Enabled) return 0;
    local n = 0;
    foreach (r in this.D.Rewards)
        if (r.Kind == "asset") n += this.claimItems(r);
    return n;
};
F.packMountPrize <- function( key, rec )
{
    local r = this.prize(key,"mount",rec.Mount);
    if (r.State != "unclaimed") return false;
    r.RewardUID = rec.UID;
    r.Receipt = "mount." + rec.UID;
    r.State = "reserved_pending";
    if (M.storeRecord(rec)) { r.State = "delivered"; return true; }
    foreach (p in M.getPending()) if (!p.IsArmor && p.Record.UID == rec.UID) return true;
    r.State = "unclaimed";
    return false;
};
F.mountPrize <- function( key, type, living = false )
{
    if (key in this.D.Rewards && this.D.Rewards[key].State != "unclaimed") return false;
    local wreck = S.isActive() && !living, map = M.Content.BoneBindMap;
    if (wreck && !(type in map)) return false;
    local mid = wreck ? map[type] : type;
    if (!(mid in M.Mounts) || wreck && !M.Mounts[mid].Undead) return false;
    local rec = M.newRecord(mid,{ Source = "faction", FactoryGiven = true, Champ = false });
    if (wreck) M.makeWreck(rec);
    else rec.Dur = ::Math.max(1,rec.DurMax*30/100);
    return this.packMountPrize(key,rec);
};
F.recordMountClaim <- function( uid )
{
    if (!this.Enabled || this.D == null) return;
    foreach (r in this.D.Rewards)
        if (r.Kind == "mount" && r.State == "reserved_pending" && r.RewardUID == uid) { r.State = "delivered"; return; }
};
F.rewardLegends <- function( h, id )
{
    if (this.isFrontier(h.Kind) || !(id in this.BossData)) return;
    local d = this.BossData[id], owner = h.Kind == "court" ? "GoblinCourt" : "" + h.Original;
    local key = "FirstLoot." + owner + "." + d.Loot;
    if (!(key in this.D.Rewards))
    {
        local w = this.legend(d.Weapon);
        w.m.FH_Protected = false;
        w.m.NoSoulInheritClone = false;
        w.m.IsDroppedAsLoot = true;
        this.holdItem(key,[w]);
    }
    this.fixedPrize("FirstJade."+id,"misc/pale_jade_item",1,true);
    if (id == "goblin_king_boss" && !("EverSigned" in this.D.Court && this.D.Court.EverSigned))
        this.mountPrize("FirstMount."+id,"giant_spider");
    if (id == "goblin_marshal_boss")
    {
        local roll = this.prize("FirstMount."+id,"mount","frenzied_direwolf");
        if (!("RollResolved" in roll))
        {
            roll.RollResolved <- true;
            roll.Roll <- ::Math.rand(1,100);
            if (roll.Roll <= 75) this.mountPrize(roll.Key,"frenzied_direwolf");
            else { roll.State = "delivered"; roll.Receipt = "miss"; }
        }
    }
};
F.rewardBattle <- function( h, b, receipt )
{
    if (this.isFrontier(h.Kind)) return this.rewardFrontier(h,b,receipt);
    if (b.Kind != "assault" && b.Kind != "location" || !receipt.Valid || receipt.Outcome != "victory" || b.Unresolved) return;
    foreach (id, _ in h.FirstKills) this.rewardLegends(h,id);
    h.FirstKills.clear();
    if (h.Kind == "court")
    {
        this.fixedPrize("FirstLoot.GoblinCourt.EmperorFace","helmets/legendary/emperors_countenance");
        if (S.isActive()) S.markLegend("Goblin",true);
    }
    if (h.Kind == "holy")
    {
        if (!("FirstLoot.Holy.Sets" in this.D.Rewards))
        {
            local pieces = [];
            foreach (path in this.HolyItems) pieces.push(::new("scripts/items/"+path));
            this.holdItem("FirstLoot.Holy.Sets",pieces);
        }
        this.fixedPrize("FirstJade.Holy","misc/pale_jade_item",2,true);
        if (!("FirstLoot.Holy.Chest" in this.D.Rewards))
        {
            local g = this.prize("FirstLoot.Holy.Chest","supply");
            g.Crowns <- ::Math.rand(2500,4000);
            ::World.Assets.addMoney(g.Crowns);
            ::World.Assets.addArmorParts(::Math.rand(35,55));
            ::World.Assets.addMedicine(::Math.rand(20,35));
            ::World.Assets.addAmmo(::Math.rand(50,80));
            local upgrades = ["metal_plating_upgrade","metal_pauldrons_upgrade","horn_plate_upgrade","light_padding_replacement_upgrade"];
            for (local i=0;i<2;++i) this.fixedPrize("FirstLoot.Holy.Upgrade"+i, "armor_upgrades/" + upgrades.remove(::Math.rand(0,upgrades.len()-1)));
            foreach (i,path in ["loot/golden_chalice_item","loot/ornate_tome_item","loot/gemstones_item"]) this.fixedPrize("FirstLoot.Holy.Treasure"+i,path);
            g.State = "delivered";
        }
    }
};
F.raidPrize <- function( h, a, playerVictory )
{
    if (this.isFrontier(h.Kind)) return this.frontierSpoils(h,a,playerVictory);
    if (!playerVictory || a.Active || a.Damage <= 0 || a.Index != 0 || h.Kind == "court" || !S.Flight.isEnabled()) return false;
    local generation = "Raid." + h.UID + "." + a.Slot + "." + a.Damage;
    if (generation in this.D.Rewards) return false;
    local first = "FirstRaidWreck." + h.UID + "." + a.Slot;
    local entry = this.prize(generation,"bundle");
    local pool = h.Kind == "north" ? "SkyAeriePool" : h.Kind == "south" ? "EaglePool" : "SanctumAerie", n = 0;
    local key = generation;
    if (!(first in this.D.Rewards))
    {
        local r = this.prize(first,"initial");
        key = first;
        n = a.InitialAwards;
        r.Count <- n;
        r.State = "delivered";
    }
    else
    {
        local free = this.available(h,pool,true), cost = free >= 240 ? 240 : free >= 100 ? 100 : 0;
        local charge = {}; charge[pool] <- cost;
        if (cost>0 && this.debit(h,key,charge,true)) n = cost==240 ? 2 : 1;
    }
    local options = h.Kind=="north" ? ["royal_pegasus","royal_gryphon"] : h.Kind=="south" ? ["desert_eagle","golden_eagle"] : ["sanctum_pegasus","sanctum_gryphon"];
    for (local i=0;i<n;++i) this.mountPrize(key+"."+i,options[i]);
    if (n==0) this.fixedPrize(generation+".supply","supplies/cured_venison_item");
    entry.Count <- n;
    entry.State = "delivered";
    return true;
};
F.Hooks.Init.push(function( h )
{
    h.FirstKills <- {};
    foreach (child in h.Children) child.InitialAwards <- child.Index == 0 && h.Kind != "court" ? ::Math.rand(1,2) : 0;
});
M.on("settle.before",function( context )
{
    if (context.Entry == null || context.Entry.Record == null) return;
    local r = context.Entry.Record;
    if ("FH_NoCapture" in r && r.FH_NoCapture)
    {
        context.Outcome.Result = "none";
        context.Outcome.DropArmor = false;
    }
});

F.courtLegendIsManaged <- function()
{
    return this.Enabled && this.on("GoblinEcology") && this.getHub("court") != null;
};
F.validHQWin <- function()
{
    local b = this.Active;
    if (b == null || b.Hub != "holy") return true;
    return b.PendingWaves.len() == 0 && !b.Unresolved && !b.Disengaged && b.Enlisted.len() == b.Outcomes.len() && M.Enemies.isCrusaderHQBattle() && M.Enemies.isLootAllowedInCurrentBattle();
};
F.Hooks.Update.push(function()
{
    if (F.PendingPrizes.len()==0 || F.Active!=null || ::World.State.m.CombatProperties!=null) return;
    local now=::Time.getRealTimeF();
    if (now<F.NextPrizeCheck && F.NextPrizeCheck-now<=0.5) return;
    F.NextPrizeCheck=now+0.5;
    local stash=::World.Assets.getStash();
    if (stash==null || !stash.hasEmptySlot()) return;
    foreach (key,_ in clone F.PendingPrizes)
    {
        if (!(key in F.D.Rewards)) { delete F.PendingPrizes[key]; continue; }
        local r=F.D.Rewards[key];
        if (r.State!="reserved_pending" || !r.Released) { delete F.PendingPrizes[key]; continue; }
        F.claimItems(r);
        if (!stash.hasEmptySlot()) break;
    }
});
