// A location dies before world_state.onCombatFinished restores the world screen.
// Opening a second screen there leaves the world visible over an active event.
local D = ::LocalDavkul;

// Dispatch immutable identifiers and counts. The optional listener cannot delay a raid or a rescue.
D.linkNotice <- function( kind, entity, origin=null, town=null, count=0 )
{
    if (!("PaleSovereign" in ::getroottable()) || !("FH" in ::PaleSovereign)) return;
    local f=::PaleSovereign.FH;
    if (!f.Enabled || !("davkulNotice" in f) || !f.on("DavkulLink") || f.Loading || f.IsPreSim) return;
    local joined=false;
    if (kind=="lost" || kind=="destroyed")
        foreach (p in ::World.State.m.PartiesInCombat) if (D.valid(p) && p.getID()==entity.getID()) {joined=true;break;}
    f.davkulNotice(kind,entity.getID(),D.valid(origin)?origin.getID():0,D.valid(town)?town.getID():0,count,joined);
};
D.linkSites <- function()
{
    local result={ Camps=[], Rituals=[], Beaten=false }, f=D.faction();
    if (!D.valid(f)) return result;
    result.Beaten=f.getFlags().get("CultistLegendaryLocationBeat")==true;
    foreach (site in f.getSettlements())
    {
        if (!D.live(site)) continue;
        if (site.m.TypeID=="location.cultist_camp") result.Camps.push(site.getID());
        else if (site.m.TypeID=="location.cultist_minor_ritual_site") result.Rituals.push(site.getID());
    }
    return result;
};

D.queueRescue <- function( party )
{
    local flags = party.getFlags();
    if (!flags.has("SlavesFreed")) return 0;
    local count = flags.getAsInt("SlavesFreed");
    if (count <= 0) return 0;
    local ledger = ::World.Flags;
    ledger.set(D.RescueFlag, ledger.getAsInt(D.RescueFlag) + count);
    flags.remove("SlavesFreed");
    ::World.State.m.LocalDavkulCheckRescue = true;
    return count;
};

D.screenReady <- function( state )
{
    if (state.m.CombatProperties != null || state.m.LastEnteredTown != null
        || state.m.MenuStack.hasBacksteps() || state.isInputLocked()
        || (("State" in ::Tactical) && ::Tactical.State != null)) return false;
    if (::LoadingScreen != null && (::LoadingScreen.isVisible() || ::LoadingScreen.isAnimating())) return false;
    if (state.m.WorldScreen == null || !state.m.WorldScreen.isVisible() || state.m.WorldScreen.isAnimating()) return false;
    if (state.m.WorldTownScreen != null && (state.m.WorldTownScreen.isVisible() || state.m.WorldTownScreen.isAnimating())) return false;
    return ::World.Events.m.ActiveEvent == null && state.m.EventScreen != null
        && !state.m.EventScreen.isVisible() && !state.m.EventScreen.isAnimating();
};

D.canResolve <- function( contract )
{
    local state = ::World.State;
    if (D.screenReady(state)) return true;
    // The engine performs a single contract update even on a paused world map.
    // Retry that particular update when another post-battle screen has closed.
    state.m.LocalDavkulRetry = contract.getID();
    return false;
};

D.processPending <- function( state )
{
    if (!state.m.LocalDavkulCheckRescue && state.m.LocalDavkulRetry == null) return;
    if (state.m.IsGameOver || state.m.IsTriggeringContractUpdatesOnce || !D.screenReady(state)) return;
    if (state.m.LocalDavkulRetry != null)
    {
        local nextID = state.m.LocalDavkulRetry;
        state.m.LocalDavkulRetry = null;
        local contract = ::World.Contracts.getActiveContract();
        if (contract != null && contract.getID() == nextID
            && (contract.getType() == "contract.drive_away_cultists" || contract.getType() == "contract.free_cultist_prisoner"))
        {
            contract.update();
            return;
        }
    }
    local ledger = ::World.Flags;
    local count = ledger.getAsInt(D.RescueFlag);
    state.m.LocalDavkulCheckRescue = false;
    if (count <= 0) return;
    local event = ::World.Events.getEvent(D.RescueEvent);
    if (event == null)
    {
        ::logWarning("[Davkul] Rescue event unavailable. Keeping the campaign's pending count.");
        return;
    }
    event.m.SlavesFreed = count;
    if (::World.Events.fire(D.RescueEvent, false))
    {
        local left = ledger.getAsInt(D.RescueFlag) - count;
        if (left > 0) ledger.set(D.RescueFlag, left);
        else ledger.remove(D.RescueFlag);
        state.m.LocalDavkulCheckRescue = left > 0;
    }
    else state.m.LocalDavkulCheckRescue = true;
};

::DavkulRising.hook("scripts/states/world_state", function(q)
{
    q.m.LocalDavkulCheckRescue <- true;
    q.m.LocalDavkulRetry <- null;
    q.onUpdate = @(__original) function()
    {
        local ret = __original();
        if (this.m.LocalDavkulCheckRescue || this.m.LocalDavkulRetry != null)
            D.processPending(this);
        return ret;
    };
});

// Reforged starts every offer returned by settlement.getContracts on entry.
// Never let a stale, unaccepted offer dereference a missing camp, town or employer.
D.offerTarget <- function( contract )
{
    local kind = contract.getType();
    if (kind == "contract.drive_away_cultists") return contract.m.Destination;
    if (kind == "contract.free_cultist_prisoner") return contract.m.CultistLair;
    return null;
};

D.retireOffers <- function( camp )
{
    foreach (contract in clone ::World.Contracts.getOpenContracts())
    {
        if (contract == null || contract.isActive()) continue;
        local target = D.offerTarget(contract);
        if (D.valid(target) && target.getID() == camp.getID())
            ::World.Contracts.removeContract(contract);
    }
};

::DavkulRising.hook("scripts/entity/world/settlement", function(q)
{
    q.getContracts = @(__original) function()
    {
        local offers = __original(), filtered = null;
        for (local i = offers.len() - 1; i >= 0; --i)
        {
            local c = offers[i];
            if (c == null) continue;
            local kind = c.getType();
            if (kind != "contract.drive_away_cultists" && kind != "contract.free_cultist_prisoner") continue;
            if (c.isActive()) continue;
            local dest = D.offerTarget(c);
            if (D.live(dest) && !dest.getFlags().get("ContractLocation") && c.isValid()) continue;
            if (filtered == null) filtered = clone offers;
            filtered.remove(i);
        }
        return filtered != null ? filtered : offers;
    };
});
