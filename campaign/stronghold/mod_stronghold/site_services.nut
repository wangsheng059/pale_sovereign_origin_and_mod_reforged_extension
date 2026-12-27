// These services are available before the optional origin and faction adapters load.
local H = ::Stronghold;
H.SiteAPIVersion <- 1;
H.Adapter <- {};
H.bindAdapter <- function( _version, _adapter )
{
    if (_version != this.SiteAPIVersion || this.Adapter.len() != 0) return false;
    this.Adapter = _adapter;
    return true;
};

H.withoutBases <- function( _manager, _fn, _args )
{
    local previous = _manager.getSettlements;
    _manager.getSettlements = function()
    {
        return previous.call(_manager).filter(@(_i, _s) _s.getFlags().get("IsPlayerBase") != true);
    };
    local ret;
    try { ret = _fn.pacall(_args); }
    catch (e)
    {
        _manager.getSettlements = previous;
        throw e;
    }
    _manager.getSettlements = previous;
    return ret;
};

H.describeSite <- function( _s )
{
    if (_s == null || ::MSU.isNull(_s)) return { Reason = "missing" };
    local f = _s.getFlags();
    if (f.get("IsPlayerBase") != true)
    {
        if ("Conquest" in ::getroottable() && "describeSite" in ::Conquest) return ::Conquest.describeSite(_s);
        return { Reason = "not_base" };
    }
    local main = f.get("IsMainBase") == true, owner = _s.getFaction();
    local pale = main && "isCastle" in this.Adapter && this.Adapter.isCastle(_s);
    return { SiteKind = !main ? "hamlet" : (pale ? "pale_castle" : "stronghold"), SiteUID = "b." + _s.getID(),
        OriginalFactionUID = owner, OwnerUID = owner, OwnershipEpoch = f.getAsInt("StrongholdEpoch"),
        Capabilities = { Conquest = false, Warehouse = main, Garrison = main, Manage = true, Support = main } };
};

H.listBases <- function( _main = null, _settlements = null )
{
    local ret = [];
    foreach (s in (_settlements == null ? ::World.EntityManager.getSettlements() : _settlements))
    {
        if (s == null || ::MSU.isNull(s) || !s.isAlive() || s.getFlags().get("IsPlayerBase") != true) continue;
        if (_main == null || (s.getFlags().get("IsMainBase") == true) == _main) ret.push(s);
    }
    return ret;
};

H.getFacilityState <- function( _town, _a )
{
    if (_town == null || ::MSU.isNull(_town) || _a == null || ::MSU.isNull(_a) || !_town.isAlive()) return { Reason = "missing" };
    local slot = null;
    foreach (i, a in _town.getAttachedLocations())
        if (a.getID() == _a.getID()) { slot = i; break; }
    if (slot == null) return { Reason = "wrong_site" };
    local flags = _town.getFlags(), native = flags.get("IsPlayerBase") == true;
    if (!native && _a.getFlags().get("FH_ManagedFacility") == true)
        return "facility" in this.Adapter ? this.Adapter.facility(_town, _a, false) : { Reason = "managed" };
    local day = native && flags.has(_a.m.ID) ? flags.get(_a.m.ID) + 7 * ::World.getTime().SecondsPerDay : null;
    local reason = _a.isActive() ? "intact" : (!native && !_a.isUsable() ? "unusable" : "");
    if (native && (day == null || day >= ::Time.getVirtualTimeF())) reason = "not_due";
    if (!native && (!("Conquest" in ::getroottable()) || !::Conquest.isOwnedByPlayer(_town))) reason = "not_owned";
    return { Reason = reason, Slot = slot, Native = native, Level = _a.getLevel(), Ruined = !_a.isActive(), Order = day,
        Price = native ? 0 : 400, SiteUID = (native ? "b." : "s.") + _town.getID(), FacilityUID = _a.getID() };
};

H.requestRepair <- function( _town, _a )
{
    local state = this.getFacilityState(_town, _a);
    if ("Managed" in state && state.Managed) return this.Adapter.facility(_town, _a, true);
    if (state.Reason != "") return state;
    if (::World.Assets.getMoney() < state.Price) return { Reason = "money" };
    if (state.Price > 0) ::World.Assets.addMoney(-state.Price);
    try { _a.setActive(true); }
    catch (e)
    {
        if (!_a.isActive() && state.Price > 0) ::World.Assets.addMoney(state.Price);
        throw e;
    }
    if (state.Native) _town.getFlags().remove(_a.m.ID);
    state.Ruined = false;
    state.Committed <- true;
    return state;
};

// An aid request belongs to one world party and one battle, independent of the contract's attack counter.
H.reserveSupport <- function( _r )
{
    local p = ::World.getEntityByID(_r.PartyUID);
    if (p == null || !p.isAlive()) return { Reason = "no_party" };
    local f = p.getFlags();
    if (f.get("SH_Released") == _r.RequestUID) return { Reason = "released" };
    if (f.has("SH_Request") && f.get("SH_Request") != _r.RequestUID) return { Reason = "busy" };
    if (f.has("SH_Request") && (f.get("SH_Source") != _r.SourceSiteUID || f.get("SH_Battle") != _r.BattleUID
        || f.getAsInt("SH_Wave") != _r.WaveIndex)) return { Reason = "mismatch" };
    if (!f.has("SH_Request"))
    {
        f.set("SH_Source", _r.SourceSiteUID);
        f.set("SH_Battle", _r.BattleUID);
        f.set("SH_Request", _r.RequestUID);
        f.set("SH_Wave", _r.WaveIndex);
        f.set("SH_Before", p.getTroops().len());
    }
    return { Reason = "", RequestUID = _r.RequestUID, Available = f.getAsInt("SH_Before"), PaidDay = f.getAsInt("PaleFollowPaidDay") };
};

H.releaseSupport <- function( _r )
{
    local p = ::World.getEntityByID(_r.PartyUID);
    if (p == null || !p.isAlive()) return false;
    local f = p.getFlags();
    if (f.get("SH_Request") != _r.RequestUID || f.get("SH_Battle") != _r.BattleUID || f.get("SH_Source") != _r.SourceSiteUID
        || f.getAsInt("SH_Wave") != _r.WaveIndex) return false;
    f.set("SH_Released", _r.RequestUID);
    foreach (key in ["SH_Request", "SH_Source", "SH_Battle", "SH_Wave", "SH_Before"]) f.remove(key);
    return true;
};

H.reportWave <- function( _r, _entered, _survivors )
{
    local p = ::World.getEntityByID(_r.PartyUID);
    if (p == null || !p.isAlive() || _entered < _survivors || _survivors < 0
        || _entered > p.getFlags().getAsInt("SH_Before") || !this.releaseSupport(_r)) return null;
    return { RequestUID = _r.RequestUID, Entered = _entered, Returned = _survivors, PaidDay = p.getFlags().getAsInt("PaleFollowPaidDay") };
};

H.markDefense <- function( _properties, _party )
{
    local c = ::World.Contracts.getActiveContract();
    if (c == null || c.getType() != "contract.stronghold_defeat_assailant_contract") return;
    if (c.m.Target == null || c.m.Target.isNull() || c.m.Target.getID() != _party.getID()) return;
    local s = c.m.Home;
    if (s == null || ::MSU.isNull(s) || s.getFlags().get("IsMainBase") != true) return;
    local f = c.m.Flags;
    local battle = "sh." + s.getID() + "." + _party.getID() + "." + c.m.AttacksRemaining;
    _properties.StrongholdBattleUID <- battle;
    f.set("SH_Defense", battle);
    f.set("SH_Target", _party.getID());
};

H.isDefense <- function( _contract, _combatID )
{
    if (_combatID != "Stronghold" || !_contract.m.HasSpawnedUnit) return false;
    local flags = _contract.m.Flags;
    if (!flags.has("SH_Defense")) return false;
    local target = _contract.m.Target;
    return target == null || target.isNull() || flags.getAsInt("SH_Target") == target.getID();
};
