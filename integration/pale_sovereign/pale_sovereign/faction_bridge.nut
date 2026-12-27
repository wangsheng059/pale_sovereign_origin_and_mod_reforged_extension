local S = ::PaleSovereign;
local F = { Ready = false, Enabled = false, LastNearby = -1 };
S.FH <- F;
local root = ::getroottable();
if (!("Conquest" in root) || !("Stronghold" in root)
    || !("SiteAPIVersion" in ::Conquest) || ::Conquest.SiteAPIVersion != 1
    || !("SiteAPIVersion" in ::Stronghold) || ::Stronghold.SiteAPIVersion != 1
    || ::Conquest.Adapter.len() != 0 || ::Stronghold.Adapter.len() != 0)
{
    ::logWarning("[FactionHub] Conquest/Stronghold site API mismatch; campaign extensions disabled");
    return;
}
local C = ::Conquest, H = ::Stronghold;
F.nearby <- function( _action )
{
    if (!S.isActive() || !S.canOpenManualEvent()) return false;
    local shared = S.patrolSharesConquestKey();
    if (!shared && _action == "assault") return false;
    if (this.LastNearby == ::Time.getFrame()) return true;
    local town = shared ? C.getNearbySettlement() : null;
    if (S.openPatrolCommandDialog(town))
    {
        this.LastNearby = ::Time.getFrame();
        return true;
    }
    if (town != null)
    {
        this.LastNearby = ::Time.getFrame();
        return C.openSite(town);
    }
    return false;
};
H.bindAdapter(1, {
    isCastle = @(s) S.isActive() && S.isCastle(s),
    facility = function( town, loc, repair )
    {
        if (!F.Enabled || !("facilityRequest" in F)) return { Reason = "disabled" };
        return F.facilityRequest(town, loc, repair);
    }
});
C.bindAdapter(1, {
    nearby = @(action) F.nearby(action),
    describeLocation = function( s )
    {
        if (F.Enabled && "describeLocation" in F) return F.describeLocation(s);
        return null;
    },
    preflight = function( s, r )
    {
        if (::World.Contracts.getActiveContract() != null && !r.Defense
            && !(F.Enabled && "allowsAssault" in F && F.allowsAssault(s))) return false;
        return !F.Enabled || !("preflight" in F) || F.preflight(s, r);
    },
    deploy = @(s, r, p) F.Enabled && "deploy" in F && F.deploy(s, r, p),
    cancelBattle = function( r ) { if (F.Enabled && "cancelBattle" in F) F.cancelBattle(r); },
    finishBattle = function( r, receipt ) { if (F.Enabled && "finishBattle" in F) F.finishBattle(r, receipt); },
    ownerChanged = function( town, tx, step )
    {
        S.afterConquestOwnerChanged(town, tx, step);
        if (F.Enabled && "ownerChanged" in F) F.ownerChanged(town, tx, step);
    }
});
F.Ready = true;
