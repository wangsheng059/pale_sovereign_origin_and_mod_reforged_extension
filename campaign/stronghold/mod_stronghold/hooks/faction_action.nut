::mods_hookChildren("factions/faction_action", function(o){
	// Switcheroo to discount stronghold bases
	local getTileToSpawnLocation = ::mods_getMember(o, "getTileToSpawnLocation");
	::mods_override(o, "getTileToSpawnLocation", function(_maxTries = 10, _notOnTerrain = [], _minDistToSettlements = 7, _maxDistToSettlements = 1000, _maxDistanceToAllies = 1000, _minDistToEnemyLocations = 7, _minDistToAlliedLocations = 7, _nearTile = null, _minY = 0.0, _maxY = 1.0)
	{
		return ::Stronghold.withoutBases(this.World.EntityManager.get(), getTileToSpawnLocation, [this, _maxTries, _notOnTerrain, _minDistToSettlements, _maxDistToSettlements, _maxDistanceToAllies, _minDistToEnemyLocations, _minDistToAlliedLocations, _nearTile, _minY, _maxY]);
	})

	local getDistanceToSettlements = ::mods_getMember(o,  "getDistanceToSettlements");
	::mods_override(o, "getDistanceToSettlements", function(_from)
	{
		return ::Stronghold.withoutBases(this.World.EntityManager.get(), getDistanceToSettlements, [this, _from]);
	})
})
