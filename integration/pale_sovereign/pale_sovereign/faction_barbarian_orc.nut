// The engine must simulate its original factions before we expand the world.
local S=::PaleSovereign, F=S.FH;
F.frontierState <- function()
{
    if (!("Front" in this.D))
        this.D.Front <- { Tribes={}, Pacts={}, Cooldowns={}, Relations={}, Consequences={}, Road=[], Camps={}, Offers={}, Bosses={},
            NorthRelation=-1, FeudAt=this.D.Day+::Math.rand(18,28), TrucePaid=false, GiftDay=-10, War=false, BloodPact=false, HearthPrices={},
            Intimidation={orc_bloodfang=0,orc_mirefang=0,orc_skullsplitter=0}, Records={}, Landmarks={}, Contracts={},
            ExtortRivalTribe="", Smuggler=0, Stocks={}, Oaths={}, Control={}, Costs={}, LastDay=-1 };
    return this.D.Front;
};
F.wildDistance <- function(a,b)
{
    if (a==null || b==null) return null;
    local start=this.worldTileKey(a), end=this.worldTileKey(b);
    if (start==end) return 0;
    local key=start+"."+end+"."+a.HasRoad+"."+b.HasRoad;
    if (key in this.Routes) {++this.Track.Reused;return this.Routes[key];}
    if (this.Routes.len()>=1024) this.Routes.clear();
    ++this.Track.Calls;
    local nav=::World.getNavigator(), settings=nav.createSettings();
    settings.ActionPointCosts=::Const.World.TerrainTypeNavCost;
    settings.RoadMult=1.0/::Const.World.MovementSettings.RoadMult;
    local p=nav.findPath(a,b,settings,0);
    local distance=p==null || p.isEmpty()?null:p.getSize();
    this.Routes[key] <- distance;
    return distance;
};
F.frontierPlot <- function(k, taken, from=null, lo=0, hi=999)
{
    local map=::World.getMapSize(), towns=::World.EntityManager.getSettlements(), court=this.site(this.getHub("court"));
    local tt=::Const.World.TerrainType, list=[], isOrc=this.isTribe(k);
    local types={barbarian=["Snow","Tundra"],orc_bloodfang=["Hills","Highlands"],orc_mirefang=["Swamp","LeaveForest","Forest"],
        orc_skullsplitter=["Plains","Steppe","LeaveForest"],smuggler=["LeaveForest","Forest"],revival=["Desert","Steppe"],exile=["Snow","Tundra"]};
    local origin=from!=null?from:(towns.len()>0?towns[0].getTile():null);
    if (origin==null) return null;
    for (local y=5;y<map.Y-5;++y)
    for (local x=5;x<map.X-5;++x)
    {
        local t=::World.getTileSquare(x,y);
        if (!this.land(t)) continue;
        local d=from==null?0:t.getDistanceTo(from);
        if (d<lo || d>hi) continue;
        local landOk=this.terrainIn(t,types[k]), rank=landOk?80:0;
        if (k=="barbarian" || k=="exile")
        {
            if (y<map.Y*0.64) continue;
            rank+=y*40/map.Y;
        }
        else if (isOrc && y>map.Y*0.84) continue;
        local bad=false;
        foreach (o in taken) if (t.getDistanceTo(o)<22) { bad=true;break; }
        if (bad || !this.safePlot(t)) continue;
        local away=court==null?999:t.getDistanceTo(court.getTile());
        if (isOrc && away<12) continue;
        local near=999;
        foreach (city in towns)
        {
            if (city==null || !city.isAlive()) continue;
            near=::Math.min(near,t.getDistanceTo(city.getTile()));
            if (near<9) break;
        }
        if (near<9) continue;
        if (k=="orc_skullsplitter" && landOk && (near>=14 && near<=32 || away>=14 && away<=32)) rank+=35;
        if (k=="orc_bloodfang" || k=="orc_mirefang")
            for (local j=0;j<6;++j)
            {
                local n=t.getNextTile(j);
                if (k=="orc_bloodfang" && (n.Type==tt.Mountains || this.terrainIn(n,["Hills","Highlands"]))) rank+=23;
                if (k=="orc_mirefang" && n.Type==tt.Swamp) rank+=30;
            }
        list.push({Tile=t, Rank=rank+::Math.rand(0,18), ID=this.worldTileKey(t)});
    }
    list.sort(@(a,b) a.Rank!=b.Rank ? b.Rank<=>a.Rank : a.ID<=>b.ID);
    foreach (e in list)
    {
        local dist=this.wildDistance(origin,e.Tile);
        if (dist!=null && (from==null || dist>=lo && dist<=hi)) return e.Tile;
    }
    return null;
};
F.bindFrontier <- function(h,s)
{
    local f=s.getFlags(), conquered=f.get("FH_Controlled")==true;
    if (!conquered) s.m.Name="Transient" in h?h.Name:this.Frontiers[h.Kind][0];
    local label=s.getLabel("name");
    if (label!=null) label.Text=s.getName();
    s.m.IsAttackable=!conquered && !h.Frozen && (h.Kind!="barbarian" || !this.northNeutral());
    s.m.IsShowingDefenders=!conquered;
    s.m.IsSpawningDefenders=false;
    s.m.IsDespawningDefenders=false;
    s.m.IsScalingDefenders=false;
    local brush="fh_"+h.Kind+"_hub"+(h.Destroyed?"_ruins":"");
    if (::doesBrushExist(brush) && s.hasSprite("body")) s.getSprite("body").setBrush(brush);
    if ("Transient" in h) s.getSprite("body").setBrush(h.Kind=="barbarian"?"fh_exile":"fh_revival");
    if (this.isTribe(h.Kind)) this.layer(s,"fh_war_banner",conquered?"":"fh_"+h.Kind+"_flag");
    if (!conquered) s.m.Description=this.Frontiers[h.Kind][1]+"的核心据点。"+"摧毁附属设施可切断补给，削减第二波守军。";
};
F.directAlliance <- function(a,id,yes)
{
    if (a==null || id==null || id==a.getID()) return;
    local pos=a.m.Allies.find(id);
    if (yes) { if (pos==null) a.addAlly(id); }
    else while (pos!=null) { a.m.Allies.remove(pos); pos=a.m.Allies.find(id); }
};
F.factionPair <- function(a,b,yes)
{
    if (a==null || b==null) return;
    this.directAlliance(a,b.getID(),yes);
    this.directAlliance(b,a.getID(),yes);
};
F.tribeID <- function(id)
{
    if (!this.on("OrcHub") || !("Front" in this.D)) return null;
    foreach (k,x in this.D.Front.Tribes) if (x==id) return k;
    return null;
};
F.tribeFaction <- function(k)
{
    if (!this.on("OrcHub")) return this.factionOf(["Orcs"]);
    local t=this.frontierState().Tribes;
    return k in t ? ::World.FactionManager.getFaction(t[k]) : null;
};
F.syncTribes <- function()
{
    if (!this.on("OrcHub")) return;
    local z=this.frontierState(), truce=this.isCrisis("greenskins") && !this.D.Crises.Pivot;
    local beck=this.factionOf(["RF_Beckoned"]), player=::World.FactionManager.getFaction(::Const.Faction.Player);
    foreach (i,k in this.Tribes)
    {
        local a=this.tribeFaction(k);
        if (a==null) continue;
        this.factionPair(a,beck,true);
        this.factionPair(a,player,false);
        for (local j=i+1;j<this.Tribes.len();++j)
        {
            local r=this.Tribes[j], b=this.tribeFaction(r), key=k+"."+r;
            if (b==null) continue;
            if (!(key in z.Pacts)) z.Pacts[key] <- {A=k,B=r,Until=-1,Reason="",Alliance=false,PriorA=false,PriorB=false};
            local p=z.Pacts[key];
            if (p.Until<=this.D.Day) p.Reason=truce?"oath":"";
            p.Alliance=truce && p.Until<=this.D.Day;
            this.factionPair(a,b,p.Alliance);
        }
    }
};
F.tribalWar <- function(days,reason,left=null,right=null)
{
    foreach (p in this.frontierState().Pacts)
    {
        if (left!=null && p.A!=left && p.B!=left || right!=null && p.A!=right && p.B!=right) continue;
        if (this.D.Day+days>=p.Until) { p.Until=this.D.Day+days; p.Reason=reason; }
    }
    this.syncTribes();
    if ("disbandBloodOath" in this) this.disbandBloodOath();
};
F.splitTribes <- function()
{
    local mgr=::World.FactionManager, list=mgr.m.Factions, existing=mgr.getFactionsOfType(::Const.FactionType.Orcs), z=this.frontierState();
    if (z.Tribes.len()==3)
    {
        foreach (k in this.Tribes) { local a=this.tribeFaction(k); if (a==null || a.getType()!=::Const.FactionType.Orcs) return false; }
        this.syncTribes();
        return true;
    }
    if (existing.len()!=1 && existing.len()!=3) return false;
    local orig=existing[0], extra=[], ids={}, before=list.len(), n=before+3-existing.len();
    if (n>255 || orig.getID()>=before || list[orig.getID()]!=orig) return false;
    // World IDs index the campaign's tactical teams. Standalone scenarios use Const.FactionAlliance instead.
    try
    {
        if (existing.len()==1)
        for (local i=0;i<2;++i)
        {
            local obj=::new("scripts/factions/"+orig.ClassName);
            obj.setID(before+i);
            obj.setName(this.Frontiers[this.Tribes[i+1]][1]);
            obj.setDiscovered(true);
            if ("Orcs" in ::Const.FactionTrait) obj.addTrait(::Const.FactionTrait.Orcs);
            else foreach (trait in orig.m.Traits) obj.addTrait(trait);
            if (obj.getType()!=orig.getType() || obj.getID()!=before+i || obj.m.Allies==orig.m.Allies) throw "tribe identity";
            extra.push(obj);
        }
        foreach (a in extra) list.push(a);
        local all=mgr.getFactionsOfType(::Const.FactionType.Orcs);
        if (all.len()!=3) throw "manager did not register three orcs";
        foreach (i,a in all)
        {
            local k=this.Tribes[i];
            ids[k] <- a.getID();
            if (a==orig) continue;
            foreach (b in list)
            {
                if (b==null || b.getType()==::Const.FactionType.Orcs) continue;
                this.directAlliance(a,b.getID(),orig.m.Allies.find(b.getID())!=null);
                this.directAlliance(b,a.getID(),b.m.Allies.find(orig.getID())!=null);
            }
        }
        z.Tribes=ids;
        this.syncTribes();
        orig.setName(this.Frontiers.orc_bloodfang[1]);
    }
    catch (err)
    {
        foreach (a in extra) foreach (b in list) if (b!=null) this.directAlliance(b,a.getID(),false);
        while (list.len()>before) list.pop();
        z.Tribes.clear();
        ::logWarning("[Frontier] orc registration rolled back: "+err);
        return false;
    }
    return true;
};
F.closestTribe <- function(tile)
{
    local best=null, distance=999;
    foreach (k in this.Tribes)
    {
        local site=this.site(this.getHub(k));
        if (site==null) continue;
        local d=tile.getDistanceTo(site.getTile());
        if (d<distance) { distance=d;best=k; }
    }
    return best;
};
// Pre-simulation retains one orc faction. Use a bounded three-way matching only
// once, before any of those sites acquires a persistent tribal address.
F.firstCampOwners <- function(locations)
{
    local todo=[], all={}, left={}, used={}, seen={};
    foreach (k in this.Tribes)
    {
        left[k] <- this.tribeNormalLimit(k);
        used[k] <- 0;
    }
    foreach (site in locations)
    {
        if (!this.ordinaryCamp(site,true) || site.getID() in seen) continue;
        seen[site.getID()] <- true;
        local entry={ID=site.getID(),Distance={}};
        foreach (k in this.Tribes)
        {
            local hub=this.site(this.getHub(k));
            entry.Distance[k] <- hub==null ? 999 : hub.getTile().getDistanceTo(site.getTile());
        }
        todo.push(entry);
    }
    // Assign the least interchangeable camps first. Reserve the dispatch
    // threshold for each tribe whenever the map supplies at least six camps.
    while (todo.len())
    {
        local chosen=-1, home=null, urgency=-1, low=0;
        foreach (k in this.Tribes) if (used[k]<2) low+=2-used[k];
        foreach (i,entry in todo)
        {
            local cost=2000, runner=2000, best=null;
            foreach (k in this.Tribes)
            {
                if (left[k]<=0 || (low>=todo.len() && used[k]>=2)) continue;
                local d=entry.Distance[k];
                if (d<cost) {runner=cost;best=k;cost=d;}
                else if (d<runner) runner=d;
            }
            if (best!=null && (runner-cost>urgency || (runner-cost==urgency && entry.ID<todo[chosen].ID)))
            { urgency=runner-cost;chosen=i;home=best; }
        }
        if (chosen<0) break;
        local entry=todo[chosen];
        all["c"+entry.ID] <- home;
        --left[home];++used[home];todo.remove(chosen);
    }
    return all;
};
F.reassignOrcs <- function()
{
    local old=this.tribeFaction("orc_bloodfang"), locations=clone old.getSettlements(), parties=clone old.getUnits(), camps={};
    local owners=this.firstCampOwners(locations);
    foreach (i,xs in [locations,parties]) foreach (o in xs)
    {
        if (o==null || ::MSU.isNull(o) || !o.isAlive() || o.getFlags().has("FH_UID") || o.getFlags().has("FH_ManagedFacility")) continue;
        local address="c"+o.getID();
        local k=i==0 && address in owners ? owners[address] : null, homes=[];
        if (i==1)
        {
            if ("getHome" in o) homes.push(o.getHome());
            if ("getTarget" in o) homes.push(o.getTarget());
            foreach (s in homes) if (s!=null && !::MSU.isNull(s) && ("c"+s.getID()) in camps) { k=camps["c"+s.getID()];break; }
        }
        if (k==null) k=this.closestTribe(o.getTile());
        if (k==null) continue;
        if (i==0) { camps["c"+o.getID()] <- k;this.scanOrcCampBiome(o); }
        o.getFlags().set("FH_Tribe",k);
        local a=this.tribeFaction(k);
        if (a==old) continue;
        if (i==0) { old.removeSettlement(o); a.addSettlement(o,false); }
        else { old.removeUnit(o); a.addUnit(o); }
        o.setFaction(a.getID());
        foreach (t in o.getTroops()) t.Faction <- a.getID();
    }
    local contracts=::World.Contracts;
    local jobs="getContracts" in contracts ? contracts.getContracts() : ("Contracts" in contracts.m?contracts.m.Contracts:[]);
    foreach (c in jobs)
    {
        if (c==null || typeof c!="table" || !("getHome" in c)) continue;
        local home=c.getHome();
        if (home==null || ::MSU.isNull(home) || !(("c"+home.getID()) in camps)) continue;
        if ("getFaction" in c && "setFaction" in c && c.getFaction()==old.getID()) c.setFaction(home.getFaction());
    }
};
F.tribalRoads <- function(create=true)
{
    local court=this.site(this.getHub("court")), z=this.frontierState();
    z.Road.clear();
    z.ExtortRivalTribe="";
    if (court==null || !this.freshHome(this.getHub("court"))) return;
    foreach (k in this.Tribes)
    {
        local s=this.site(this.getHub(k));
        if (s==null || !this.freshHome(this.getHub(k))) continue;
        local d=this.wildDistance(court.getTile(),s.getTile());
        if (d!=null) z.Road.push({Kind=k,Length=d,Priority=k=="orc_skullsplitter"?0:k=="orc_bloodfang"?1:2});
        if (!create || k!="orc_mirefang" || d==null) continue;
        if (court.getTile().getDistanceTo(s.getTile())<=45) { z.Smuggler=s.getID();continue; }
        local t=this.frontierPlot("smuggler",[],court.getTile(),15,22);
        if (t!=null && this.wildDistance(t,s.getTile())!=null)
        {
            local camp=this.outpost(t,"腐鳞远途毒腺走私营",s.getFaction(),"fh_orc_mirefang_2","smuggler");
            if (camp!=null) z.Smuggler=camp.getID();
        }
        if (z.Smuggler==0) foreach (a in this.getHub(k).Children)
        {
            local o=this.entity(a.ID);
            if (o!=null && this.wildDistance(court.getTile(),o.getTile())!=null) { z.Smuggler=a.ID;break; }
        }
    }
    z.Road.sort(@(a,b) a.Length==b.Length?a.Priority<=>b.Priority:a.Length<=>b.Length);
    if (z.Road.len()>0) z.ExtortRivalTribe=z.Road[0].Kind;
};
F.outpost <- function(tile,name,owner,brush,role)
{
    if (tile==null || !this.land(tile)) return null;
    local s=::World.spawnLocation("scripts/entity/world/locations/fh_frontier_supply_location",tile.Coords);
    if (s==null) return null;
    s.setFaction(owner);
    s.m.Name=name;
    s.onSpawned();
    s.getFlags().set("FH_Post",role);
    s.getFlags().set("FH_PostBrush",brush);
    s.getSprite("body").setBrush(brush);
    this.frontierState().Landmarks["s"+s.getID()] <- {ID=s.getID(),Brush=brush,Name=name,Role=role};
    return s;
};
F.newFrontier <- function(k,t,owner)
{
    if (this.getHub(k)!=null) return this.getHub(k);
    if (owner==null || t==null) { this.degraded(k,"no_legal_origin");return null; }
    local s=::World.spawnLocation("scripts/entity/world/locations/fh_frontier_hold_location",t.Coords);
    if (s==null) { this.degraded(k,"spawn_failed");return null; }
    s.setFaction(owner.getID());
    s.m.Name=this.Frontiers[k][0];
    s.onSpawned();
    return this.addHub(k,k,s,owner.getID());
};
// Never respawn cleared bases on load. Only fill a new map, after the three
// native factions have valid homes and all first-stage buildings are placed.
F.populateTribeCamps <- function()
{
    if (!this.on("OrcHub") || this.Loading || this.IsPreSim || this.frontierState().Tribes.len()!=3) return;
    local plan=this.tribePlan();
    if (plan.Filled) return;
    local map=::World.getMapSize(), towns=[], avoid=[], active=[], homes={}, pools={}, need={};
    foreach (s in ::World.EntityManager.getSettlements())
        if (s!=null && !::MSU.isNull(s) && s.isAlive()) towns.push(s.getTile());
    foreach (s in ::World.EntityManager.getLocations())
        if (s!=null && !::MSU.isNull(s) && s.isAlive()) avoid.push(s.getTile());
    foreach (k in this.Tribes)
    {
        local site=this.site(this.getHub(k)), owner=this.tribeFaction(k);
        if (site==null || owner==null) return;
        homes[k] <- site.getTile();
        pools[k] <- [];
        local count=this.activeCamps(owner);
        plan.Initial+=count;
        need[k] <- ::Math.max(0,plan.Limits[k]-count);
        foreach (camp in owner.getSettlements()) if (this.ordinaryCamp(camp,true)) active.push(camp.getTile());
    }
    plan.Filled=true;
    if (!need.orc_bloodfang && !need.orc_mirefang && !need.orc_skullsplitter) return;
    local likes={orc_bloodfang=["Mountains","Hills","Highlands"],orc_mirefang=["Swamp","LeaveForest","Forest"],
        orc_skullsplitter=["Plains","Steppe","LeaveForest"]};
    local tt=::Const.World.TerrainType;
    local seed=this.tribeLedger("orc_skullsplitter").Seed;
    for (local y=5+(seed%2);y<map.Y-5;++y)
    for (local x=5+(y+seed)%2;x<map.X-5;x+=2)
    {
        local tile=::World.getTileSquare(x,y);
        if (!this.land(tile) || tile.Type==tt.Snow || y>map.Y*0.84) continue;
        local near=999;
        foreach (town in towns)
        {
            near=::Math.min(near,tile.getDistanceTo(town));
            if (near<10) break;
        }
        if (near<10 || !this.safePlot(tile)) continue;
        local empty=true;
        foreach (p in avoid) if (tile.getDistanceTo(p)<5) { empty=false;break; }
        if (!empty) continue;
        local id=this.worldTileKey(tile), noise=(seed+37*x+59*y+x*y)%21;
        foreach (k in this.Tribes)
        {
            if (!need[k]) continue;
            local d=tile.getDistanceTo(homes[k]);
            if (d<7) continue;
            local rank=noise-::Math.abs(d-18)+(near>=15?8:0);
            if (this.terrainIn(tile,likes[k])) rank+=20;
            if (k!="orc_skullsplitter")
                for (local j=0;j<6;++j) if (this.terrainIn(tile.getNextTile(j),likes[k])) rank+=4;
            pools[k].push({Tile=tile,Rank=rank,ID=id});
        }
    }
    foreach (k in this.Tribes) pools[k].sort(@(a,b) a.Rank!=b.Rank ? a.Rank<=>b.Rank : b.ID<=>a.ID);
    local order=["orc_cave","orc_hideout","orc_camp","orc_cave","orc_settlement","orc_camp","orc_hideout","orc_cave","orc_camp","orc_settlement"];
    local remaining=true;
    while (remaining)
    {
        remaining=false;
        foreach (i,key in this.Tribes)
        {
            local k=this.Tribes[(i+seed)%3];
            if (need[k]<=0) continue;
            local owner=this.tribeFaction(k), pool=pools[k];
            while (pool.len())
            {
                local tile=pool.pop().Tile, free=true;
                foreach (p in active) if (p.getDistanceTo(tile)<7) {free=false;break;}
                if (!free || !this.safePlot(tile) || this.wildDistance(homes[k],tile)==null) continue;
                local type=order[(this.tribeLedger(k).Seed+need[k])%order.len()];
                local site=::World.spawnLocation("scripts/entity/world/locations/"+type+"_location",tile.Coords);
                if (site==null) continue;
                site.onSpawned();
                site.getFlags().set("FH_AddedCamp",true);
                site.setBanner("fh_"+k+"_flag");
                owner.addSettlement(site,false);
                this.registerTribeCamp(owner,site);
                active.push(tile);
                ++plan.Added;--need[k];
                remaining=true;
                break;
            }
        }
    }
    foreach (k,n in need) if (n>0) this.degraded(k,"no_legal_camp_plot_"+n);
};
F.setupFrontiers <- function()
{
    this.frontierState();
    if (this.on("BarbarianHub"))
    {
        local north=this.factionOf(["Barbarians"]);
        this.initNorthRelation();
        this.newFrontier("barbarian",this.frontierPlot("barbarian",[]),north);
        this.syncNorth();
        if (north!=null) foreach (s in north.getSettlements()) if (this.campValid(s)) this.arrangeLocal(s,"",true);
        if (::NorthMod.stone()==null)
        {
            local plot=this.frontierPlot("barbarian",[]);
            if (plot!=null && north!=null)
            {
                local loc=::World.spawnLocation("scripts/entity/world/locations/legendary/nem_stone_heroes_location",plot.Coords);
                if (loc!=null) { loc.setFaction(north.getID());loc.onSpawned(); }
            }
        }
    }
    if (this.on("OrcHub"))
    {
        local picked=[];
        foreach (k in this.Tribes)
        {
            local t=this.frontierPlot(k,picked);
            if (t==null) break;
            picked.push(t);
        }
        if (picked.len()==3 && this.splitTribes())
        {
            foreach (i,k in this.Tribes) this.newFrontier(k,picked[i],this.tribeFaction(k));
            this.reassignOrcs();
            foreach (key in this.Tribes)
            {
                local a=this.tribeFaction(key);
                foreach (s in a.getSettlements()) if (this.campValid(s)) this.arrangeLocal(s,"",true);
                foreach (p in a.getUnits()) if (p!=null && !::MSU.isNull(p) && p.isAlive()) this.arrangeLocal(p,"OrcRoamers",false);
            }
            this.tribalRoads();
        }
        else { this.D.Locked.OrcHub=false; ::World.Flags.set("FH.Locked.OrcHub",false); this.degraded("orc","split_unavailable"); }
    }
    if (this.on("UndeadHub"))
    {
        foreach (site in ::World.EntityManager.getLocations())
            if (site!=null && site.isAlive() && ::isKindOf(site,"black_monolith_location"))
            {
                site.m.Name="黑石方尖碑";
                this.addHub("undead","undead",site,site.getFaction());
                break;
            }
        if (this.getHub("undead")==null) this.degraded("undead","missing_monolith");
    }
};
F.Hooks.Rebind.push(function(){
    if (!("Front" in F.D)) return;
    F.syncTribes(); F.syncNorth();
    foreach (data in F.D.Front.Landmarks)
    {
        local o=F.entity(data.ID);
        if (o!=null) { o.getSprite("body").setBrush(data.Brush); o.m.Name=data.Name; }
    }
});
S.Mod.hook("scripts/entity/world/locations/legendary/black_monolith_location",function(q)
{
    q.onSpawned = @(__original) function()
    {
        local v=__original();
        if (this.m.Name=="Black Monolith") this.m.Name="黑石方尖碑";
        return v;
    }
    q.onBeforeCombatStarted = @(__original) function()
    {
        local h=F.of(this);
        if (h==null) return __original();
        F.refreshLocation(h);
        return this.location.onBeforeCombatStarted();
    }
});
