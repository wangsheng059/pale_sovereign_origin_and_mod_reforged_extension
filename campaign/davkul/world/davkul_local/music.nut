// =======================================================================
// world_state.getLocalCombatProperties: narrow wrap instead of full
// rewrite. The only thing the original mod needed from rewriting the
// whole function was to select cultist combat music when cultists are
// the dominant enemy. We only fill in Music as a fallback when the base
// chain didn't pick anything -- the rest of the vanilla/Reforged/Hardened
// logic is preserved untouched.
// =======================================================================
::DavkulRising.hook("scripts/states/world_state", function(q) {
	q.getLocalCombatProperties = @(__original) function(_pos, _ignoreNoEnemies = false) {
		local properties = __original(_pos, _ignoreNoEnemies);

		if (properties == null) return properties;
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
});
