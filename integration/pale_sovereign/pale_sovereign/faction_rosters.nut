// Rows specify a role, count, mount, number of regular champions and facility-dependent positions.
// A missing role locks that exact slot. Slots keep a serial identity across retreat and reinforcement.
local S = ::PaleSovereign, F = S.FH;
F.Defense <- {
    north = [
        ["noble_citadel_marshal_boss",1,"royal_gryphon"], ["noble_aerie_commander_boss",1,"royal_pegasus"],
        ["heavy",8,"",0,3,4], ["heavy_bill",4,"",1,3,1], ["arbalest",4,"",1], ["sword",2,"",1],
        ["knight",2,"knight_warhorse",1], ["paladin",1,"knight_warhorse",1], ["pegasus",4,"royal_pegasus",0,0,2],
        ["pegasus",3,"royal_pegasus",0,0,2], ["pegasus",2,"royal_pegasus",0,0,1], ["gryphon",1,"royal_gryphon",1,0,1],
        ["sergeant",1],["standard",1],["fencer",1]
    ],
    south = [
        ["southern_vizier_general_boss",1,"serpent_mount"],["southern_golden_eagle_captain_boss",1,"golden_eagle"],
        ["conscript",8,"",0,3,2],["polearm",5,"",1],["gunner",4,"",2],["assassin",2,"",1],["officer",2,"war_camel",1],
        ["officer",1],["mortar",1,"",0,2,1],["engineer",2,"",0,2,2],["eagle",3,"desert_eagle",0,0,3],
        ["eagle",1,"golden_eagle",1],["slave",3,"",0,3,3]
    ],
    court = [
        ["goblin_king_boss",1,"giant_spider"],["goblin_arch_shaman_boss",1,"sky_hunter_bat"],["goblin_marshal_boss",1,"frenzied_direwolf"],
        ["hunter",3,"sky_hunter_bat",1,0,1],["bat_rider",4,"cave_bat",1,0,2],["shaman",1,"cave_bat",1],
        ["rider",8,"dire_mount_wolf",1,1,3],["rider",6,"venomfang_spider",1,2,2],["spider",3,"wild_giant_spider",0,2,3],
        ["overseer",2,"",2],["ambusher",2,"",0,0,2],["guerrilla",3,"",1,1,3],["ambusher",3,"",1,2,3],["skirmisher",4]
    ],
    holy = [
        ["grandmaster",1,"sanctum_gryphon"],["cardinal",1],["witch_master",1],["judge",4,"",2],["inquisitor",1,"",1],
        ["templar",4,"",1],["oath",5,"",1],["priest",2],["hunter_champ",1,"",1],["hunter",4],["monk",5,"",1],["penitent",4,"",0,2,4]
    ]
};
F.isBoss <- @(role) role.find("_boss") != null || role == "grandmaster" || role == "cardinal" || role == "witch_master";
F.royalScout <- function(h,u,cost,roll)
{
    if (h.Kind!="north" || u.Role!="scout" || !u.Champion || u.Mount!="pegasus" ||
        this.D.Day<100 || roll>(this.D.Day<150?25:40) || !S.Flight.isEnabled() || !this.operating(h,0)) return false;
    local price=this.priceUnit(h,"scout","royal_pegasus",true,u.Bloodline);
    if (price==null || !this.quote(h,this.plus(clone cost,price.Cost))) return false;
    u.Mount="royal_pegasus";
    return true;
};
// Reassign one existing champion seat, never create an extra champion.
F.scoutCommand <- function(h,members,budget,seed)
{
    if (h.Kind!="north" || this.D.Day<100 || !this.operating(h,0)) return false;
    seed=::Math.abs(seed);
    local leader=null, scout=null;
    foreach (u in members)
    {
        if (u.Champion && !u.Boss && u.Mount=="" && !("OriginalName" in u)) leader=u;
        if (u.Role=="scout" && u.Mount=="pegasus" && !u.Champion) scout=u;
    }
    if (leader==null || scout==null || seed%2==0) return false;
    leader.Champion=false;
    scout.Champion=true;
    scout.Bloodline=(seed/2)%4==0;
    local others={};
    foreach(u in members) if(u!=scout && u!=leader) this.plus(others,u.Paid);
    this.plus(others,this.priceUnit(h,leader.Role).Cost);
    this.royalScout(h,scout,others,(seed/8)%100+1);
    local affordable=function() { return F.formationPower(members)<=budget+0.01 && F.quote(h,F.listCost(members,h)); };
    if (affordable()) return true;
    scout.Mount="pegasus";
    if (affordable()) return true;
    leader.Champion=true;
    scout.Champion=false;
    scout.Bloodline=false;
    this.listCost(members,h);
    return false;
};
F.unit <- function( h, role, mount = "", champ = false, token = "", index = 0, gate = -1, bloodline = null )
{
    local id = this.next("u"), boss = this.isBoss(role);
    if (bloodline==null) bloodline=S.Mounts.Enemies.rollBloodline(boss,champ,mount);
    local member = { UID = id, UnitUID = id, Slot = token == "" ? id : token, Index = index, Facility = gate, Role = role, Mount = mount,
        PurchasedSeat = mount!="" && !boss ? role : "",
        Armor = "", Boss = boss, Champion = champ, Bloodline = bloodline, Kind = h.Kind, Paid = {}, PaidAmount = 0, PoolID = "",
        SourceHubUID = h.UID, SourceOwnerUID = h.Owner, SourceEpoch = h.Epoch, Allocation = "stock", CavalryAllocationUID = "",
        HP = 1000, Body = 1000, Head = 1000, Durability = 1000, ArmorHP = 1000, Alive = true, InService = true, WoundedWing = false,
        BackupCamel = role == "southern_vizier_general_boss", LastHit = -10, Elite = role == "paladin" || role == "mortar" || role == "spider"
            || (mount in S.Mounts.Mounts && S.Mounts.Mounts[mount].Tier >= 3) };
    if (h.Kind=="orc_skullsplitter" && role in this.ScarTier)
        member.ScarKit <- this.scarLoadout(role,this.frontRoll(this.D.Serial,index,23));
    return member;
};
F.chargeUnit <- function( h, u, price )
{
    u.Paid = clone price.Cost;
    u.PaidAmount = price.PaidAmount;
    u.PoolID = price.PoolID;
    if (price.PaidAmount > 0)
    {
        u.CavalryAllocationUID = "mount." + u.UID;
        u.Allocation = "allocated";
    }
};
F.guardInit <- function( h )
{
    if (h.Prepared) return;
    local n = 0;
    local rows="Transient" in h ? h.Kind=="barbarian"?[["lord",1],["chosen",4],["ironbreaker",3],["marauder",4]] :
        [["legatus",1],["centurion",1],["honor_guard",4],["legion_med",6]] : this.Defense[h.Kind];
    foreach (row in rows)
        for (local i = 0; i < row[1]; ++i)
        {
            local facility = row.len() > 4 && i < row[5] ? row[4] : -1;
            local u = this.unit(h,row[0],row.len()>2?row[2]:"",row.len()>3&&i<row[3],h.UID + "/guard/" + (++n),i,facility);
            u.InService = facility < 0 || this.operating(h,facility);
            h.Roster.push(u);
        }
    if (!this.isFrontier(h.Kind)) this.guardLine(h);
    h.GuardGrade <- 2;
    h.Prepared = true;
    h.Intercepted <- 0;
    h.MissingSince <- -1;
    h.Away <- {};
    h.LastRestoration <- -100;
    h.Due.Patrol <- 5 + h.Order % 7;
    h.Due.Raid <- 31 + h.Order * 3;
    h.Due.Expedition <- 101 + (h.Order + 1) * 3;
    h.Due.Supply <- 6 + h.Order;
    h.Due.Scout <- 45 + 2 * h.Order;
    h.Due.Relief <- 20 + h.Order;
    h.Due.Recon <- 15 + h.Order;
    if (this.isLocation(h)) this.refreshLocation(h);
};
F.guardCount <- @(h) this.battleList(h).len();
F.present <- function( h, u )
{
    return u.Alive && u.InService && (u.Facility < 0 || this.operating(h,u.Facility)) && !(u.Role in h.Away);
};
F.guardDamage <- function( h, a, cause )
{
    if (!this.operating(h,a.Index))
        foreach (u in h.Roster)
            if (u.Facility == a.Index) { u.InService = false; u.Allocation = "lost"; }
    if (this.isLocation(h)) this.refreshLocation(h);
};
F.replenish <- function( h, day )
{
    if (h.Frozen || h.Siege) return;
    if ("Continuation" in h && h.Continuation.Epoch==h.Epoch && h.Continuation.Remaining.len()>0) return;
    local count = 0, cap = h.Kind == "court" ? 3 : h.Kind == "north" && !this.operating(h,3) ? 1 : 2;
    local interval = h.Kind == "court" ? 2 : h.Kind == "holy" ? 4 : 3;
    local changed = false;
    foreach (i,u in h.Roster)
    {
        if ("HolyRefuge" in u || u.Facility >= 0 && !this.operating(h,u.Facility) || u.Role in h.Away) continue;
        if (u.Alive && u.InService)
        {
            if(count<cap && this.trainGuard(h,i,u,day)) { ++count; changed=true; continue; }
            u.HP = ::Math.min(1000,u.HP+200);
            local metal = h.Kind == "holy" ? "SanctifiedArmory" : this.Pools[h.Kind][0];
            if (h.Balance[metal] > 0 && (h.Kind != "north" || this.operating(h,2)) && (h.Kind != "holy" || this.operating(h,1)))
            {
                u.Body = ::Math.min(1000,u.Body+150);
                u.Head = ::Math.min(1000,u.Head+150);
                u.ArmorHP = ::Math.min(1000,u.ArmorHP+150);
            }
            local pool = this.beastPool(h,u.Mount);
            if (u.Boss && u.Durability==0) { if (this.rearmBoss(h,u,day)) changed=true; continue; }
            if (pool != null && h.Balance[pool] > 0 && this.supplied(h,pool)) u.Durability = ::Math.min(1000,u.Durability+150);
            continue;
        }
        if (day <= h.LastBattle + 2 || count >= cap || u.Boss || u.Elite && day < h.LastElite + interval || u.Champion && day < h.LastChampion + interval * 2 + 4) continue;
        if (u.Role == "mortar" && !this.operating(h,2) || u.Role == "paladin" && !this.operating(h,2)) continue;
        local job=this.replacementJob(h,u,day);
        local role = job == "hunter_champ" ? "hunter" : job;
        // Quote the replacement's own mount. An unaffordable quote must not reroll each day.
        if (!("ReplacementBloodline" in u))
            u.ReplacementBloodline <- S.Mounts.Enemies.rollBloodline(false,u.Champion,u.Mount);
        local price = this.priceUnit(h,role,u.Mount,u.Champion,u.ReplacementBloodline);
        if (price == null || price.PoolID != "" && !this.supplied(h,price.PoolID)) continue;
        local id = "reinforce." + u.UID;
        if (!this.debit(h,id,price.Cost,true)) continue;
        local replacement = this.unit(h,job,u.Mount,u.Champion,u.Slot,u.Index,u.Facility,u.ReplacementBloodline);
        if ("EquipmentMode" in u) replacement.EquipmentMode <- u.EquipmentMode;
        if ("ScarKit" in u) replacement.ScarKit <- u.ScarKit;
        this.chargeUnit(h,replacement,price);
        if("Training" in u) replacement.Training <- u.Training;
        h.Roster[i] = replacement;
        if (u.Elite) h.LastElite = day;
        if (u.Champion) h.LastChampion = day;
        ++count;
        changed = true;
    }
    if (changed && this.isLocation(h)) this.refreshLocation(h);
};
F.Hooks.Init.push(@(h) F.guardInit(h));
F.Hooks.Damage.push(@(h,a,cause) F.guardDamage(h,a,cause));
F.Hooks.Day.push(@(h,d) F.replenish(h,d));
F.supplied <- function( h, pool )
{
    local gate = { SkyAeriePool = 0, WarhorsePool = 1, EaglePool = 0, CamelSerpentPool = 1,
        SanctumAerie = 0, SanctifiedArmory = 1, BatBrood = 0, WolfPack = 1, SpiderBrood = 2 };
    if (this.AirPools.find(pool) != null && !S.Flight.isEnabled()) return false;
    if ("FrontierPrices" in this && h.Kind in this.FrontierPrices)
    {
        foreach (i,x in this.Facilities[h.Kind]) if (pool in x.Income) return this.operating(h,i);
        return false;
    }
    return !(pool in gate) || this.operating(h,gate[pool]);
};
F.BossData <- {
    goblin_king_boss = { Name = "地精国王 · 毒巢之主", Power = 100, Stats = [145,145,95,142,86,82,28,30,9], Loot = "King", Weapon = "thorn_halberd" },
    goblin_arch_shaman_boss = { Name = "地精大萨满 · 暗洞蝠语者", Power = 90, Stats = [110,140,92,152,65,78,24,32,9], Loot = "Shaman", Weapon = "bat_staff" },
    goblin_marshal_boss = { Name = "地精元帅 · 地精潮督军", Power = 95, Stats = [145,150,95,148,86,92,25,27,9], Loot = "GoblinMarshal", Weapon = "tide_crossbow" },
    noble_citadel_marshal_boss = { Name = "家族大元帅 · 纹章统帅", Power = 120, Stats = [185,155,105,118,96,55,34,20,9], Loot = "Marshal", Weapon = "heraldic_greatsword" },
    noble_aerie_commander_boss = { Name = "皇家飞马骑士团团长", Power = 100, Stats = [140,145,95,136,88,65,28,24,9], Loot = "AerieCmd", Weapon = "royal_wing_lance" },
    southern_vizier_general_boss = { Name = "镀金大维齐尔 · 沙海督帅", Power = 110, Stats = [165,150,100,134,92,60,32,26,9], Loot = "Vizier", Weapon = "gilded_scimitar" },
    southern_golden_eagle_captain_boss = { Name = "黄金巨鹰御林统领", Power = 100, Stats = [120,140,92,154,74,96,26,34,9], Loot = "EagleCapt", Weapon = "sun_bow" }
};
F.Troop <- {
    north = { heavy = "RF_FootmanHeavy", heavy_bill = "RF_BillmanHeavy", arbalest = "RF_ArbalesterHeavy", sword = "Greatsword",
        foot = "Footman", bill = "Billman", crossbow = "Arbalester", knight = "Knight", paladin = "RF_KnightAnointed", squire = "RF_Squire",
        pegasus = "NoblePegasusKnight", scout = "NoblePegasusScout", gryphon = "NobleGryphonKnight", sergeant = "Sergeant",
        standard = "StandardBearer", fencer = "RF_Fencer", marshal = "RF_Marshal", herald = "RF_Herald" },
    south = { conscript = "Conscript", polearm = "ConscriptPolearm", gunner = "Gunner", assassin = "Assassin", officer = "Officer",
        camel = "Conscript", serpent = "Officer", mortar = "Mortar", engineer = "Engineer", eagle = "Conscript", slave = "Slave", aux = "Conscript" },
    court = { hunter = "GoblinSkyHunter", bat_rider = "GoblinBatRider", shaman = "GoblinShaman", rider = "GoblinSkirmisher",
        spider = "WildGiantSpider", overseer = "GoblinOverseer", skirmisher = "GoblinSkirmisher", ambusher = "GoblinAmbusher",
        guerrilla = "GoblinAmbusher", sapper = "GoblinSkirmisher", vampire = "VampiricBat" },
    holy = { grandmaster = "PaleCrusaderBossGrandmaster", cardinal = "PaleCrusaderBossCardinal", witch_master = "PaleCrusaderBossChiefWitchHunter",
        judge = "PaleCrusaderPaladinExemplar", inquisitor = "PaleCrusaderHighPriest", templar = "PaleCrusaderPaladin", oath = "PaleCrusaderOathbringer",
        priest = "PaleCrusaderPriest", hunter_champ = "PaleCrusaderWitchHunterChamp", hunter = "PaleCrusaderWitchHunter",
        monk = "PaleCrusaderBattleMonk", penitent = "PaleCrusaderMonk", aux = "Footman" }
};
F.BossFallback <- { goblin_king_boss = "GoblinOverseer", goblin_arch_shaman_boss = "GoblinShaman", goblin_marshal_boss = "GoblinOverseer",
    noble_citadel_marshal_boss = "RF_Marshal", noble_aerie_commander_boss = "RF_KnightAnointed",
    southern_vizier_general_boss = "Officer", southern_golden_eagle_captain_boss = "Assassin" };
F.Barding <- { giant_spider = "giant_spider_chitin_armor", sky_hunter_bat = "bat_leather_harness", frenzied_direwolf = "bone_plate_beast_armor",
    royal_gryphon = "gryphon_plate_barding", royal_pegasus = "mail_barding", knight_warhorse = "knight_barding",
    serpent_mount = "bone_scale_serpent_armor", golden_eagle = "raptor_scale_barding", desert_eagle = "raptor_scale_barding",
    war_camel = "scale_camel_barding", sanctum_gryphon = "blessed_gryphon_barding", unicorn = "blessed_barding" };
F.resolveUnit <- function( h, u, flight = null, riders = null )
{
    if (flight == null) flight = S.Flight.isEnabled();
    if (riders == null) riders = S.Mounts.Enemies.isEnemyMountsEnabled();
    local role = u.Role, mount = u.Mount, kind = u.Kind, champ = u.Champion, boss = u.Boss;
    if (this.isFrontier(kind)) return this.frontierUnit(h,u,flight,riders);
    local special = "", armor = u.Armor, penalty = h.Intercepted >= 2 ? 100 : 0;
    local air = flight && this.operating(h,0);
    if (kind == "north")
    {
        if (!this.operating(h,2))
        {
            penalty += 120;
            if (role == "heavy" && u.Index >= 6) role = "foot";
            if (role == "arbalest" && u.Index >= 2) role = "crossbow";
        }
        if (role == "noble_citadel_marshal_boss" && (!air || h.Balance.SkyAeriePool < 60)) mount = "knight_warhorse";
        if (role == "noble_aerie_commander_boss" && !air) { role = "paladin"; mount = ""; boss = false; champ = true; }
        if (role == "knight" && !this.operating(h,1)) mount = "";
        if (!air && !champ && (role=="pegasus" || role=="gryphon"))
        { role=this.operating(h,2)?"arbalest":"foot"; mount=""; }
        if (!flight || !riders)
        {
            if (role == "pegasus" || role == "gryphon") { role = "knight"; mount = ""; }
            if (role == "scout") { role = "squire"; mount = ""; }
        }
    }
    if (kind == "court")
    {
        if (role == "goblin_arch_shaman_boss" && !flight) mount = "venomfang_spider";
        if ((!flight || !riders) && (role == "hunter" || role == "bat_rider")) { role = "ambusher"; mount = ""; }
        if (!air && !champ && (role=="hunter" || role=="bat_rider")) { role="ambusher"; mount=""; }
        if (!air && role == "shaman") mount = "";
        if (role == "spider") special = "wild_giant_spider";
        if (role == "sapper") special = "goblin_infantry_sapper";
    }
    if (kind == "south")
    {
        if (!this.operating(h,1) || h.Balance.CamelSerpentPool < 60)
        {
            if (role == "southern_vizier_general_boss") mount = u.BackupCamel ? "war_camel" : "";
            if (role == "officer") mount = "";
        }
        if (!air && role == "southern_golden_eagle_captain_boss")
        { role = "assassin"; mount = ""; boss = false; champ = true; }
        if (role == "eagle")
        {
            special = "southern_eagle_archer";
            if (!air) mount = "";
        }
        if (!this.operating(h,2) && role == "gunner" && u.Index >= 2)
        { role = "conscript"; special = "southern_eagle_archer"; }
    }
    if (kind == "holy")
    {
        if (!this.operating(h,1)) penalty += 120;
        if (role == "grandmaster") mount = flight ? "sanctum_gryphon" : "unicorn";
        else if (!air && (mount == "sanctum_gryphon" || mount == "sanctum_pegasus")) mount = "";
    }
    if (!riders && role != "grandmaster" && role != "spider") mount = "";
    if (u.Durability == 0) mount = "";
    if (role == "spider" || role == "vampire") mount = "";
    if (!boss && mount=="")
    {
        if (kind=="north" && (role=="gryphon" || role=="pegasus")) role="knight";
        if (kind=="north" && role=="scout") role="squire";
        if (kind=="court" && (role=="bat_rider" || role=="hunter")) role="ambusher";
        if (kind=="south" && role=="eagle") { role="conscript"; special=""; }
    }
    if (role in this.BossFallback) special = role;
    if (mount != u.Mount || armor == "") armor = mount in this.Barding ? this.Barding[mount] : "";
    local template = role in this.BossFallback ? this.BossFallback[role] : this.Troop[kind][role];
    return { Role = role, Template = template, Special = special, Champion = champ, Boss = boss, Mount = mount, Armor = armor,
        Bloodline = mount!="" && (boss || (champ && u.Bloodline)),
        Penalty = penalty, UnitUID = u.UID, SourceHubUID = h.UID, Origin = h.Original, Kind = kind };
};
F.troop <- function( h, u, faction, party = null )
{
    local d = this.resolveUnit(h,u,null,"Friendly" in u ? true : null), templates = ::Const.World.Spawn.Troops;
    if ("Friendly" in u)
    {
        d.Friendly <- true;
        d.Penalty=0;
        if ("BaseScript" in u) d.Mount=S.Flight.isFlyingMount(u.Mount) && !S.Flight.isEnabled()?"":u.Mount;
    }
    if (!(d.Template in templates)) throw "Missing FH troop " + d.Template;
    local t = clone templates[d.Template];
    if (d.Special != "") t.Script <- "scripts/entity/tactical/enemies/" + d.Special;
    if ("Script" in d) t.Script <- d.Script;
    if ("BaseScript" in u && (u.Role==d.Role || "Friendly" in u && u.PurchasedSeat==""))
    {
        t.Script <- u.BaseScript;
        if ("WorldID" in u) t.ID <- u.WorldID;
    }
    local pricing=this.rosterPrice(h,u,d);
    t.Strength <- pricing.Strength;
    t.Cost <- pricing.Cost;
    d.PriceSource <- pricing.Source;
    d.PurchasedSeat <- "PurchasedSeat" in u ? u.PurchasedSeat : "";
    if ("EquipmentMode" in u) d.EquipmentMode <- u.EquipmentMode;
    if (d.Mount!="") t.PaleMountBaseStrength <- pricing.Foot;
    if ("PatrolID" in u) d.PatrolID <- u.PatrolID;
    t.Faction <- faction;
    t.Party <- party == null ? null : ::WeakTableRef(party);
    t.Variant <- "OriginalVariant" in u?u.OriginalVariant:d.Champion ? 1 : 0;
    t.Name <- "OriginalName" in u?u.OriginalName:"";
    S.ChampionNames.roster(t,u,d);
    t.PaleMountDecided <- true;
    t.FH_UnitUID <- u.UID;
    t.FH_Profile <- d;
    if ("Friendly" in d)
    {
        t.FH_Ally <- true;
        t.PaleAlly <- true;
    }
    t.Callback <- function( actor, tag )
    {
        local flags = actor.getFlags();
        flags.set("FH_UnitUID",d.UnitUID);
        flags.set("FH_Source",d.SourceHubUID);
        flags.set("FH_Role",d.Role);
        flags.set("FH_Kind",d.Kind);
        flags.set("FH_Approved",d.Mount);
        if (d.Boss) flags.set("FH_Boss",true);
        if (F.isFrontier(h.Kind)) F.applyFrontierActor(actor,d,u);
        if ("EquipmentMode" in d) F.applyLineKit(actor,d.EquipmentMode);
        if ("PatrolID" in d) flags.set("FH_PatrolBoss",d.PatrolID);
        if (d.Role == "goblin_arch_shaman_boss" && !F.operating(h,0)) flags.set("FH_NoBats",true);
        if (d.Role == "goblin_king_boss" && !F.operating(h,2)) flags.set("FH_ShortWeb",true);
    };
    return t;
};
F.refreshLocation <- function( h )
{
    local s = this.site(h);
    if (s == null || !this.isLocation(h)) return;
    local troops = [];
    s.getFlags().set("PaleFlightSpawnInjected",true);
    s.getFlags().set("FH_RosterID",h.UID);
    if (!h.Frozen)
        foreach (u in h.Roster)
            if (this.present(h,u)) troops.push(this.troop(h,u,s.getFaction(),s));
    this.publishTroops(s,troops);
    s.m.IsSpawningDefenders = false;
    s.m.IsDespawningDefenders = false;
};
F.Hooks.Rebind.push(function()
{
    foreach (h in F.hubs()) if (F.isLocation(h)) F.refreshLocation(h);
});

// Upgrade fixed seats once in existing campaigns. Never replace an actor or
// overwrite a casualty, injury, ownership transition or captured occupation force.
F.upgradeGuard <- function(h)
{
    if ("GuardGrade" in h || "Transient" in h || h.Destroyed || h.Frozen || h.Siege || !h.Prepared ||
        !(h.Kind in this.Defense) || "Continuation" in h && h.Continuation.Epoch==h.Epoch) return;
    local slots={}, n=0, desired=0, have=0;
    foreach (row in this.Defense[h.Kind])
        for (local i=0;i<row[1];++i)
        {
            ++n;
            if (row.len()>3 && i<row[3]) {slots[h.UID+"/guard/"+n] <- true;++desired;}
        }
    foreach (u in h.Roster) if (!u.Boss && u.Champion) ++have;
    foreach (u in h.Roster)
    {
        if (have>=desired) break;
        if (u.Boss || u.Champion || !(u.Slot in slots) || "OriginalVariant" in u) continue;
        u.Champion=true;
        if ("ReplacementBloodline" in u) delete u.ReplacementBloodline;
        ++have;
    }
    h.GuardGrade <- 2;
    if (this.isLocation(h)) this.refreshLocation(h);
};
F.Hooks.Day.push(@(h,d) F.upgradeGuard(h));
