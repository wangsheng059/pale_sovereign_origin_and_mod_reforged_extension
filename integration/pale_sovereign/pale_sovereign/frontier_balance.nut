// A new campaign may follow a campaign with a different ruleset in the same process.
// Capture each upstream value exactly once and always write absolute values.
local S = ::PaleSovereign, F = S.FH;
F.BalanceSources <- {};
F.balanceValue <- function(id, obj, field, value, enabled)
{
    local cache=this.BalanceSources;
    if (!(id in cache)) cache[id] <- obj[field];
    obj[field]=enabled ? value : cache[id];
};
// HP, world strength, purchase cost, resource floor, XP, companion strength, value, head/body.
F.BeastBalance <- {
    WildWyvern=[430,68,66,175,500,46,2700,130,160],
    WildWyvernYoung=[270,42,40,115,330,30,1450,75,100],
    WildGryphon=[450,70,68,180,520,48,2800,110,145],
    WildEagle=[180,32,30,105,255,23,null],
    FrostEagle=[205,38,36,130,300,27,null],
    BPAshVulture=[160,25,24,85,215,19,null],
    WildGiantSpider=[230,44,42,150,350,32,null,85,110]
};
F.DedicatedPrices <- {
    NoblePegasusScout=[42,null], NoblePegasusKnight=[68,null], NobleGryphonKnight=[86,"WildGryphon"],
    GoblinBatRider=[32,null], GoblinSkyHunter=[42,null], OrcSkyRaider=[48,"WildWyvernYoung"], OrcWyvernRider=[76,"WildWyvern"]
};
F.syncDynamicPrice <- function(key, price, minimum=null)
{
    local uid="Unit.Pale."+key;
    local update=function(u)
    {
        if (u==null) return;
        if (typeof u=="instance" && "m" in u && "Cost" in u.m) u=u.m;
        if ("Cost" in u) u.Cost=price; else if (typeof u=="table") u.Cost <- price;
        if (minimum==null) return;
        if ("StartingResourceMin" in u) u.StartingResourceMin=minimum;
        else if (typeof u=="table") u.StartingResourceMin <- minimum;
    };
    foreach (u in S.FlightContent.PendingDSUnits) if (u.ID==uid) update(u);
    if ("DynamicSpawns" in ::getroottable() && S.FlightContent.WorldAfterHooksInstalled)
        update(::DynamicSpawns.Public.getUnit(uid));
};
F.syncPetBalance <- function(key, troop, a, row, on)
{
    if (!("Companions" in ::Const) || !("AC_PH_Compat" in ::getroottable())) return;
    local c=::Const.Companions;
    if (!("TypeList" in c) || !("Library" in c)) return;
    local script=troop.Script.slice("scripts/entity/tactical/enemies/".len());
    foreach (name in [key,"BGP_"+script])
    {
        if (!(name in c.TypeList)) continue;
        local info=c.Library[c.TypeList[name]];
        this.balanceValue(name+".Party",info,"PartyStrength",row[5],on);
        if (row[6]!=null) this.balanceValue(name+".Value",info,"Value",row[6],on);
        info.BasicAttributes.Hitpoints=::Math.max(1,::Math.floor(a.Hitpoints*::AC_PH_Compat.PetHpMult));
        if (key=="WildGiantSpider")
        {
            info.BasicAttributes.MeleeSkill=a.MeleeSkill;
            info.BasicAttributes.MeleeDefense=a.MeleeDefense;
        }
    }
};
F.syncBalance <- function()
{
    local on=::Elemental.enabled(), actors=::Const.Tactical.Actor, troops=::Const.World.Spawn.Troops;
    foreach (key,hp in {grave_guard=72, nether_bombardier=72, bloated_corpse=170, fallen_hero=135,
        skeleton_king=57, barrow_knight=80, necropolis_knight=75, dread_corpse_lord=112,
        corpse_colossus=240, carnage_fiend=129, headless_rider=90})
    {
        local b=S.TierBranches[key];
        this.balanceValue(key+".HP",b.Stats,0,hp,on);
        if ("StatRanges" in b && "Hitpoints" in b.StatRanges)
            this.balanceValue(key+".range",b.StatRanges,"Hitpoints",[hp-7,hp+7],on);
    }
    this.balanceValue("marshal",this.BossData.noble_citadel_marshal_boss.Stats,0,170,on);
    this.balanceValue("spider.price",this.BeastPrice.wild_giant_spider,1,16,on);
    foreach (key,hp in {PaleCrusaderPaladinExemplar=170,PaleCrusaderBossGrandmaster=235,BPGargoyle=140,BPFlamewingWyvernBoss=960})
        this.balanceValue(key+".HP",actors[key],"Hitpoints",hp,on);
    if ("Cultist_Prophet" in actors) this.balanceValue("prophet",actors.Cultist_Prophet,"Stamina",180,on);
    this.balanceValue("gargoyle.head",actors.BPGargoyle.Armor,::Const.BodyPart.Head,145,on);
    this.balanceValue("gargoyle.body",actors.BPGargoyle.Armor,::Const.BodyPart.Body,125,on);
    foreach (key,row in this.BeastBalance)
    {
        local a=actors[key], t=troops[key];
        this.balanceValue(key+".HP",a,"Hitpoints",row[0],on);
        this.balanceValue(key+".strength",t,"Strength",row[1],on);
        this.balanceValue(key+".cost",t,"Cost",row[2],on);
        this.balanceValue(key+".xp",a,"XP",row[4],on);
        if (row.len()>7)
        {
            this.balanceValue(key+".head",a.Armor,::Const.BodyPart.Head,row[7],on);
            this.balanceValue(key+".body",a.Armor,::Const.BodyPart.Body,row[8],on);
        }
        if (key=="WildGiantSpider")
        {
            this.balanceValue(key+".ms",a,"MeleeSkill",70,on);
            this.balanceValue(key+".md",a,"MeleeDefense",12,on);
        }
        this.syncDynamicPrice(key,t.Cost,row[3]);
        this.syncPetBalance(key,t,a,row,on);
    }
    foreach (key,row in this.DedicatedPrices)
    {
        local price=row[1]==null ? row[0] : ::Math.max(row[0],troops[row[1]].Strength+1);
        troops[key].Strength=price;
        troops[key].Cost=price;
        this.syncDynamicPrice(key,price);
    }
};

// The seat is a purchase record. A rider selected by the generic mount roll has no seat.
F.mountedPrice <- function(foot, seat, mount, elite=false)
{
    if (seat=="" || mount=="" || !(mount in S.Mounts.Mounts)) return foot;
    local troops=::Const.World.Spawn.Troops;
    if (seat=="eagle") return ::Math.max(40,troops.WildEagle.Strength+1);
    if (mount=="carrion_vulture") return ::Math.max(elite?40:34,troops.BPAshVulture.Strength+1);
    if (mount=="giant_spider") return ::Math.max(50,troops.WildGiantSpider.Strength+1);
    if (["serpent_mount","necroserpent","gilded_necroserpent"].find(mount)!=null) return elite || mount=="gilded_necroserpent"?70:56;
    if (mount=="sanctum_gryphon") return ::Math.max(88,troops.WildGryphon.Strength+1);
    if (["knight","rider","camel","serpent","officer","shaman"].find(seat)==null) return foot;
    return foot+[0,4,6,9,12,15][::Math.min(5,::Math.max(1,S.Mounts.Mounts[mount].Tier))];
};
F.rosterPrice <- function(h,u,d)
{
    local def=::Const.World.Spawn.Troops[d.Template];
    local fixed=d.Boss && d.Role in this.BossData;
    local own="BasePower" in u && u.Role==d.Role;
    local seat="PurchasedSeat" in u ? u.PurchasedSeat : "";
    local foot=own ? u.BasePower : def.Strength;
    local price="Cost" in def?def.Cost:def.Strength;
    if (own && "BaseCost" in u) price=u.BaseCost;
    local source="foot", strength=foot;
    if (fixed) { strength=this.BossData[d.Role].Power; source="fixed"; }
    else if (d.Template in this.DedicatedPrices)
    {
        source="dedicated"; strength=def.Strength; price=def.Cost;
    }
    else if (d.Special=="wild_giant_spider") { strength=def.Strength; price=def.Cost; source="beast"; }
    else if (seat!="" && d.Role==u.Role && d.Mount!="" && u.Durability>0)
    {
        source="seat"; strength=this.mountedPrice(foot,seat,d.Mount,u.Champion);
    }
    if (this.isFrontier(h.Kind))
    {
        strength=d.Strength;price=d.Cost;
        source=fixed?"fixed":d.Mount!=""?"dedicated":"frontier";
    }
    // Native troops already carry their own champion budget.
    if (d.Champion && !d.Boss && !own) strength*=1.20;
    if (u.WoundedWing && d.Mount!="" && S.Flight.isFlyingMount(d.Mount)) strength*=0.85;
    return {Strength=::Math.maxf(1.0,strength),Cost=price,Source=source,Foot=foot};
};
