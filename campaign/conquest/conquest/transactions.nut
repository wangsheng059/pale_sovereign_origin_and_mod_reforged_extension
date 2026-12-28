// The base mod owns settlement transfers. Extensions receive committed steps only.
local C = ::Conquest;
C.SiteAPIVersion <- 1;
C.Adapter <- {};
C.Battle <- null;
C.Window <- null;
C.Transfers <- {};
C.PendingEvent <- null;
C.bindAdapter <- function( _version, _adapter )
{
    if (_version != this.SiteAPIVersion || this.Adapter.len() != 0) return false;
    this.Adapter = _adapter;
    return true;
};

C.ownerID <- function( _s )
{
    local o = _s.getOwner();
    return o == null || ::MSU.isNull(o) ? _s.getFaction() : o.getID();
};

C.canTarget <- function( _s )
{
    if (_s == null || ::MSU.isNull(_s) || !_s.isAlive() || !_s.isActive() || _s.getFlags().get("IsPlayerBase") == true)
        return false;
    local owner = _s.getOwner();
    return (owner == null || ::MSU.isNull(owner) || owner.getType() != ::Const.FactionType.Player)
        && (!("canTarget" in this.Adapter) || this.Adapter.canTarget(_s));
};

C.describeSite <- function( _s )
{
    if (_s == null || ::MSU.isNull(_s)) return { Reason = "missing" };
    local f = _s.getFlags();
    if (f.get("IsPlayerBase") == true)
    {
        if ("Stronghold" in ::getroottable() && "describeSite" in ::Stronghold) return ::Stronghold.describeSite(_s);
        return { Reason = "player_base" };
    }
    if ("describeLocation" in this.Adapter)
    {
        local site = this.Adapter.describeLocation(_s);
        if (site != null) return site;
    }
    if (!::isKindOf(_s, "settlement")) return { Reason = "not_settlement" };
    local owner = this.ownerID(_s);
    return { SiteKind = f.has("FH_Kind") ? f.get("FH_Kind") : "settlement",
        SiteUID = f.has("FH_UID") ? f.get("FH_UID") : "s." + _s.getID(),
        OwnerUID = owner, OriginalFactionUID = f.has("FH_Original") ? f.get("FH_Original") : owner,
        OwnershipEpoch = f.getAsInt("FH_Epoch"), Capabilities = { Conquest = this.canTarget(_s), Manage = this.isOwnedByPlayer(_s) } };
};

C.clearSession <- function()
{
    this.Transfers.clear();
    this.Battle = null;
    this.Window = null;
    this.Target = null;
    this.PendingEvent = null;
};

C.openSite <- function( _town, _defer = false )
{
    if (this.Window != null || this.Battle != null || this.PendingEvent != null || !this.canTarget(_town)) return false;
    local d = this.describeSite(_town);
    if (!("Capabilities" in d) || !d.Capabilities.Conquest) return false;
    this.Window = { Site = ::WeakTableRef(_town), Owner = d.OwnerUID, Epoch = d.OwnershipEpoch, Event = this.getEventFor(_town) };
    this.Target = this.Window.Site;
    if (_defer) this.PendingEvent = this.Window.Event;
    else return this.dispatchSite();
    return true;
};

C.dispatchSite <- function()
{
    local w = this.Window;
    this.PendingEvent = null;
    this.Window = null;
    this.Target = null;
    if (w == null || w.Site.isNull()) return false;
    local s = w.Site.get();
    if (!this.canTarget(s) || this.ownerID(s) != w.Owner || s.getFlags().getAsInt("FH_Epoch") != w.Epoch || this.getEventFor(s) != w.Event)
        return false;
    this.Target = w.Site;
    return ::World.Events.fire(w.Event, false);
};

C.makeRequest <- function( _town, _combatID )
{
    if (!this.canTarget(_town)) return null;
    local d = this.describeSite(_town);
    if (!("SiteUID" in d)) return null;
    local defense = _combatID == "ConquestSiege";
    local n = ::World.Statistics.getFlags().getAsInt("ConquestBattleNo") + 1;
    return { BattleUID = d.SiteUID + ":" + d.OwnershipEpoch + ":" + n, Serial = n, CombatID = _combatID,
        Target = ::WeakTableRef(_town), TargetHubUID = d.SiteUID, ExpectedEpoch = d.OwnershipEpoch, OwnerUID = d.OwnerUID,
        AttackerUID = defense ? _town.getFlags().getAsInt("ConquestSiegeFaction") : ::Const.Faction.Player,
        RosterID = d.SiteUID + "." + d.OwnershipEpoch, Defense = defense, State = "preview" };
};

C.matchesRequest <- function( _r )
{
    if (_r == null || _r.Target == null || _r.Target.isNull()) return false;
    local s = _r.Target.get();
    if (!this.canTarget(s)) return false;
    local d = this.describeSite(s);
    return "SiteUID" in d && d.SiteUID == _r.TargetHubUID && d.OwnerUID == _r.OwnerUID && d.OwnershipEpoch == _r.ExpectedEpoch
        && this.isOwnedByPlayer(s) == _r.Defense && (!_r.Defense || (this.isBesieged(s) && this.getSiegeFaction(s) != null
            && s.getFlags().getAsInt("ConquestSiegeFaction") == _r.AttackerUID));
};

C.prepareBattle <- function( _r )
{
    if (this.Battle != null || !this.matchesRequest(_r) || _r.State != "preview") return false;
    local s = _r.Target.get();
    if (::World.State.m.CombatProperties != null || s.getTile().getDistanceTo(::World.State.getPlayer().getTile()) > 1
        || ::World.Statistics.getFlags().getAsInt("ConquestBattleNo") >= _r.Serial) return false;
    if ("preflight" in this.Adapter && !this.Adapter.preflight(s, _r)) return false;
    this.Battle = _r;
    _r.State = "prepared";
    return true;
};

C.launchBattle <- function( _event )
{
    local r = _event.m.Request;
    if (!this.prepareBattle(r)) return false;
    local town = r.Target.get(), started = false;
    try
    {
        _event.registerToShowAfterCombat(r.Defense ? "Won" : "Victory", r.Defense ? "Lost" : "Defeat");
        local ok = r.Defense ? this.startSiegeBattle(town) : this.startAssault(town);
        started = typeof ok != "bool" || ok;
    }
    catch (e) { ::logError("[Conquest] start " + r.BattleUID + ": " + e); }
    if (!started)
    {
        this.Battle = null;
        r.State = "cancelled";
        _event.registerToShowAfterCombat(null, null);
        if ("cancelBattle" in this.Adapter) this.Adapter.cancelBattle(r);
        return false;
    }
    ::World.Statistics.getFlags().set("ConquestBattleNo", r.Serial);
    r.State = "active";
    if (!r.Defense) this.onAssaultStarted(town);
    return true;
};

C.finishBattle <- function( _result )
{
    local r = this.Battle;
    if (r == null || r.State != "active" || r.BattleUID != _result.BattleUID) return null;
    local valid = this.matchesRequest(r);
    r.State = "closed";
    this.Battle = null;
    local receipt = { BattleUID = r.BattleUID, CombatID = r.CombatID, TargetHubUID = r.TargetHubUID,
        Outcome = _result.Outcome, Valid = valid, Captured = false };
    foreach (k in ["Entered", "Dead", "Retreated", "Downgraded", "Absent"])
        receipt[k] <- k in _result ? _result[k] : [];
    if ("finishBattle" in this.Adapter) this.Adapter.finishBattle(r, receipt);
    if (!receipt.Valid || receipt.Outcome == "retreat" || receipt.Outcome == "partial") return receipt;
    local s = r.Target.get();
    if (r.Defense)
    {
        if (_result.Outcome == "victory") this.onSiegeRepelled(s, true);
        else this.onSiegeLost(s);
    }
    else if (_result.Outcome == "victory")
    {
        this.capture(s);
        receipt.Captured = this.isOwnedByPlayer(s) && s.getFlags().getAsInt("FH_Epoch") == r.ExpectedEpoch + 1;
    }
    return receipt;
};

C.resolveEvent <- function( _event, _won )
{
    local r = _event.m.Request;
    if (r == null) return null;
    if ("Receipt" in r) return r.Receipt;
    local outcome = _won ? "victory" : ("Retreat" in r && r.Retreat ? "retreat" : "defeat");
    r.Receipt <- this.finishBattle({ BattleUID = r.BattleUID, Outcome = outcome });
    return r.Receipt;
};

// Save the cursor before any notifications. A retry resumes the same transaction.
C.afterOwnerChanged <- function( _s )
{
    local f = _s.getFlags();
    if (!f.has("FH_TransferStep")) return true;
    local tx = { TxID = f.get("FH_TransferID"), OldOwnerUID = f.get("FH_PreviousOwner"), NewOwnerUID = f.get("FH_Owner"),
        SiteUID = this.describeSite(_s).SiteUID, OwnershipEpoch = f.getAsInt("FH_Epoch"), Cause = f.get("FH_Cause") };
    local steps = ["contracts", "governance", "orders", "diplomacy", "shop", "refresh"];
    for (local i = f.getAsInt("FH_TransferStep"); i < steps.len(); ++i)
    {
        local step = steps[i];
        try
        {
            if (step == "contracts" && tx.Cause != "external")
            {
                local old = ::World.FactionManager.getFaction(tx.OldOwnerUID);
                if (old != null && old.getType() != ::Const.FactionType.Settlement)
                    foreach (c in clone old.getContracts())
                        if (c.getHome() != null && c.getHome().getID() == _s.getID() && !c.isActive())
                            ::World.Contracts.removeContract(c);
            }
            if (step == "diplomacy" && tx.Cause != "external") _s.updatePlayerRelation();
            if ("ownerChanged" in this.Adapter) this.Adapter.ownerChanged(_s, tx, step);
            if (step == "shop" && tx.Cause != "external" && f.get("FH_Refresh") != tx.TxID)
            {
                _s.resetShop();
                _s.updateShop(true);
                f.set("FH_Refresh", tx.TxID);
            }
            f.set("FH_TransferStep", i + 1);
        }
        catch (e)
        {
            ::logError("[Conquest] pending " + tx.TxID + "/" + step + ": " + e);
            return false;
        }
    }
    f.remove("FH_TransferStep");
    return true;
};

C.commitOwner <- function( _s, _old, _new, _txID, _cause )
{
    local f = _s.getFlags(), epoch = f.getAsInt("FH_Epoch") + 1;
    if (!f.has("FH_Original")) f.set("FH_Original", _old);
    f.set("FH_PreviousOwner", _old);
    f.set("FH_Owner", _new);
    f.set("FH_Epoch", epoch);
    f.remove("ConquestTrade");
    f.remove("ConquestTradeDue");
    f.set("FH_Cause", _cause);
    f.set("FH_TransferID", _txID);
    f.set("FH_TransferStep", 0);
    this.afterOwnerChanged(_s);
    return { Status = "committed", TxID = _txID, OwnershipEpoch = epoch };
};

C.observeOwner <- function( _s, _previous )
{
    if (_s.getID() in this.Transfers || _s.getFlags().get("IsPlayerBase") == true) return;
    local f = _s.getFlags(), owner = this.ownerID(_s);
    if (owner == _previous) return;
    local old = f.has("FH_Owner") ? f.get("FH_Owner") : _previous;
    if (old == owner || !this.afterOwnerChanged(_s)) return;
    this.commitOwner(_s, old, owner, "external." + _s.getID() + "." + (f.getAsInt("FH_Epoch") + 1), "external");
};

C.transferSite <- function( _s, _newOwner, _tx )
{
    local rejected = { Status = "rejected", TxID = _tx.TxID, OwnershipEpoch = _tx.ExpectedEpoch };
    if (_newOwner == null || !this.canTarget(_s) || _s.getID() in this.Transfers) return rejected;
    local d = this.describeSite(_s), f = _s.getFlags(), id = _s.getID();
    if (!("SiteUID" in d) || d.SiteUID != _tx.SiteUID || _newOwner.getID() != _tx.NewOwnerUID) return rejected;
    if (f.get("FH_TransferID") == _tx.TxID || d.OwnerUID == _tx.NewOwnerUID)
        return { Status = "unchanged", TxID = _tx.TxID, OwnershipEpoch = d.OwnershipEpoch };
    if (d.OwnerUID != _tx.OldOwnerUID || d.OwnershipEpoch != _tx.ExpectedEpoch || !this.afterOwnerChanged(_s)) return rejected;
    local snapshot = { Factions = clone _s.m.Factions, Main = _s.getFaction(), Owner = _s.getOwner(), Members = [], Locations = [] };
    local ids = clone snapshot.Factions;
    if (ids.find(_newOwner.getID()) == null) ids.push(_newOwner.getID());
    foreach (fid in ids)
    {
        local faction = ::World.FactionManager.getFaction(fid);
        if (faction != null) snapshot.Members.push({ Faction = faction, Settlements = clone faction.m.Settlements, Allies = clone faction.m.Allies });
    }
    foreach (a in _s.getAttachedLocations()) snapshot.Locations.push([a, a.getFaction()]);
    this.Transfers[id] <- _tx.TxID;
    try
    {
        this.applyTransfer(_s, _newOwner);
        if (this.ownerID(_s) != _newOwner.getID()) throw "owner mismatch";
    }
    catch (e)
    {
        foreach (row in snapshot.Members)
        {
            row.Faction.m.Settlements = row.Settlements;
            row.Faction.m.Allies = row.Allies;
        }
        _s.m.Factions = snapshot.Factions;
        _s.setFaction(snapshot.Main);
        _s.m.Owner = snapshot.Owner;
        foreach (row in snapshot.Locations) row[0].setFaction(row[1]);
        delete this.Transfers[id];
        ::logError("[Conquest] rollback " + _tx.TxID + ": " + e);
        return rejected;
    }
    local receipt;
    try { receipt = this.commitOwner(_s, d.OwnerUID, _newOwner.getID(), _tx.TxID, _tx.Cause); }
    catch (e) { delete this.Transfers[id]; throw e; }
    delete this.Transfers[id];
    return receipt;
};

C.transfer <- function( _s, _newOwner )
{
    if (_s == null || _newOwner == null || !this.canTarget(_s)) return null;
    local d = this.describeSite(_s);
    if (!("SiteUID" in d)) return null;
    local cause = ::isKindOf(_newOwner, "conquest_realm_faction") ? "capture" : "loss";
    local tx = { TxID = d.SiteUID + "." + (d.OwnershipEpoch + 1) + "." + _newOwner.getID(), SiteUID = d.SiteUID,
        OldOwnerUID = d.OwnerUID, ExpectedEpoch = d.OwnershipEpoch, NewOwnerUID = _newOwner.getID(), Cause = cause };
    local result = this.transferSite(_s, _newOwner, tx);
    return result.Status == "committed" ? _s.getFactionOfType(::Const.FactionType.Settlement) : null;
};
