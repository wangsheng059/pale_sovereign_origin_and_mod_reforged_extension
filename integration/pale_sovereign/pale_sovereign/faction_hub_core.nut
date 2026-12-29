local S = ::PaleSovereign, F = S.FH, C = ::Conquest;
F.Switches <- ["NobleCitadels", "SouthernCities", "GoblinEcology", "GoblinPaleDiplomacy", "CrusaderLink", "CrisisLink", "DavkulLink", "BarbarianHub", "BarbarianCrisis", "OrcHub", "UndeadHub"];
F.Version <- 1;
F.D <- null;
F.Loading <- false;
F.IsPreSim <- false;
F.Creating <- false;
F.Active <- null;
F.SpawnCtx <- null;
F.HubChildren <- {};
F.HubLocationAdapter <- {};
F.HubAdapter <- {};
F.LiveHour <- -1;
F.Hooks <- { Day = [], Hour = [], Update = [], Rebind = [], Ownership = [], Damage = [], Init = [] };
F.reset <- function()
{
    if ("resetFieldStats" in this) this.resetFieldStats();
    ::NorthMod.Circle=null;
    ::NorthMod.Fixes.DuelBro=null;
    ::NorthMod.Fixes.DuelPending=false;
    ::NorthMod.Fixes.RetirePending=false;
    ::NorthMod.Fixes.PendingStoneHeroesReward=false;
    this.Enabled = false;
    this.IsPreSim = false;
    this.Loading = false;
    this.Active = null;
    this.SpawnCtx = null;
    this.LastNearby = -1;
    this.D = null;
    this.HubChildren.clear();
    this.LiveHour=-1;
    if ("Physical" in this) { this.Physical.clear();this.PendingPrizes.clear();this.NextPrizeCheck=0.0; }
    if ("StockAssets" in this) { this.StockAssets.clear(); this.ShopCtx=null; }
    if ("clearUI" in this) this.clearUI();
};
F.blank <- function( locked, day )
{
    return { Schema = this.Version, Locked = locked, Day = day, Serial = 0, Hubs = {}, Order = [], Receipts = {}, Rewards = {},
        Shipments = {}, Captured = {}, Parties = {}, Plans = {}, Shops = {}, Degraded = [], Intel = [], Events = {}, News = [],
        Contracts = {}, ActiveContracts = {}, Aftermath = [], Retinue = {}, Crises = {}, Alliances = {}, Rifts = {}, Cases = {},
        Locks = {}, Encounter = null, Contacts = {}, Filed = {}, Requests = [], MissionLog = [], ContractID = "", QuestTargets = {}, Court = {}, Patrols = {}, LastDay = day, LastHour = -1, Stages = [false,false,false], History = {}, Tourney = {} };
};
F.next <- function( key )
{
    return key + "." + (++this.D.Serial);
};
F.normalize <- function( raw, pale )
{
    local locked = clone raw;
    foreach (key in ["BarbarianHub","BarbarianCrisis","OrcHub","UndeadHub","ElementalPhys"])
        if (!(key in locked)) locked[key] <- false;
    locked.BarbarianCrisis = locked.BarbarianHub && locked.CrisisLink && locked.BarbarianCrisis;
    locked.GoblinPaleDiplomacy = pale && raw.GoblinEcology && raw.GoblinPaleDiplomacy;
    return locked;
};
F.unlock <- function()
{
    local raw = {};
    foreach (key in this.Switches)
        raw[key] <- S.MSU.ModSettings.getSetting("FactionRework_" + key).getValue() == true;
    raw.ElementalPhys <- ::Elemental.Mod.ModSettings.getSetting("ElementalPhys_Enabled").getValue();
    local locked = this.normalize(raw, S.isActive());
    this.D = this.blank(locked, ::World.getTime().Days);
    this.syncBalance();
    ::World.Flags.set("FH.Schema", this.Version);
    this.Enabled = true;
    foreach (key, value in locked)
    {
        ::World.Flags.set("FH.Locked." + key, value);
        if (value) this.Enabled = true;
    }
};
F.on <- function( key )
{
    return this.Enabled && this.D != null && this.D.Locked[key];
};
F.entity <- function( id )
{
    if (id == null || typeof id != "integer" || id <= 0) return null;
    local obj = ::World.getEntityByID(id);
    return obj == null || ::MSU.isNull(obj) || !obj.isAlive() ? null : obj;
};
F.getHub <- function( uid )
{
    return this.D != null && typeof uid == "string" && uid in this.D.Hubs ? this.D.Hubs[uid] : null;
};
F.site <- function( h )
{
    if (h == null || h.Destroyed) return null;
    local s = this.entity(h.ID);
    return s != null && s.getFlags().get("FH_UID") == h.UID ? s : null;
};
F.of <- function( s )
{
    if (!this.Enabled || s == null || ::MSU.isNull(s)) return null;
    local h = this.getHub(s.getFlags().get("FH_UID"));
    return h != null && h.ID == s.getID() && !h.Destroyed ? h : null;
};
F.hubs <- function( kind = null )
{
    local list = [];
    if (this.Enabled)
        foreach (uid in this.D.Order)
        {
            local h = this.getHub(uid);
            if (h != null && !h.Destroyed && (kind == null || h.Kind == kind)) list.push(h);
        }
    return list;
};
F.isFrontier <- @(kind) kind == "barbarian" || kind == "undead" || F.isTribe(kind);
F.isTribe <- @(kind) kind == "orc_bloodfang" || kind == "orc_mirefang" || kind == "orc_skullsplitter";
F.isLocation <- @(h) h.Kind == "court" || h.Kind == "holy" || F.isFrontier(h.Kind);
F.describeLocation <- function( s )
{
    local flags = s.getFlags();
    local child = flags.get("FH_ManagedFacility") == true;
    local h = child ? this.getHub(flags.get("FH_Parent")) : this.of(s);
    if (h == null || !child && !this.isLocation(h)) return null;
    return { SiteKind = child ? "facility" : h.Kind, SiteUID = child ? flags.get("FH_FacilityUID") : h.UID,
        OwnerUID = h.Owner, OriginalFactionUID = h.Original, OwnershipEpoch = h.Epoch,
        Capabilities = { Conquest = false, Manage = h.Frozen, Raid = child && !h.Frozen } };
};
F.HubAdapter.describeSite <- @(s) C.describeSite(s);
F.HubLocationAdapter.transfer <- function( h, tx )
{
    local s = F.site(h);
    if (s == null || !F.isLocation(h) || tx.SiteUID != h.UID || tx.OldOwnerUID != h.Owner || tx.ExpectedEpoch != h.Epoch)
        return { Status = "rejected" };
    if (h.Owner == tx.NewOwnerUID || s.getFlags().get("FH_TransferID") == tx.TxID)
        return { Status = "unchanged", OwnershipEpoch = h.Epoch };
    local old = s.getFaction();
    s.setFaction(tx.NewOwnerUID);
    if (s.getFaction() != tx.NewOwnerUID) { s.setFaction(old); return { Status = "rejected" }; }
    tx.OwnershipEpoch <- h.Epoch + 1;
    s.getFlags().set("FH_TransferID", tx.TxID);
    s.getFlags().set("FH_Epoch", tx.OwnershipEpoch);
    s.getFlags().set("FH_Owner", tx.NewOwnerUID);
    F.changeOwner(h, tx);
    foreach (fn in F.Hooks.Ownership) fn(h, tx);
    return { Status = "committed", OwnershipEpoch = h.Epoch };
};
F.ownerChanged <- function( town, tx, step )
{
    local h = this.of(town);
    if (step!="orders") return;
    this.invalidateRoads();
    if(h==null)
    {
        local id="t"+town.getID();
        if("TownDefenses" in this.D && id in this.D.TownDefenses) delete this.D.TownDefenses[id];
        foreach(key in ["FH_Defense_north","FH_Defense_south"]) town.getFlags().remove(key);
        return;
    }
    this.changeOwner(h, tx);
    foreach (fn in this.Hooks.Ownership) fn(h, tx);
};
F.citadelName <- function( label )
{
    local name=::strip(label), house="家族", keep="主堡";
    if (name.len()>=keep.len() && name.slice(name.len()-keep.len())==keep)
        name=::strip(name.slice(0,name.len()-keep.len()));
    if (name.find(house)==0) name=::strip(name.slice(house.len()));
    if (name.len()>=house.len() && name.slice(name.len()-house.len())==house)
        name=::strip(name.slice(0,name.len()-house.len()));
    return name+house+keep;
};
F.addHub <- function( kind, uid, s, owner, temporary = false )
{
    if (this.getHub(uid) != null || s == null || s.getFlags().get("IsPlayerBase") == true) return null;
    local f = s.getFlags();
    local h = { Kind = kind, UID = uid, ID = s.getID(), Original = owner, Owner = owner, Epoch = 0, Name = s.getName(),
        Frozen = false, Destroyed = false, Children = [], SavedCapacity = 0, Added = 0, Roster = [], LastBattle = -100,
        LastElite = -20, LastChampion = -20, LastRepair = -20, LastDay = this.D.Day, State = "ready", StateUntil = 0,
        Due = {}, Scouting = {}, Route = "hostile", Prepared = false, Siege = false, Replacements = {}, Order = this.D.Order.len() };
    if (!this.isLocation(h)) h.SavedCapacity = s.m.AttachedLocationsMax;
    if (kind == "north")
    {
        local name = ::World.FactionManager.getFaction(owner).getName();
        h.Name = this.citadelName(name);
    }
    if (kind == "court") h.Name = "地精王庭";
    f.set("FH_UID", uid);
    f.set("FH_Kind", kind);
    f.set("FH_Original", owner);
    f.set("FH_Owner", owner);
    f.set("FH_Epoch", 0);
    this.initAccounts(h);
    this.D.Hubs[uid] <- h;
    this.D.Order.push(uid);
    this.HubChildren[uid] <- h.Children;
    if (temporary) h.Transient <- true;
    else this.installFacilities(h, s);
    this.bindSite(h, s);
    return h;
};
F.bindSite <- function( h, s )
{
    this.HubChildren[h.UID] <- h.Children;
    if (!this.isLocation(h)) s.m.AttachedLocationsMax = h.SavedCapacity + h.Added;
    if (h.Kind == "north" || h.Kind == "court")
    {
        s.m.Name = h.Name;
        local label = s.getLabel("name");
        if (label != null) label.Text = s.getName();
    }
    if (h.Kind == "court")
    {
        s.m.OnEnter = null;
        s.m.OnDestroyed = "event.fr_goblin_court_fallen";
        s.m.IsAttackable = h.Route == "hostile";
        s.m.OnEnterCallback = null;
        if ("bindCourt" in this) this.bindCourt(h, s);
    }
    if (this.isFrontier(h.Kind)) this.bindFrontier(h,s);
    this.markCapital(h,s);
    foreach (slot in h.Children)
    {
        local loc = this.entity(slot.ID);
        if (loc != null) this.paintFacility(h, slot, loc);
    }
};
F.selectCapital <- function( faction )
{
    local chosen = null, score = -1;
    foreach (s in faction.getSettlements())
    {
        if (s == null || !s.isAlive() || s.getFlags().get("IsPlayerBase") == true || !::isKindOf(s, "settlement")
            || C.ownerID(s) != faction.getID() || s.getFlags().has("FH_UID")) continue;
        local rank = (s.isMilitary() ? 100 : 0) + s.getSize();
        if (rank > score || rank == score && s.getID() < chosen.getID()) { chosen = s; score = rank; }
    }
    return chosen;
};
F.startMap <- function()
{
    if (this.D != null) return;
    this.unlock();
    if (!this.Enabled) return;
    this.IsPreSim = true;
    if (this.on("NobleCitadels"))
        foreach (house in ::World.FactionManager.getFactionsOfType(::Const.FactionType.NobleHouse))
        {
            local town = this.selectCapital(house);
            if (town != null) this.addHub("north", "north." + house.getID(), town, house.getID());
            else this.degraded("north." + house.getID(), "no_settlement");
        }
    if (this.on("SouthernCities"))
        foreach (town in ::World.EntityManager.getSettlements())
            if (town.isAlive() && ::isKindOf(town, "city_state") && town.getFlags().get("IsPlayerBase") != true)
                this.addHub("south", "south." + town.getID(), town, C.ownerID(town));
    this.D.Stages[0] = true;
    ::World.Flags.set("FH.InitStage1Done", true);
};
F.finishMap <- function()
{
    this.IsPreSim = false;
    if (!this.Enabled || this.D.Stages[1]) return;
    if (this.on("GoblinEcology"))
    {
        foreach (loc in ::World.EntityManager.getLocations())
            if (loc != null && loc.isAlive() && ::isKindOf(loc, "unique_goblin_city_location"))
            {
                this.addHub("court", "court", loc, loc.getFaction());
                break;
            }
        if (this.getHub("court") == null) this.degraded("court", "missing_court");
    }
    this.D.Day = ::World.getTime().Days;
    this.D.LastDay = this.D.Day;
    this.setupFrontiers();
    this.D.Stages[1] = true;
    ::World.Flags.set("FH.InitStage1BDone", true);
    foreach (h in this.hubs()) foreach (fn in this.Hooks.Init) fn(h);
    this.ensureHoly();
    this.populateTribeCamps();
};
F.ensureHoly <- function()
{
    if (!this.on("CrusaderLink") || this.Loading || this.IsPreSim || !this.D.Stages[1] || this.D.Stages[2] || !S.isCrusadersEnabled()) return;
    local hq = S.findCrusaderHQ();
    if (hq == null || ::MSU.isNull(hq) || !hq.isAlive()) return;
    local hub = this.addHub("holy", "holy", hq, hq.getFaction());
    if (hub == null) return;
    this.D.Stages[2] = true;
    ::World.Flags.set("FH.InitStage2Done", true);
    foreach (fn in this.Hooks.Init) fn(hub);
};
F.rebind <- function()
{
    this.invalidateRoads();
    this.LiveHour=-1;
    this.HubChildren.clear();
    foreach (h in this.hubs())
    {
        local s = this.site(h);
        if (s == null) continue;
        this.bindSite(h, s);
        if (!this.isLocation(h))
        {
            if (C.ownerID(s) != h.Owner) C.observeOwner(s, h.Owner);
            if (s.getFlags().has("FH_TransferStep")) C.afterOwnerChanged(s);
        }
    }
    foreach (fn in this.Hooks.Rebind) fn();
    this.ensureHoly();
};
F.tick <- function()
{
    if (!this.Enabled || this.Loading || this.IsPreSim || !this.D.Stages[1]) return;
    local day = ::World.getTime().Days;
    while (this.D.LastDay < day)
    {
        local started=::Time.getRealTimeF();
        this.D.Day = this.D.LastDay + 1;
        foreach (h in this.hubs())
        {
            if (h.LastDay >= this.D.Day) continue;
            local s = this.site(h);
            if (s == null) continue;
            if (!this.isLocation(h) && C.ownerID(s) != h.Owner) C.observeOwner(s, h.Owner);
            h.Siege = !this.isLocation(h) && (C.isBesieged(s) || s.hasSituation("situation.besieged"));
            if (h.Kind != "holy" || S.isCrusadersEnabled())
            {
                this.facilityDay(h);
                foreach (fn in this.Hooks.Day) fn(h, this.D.Day);
            }
            h.LastDay = this.D.Day;
            if (!this.reconcile(h)) throw "FH ledger mismatch at " + h.UID;
        }
        this.regionDay(this.D.Day);
        if (this.D.Day%10==0) this.archiveOrders(this.D.Day);
        this.D.LastDay = this.D.Day;
        this.measureDay(this.D.Day,started);
    }
    local hour=this.D.Day*24+::World.getTime().Hours;
    if (this.LiveHour!=hour)
    {
        foreach (fn in this.Hooks.Hour) fn();
        this.LiveHour=hour;
    }
    foreach (fn in this.Hooks.Update) fn();
};
F.save <- function( stream )
{
    if (this.D==null || !this.Enabled) return;
    this.syncGoods();
    // World.Flags has a U16 entry count. A roster already needs more than 65,535
    // flag entries on day one. Write the typed tree directly to the campaign stream.
    ::MSU.Serialization.serialize(this.D,stream);
};
F.load <- function( stream )
{
    local state=::MSU.Serialization.deserialize(stream);
    if (state==null || state.Schema!=this.Version) throw "Invalid faction campaign stream";
    this.D=state;
    this.syncBalance();
    this.Enabled=true;
    return true;
};
S.Mod.hook("scripts/factions/faction_manager", function(q)
{
    q.runSimulation = @(__original) function()
    {
        if (!F.Creating || F.D != null || ::World.State.getPlayer() == null) return __original();
        F.startMap();
        local result;
        try { result = __original(); }
        catch (e) { F.IsPreSim = false; throw e; }
        F.finishMap();
        return result;
    };
});
S.Mod.hook("scripts/states/world_state", function(q)
{
    q.startNewCampaign = @(__original) function()
    {
        F.reset();
        F.Creating = true;
        local result;
        try { result = __original(); }
        catch (e) { F.Creating = false; throw e; }
        F.Creating = false;
        F.ensureHoly();
        return result;
    };
    q.onSerialize = @(__original) function( _out )
    {
        ::World.Flags.set("FH.CampaignData",F.Enabled && F.D!=null);
        local value = __original(_out);
        if (F.Enabled && F.D!=null)
        {
            F.save(_out);
            F.writePhysical(_out);
        }
        return value;
    };
    q.onDeserialize = @(__original) function( _in )
    {
        F.reset();
        F.Loading = true;
        local result;
        try { result = __original(_in); }
        catch (e) { F.Loading = false; throw e; }
        F.Loading = false;
        if (::World.Flags.get("FH.CampaignData")==true && F.load(_in))
        {
            F.readPhysical(_in);
            ::NorthMod.endFoot();
            F.rebind();
        }
        return result;
    };
    q.onUpdate = @(__original) function()
    {
        local result = __original();
        if (F.Enabled && !F.Creating && this.getPlayer() != null && !::MSU.isNull(this.getPlayer())) F.tick();
        return result;
    };
});
