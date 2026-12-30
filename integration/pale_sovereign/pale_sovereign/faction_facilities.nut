local S = ::PaleSovereign, F = S.FH;
local slots = function( id, name, scripts, terrain, income, gold, beast = "" )
{
    return { Role = id, Name = name, Bases = scripts, Terrain = terrain, Income = income, Gold = gold, Beast = beast };
};
F.Facilities <- {
    north = [
        slots("noble_royal_aerie","皇家鹰巢塔",["stone_watchtower"],["Hills","Highlands"],{SkyAeriePool=16},0),
        slots("noble_warhorse_stud","骑士团马厩牧场",["goat_herd","pig_farm"],["Plains","Steppe"],{WarhorsePool=16,Manpower=8},0),
        slots("noble_armory_foundry","军械高炉铁矿",["blast_furnace","ore_smelters","surface_iron_vein"],["Hills","Highlands"],{Armory=20},25),
        slots("noble_levy_manor","领地军屯村",["militia_trainingcamp","fortified_outpost"],["Plains","Farmland"],{Manpower=20},35)
    ],
    south = [
        slots("southern_eagle_spire","沙漠巨鹰栖塔",["stone_watchtower_oriental"],["Hills","DesertHills","Oasis"],{EaglePool=16},0),
        slots("southern_serpent_menagerie","蛇驼兽苑",["goat_herd_oriental"],["Desert","Steppe","Oasis"],{CamelSerpentPool=16},0),
        slots("southern_alchemy_works","硫磺硝石炼金坊",["dye_maker_oriental"],["DesertHills","Hills","Badlands"],{AlchemyPowder=20},30),
        slots("southern_spice_oasis","香料奴隶绿洲",["plantation","incense_dryer"],["Oasis","Desert"],{SpiceGold=20},45)
    ],
    court = [
        slots("goblin_court_nest_bat","暗洞蝠巢",[],["Hills","Forest"],{BatBrood=12,Stockpile=4},15,"BatBrood"),
        slots("goblin_court_nest_wolf","荒原狼窟",[],["Plains","Steppe"],{WolfPack=12,Stockpile=8},15,"WolfPack"),
        slots("goblin_court_nest_spider","毒沼蛛巢",[],["Swamp","Forest","LeaveForest"],{SpiderBrood=12,Stockpile=4},15,"SpiderBrood")
    ],
    holy = [
        slots("crusader_hub.pegasus_sanctuary","圣廷飞马圣厩",[],["Hills","Plains"],{SanctumAerie=12},0),
        slots("crusader_hub.consecration_forge","净世祝圣锻炉",[],["Hills","Highlands"],{SanctifiedArmory=16},20),
        slots("crusader_hub.inquisition_abbey","审判修道院",[],["Plains","Hills"],{Zeal=20},30)
    ]
};
F.degraded <- function( uid, slot )
{
    this.D.Degraded.push(uid + "/" + slot);
    ::World.Flags.set("FH_PlacementDegraded", this.D.Degraded.len());
    ::logWarning("[FactionHub] unavailable " + uid + "/" + slot);
};
F.land <- function( t )
{
    if (t == null || t.IsOccupied || t.HasRoad) return false;
    local tt = ::Const.World.TerrainType;
    return t.Type != tt.Ocean && t.Type != tt.Shore && t.Type != tt.Mountains && (!("Impassable" in tt) || t.Type != tt.Impassable);
};
F.safePlot <- function( t )
{
    if (!this.land(t)) return false;
    // Keep at least four free neighbours in a single walkable arc. Reject narrow isthmuses.
    local arc = 0, clear = 0, roads = 0, last = false, first = false;
    for (local d = 0; d < 6; ++d)
    {
        if (!t.hasNextTile(d)) return false;
        local n = t.getNextTile(d);
        if (n.IsOccupied) return false;
        if (n.HasRoad) ++roads;
        local open = this.land(n) || n.HasRoad;
        if (open) { ++clear; if (!last) ++arc; }
        if (d == 0) first = open;
        last = open;
    }
    if (first && last && arc > 1) --arc;
    return clear >= 4 && roads <= 1 && arc == 1;
};
// A world tile's ID is only stable for the current scene. Persist its grid coordinates.
F.worldTileKey <- function( t )
{
    local q=t.SquareCoords;
    return (q.Y<<16) | q.X;
};
F.plotRank <- function( spec, t, radius )
{
    if (radius>6) return 4;
    if (this.terrainIn(t,spec.Terrain)) return radius<=4?1:2;
    return 3;
};
F.findPlot <- function( s, spec )
{
    local origin=s.getTile(), x=origin.SquareCoords.X, y=origin.SquareCoords.Y, size=::World.getMapSize();
    local taken=[], candidates=[], h=this.of(s), nav=::World.getNavigator();
    if (h!=null) foreach (a in h.Children)
    {
        local e=this.entity(a.ID);
        if (e!=null) taken.push(e.getTile());
    }
    local tt=::Const.World.TerrainType;
    for (local i=::Math.max(0,x-9);i<=::Math.min(size.X-1,x+9);++i)
    for (local j=::Math.max(0,y-9);j<=::Math.min(size.Y-1,y+9);++j)
    {
        local t=::World.getTileSquare(i,j), d=origin.getDistanceTo(t);
        if (d<2 || d>8 || !this.safePlot(t) || t.HasRiver) continue;
        local rank=this.plotRank(spec,t,d), clearance=5, access=0;
        foreach (other in taken) clearance=::Math.min(clearance,t.getDistanceTo(other));
        if (clearance<2) continue;
        for (local k=0;k<6;++k)
        {
            local n=t.getNextTile(k);
            if (n.HasRoad) access=1;
        }
        local nearRoad="Role" in spec && (spec.Role=="noble_levy_manor" || spec.Role=="southern_spice_oasis" || spec.Role=="noble_armory_foundry");
        local habitat="Beast" in spec && (spec.Beast=="SpiderBrood" && t.Type==tt.Swamp || spec.Beast=="WolfPack" && t.Type==tt.Steppe)?65:0;
        local score=rank*1000+(5-clearance)*45+d*15+(nearRoad?1-access:access)*35-habitat+(i*7+j*3+x*5+y)%13;
        candidates.push({T=t,Key=this.worldTileKey(t),Score=score,Range=d});
    }
    candidates.sort(@(a,b) a.Score!=b.Score?a.Score<=>b.Score:a.Key<=>b.Key);
    local settings=nav.createSettings();
    settings.ActionPointCosts=::Const.World.TerrainTypeNavCost;
    settings.RoadMult=1.0/::Const.World.MovementSettings.RoadMult;
    local best=null;
    foreach (v in candidates)
    {
        // Keep the five placement tiers intact. Avoid placing a satellite across an inlet.
        ++this.Track.Calls;
        local path=nav.findPath(origin,v.T,settings,0);
        if (path==null || path.isEmpty()) continue;
        if (path.getSize()<=v.Range*2+2) return v.T;
        if (best==null) best=v.T;
    }
    return best;
};
F.findChild <- function( h, role )
{
    if (h == null) return null;
    foreach (a in h.Children) if (a.UID == role || a.Role == role) return a;
    return null;
};
F.operating <- function( h, role )
{
    if (h == null || h.Destroyed) return false;
    foreach (a in h.Children) if ((a.Index == role || a.Role == role) && a.Active) return true;
    return false;
};
F.installFacilities <- function( h, town )
{
    local defs = this.Facilities[h.Kind];
    foreach (index, spec in defs)
    {
        local loc = null, reused = false;
        if (!this.isLocation(h))
        {
            foreach (key in spec.Bases)
            {
                foreach (a in town.getAttachedLocations())
                    if (a.getTypeID() == "attached_location." + key && !a.getFlags().has("FH_ManagedFacility"))
                    { loc = a; reused = true; break; }
                if (loc != null) break;
            }
        }
        if (loc == null)
        {
            local t = this.findPlot(town, spec);
            if (t == null) { this.degraded(h.UID,spec.Role); continue; }
            if (this.isLocation(h))
            {
                local path = this.isFrontier(h.Kind) ? "fh_frontier_supply" : h.Kind == "court" ? spec.Role : "crusader_hub_" + ::split(spec.Role,".")[1];
                loc = ::World.spawnLocation("scripts/entity/world/locations/" + path + "_location",t.Coords);
                if (loc != null)
                {
                    loc.setFaction(h.Owner);
                    loc.onSpawned();
                }
            }
            else
            {
                loc = ::World.spawnLocation("scripts/entity/world/attached_location/" + spec.Bases[0] + "_location", t.Coords);
                if (loc != null)
                {
                    loc.setSettlement(town);
                    if (!loc.onBuild()) { loc.die(); loc = null; }
                    else
                    {
                        town.m.AttachedLocations.push(loc);
                        loc.setFaction(town.getFaction());
                        town.m.AttachedLocationsMax = h.SavedCapacity + (++h.Added);
                    }
                }
            }
        }
        if (loc == null) { this.degraded(h.UID, spec.Role); continue; }
        // A promoted production slot begins in service even when the map generator supplied a ruin.
        if (!this.isLocation(h) && !loc.isActive()) loc.setActive(true);
        local uid = h.UID + "/" + spec.Role + ".1", active = this.isLocation(h) || loc.isActive();
        local a = { UID = uid, ID = loc.getID(), Role = spec.Role, Index = index, Slot = h.Children.len() + 1, Reused = reused,
            Active = active, Damage = 0, DamagedDay = active ? -1 : this.D.Day, Job = null, Retry = 0,
            Pending = { Stockpile = 0, StrategicCrowns = 0 }, Shipment = "", LastShip = this.D.Day, LastDay = this.D.Day };
        if (spec.Beast != "") a.Pending[spec.Beast] <- 0;
        a.Placement <- reused?0:this.plotRank(spec,loc.getTile(),town.getTile().getDistanceTo(loc.getTile()));
        h.Children.push(a);
        local flags = loc.getFlags();
        flags.set("FH_ManagedFacility", true);
        flags.set("FH_Role", spec.Role);
        flags.set("FH_Parent", h.UID);
        flags.set("FH_FacilityUID", uid);
        flags.set("BuildingSlot", a.Slot);
        this.paintFacility(h, a, loc);
    }
    if (!this.isLocation(h) && h.Added > 0) town.onAttachedLocationsChanged();
};
F.paintFacility <- function( h, a, loc )
{
    local spec = this.Facilities[h.Kind][a.Index];
    loc.m.Name = spec.Name;
    this.layer(loc,"fh_frame",a.Job!=null && a.Job.Due>0?"fh_state_scaffold":"");
    loc.m.Description = h.Name + "的附属设施。" + (a.Active ? "稳定供应本地守军和商队。" : a.Job == null ? "已被焚毁，等待工兵重建。" : "正在重建。");
    local id = "fh_" + h.Kind + "_" + a.Index, key = id + (a.Active ? "" : "_ruins");
    if ("Obelisk" in a && a.Obelisk!="open")
    {
        if (a.Obelisk=="siphoning") key="fh_obelisk_active";
        if (a.Obelisk=="depleted") key="fh_obelisk_spent";
        if (a.Obelisk=="ruined") key="fh_obelisk_broken";
    }
    if (::doesBrushExist(key))
    {
        if (!this.isLocation(h))
        {
            loc.m.Sprite = id;
            loc.m.SpriteDestroyed = id + "_ruins";
        }
        loc.getSprite("body").setBrush(key);
        this.scaleBuilding(loc);
    }
    if (this.isLocation(h))
    {
        loc.m.IsAttackable = false;
        loc.m.IsShowingDefenders = false;
        loc.m.IsShowingBanner = false;
    }
};
F.facilityRequest <- function( town, loc, repair )
{
    local h = this.of(town), a = this.findChild(h, loc.getFlags().get("FH_FacilityUID"));
    if (a == null || a.ID != loc.getID()) return { Reason = "wrong_site" };
    local reason = a.Active ? "intact" : a.Job != null ? "ordered" : this.D.Day < a.Retry ? "cooldown" : "";
    if (repair && reason == "" && (!("sendRepair" in this) || !this.sendRepair(h, a))) reason = "unavailable";
    return { Managed = true, Reason = reason, Order = a.Job, Slot = a.Slot, Level = 1, Price = this.RepairPrice[h.Kind], Ruined = !a.Active };
};
F.damageManagedFacility <- function( uid, cause )
{
    if (!this.Enabled || this.Loading || this.IsPreSim || typeof uid != "string") return false;
    local h = this.getHub(::split(uid,"/")[0]), a = this.findChild(h,uid);
    if (a == null || h.Destroyed || !a.Active && a.Job == null) return false;
    if ("Obelisk" in a && (a.Obelisk=="siphoning" || a.Obelisk=="decision") && cause!="depleted") return false;
    local intact = a.Active, loc = this.entity(a.ID);
    a.Active = false;
    a.Job = null;
    a.LastAttacker <- cause;
    a.DamagedDay = this.D.Day;
    a.Retry = this.D.Day + 1;
    ++a.Damage;
    if (loc != null)
    {
        loc.getFlags().remove("FH_RepairVoucher");
        if (!this.isLocation(h) && loc.isActive()) loc.setActive(false);
        this.paintFacility(h,a,loc);
    }
    if (intact) foreach (fn in this.Hooks.Damage) fn(h,a,cause);
    return intact;
};
F.validJob <- function( h, a )
{
    local j = a.Job;
    return j != null && !a.Active && j.Hub == h.UID && j.Owner == h.Owner && j.Epoch == h.Epoch
        && j.Slot == a.Slot && j.Instance == a.ID && j.Damage == a.Damage && j.Due > 0 && this.D.Day >= j.Due;
};
F.finishRepair <- function( h, a )
{
    local loc = this.entity(a.ID);
    if (loc == null || !this.validJob(h,a)) return false;
    local f = loc.getFlags();
    f.set("FH_RepairVoucher", a.Job.ID);
    if (!this.isLocation(h)) loc.setActive(true);
    f.remove("FH_RepairVoucher");
    if (!this.isLocation(h) && !loc.isActive()) return false;
    a.Active = true;
    if ("FixedDays" in a) delete a.FixedDays;
    a.Job = null;
    this.paintFacility(h,a,loc);
    return true;
};
F.facilityDay <- function( h )
{
    local day = this.D.Day, damaged = null, nestCount = 0;
    foreach (a in h.Children)
    {
        if ("Obelisk" in a && a.Obelisk!="open") continue;
        if (a.LastDay >= day || ("Retired" in a && a.Retired)) continue;
        a.LastDay = day;
        if (a.Job != null && this.validJob(h,a)) this.finishRepair(h,a);
        if (!a.Active)
        {
            if (a.Job == null && a.Retry <= day && (damaged == null || a.DamagedDay < damaged.DamagedDay)) damaged = a;
            continue;
        }
        if (h.Frozen || h.Siege) continue;
        local spec = this.Facilities[h.Kind][a.Index];
        if (h.Kind == "court")
        {
            if (spec.Beast != "BatBrood" || S.Flight.isEnabled())
                a.Pending[spec.Beast] = ::Math.min(120, a.Pending[spec.Beast] + spec.Income[spec.Beast]);
            a.Pending.Stockpile = ::Math.min(80,a.Pending.Stockpile + spec.Income.Stockpile);
            if (++nestCount <= 4) a.Pending.StrategicCrowns = ::Math.min(150,a.Pending.StrategicCrowns + spec.Gold);
            if (day - a.LastShip >= 5 && a.Shipment == "" && "sendNest" in this) this.sendNest(h,a);
        }
        else
        {
            foreach (k, n in spec.Income)
                if (this.AirPools.find(k) == null || S.Flight.isEnabled()) this.credit(h,k,n);
            this.credit(h,"StrategicCrowns",spec.Gold);
        }
    }
    if (damaged == null || h.Siege || (h.Kind=="court" || this.isFrontier(h.Kind)) && h.Frozen) return;
    if (!this.quote(h, this.RepairPrice[h.Kind],this.isFrontier(h.Kind)) && day - h.LastEmergency >= 10)
    {
        this.credit(h,"EmergencyRepairFund",40,"Produced",false);
        h.LastEmergency = day;
    }
    if ("sendRepair" in this) this.sendRepair(h,damaged);
};
S.Mod.hook("scripts/entity/world/attached_location", function(q)
{
    q.setActive = @(__original) function( _active )
    {
        if (F.Enabled && !F.Loading && this.getFlags().get("FH_ManagedFacility") == true)
        {
            local f = this.getFlags(), uid = f.get("FH_FacilityUID");
            if (F.IsPreSim) return;
            if (_active && !this.isActive())
            {
                local h = F.getHub(f.get("FH_Parent")), a = F.findChild(h,uid);
                if (a == null || !F.validJob(h,a) || f.get("FH_RepairVoucher") != a.Job.ID) return;
            }
            if (!_active && F.damageManagedFacility(uid,"world")) return;
        }
        return __original(_active);
    };
    q.onRaided = @(__original) function( ... )
    {
        if (F.Enabled && this.getFlags().get("FH_ManagedFacility") == true)
            F.damageManagedFacility(this.getFlags().get("FH_FacilityUID"),"raid");
        local args = [this]; args.extend(vargv);
        return __original.acall(args);
    };
});
