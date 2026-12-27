// Keep helpers private. The integrated pack also includes other debug and random utilities.
::LocalDavkul <- {
    Debug = false,
    RescueFlag = "LocalDavkul.Rescued",
    RescueEvent = "event.party.cultist_destroyed"
};
local D = ::LocalDavkul;

D.log <- function( message, source = "mod_cultists" )
{
    if (D.Debug) ::logInfo("[" + source + "] " + message);
};

D.pick <- function( list )
{
    return typeof list == "array" && list.len() != 0 ? list[::Math.rand(0, list.len() - 1)] : null;
};

D.faction <- function()
{
    return ::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists);
};

D.valid <- function( obj )
{
    return obj != null && !::MSU.isNull(obj);
};

D.live <- function( entity )
{
    return D.valid(entity) && entity.isAlive();
};

D.resolve <- function( id )
{
    if (id == 0) return null;
    local entity = ::World.getEntityByID(id);
    return D.valid(entity) ? ::WeakTableRef(entity) : null;
};

D.findLair <- function( town )
{
    local faction = D.faction();
    if (faction == null || !D.live(town)) return null;
    foreach (lair in faction.getLairs())
        if (D.live(lair.m.TargetSettlement) && lair.m.TargetSettlement.getID() == town.getID())
            return lair;
    return null;
};

D.prisonLairs <- function( house )
{
    local faction = D.faction(), result = [];
    if (house == null || faction == null) return result;
    foreach (lair in faction.getLairs())
    {
        if (lair.m.Size <= 1 || !D.live(lair.m.TargetSettlement) || lair.getFlags().get("ContractLocation")) continue;
        local owner = lair.m.TargetSettlement.getFactionOfType(::Const.FactionType.NobleHouse);
        if (D.valid(owner) && owner.getID() == house.getID()) result.push(lair);
    }
    return result;
};

// Never clear the shared roster. Other events and contracts can own a temporary recruit.
D.releaseRecruit <- function( recruit )
{
    if (!D.valid(recruit)) return;
    local roster = ::World.getTemporaryRoster();
    foreach (candidate in roster.getAll())
        if (candidate.getID() == recruit.getID())
        {
            roster.remove(candidate);
            break;
        }
};
