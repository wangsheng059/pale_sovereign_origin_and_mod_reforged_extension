// =======================================================================
// build_unique_locations_action: spawn the cultist legendary camp during
// world generation. Hardened hooks `create` on this same class to tighten
// the spawn distance; that hook is unaffected by ours.
// =======================================================================
::DavkulRising.hook("scripts/factions/actions/build_unique_locations_action", function(q) {
	q.m.BuildGrandCultistSite <- true;

	q.updateBuildings = @(__original) function() {
		__original();
		local locations = ::World.EntityManager.getLocations();
		foreach (v in locations) {
			if (v.getTypeID() == "location.cultist_legendary_camp") {
				this.m.BuildGrandCultistSite = false;
				break;
			}
		}
	}

	q.onExecute = @(__original) function(_faction) {
		if (this.m.BuildGrandCultistSite) {
			local camp;
			local avoidTerrain = [
				::Const.World.TerrainType.Mountains,
				::Const.World.TerrainType.Swamp,
				::Const.World.TerrainType.Hills,
				::Const.World.TerrainType.Forest,
				::Const.World.TerrainType.SnowyForest,
				::Const.World.TerrainType.LeaveForest,
				::Const.World.TerrainType.AutumnForest
			];
			// Pull distance-to-others from Hardened's adjusted value when present.
			local distanceToOthers = ("HD_DistanceToOthers" in this.m) ? this.m.HD_DistanceToOthers : 15;
			local tile = this.getTileToSpawnLocation(::Const.Factions.BuildCampTries * 100, avoidTerrain, distanceToOthers + 20, 1000, 1000, 7, 7);

			if (tile != null) {
				camp = ::World.spawnLocation("scripts/entity/world/locations/cultist_legendary_location", tile.Coords);
			}
			if (camp != null) {
				camp.onSpawned();
				camp.setBanner("banner_13");	// will be re-skinned once faction picks its banner
				::World.Flags.set("spawnedLegendaryCultistLocation", true);
				if (::LocalDavkul.Debug) ::LocalDavkul.log("spawned cultist legendary site during build_unique_locations_action", "mod_cultists");
			}
		}
		__original(_faction);
	}
});
