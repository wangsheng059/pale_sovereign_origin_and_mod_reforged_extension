// =======================================================================
// world_state.getLocalCombatProperties & startCombat: narrow wrap instead
// of full rewrite. Assigns custom cultist battle music when cultists are
// the enemy, and upgrades music to CultistBossTracks for the legendary
// Grand Ritual Site (location.cultist_legendary_camp).
// =======================================================================
local function isLegendaryCultistCombat(_props) {
	if (_props == null) return false;
	try {
		if (("Parties" in _props) && _props.Parties != null) {
			foreach (p in _props.Parties) {
				if (p == null) continue;
				try {
					if (p.getTypeID() == "location.cultist_legendary_camp")
						return true;
				} catch (e1) {}
			}
		}
	} catch (e2) {}
	try {
		local lastLoc = ::World.State.getLastLocation();
		if (lastLoc != null && !::MSU.isNull(lastLoc) && lastLoc.isAlive()
			&& lastLoc.getTypeID() == "location.cultist_legendary_camp")
		{
			if (("Tile" in _props) && _props.Tile != null && lastLoc.getTile() != null
				&& lastLoc.getTile().getDistanceTo(_props.Tile) <= 2)
				return true;
		}
	} catch (e3) {}
	return false;
}

::DavkulRising.hook("scripts/states/world_state", function(q) {
	q.getLocalCombatProperties = @(__original) function(_pos, _ignoreNoEnemies = false) {
		local properties = __original(_pos, _ignoreNoEnemies);

		if (properties == null) return properties;
		if (isLegendaryCultistCombat(properties) && ("CultistBossTracks" in ::Const.Music)) {
			properties.Music = ::Const.Music.CultistBossTracks;
			return properties;
		}
		if (!("Music" in properties) || properties.Music != null) return properties;

		local cultists = ::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists);
		if (cultists != null && properties.EnemyBanners != null) {
			foreach (banner in properties.EnemyBanners) {
				if (banner == cultists.getBanner()) {
					properties.Music = cultists.getCombatMusic();
					break;
				}
			}
		}

		return properties;
	}

	q.startCombat = @(__original) function(_properties, _isPlayerInitiated = true, _isCombatantsVisible = true, _allowFormationPicking = true) {
		if (isLegendaryCultistCombat(_properties) && ("CultistBossTracks" in ::Const.Music)) {
			_properties.Music = ::Const.Music.CultistBossTracks;
		}
		return __original(_properties, _isPlayerInitiated, _isCombatantsVisible, _allowFormationPicking);
	}
});
