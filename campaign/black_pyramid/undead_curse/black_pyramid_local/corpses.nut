// A corpse is an object, not a tile coordinate. A later casualty can occupy the same hex.
local BP = ::LocalBlackPyramid;

BP.usableCorpse <- function( tile )
{
    if (tile == null || !tile.IsCorpseSpawned || !tile.Properties.has("Corpse")) return null;
    local corpse = tile.Properties.get("Corpse");
    if (typeof corpse != "table" || ("BGP_Consumed" in corpse && corpse.BGP_Consumed)
        || ("UC_Consumed" in corpse && corpse.UC_Consumed)) return null;
    if ("BGP" in ::getroottable() && "Necro" in ::BGP)
    {
        local N = ::BGP.Necro;
        if (N.isConsecratedCorpse(corpse) || N.isUnconsciousCorpse(corpse) || N.isGuardCorpse(corpse)) return null;
    }
    return corpse;
};

BP.consume <- function( tile, corpse )
{
    if (typeof corpse != "table" || tile.Properties.get("Corpse") != corpse) return false;
    corpse.UC_Consumed <- true;
    if ("BGP" in ::getroottable() && "Necro" in ::BGP) ::BGP.Necro.consumeCorpse(corpse);
    ::Tactical.Entities.removeCorpse(tile);
    tile.clear(::Const.Tactical.DetailFlag.Corpse);
    tile.Properties.remove("Corpse");
    tile.Properties.remove("IsSpawningFlies");
    return true;
};

BP.spawnSkeleton <- function( tile )
{
    local previous = ::Const.Movement.AnnounceDiscoveredEntities, unit = null;
    ::Const.Movement.AnnounceDiscoveredEntities = false;
    try { unit = ::Tactical.spawnEntity(::UndeadCurse.Const.Skeleton.MinionScript, tile.Coords.X, tile.Coords.Y); }
    catch (err)
    {
        ::Const.Movement.AnnounceDiscoveredEntities = previous;
        throw err;
    }
    ::Const.Movement.AnnounceDiscoveredEntities = previous;
    return unit;
};
