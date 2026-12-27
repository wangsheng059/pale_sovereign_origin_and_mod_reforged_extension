::DavkulRising.hook("scripts/states/world/asset_manager", function(q) {
	q.update = @(__original) function(_worldState) {
		__original(_worldState);
		if (::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists) == null) {
			local cultist_faction = ::new("scripts/factions/cultist_faction");
			local faction_manager = ::World.FactionManager;
			cultist_faction.setID(faction_manager.m.Factions.len());
			cultist_faction.setName("邪教徒");
			cultist_faction.setDiscovered(true);
			cultist_faction.addTrait(::Const.CultistTraits);
			faction_manager.m.Factions.push(cultist_faction);
			::World.Flags.set("spawnedCultists", true);
			cultist_faction.m.Flags.set("RitualSitesBeat", 0);
			if (::LocalDavkul.Debug) ::LocalDavkul.log("cultist faction created", "mod_cultists");
		}
	}
});
