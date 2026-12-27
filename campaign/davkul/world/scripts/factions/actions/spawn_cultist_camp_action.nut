//spawns the base close to a village, only one || only spawns another one after previous is lvl3

this.spawn_cultist_camp_action <- this.inherit("scripts/factions/faction_action", {
	m = {},
	function create()
	{
		this.m.ID = "spawn_cultist_base_action";
		this.faction_action.create();
	}

	function onUpdate( _faction )
	{
		if (!_faction.getSettlementSpawn()) return;

		this.m.Score = 100;
	}

	function onClear()
	{
	}

	function onExecute( _faction )
	{
		local camp;
		local minY = this.Const.DLC.Desert ? 0.2 : 0.0;
		local tile;
		local result = findSettlementAndTile(_faction)
		if (result == null) return;
		local tile = result.Tile

		if (tile != null)
		{
			camp = this.World.spawnLocation("scripts/entity/world/locations/cultist_camp_location", tile.Coords);
			camp.setTargetSettlement(result.Settlement)
			camp.onSpawned();
			camp.setBanner(_faction.getBannerSmall())
			if (::LocalDavkul.Debug) camp.getSprite("selection").Visible = true;
			_faction.addSettlement(camp, false);
			#this.World.getCamera().moveTo(camp)
			if (::LocalDavkul.Debug) ::LocalDavkul.log("spawned cultist lair close to " + result.Settlement.getName() + " resources:" +camp.m.Resources, "mod_cultists")
		}
	}

	function findSettlementAndTile(_faction)
	{
		local tile;
		local targetSettlement;
		local avoidTerrain = [
		this.Const.World.TerrainType.Mountains,
		this.Const.World.TerrainType.Swamp,
		this.Const.World.TerrainType.Hills,
		this.Const.World.TerrainType.Forest,
		this.Const.World.TerrainType.SnowyForest,
		this.Const.World.TerrainType.LeaveForest,
		this.Const.World.TerrainType.AutumnForest
		]
		local villages = []
		local cultistVillages = []
		local alreadyTargetedVillages = []
		local biggestVillageToTarget = this.Math.max(1, this.Math.floor(_faction.getLairs().len()/2)) // scales targetable villages with number of cultist locations

		foreach (settlement in _faction.getLairs())
		{
			if (settlement.m.Size == 3) cultistVillages.push(settlement)
			if (::LocalDavkul.live(settlement.m.TargetSettlement)) alreadyTargetedVillages.push(settlement.m.TargetSettlement.getID())
		}

		foreach (settlement in this.World.EntityManager.getSettlements())
		{
			if (settlement.isMilitary() || settlement.isSouthern() || settlement.isIsolated() || settlement.m.Size >  biggestVillageToTarget || alreadyTargetedVillages.find(settlement.getID()) != null || (settlement.m.Flags.has("CultistProtection") && this.Time.getVirtualTimeF() < settlement.m.Flags.get("CultistProtection"))){
				continue
			}
			villages.push(settlement)
		}
		//failsave, can choose any size village
		if (villages.len() == 0)
		{
			foreach (settlement in this.World.EntityManager.getSettlements())
			{
				// BUGFIX: was `!alreadyTargetedVillages.find(settlement.getID())`.
				// array.find() returns the INDEX or null. Index 0 is falsy in
				// squirrel, so the first targeted village (index 0 in the list)
				// would incorrectly pass the filter and be picked again.
				// Use explicit `== null` like the main filter does on line 70.
				if (!settlement.isMilitary() && !settlement.isIsolated() && alreadyTargetedVillages.find(settlement.getID()) == null) villages.push(settlement)
			}
		}

		//last resort failsave
		if (villages.len() == 0) return

		local tries = 0
		while (tile == null && tries < 100)
		{
			tries++
			if (cultistVillages.len() > 0)
			{
				//choose closest settlement to a random cultist location
				local cultistTile = cultistVillages[this.Math.rand(0, cultistVillages.len() -1)].getTile()
				local closestDist = 9999
				foreach (village in villages){
					local d = cultistTile.getDistanceTo(village.getTile());
					if (d < closestDist)
					{
						targetSettlement = village;
						closestDist = d;
					}

				}

			}
			else{
				//if no cultist location, choose random settlement
				targetSettlement = villages[this.Math.rand(0, villages.len() -1)]
			}
			tile = this.getTileToSpawnLocation(this.Const.Factions.BuildCampTries, avoidTerrain, 7, 10, 1000, 7, 7, targetSettlement.getTile());
		}
		return {Tile = tile, Settlement = targetSettlement}

	}



});
