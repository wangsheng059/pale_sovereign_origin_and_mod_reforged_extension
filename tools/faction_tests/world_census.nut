// Inserted into the disposable world-speed scenario. Count each live entity once.
// Never infer the number of live maps, camps or parties from spawn budgets.
local function census(day, registered)
{
    local mgr=::World.FactionManager, em=::World.EntityManager, types=::Const.World.LocationType;
    local factionNames={}, bySide={}, units={}, towns={}, posts={}, hubs={}, locations={}, kinds={}, source={};
    local rawLairs=0, lairs=0, hostile=0, special=0, quest=0, assets=0, other=0, friendly=0, wild=0;
    local stock=0, nonHub=0, warlords=0, independent=0, liveHubs=0, sovereign=0, legendary=0;
    foreach (k,v in ::Const.FactionType) if (typeof v=="integer" && k!="COUNT") factionNames[v] <- k;
    local function side(e)
    {
        local id=e.getFaction(), owner=id<0 || id>=mgr.m.Factions.len()?null:mgr.getFaction(id);
        local ft=owner==null?-1:owner.getType(), tribe=F.tribeID(id);
        local name=tribe!=null?tribe:ft in factionNames?factionNames[ft]:"NoFaction";
        if (ft==::Const.FactionType.Orcs && tribe==null) name="orc_native";
        if (e.getID()==player.getID()) name="Player";
        if (!(name in bySide)) bySide[name] <- {Parties=0,Camps=0,Unique=0,Hubs=0,Towns=0,Enemies=0,HostileCamps=0};
        return name;
    }
    local function live(e) {return e!=null && !::MSU.isNull(e) && e.isAlive();}
    local function party(p,src)
    {
        if (!live(p) || !p.isParty()) return;
        local id=p.getID();
        if (!(id in source)) source[id] <- 0;
        source[id]=source[id] | src;
        if (id in units) return;
        units[id] <- true;
        local name=side(p), row=bySide[name];
        if (src!=1) T.logPair("world_extra",{seed=seed,day=day,id=id,side=name,kind=p.ClassName,player=p.getID()==player.getID()?1:0});
        ++row.Parties;
        if (!p.isAlliedWithPlayer()) {++hostile;++row.Enemies;}
        else ++friendly;
    }
    foreach (f in mgr.getFactions())
    {
        if (f==null || ::MSU.isNull(f)) continue;
        foreach (p in f.getUnits()) party(p,1);
    }
    local fromFactions=units.len(), playerID=player.getID();
    party(player,2);
    local size=::World.getMapSize(), center=::World.getTileSquare(size.X/2,size.Y/2).Pos;
    local far=::World.getTileSquare(size.X-1,size.Y-1).Pos;
    local radius=2.0*(::Math.abs(far.X-center.X)+::Math.abs(far.Y-center.Y));
    local all=::World.getAllEntitiesAtPos(center,radius);
    foreach (p in all)
    {
        if (!live(p)) continue;
        if (p.isParty()) party(p,4);
        else if (p.isLocation()) locations[p.getID()] <- p;
    }
    local spatial=0, unregistered=0;
    foreach(id,mask in source)
    {
        if (mask & 4) ++spatial;
        if (!(mask & 1)) ++unregistered;
    }
    foreach (town in em.getSettlements()) if (live(town))
    {
        if (town.getID() in towns) continue;
        towns[town.getID()] <- true;
        local name=side(town);
        ++bySide[name].Towns;
        foreach (attached in town.getAttachedLocations()) if (live(attached)) posts[attached.getID()] <- true;
    }
    foreach (h in F.hubs())
    {
        local s=F.site(h);
        if (!live(s)) continue;
        local id=s.getID();
        if (!(id in hubs))
        {
            hubs[id] <- true;
            if (id in towns) ++sovereign;
            else
            {
                ++liveHubs;
                local name=side(s);
                ++bySide[name].Hubs;
            }
            if (F.isTribe(h.Kind)) ++warlords;
        }
        foreach (a in h.Children)
        {
            local e=F.entity(a.ID);
            if (live(e)) posts[e.getID()] <- true;
        }
    }
    foreach (s in em.getLocations()) if (live(s)) locations[s.getID()] <- s;
    foreach (id,s in locations)
    {
        if (id in towns || id in posts) continue;
        local flags=s.getFlags(), lair=s.isLocationType(types.Lair), unique=s.isLocationType(types.Unique);
        if (lair) ++rawLairs;
        if (id in hubs) continue;
        if (flags.has("FH_Post") || flags.has("FH_ManagedFacility") || flags.has("IsPlayerBase")) {++assets; continue;}
        local who=side(s), row=bySide[who], label="other";
        if (s.getTypeID()=="location.nem_stone_heroes") {++legendary; label="duel";}
        else if (unique) {++row.Unique;++special;label="unique";}
        else if (flags.has("IsContractLocation") || flags.has("IsQuestLocation")) {++quest;label="quest";}
        else if (lair)
        {
            ++lairs; ++row.Camps; label="ordinary";
            if (!s.isAlliedWithPlayer()) {++wild;++row.HostileCamps;}
            if (who=="orc_native") ++independent;
            else if (F.isTribe(who)) ++stock;
            else ++nonHub;
        }
        else ++other;
        local tag=label+"."+s.getTypeID();
        kinds[tag] <- (tag in kinds?kinds[tag]:0)+1;
    }
    T.logPair("world_total",{seed=seed,day=day,camps=lairs,hostileCamps=wild,major=stock,minor=independent,nonOrc=nonHub,
        active=units.len(),registered=fromFactions,spatial=spatial,extra=unregistered,playerInList=playerID in registered?1:0,
        enemy=hostile,friendly=friendly,towns=towns.len(),urban=sovereign,hubs=liveHubs,forts=warlords,attached=posts.len(),
        rawLairs=rawLairs,unique=special,duel=legendary,quest=quest,assets=assets,other=other});
    foreach (name,r in bySide)
    {
        if (r.Parties+r.Camps+r.Unique+r.Hubs+r.Towns==0) continue;
        T.logPair("world_faction",{seed=seed,day=day,side=name,camps=r.Camps,parties=r.Parties,unique=r.Unique,hubs=r.Hubs,
            towns=r.Towns,enemy=r.Enemies,hostileCamps=r.HostileCamps});
    }
    local summary="", lines=0;
    foreach (id,n in kinds)
    {
        summary+=id+"="+n+",";
        if (++lines%5==0) {T.logPair("world_sites",{seed=seed,day=day,list=summary}); summary="";}
    }
    if (summary!="") T.logPair("world_sites",{seed=seed,day=day,list=summary});
    c.eq(fromFactions,registered.len(),"matched faction census");
    c.eq(spatial,units.len(),"every live party found on the map");
    c.eq(units.len(),hostile+friendly,"active parties accounted for");
    c.eq(lairs,nonHub+stock+independent,"ordinary lair accounting");
    c.ok(lairs>0 && playerID in units && spatial>0 && units.len()>=registered.len(),"world scan coverage");
}
