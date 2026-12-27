// mod_cultists.nut
//
// Davkul Rising - Reforged + Hardened compatibility version.
//
// Changes vs original:
//   * Registered via Modern Hooks `::Hooks.register` so we can queue AFTER
//     mod_reforged and mod_hardened, which is required for any hook chain
//     where they also hook the same class.
//   * Hooks that overlap with Reforged/Hardened (perk_mastery_throwing,
//     item_container, world_state, build_unique_locations_action) are
//     converted to the `q.method = @(__original) function(){ ... __original(...) ... }`
//     pattern so the chain is preserved.
//   * Bugfix: `o.PossibleSkills.push(...)` -> `q.m.PossibleSkills.push(...)`
//     so the sling skill is actually appended.
//   * Bugfix: the hook on `skills/ai/tactical/behaviors/ai_engage_ranged` was
//     pointing at a class that doesn't exist in vanilla. Replaced with
//     `ai_engage_ranged_opponent` which is the real vanilla class.
//   * Cosmetic: dropped the unconditional `Factions.resize(128)` in joinCombat.
//     Reforged + Hardened + Davkul together stay well under 100 factions, and
//     blindly resizing on every join breaks Hardened's `isInCombat` helper
//     when run with a stale array on game load.
//   * The full rewrite of `world_state.getLocalCombatProperties` was replaced
//     by a narrowly targeted wrap that only fills in cultist combat music as
//     a fallback when the base function hasn't picked any -- the rest of the
//     vanilla/Reforged/Hardened logic is preserved.

::DavkulRising <- ::Hooks.register("mod_davkul_rising", "1.05.0", "达库尔崛起（重铸/硬化兼容版）");

::DavkulRising.require([
	"mod_modern_hooks >= 0.4.10",
	"mod_msu >= 1.8.0",
	"mod_reforged >= 0.8.17",
]);

// ---------------------------------------------------------------------------
// Const-data registration (FactionType, EntityType, AI behaviours, item
// types, troop templates, spawnlists) is handled by the files in
// !mods_preload/!config/ which auto-load at preload time, before any
// queued bucket runs. They have idempotency guards added in this version
// so they remain safe across reloads / hot-patching.
// ---------------------------------------------------------------------------
// Normal bucket: all class hooks and globals. Runs after both Reforged and
// Hardened are fully loaded, so when we wrap a method that they also wrapped,
// __original on our side is "their wrapped version" and the chain is intact.
// ---------------------------------------------------------------------------
::DavkulRising.queue([">mod_reforged", ">mod_hardened"], function() {
    ::include("davkul_local/core");
    ::include("davkul_local/faction");
    ::include("davkul_local/combat_hooks");
    ::include("davkul_local/legendary");
    ::include("davkul_local/barbarian");
    ::include("davkul_local/music");
    ::include("davkul_local/aftermath");
});
