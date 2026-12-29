local mod = ::BP_Augmenteds_rf <- {
	ID = "mod_bp_augmenteds_rf"
	Name = "BP额外特技（Reforged）"
	Version = "1.6.10"
};

::mods_registerMod(mod.ID, mod.Version, mod.Name);

// -----------------------------------------------------------------------------
// Direct HP damage that respects the vanilla "cheat death" rules.
// Code that lowers HP by hand (setHitpoints / kill) skips actor.onDamageReceived,
// and with it the Lorekeeper potion and Nine Lives. This helper repeats exactly
// what onDamageReceived does at 0 HP (same frame check), plus IsAbleToDie.
// Returns true if the target is at 0 HP (killed, or left at 0 for the caller
// to kill when _noKill is true).
// -----------------------------------------------------------------------------
::BP_applyDirectHPDamage <- function( _target, _dmg, _killer = null, _skill = null, _fatality = null, _noKill = false )
{
	if (_target == null || _dmg <= 0) return false;
	if (!_target.isAlive() || _target.isDying()) return false;
	if (::Elemental.enabled() && _target.isPlacedOnMap())
    {
        ::Elemental.deal(_target,_killer,_skill,1,_dmg,"direct",0,false,null,false,_noKill);
        return !::Elemental.alive(_target);
    }
    if (_fatality == null) _fatality = ::Const.FatalityType.None;

	local hp = _target.getHitpoints() - _dmg;
	if (hp > 0) { _target.setHitpoints(hp); return false; }

	try { if (!_target.isAbleToDie()) { _target.setHitpoints(1); return false; } } catch (e) {}

	local skills = _target.getSkills();
	local lk = skills.getSkillByID("effects.lorekeeper_potion");
	if (lk != null && (!lk.isSpent() || lk.getLastFrameUsed() == ::Time.getFrame()))
	{
		skills.removeByType(::Const.SkillType.DamageOverTime);
		_target.setHitpoints(_target.getHitpointsMax());
		lk.setSpent(true);
		::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(_target) + "被博学者的力量复活！");
		return false;
	}
	local nl = skills.getSkillByID("perk.nine_lives");
	if (nl != null && (!nl.isSpent() || nl.getLastFrameUsed() == ::Time.getFrame()))
	{
		skills.removeByType(::Const.SkillType.DamageOverTime);
		_target.setHitpoints(::Math.rand(11, 15));
		nl.setSpent(true);
		::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(_target) + "触发了九命，死里逃生！");
		return false;
	}

	_target.setHitpoints(0);
	if (_noKill) return true;
	try { _target.kill(_killer, _skill, _fatality); }
	catch (e) { ::logError("[BP] kill() failed: " + e); }
	return true;
};

// Queue after Reforged, DPF and stdlib - ensures ::Const.Perks exists and
// ::DynamicPerks is ready by the time our code runs.
::mods_queue(mod.ID, "stdlib, >mod_reforged, >mod_dynamic_perks", function() {
	::include("black_pyramid_local/aug_shared");
	::include("black_pyramid_local/aug_perks");
	::include("black_pyramid_local/aug_hands");
	::include("black_pyramid_local/aug_inventory");
	::include("black_pyramid_local/aug_weapons");
	::include("black_pyramid_local/aug_traits");
	::include("black_pyramid_local/aug_character");
	::include("black_pyramid_local/aug_groups");
});

// -------------------------------------------------------------------------------
// Compat (Hardened + Reforged): guard HD_isEngagedInMelee against a removed actor.
//
//   Hardened's actor.HD_isEngagedInMelee (mod_hardened .../entity/tactical/actor.nut)
//   calls this.getTile().hasZoneOfControlOtherThan(...) with no placement check.
//   Right after a Retreat the actor is off the map and getTile() is a stale tile
//   whose native ZoC query HARD-CRASHES (C++, past any Squirrel try/catch) — it
//   reproduces when a skill-tooltip refresh (through MSU / quickly_swap_items)
//   recomputes ZoC on the just-retreated fighter. We short-circuit to "not
//   engaged" before the tile is ever touched, using the same "stably placed" gate
//   as the Master of Disguise hook (reads only flags/placement, never the tile).
//   Registered in its own queue AFTER Hardened so the method exists when we wrap
//   it; a harmless no-op if Hardened isn't installed (the guard skips).
// -------------------------------------------------------------------------------
::mods_queue(mod.ID, ">mod_hardened", function() {
	::mods_hookExactClass("entity/tactical/actor", function( cls ) {
		if (!("HD_isEngagedInMelee" in cls)) return;	// Hardened absent / method not here
		local origHD_isEngagedInMelee = cls.HD_isEngagedInMelee;
		cls.HD_isEngagedInMelee = function() {
			// "Stably placed" test — flags/placement only, never the tile, so it is
			// safe on a removed/dying/travelling actor. Must pass before getTile().
			if (this == null || ::MSU.isNull(this)) return false;
			if (!this.isAlive() || this.isDying()) return false;
			if (!this.isPlacedOnMap()) return false;
			if (this.m.IsMoving) return false;
			if (::Tactical.getNavigator().isTravelling(this)) return false;
			return origHD_isEngagedInMelee.call(this);
		}
	});
});
