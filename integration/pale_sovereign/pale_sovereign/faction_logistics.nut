local S = ::PaleSovereign, F = S.FH;
F.worldFigures <- { north = "figure_noble_01", south = "figure_southern_01", court = "figure_goblin_05", holy = "figure_pale_crusader_01" };
F.supplyRole <- { north = "foot", south = "conscript", court = "skirmisher", holy = "penitent" };
F.position <- function( p, t )
{
    return p.getTile().getDistanceTo(t);
};
F.departure <- function( origin, goal=null, caravan=false )
{
    local tile=origin.getTile(), best=null, score=100000;
    for (local i=0; i<6; ++i)
    {
        if (!tile.hasNextTile(i)) continue;
        local t=tile.getNextTile(i);
        if (!this.land(t) && !(caravan && t.HasRoad && !t.IsOccupied)) continue;
        if (goal==null) return t;
        local value=t.getDistanceTo(goal)*10+(t.HasRiver?6:0)-(caravan && t.HasRoad?16:0);
        if (value<score) { best=t;score=value; }
    }
    // A dense port can be surrounded by roads with attached sites. Caravans may
    // leave the town itself, as native trade orders do, without occupying a facility.
    return best==null && caravan ? tile : best;
};
// The path is a scratch object. Estimate it once and let the native controller retain its own live order.
F.roadQuote <- function( from, target, party, roads=false )
{
    local cfg=::Const.World.MovementSettings, nav=::World.getNavigator(), settings=nav.createSettings();
    settings.ActionPointCosts=::Const.World.TerrainTypeNavCost;
    settings.RoadMult=roads?0.2:1.0/cfg.RoadMult;
    settings.RoadOnly=roads;
    ++this.Track.Calls;
    local path=nav.findPath(from,target,settings,0);
    if (path==null || path.isEmpty()) return null;
    // MSU redirects getBaseMovementSpeed() to the previous frame's fully modified speed.
    // Factor the origin tile out before applying each actual terrain, river and night step.
    local speed=cfg.Speed*party.getFinalMovementSpeedMult()/
        (party.getRoadMovementSpeedMult()*party.getRiverMovementSpeedMult()*party.getNightTimeMovementSpeedMult());
    local tm=::World.getTime(),seconds=0.0,prev=from.Pos, tile=from, n=path.getSize(), paved=0, steps=0;
    while (!path.isEmpty() && steps<=n)
    {
        local at=path.getCurrent(), next=::World.tileToWorld(at);
        local dx=next.X-prev.X,dy=next.Y-prev.Y;
        local v=party.isIgnoringCollision()?1.0: ::Const.World.TerrainTypeSpeedMult[tile.Type];
        if (tile.HasRoad) {if (!party.isIgnoringCollision()) v=::Math.maxf(v*cfg.RoadMult,1.0);++paved;}
        if (tile.HasRiver) v*=cfg.RiverMult;
        local h=(tm.Hours+(seconds*24.0/tm.SecondsPerDay).tointeger())%24;
        if (party.isSlowerAtNight() && (h<6 || h>=20)) v*=cfg.NighttimeMult;
        seconds+=::Math.pow(dx*dx+dy*dy,0.5)/::Math.maxf(1.0,speed*v);
        prev=next;
        tile=::World.getTile(at.X,at.Y);
        path.pop();
        ++steps;
    }
    if (!path.isEmpty()) return null;
    local hours=::Math.max(1,::Math.ceil(seconds*24.0/tm.SecondsPerDay).tointeger());
    return { Steps=n, Hours=hours, Paved=paved, PreferRoads=roads, At=this.D.Day*24+tm.Hours, To=this.worldTileKey(target) };
};
F.travelQuote <- function( from, target, party, caravan )
{
    if (from.ID==target.ID) return {Steps=0,Hours=0,Paved=0,PreferRoads=false,At=this.D.Day*24+::World.getTime().Hours,To=this.worldTileKey(target)};
    local route=this.roadQuote(from,target,party);
    if (route==null) return null;
    if (caravan && route.Steps>=6 && from.HasRoad && target.HasRoad && route.Paved*4<route.Steps*3)
    {
        local road=this.roadQuote(from,target,party,true);
        if (road!=null && road.Paved>route.Paved && road.Hours*10<=route.Hours*11) return road;
    }
    return route;
};
F.journeyLimit <- function( group, allowance=0 )
{
    if (!("Trip" in group)) return this.D.Day+allowance;
    local route=group.Trip;
    // Two full days to recover from combat or a broken order, and half a trip for detours.
    local hours=route.Hours+::Math.max(48,(route.Hours+1)/2);
    local dt=(hours+::World.getTime().Hours+23)/24;
    return this.D.Day+::Math.max(allowance,::Math.max(4,dt));
};
F.route <- function( party, target, group=null, force=false )
{
    if (party==null || target==null || party.isInCombat()) return false;
    local c=party.getController();
    if (c==null) return false;
    if (!force && group==null && c.hasOrders())
    {
        local old=c.getCurrentOrder();
        if (old!=null && ::isKindOf(old,"move_order") && old.m.TargetTile!=null && old.m.TargetTile.ID==target.ID) return true;
    }
    local q=null;
    if (group!=null)
    {
        local goods=group.Kind=="supply" || group.Kind=="nest" || group.Kind=="auction";
        q=this.travelQuote(party.getTile(),target,party,goods);
        if (q==null) return false;
        group.Trip <- q;
        if (!force)
        {
            group.LastMove=this.D.Day;
            group.LastTile=this.worldTileKey(party.getTile());
            group.Replans <- 0;
            group.LastProgress <- this.fieldHour();
            if ("Waypoint" in group) delete group.Waypoint;
        }
    }
    c.clearOrders();
    party.setPath(null);
    local move=::new("scripts/ai/world/orders/move_order");
    move.setDestination(target);
    if (q!=null && q.PreferRoads) move.setRoadsOnly(true);
    c.addOrder(move);
    return true;
};
F.recoverTrip <- function( g,p,target )
{
    if (!("Trip" in g) || target==null || p.isInCombat() || g.State=="holding" || "Detour" in g ||
        g.State=="stationed" || g.State=="retinue" || "Lamp" in g || g.Chase!=null || g.Mission=="revenge" || g.Mission=="challenge") return;
    local now=this.fieldHour();
    if (!("LastProgress" in g)) g.LastProgress <- now;
    if ("Waypoint" in g && (now>=g.Waypoint || !p.getController().hasOrders()))
    {
        delete g.Waypoint;
        this.route(p,target.getTile(),g,true);
        return;
    }
    if (now-g.LastProgress<6+2*g.Replans || this.D.Day>=g.Ends) return;
    g.LastProgress=now;
    if (g.Replans>=3)
    {
        if (g.Cargo!="" && g.State=="outbound") this.resolveShipment(this.D.Shipments[g.Cargo],"returning");
        else if (g.State=="outbound" && g.Kind!="engineers" && !this.fieldBound(g)) this.goHome(g,p);
        return;
    }
    ++g.Replans;
    if (g.Replans>1)
    {
        local step=this.fieldStep(p,target.getTile(),false,2*g.Replans);
        if (step!=null && this.route(p,step)) {g.Waypoint <- now+5;return;}
    }
    this.route(p,target.getTile(),g,true);
};
F.publishTroops <- function( party,list )
{
    if (!party.isInCombat())
    {
        party.m.Troops=list;
        party.updateStrength();
        return;
    }
    // Loading a live combat reconstructs the combatants first. Bind saved metadata
    // to those same objects. Do not reset accumulated attrition or initiative.
    local current=party.getTroops();
    foreach (i,old in current)
    {
        if ("FH_UnitUID" in old || i>=list.len()) continue;
        local fresh=list[i];
        foreach (key,value in fresh)
            if (key!="Initiative" && key!="Strength" && key!="Party" && key!="Faction") old[key] <- value;
    }
};
F.writeTroops <- function( group, party )
{
    local list = [];
    foreach (u in group.Members)
    {
        local source = this.getHub(u.SourceHubUID);
        if (!u.Alive || source == null) continue;
        list.push(this.troop(source,u,party.getFaction(),party));
    }
    this.publishTroops(party,list);
};
F.newParty <- function( h, origin, target, kind, label, members, uid = null )
{
    if (this.IsPreSim || origin == null || target == null || h.Destroyed || members.len() == 0) return null;
    local t = this.departure(origin,target.getTile(),kind=="supply" || kind=="nest" || kind=="auction" || kind=="escort"), faction = ::World.FactionManager.getFaction(h.Owner);
    // Before the first stronghold there is no faction object for the player.
    if (kind=="escort") faction=::Stronghold.getPlayerFaction();
    if (t == null || (faction == null && kind!="escort")) return null;
    if (uid == null) uid = this.next("party");
    local p = ::World.spawnEntity("scripts/entity/world/party",t.Coords);
    if (p == null) return null;
    local group = { UID = uid, ID = p.getID(), Kind = kind, Name = label, Source = h.UID, Owner = h.Owner, Epoch = h.Epoch,
        Target = target.getID(), Destination = target.getID(), Contributors = [h.UID], Members = members, Start = this.D.Day,
        Ends = this.D.Day + 14, Hours = 0, State = "outbound", LastMove = this.D.Day, LastTile = this.worldTileKey(t),
        Battle = "", Cargo = "", Facility = "", PatrolRole = "", OriginSize = members.len(), Power = 0, Objective = "",
        Committed = false, Mission = "", Bonus = 0, Allies = [], Part = 0, StartPower = 0, Recall = false, Tier = 0, CrisisEpoch = 0, Intel = null, Chase = null, Limit = this.period(this.D.Day)[9] };
    try
    {
        local flags = p.getFlags();
        flags.set("PaleFlightSpawnInjected", true);
        flags.set("FH_RosterID", uid);
        flags.set("FH_Group", uid);
        flags.set("FH_Source",h.UID);
        p.setFaction(faction==null ? ::World.State.getPlayer().getFaction() : faction.getID());
        p.setName(label);
        p.setDescription(label + "，受命于" + h.Name + "。");
        p.setMovementSpeed(kind == "scout" ? 140 : kind == "patrol" ? 110 : 95);
        p.setAlwaysAttackPlayer(false);
        p.m.IsAttackableByAI = true;
        if (faction!=null && faction.m.Base!=null && faction.m.Base!="" && ::doesBrushExist(faction.m.Base)) p.getSprite("base").setBrush(faction.m.Base);
        local banner = faction==null?"":faction.getBannerSmall();
        if (banner != "" && ::doesBrushExist(banner)) p.getSprite("banner").setBrush(banner);
        this.writeTroops(group,p);
        if (p.getTroops().len() == 0) { p.die(); return null; }
        group.Power = p.getStrength();
        group.StartPower = group.Power;
        p.setOriginalStrength(group.Power);
        if (faction!=null) faction.addUnit(p);
        local c = p.getController();
        foreach (id in [::Const.World.AI.Behavior.ID.Flee,::Const.World.AI.Behavior.ID.Attack])
        {
            local b = c.getBehavior(id);
            if (b != null) b.setEnabled(false);
        }
        // Escort controllers receive a follow or local patrol order immediately after registration.
        if (kind!="escort" && !this.route(p,target.getTile(),group)) { p.die(); return null; }
        group.Ends=this.journeyLimit(group,kind=="supply" || kind=="nest"?0:14);
        this.D.Parties[uid] <- group;
        this.markCompany(group,p);
    }
    catch (e)
    {
        if (p.isAlive()) p.die();
        throw e;
    }
    return group;
};
F.endParty <- function( g )
{
    if (!(g.UID in this.D.Parties)) return;
    local p = this.entity(g.ID);
    if (p != null && (!p.isParty() || p.getFlags().get("FH_Group") != g.UID)) p = null;
    if (p != null && p.isInCombat()) { g.State = "closing"; return; }
    delete this.D.Parties[g.UID];
    if (p != null)
    {
        p.getFlags().remove("FH_Group");
        p.getFlags().remove("FH_Cargo");
        p.die();
    }
};
F.listCost <- function( members, h )
{
    local cost = {};
    foreach (u in members)
    {
        if (u.SourceHubUID != h.UID) continue;
        local key = u.Role == "hunter_champ" ? "hunter" : u.Role;
        local price = this.priceUnit(h,key,u.Mount,u.Champion,u.Bloodline,u.Boss);
        if (price == null) return null;
        this.chargeUnit(h,u,price);
        this.plus(cost,price.Cost);
    }
    return cost;
};
F.makeFoot <- function( h, n )
{
    local members = [];
    for (local i=0; i<n; ++i) members.push(this.unit(h,this.supplyRole[h.Kind]));
    return members;
};
F.shipment <- function( source, target, cargo, group, slot = null, price = 0 )
{
    local id = this.next("shipment"), items = [];
    foreach (key, amount in cargo)
    {
        if (amount <= 0) continue;
        local to = key;
        if (source.Kind == "north" && target.Kind == "holy")
            to = key == "Armory" ? "SanctifiedArmory" : key == "SkyAeriePool" ? "SanctumAerie" : key;
        items.push({ PoolID = key, To = to, Amount = amount, Receipt = "", Accepted = 0 });
    }
    local order = { ShipmentID = id, SourceHubUID = source.UID, SourceOwnerUID = source.Owner, SourceEpoch = source.Epoch,
        TargetHubUID = target.UID, TargetOwnerUID = target.Owner, TargetEpoch = target.Epoch,
        ReturnHubUID = source.UID, ReturnOwnerUID = source.Owner, ReturnEpoch = source.Epoch,
        State = "outbound", Items = items, Slot = slot == null ? "" : slot.UID, PartyUID = group.UID, Price = price,
        Payment = "procure." + group.UID, Start = this.D.Day, End = -1, CapturedCargoID = "" };
    this.D.Shipments[id] <- order;
    group.Cargo = id;
    this.entity(group.ID).getFlags().set("FH_Cargo",id);
    if (slot != null) slot.Shipment = id;
    return order;
};
F.validSide <- function( shipment, side )
{
    local h = this.getHub(shipment[side+"HubUID"]);
    return h != null && !h.Destroyed && h.Owner == shipment[side+"OwnerUID"] && h.Epoch == shipment[side+"Epoch"] && this.site(h) != null;
};
F.canReceive <- function( sh )
{
    if (!this.validSide(sh,"Target")) return false;
    local h = this.getHub(sh.TargetHubUID);
    if (h.Siege || h.Frozen || h.Kind == "holy" && !S.isCrusadersEnabled()) return false;
    foreach (it in sh.Items) if (!(it.To in h.Balance)) return false;
    if (sh.Price == 0 && sh.Slot == "" && h.Kind == "holy" && !this.operating(h,1)) return false;
    return true;
};
F.resolveShipment <- function( sh, outcome )
{
    if (sh.State != "outbound" && sh.State != "returning") return false;
    local source = this.getHub(sh.SourceHubUID), target = this.getHub(sh.TargetHubUID);
    local g = sh.PartyUID in this.D.Parties ? this.D.Parties[sh.PartyUID] : null;
    local slot = this.findChild(source,sh.Slot);
    if (outcome == "delivered" && sh.State != "outbound") return false;
    if (outcome == "delivered" && !this.canReceive(sh)) outcome = "returning";
    if (outcome == "returned" && sh.State != "returning") return false;
    if (outcome == "returning" || outcome == "returned")
    {
        if (!this.validSide(sh,"Source") || !this.validSide(sh,"Return") || slot != null && !slot.Active) outcome = "lost";
        else if (outcome == "returning")
        {
            if (sh.State == "returning") return false;
            local dest = slot == null ? this.site(source) : this.entity(slot.ID);
            if (dest != null && g != null && this.route(this.entity(g.ID),dest.getTile(),g))
            {
                sh.State = "returning";
                g.State = "returning";
                this.markCompany(g,this.entity(g.ID));
                g.Destination = dest.getID();
                g.Ends = this.journeyLimit(g);
                return true;
            }
            outcome = "lost";
        }
    }
    if (["delivered","returned","captured","lost"].find(outcome) == null) return false;
    local payment = 0;
    if (outcome == "captured")
    {
        sh.CapturedCargoID = this.next("captured");
        this.D.Captured[sh.CapturedCargoID] <- { Shipment = sh.ShipmentID, Outcome = "", Day = this.D.Day };
    }
    foreach (it in sh.Items)
    {
        if (it.Receipt != "") continue;
        if (outcome == "delivered")
        {
            if ("Foal" in sh && this.foalReceipt(sh,it)) continue;
            it.Accepted = this.credit(target,it.To,it.Amount,"Delivered",sh.Price == 0);
            if (sh.Price > 0) payment += it.Accepted * 150 / 4;
        }
        if (outcome == "returned")
        {
            if (slot == null) it.Accepted = this.credit(source,it.PoolID,it.Amount,"Refund",false);
            else
            {
                local cap = it.PoolID == "StrategicCrowns" ? 150 : it.PoolID == "Stockpile" ? 80 : 120;
                it.Accepted = ::Math.min(it.Amount,cap-slot.Pending[it.PoolID]);
                slot.Pending[it.PoolID] += it.Accepted;
            }
        }
        it.Receipt = outcome;
    }
    if (sh.Price > 0)
    {
        if (outcome == "captured") payment = sh.Price;
        if (payment > 0 && this.validSide(sh,"Target") && this.commit(target,sh.Payment,{ StrategicCrowns = payment },sh.ShipmentID) != null)
        {
            if (this.validSide(sh,"Source")) this.credit(source,"StrategicCrowns",payment,"Delivered",false);
            if (outcome == "delivered") target.Due.LocalSupply <- this.D.Day + 3;
        }
        else this.cancel(target,sh.Payment);
    }
    if (outcome == "captured" || outcome == "lost")
    {
        if (target != null && this.validSide(sh,"Target")) ++target.Intercepted;
    }
    if (outcome == "delivered" && !target.Siege) target.Intercepted = 0;
    if (slot != null && slot.Shipment == sh.ShipmentID) slot.Shipment = "";
    sh.State = outcome;
    sh.End = this.D.Day;
    if (outcome=="captured" && g!=null && "Captor" in g) this.seizePowder(sh,this.entity(g.Captor));
    if ("cargoResult" in this) this.cargoResult(sh);
    if (g != null) this.endParty(g);
    return true;
};
F.sendNest <- function( h, a )
{
    if (h.Frozen || !a.Active || a.Shipment != "" || h.Siege) return false;
    local spec = this.Facilities[h.Kind][a.Index], cargo = {};
    cargo[spec.Beast] <- ::Math.min(60,a.Pending[spec.Beast]);
    cargo.Stockpile <- ::Math.min(spec.Income.Stockpile * 5,a.Pending.Stockpile);
    cargo.StrategicCrowns <- ::Math.min(75,a.Pending.StrategicCrowns);
    local members = [];
    if (S.Mounts.Enemies.isEnemyMountsEnabled() && S.Flight.isEnabled() && this.operating(h,0) && this.operating(h,1) && this.operating(h,2)
        && this.D.Day >= 45)
    {
        foreach (id in ["dire_mount_wolf","spider","cave_bat","cave_bat"])
            members.push(this.unit(h,id == "cave_bat" ? "bat_rider" : "rider",id));
    }
    local id = this.next("nest"), price = this.listCost(members,h);
    if (members.len() == 0 || !this.quote(h,price))
    {
        members = this.makeFoot(h,4);
        price = this.listCost(members,h);
    }
    local prepaid = 0;
    if (!this.reserve(h,id,price))
    {
        if (cargo.Stockpile < price.Stockpile) return false;
        prepaid = price.Stockpile;
        cargo.Stockpile -= prepaid;
    }
    local g = this.newParty(h,this.entity(a.ID),this.site(h),"nest",spec.Name+"补给队",members);
    if (g == null) { this.cancel(h,id); return false; }
    if (prepaid == 0 && this.commit(h,id,null,g.UID) == null) { this.endParty(g); return false; }
    a.Pending.Stockpile -= prepaid;
    foreach (key,n in cargo) a.Pending[key] -= n;
    local sh = this.shipment(h,h,cargo,g,a);
    sh.EscortFromCargo <- prepaid;
    a.LastShip = this.D.Day;
    return true;
};
F.sendCargo <- function( source, target, cargo, name, price = 0, station = null )
{
    if (source.Frozen || target.Frozen || source.Siege || target.Siege || cargo.len()==0) return null;
    local dest=this.site(target);
    if (station==null && source.UID==target.UID) return null;
    if (station!=null)
    {
        // Only a quoted signet detachment can station its own load at a
        // friendly outpost. It returns through the normal refund ledger.
        if (source!=target || price!=0 || source.Kind!="north" || this.findChild(source,station.UID)!=station
            || !station.Active || !this.isCrisis("noble") || this.locked(station.UID)) return null;
        dest=this.entity(station.ID);
    }
    if (dest==null || !this.lampSupplyReady(source.ID) || !this.lampSupplyReady(dest.getID())) return null;
    local id = this.next("cargo"), pay = "procure." + id, guards = this.makeFoot(source,4);
    local costs = this.listCost(guards,source);
    foreach (key,n in cargo)
        if (!(key in source.Balance) || n <= 0 || price > 0 && source.Floor[key] != 60) return null;
    if (!this.reserve(source,id,cargo) || !this.reserve(source,id+".guards",costs))
    {
        this.cancel(source,id);
        return null;
    }
    if (price > 0 && !this.reserve(target,pay,{StrategicCrowns=price}))
    {
        this.cancel(source,id);
        this.cancel(source,id+".guards");
        return null;
    }
    local g = this.newParty(source,this.site(source),dest,"supply",name,guards,id);
    if (g == null)
    {
        this.cancel(source,id);
        this.cancel(source,id+".guards");
        this.cancel(target,pay);
        return null;
    }
    this.commit(source,id,cargo,id,"Loaded");
    this.commit(source,id+".guards",costs,id);
    return this.shipment(source,target,cargo,g,null,price);
};
F.procure <- function( h, ally, pool, points )
{
    if (this.D.Day <= 100 || this.D.Day < h.LastPurchase+10 || points < 1 || points > 6 || !this.allied(h,ally)) return false;
    local to = h.Kind == "holy" && pool == "Armory" ? "SanctifiedArmory" : pool;
    if (!(to in h.Balance) || !(pool in ally.Balance) || h.Floor[to] != 60) return false;
    local amount = ::Math.min(points,::Math.min((h.Cap[to]-h.Balance[to])/4,this.available(ally,pool)/4));
    if (amount < 1) return false;
    local cargo = {};
    cargo[pool] <- amount*4;
    if (this.sendCargo(ally,h,cargo,"盟军物资车队",amount*150) == null) return false;
    h.LastPurchase = this.D.Day;
    return true;
};
F.sendRepair <- function( h, a )
{
    if (a.Active || a.Job != null || a.Retry > this.D.Day || h.Siege || h.Destroyed) return false;
    local price = this.RepairPrice[h.Kind], id = this.next("repair");
    if (!this.quote(h,price,this.isFrontier(h.Kind))) price = { EmergencyRepairFund = 80 };
    if (!this.reserve(h,id,price,this.isFrontier(h.Kind))) return false;
    local members = this.makeFoot(h,4);
    if (h.Kind == "court") members[0].Role = "sapper";
    if (h.Kind == "south") members[0].Role = "engineer";
    local target = this.entity(a.ID);
    local g = this.newParty(h,this.site(h),target,"engineers",h.Name+"工兵队",members);
    if (g == null) { this.cancel(h,id); return false; }
    if (this.commit(h,id,null,g.UID) == null) { this.endParty(g); return false; }
    g.Facility = a.UID;
    g.Mission = id;
    a.Job = { ID = id, Hub = h.UID, Slot = a.Slot, Epoch = h.Epoch, Owner = h.Owner, Instance = a.ID, Damage = a.Damage,
        Party = g.UID, Due = 0, Start = this.D.Day, Price = clone price, Fixed = false };
    g.Paid <- clone price;
    h.LastRepair = this.D.Day;
    return true;
};
F.arriveRepair <- function( g, h )
{
    local a = this.findChild(h,g.Facility);
    if (a == null || a.Job == null || a.Job.ID != g.Mission || a.Job.Damage != a.Damage || a.Active
        || h.Owner != g.Owner || h.Epoch != g.Epoch) return false;
    if (a.Job.Due>0 || a.Job.Party!=g.UID) return false;
    a.Job.Due = this.D.Day + ::Math.rand(2,5);
    a.Job.Party = "";
    this.paintFacility(h,a,this.entity(a.ID));
    this.endParty(g);
    return true;
};
F.partyLost <- function( g, intercepted = true )
{
    if (!(g.UID in this.D.Parties)) return;
    this.winterLoss(g,intercepted?"combat":"lost");
    local h = this.getHub(g.Source);
    if (g.Cargo != "")
    {
        this.resolveShipment(this.D.Shipments[g.Cargo],intercepted ? "captured" : "lost");
        return;
    }
    if (g.Kind == "engineers")
    {
        local a = this.findChild(h,g.Facility);
        if (a != null && a.Job != null && a.Job.ID == g.Mission)
        {
            a.Job = null;
            a.Retry = this.D.Day + 5;
        }
    }
    if (g.Kind=="reconquest" && h!=null && h.Epoch==g.Epoch) this.retakeLost(h,g.UID);
    if ("lostFrontTask" in this) this.lostFrontTask(h,g,intercepted);
    if ("onGroupLost" in this) this.onGroupLost(g,intercepted);
    this.endParty(g);
};
F.recallOrders <- function( h )
{
    foreach (id, sh in clone this.D.Shipments)
        if ((sh.SourceHubUID == h.UID || sh.TargetHubUID == h.UID) && sh.State == "outbound") this.resolveShipment(sh,"returning");
    foreach (id, g in clone this.D.Parties)
        if (g.Source == h.UID && g.Epoch != h.Epoch && g.Cargo == "") this.partyLost(g,false);
};
F.rebindParties <- function()
{
    foreach (id,g in clone this.D.Parties)
    {
        local p = this.entity(g.ID);
        if (p == null || !p.isParty() || p.getFlags().get("FH_Group") != id)
        {
            // A recycled entity ID must never be used to repaint or retire its new owner.
            g.ID = 0;
            this.partyLost(g,false);
            continue;
        }
        this.writeTroops(g,p);
    }
};
F.updateOrders <- function()
{
    local hour = this.D.Day*24 + ::World.getTime().Hours;
    if (hour == this.D.LastHour) return;
    this.D.LastHour = hour;
    this.fieldSnapshot(hour);
    foreach (uid, g in clone this.D.Parties)
    {
        if (!(uid in this.D.Parties)) continue;
        local p = this.entity(g.ID), h = this.getHub(g.Source);
        if (p == null) { this.partyLost(g); continue; }
        if (p.isInCombat())
        {
            g.LastMove=this.D.Day;g.LastProgress <- hour;
            continue;
        }
        if (g.State == "closing") { this.endParty(g); continue; }
        if (h == null || h.Destroyed || g.Epoch != h.Epoch || p.getFlags().get("FH_Group") != uid)
        { this.partyLost(g,false); continue; }
        if (g.State=="escort") continue;
        if ("Native" in g) { this.nativeDay(g,h,p); continue; }
        local position=this.worldTileKey(p.getTile());
        if (position!=g.LastTile)
        {
            g.LastMove=this.D.Day;g.LastTile=position;g.LastProgress <- hour;
            if (!("Waypoint" in g)) g.Replans <- 0;
        }
        if (g.State=="outbound" && !this.checkRaid(h,g,true)) {this.goHome(g,p);continue;}
        if ("Post" in g && this.winterPost(g,h,p)) continue;
        local dest = this.entity(g.Destination);
        if ("SignetRun" in g && g.State=="outbound" && g.Cargo in this.D.Shipments
            && this.signetStation(h,g,p,this.D.Shipments[g.Cargo],dest)) continue;
        local waiting=g.State=="holding" || g.State=="stationed" || "Lamp" in g || g.State=="retinue";
        if (waiting) g.LastMove=this.D.Day;
        if (dest!=null && !waiting && p.getTile().getDistanceTo(dest.getTile())>1) this.recoverTrip(g,p,dest);
        if (g.Cargo != "")
        {
            local sh = this.D.Shipments[g.Cargo];
            if (sh.State == "outbound" && (!this.canReceive(sh) || dest == null || this.D.Day >= g.Ends || this.D.Day-g.LastMove>4))
            { this.resolveShipment(sh,"returning"); continue; }
        }
        if (dest == null || this.D.Day - g.LastMove > 4 || this.D.Day > g.Ends) { this.partyLost(g,false); continue; }
        local near = p.getTile().getDistanceTo(dest.getTile()) <= 1;
        if (g.Cargo != "" && near)
        {
            this.resolveShipment(this.D.Shipments[g.Cargo],g.State == "outbound" ? "delivered" : "returned");
            continue;
        }
        if (g.Kind == "engineers" && near)
        {
            if (!this.arriveRepair(g,h)) this.partyLost(g,false);
            continue;
        }
        if (!near && !waiting && g.Ends>this.D.Day+1 && this.fieldTactics(h,g,p,dest)) continue;
        if (g.Cargo == "" && g.Kind != "engineers" && "updateMilitary" in this) this.updateMilitary(h,g,p,dest,near);
    }
    this.Nearby.clear();
};
F.Hooks.Hour.push(@() F.updateOrders());
F.Hooks.Rebind.push(@() F.rebindParties());
S.Mod.hook("scripts/entity/world/party", function(q)
{
    q.onCombatLost = @(__original) function()
    {
        local id = this.getFlags().get("FH_Group");
        if (F.Enabled && typeof id == "string" && id in F.D.Parties)
        {
            local g = F.D.Parties[id];
            g.ID = 0;
            F.partyLost(g);
        }
        return __original();
    };
});

F.allied <- function( h, other )
{
    if (h == null || other == null || h.Frozen || other.Frozen || h.Destroyed || other.Destroyed) return false;
    local faction = ::World.FactionManager.getFaction(h.Owner);
    return h.Owner == other.Owner || faction != null && faction.isAlliedWith(other.Owner);
};
