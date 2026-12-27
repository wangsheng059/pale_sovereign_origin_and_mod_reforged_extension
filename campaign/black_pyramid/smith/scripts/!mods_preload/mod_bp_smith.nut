// ============================================================
// Black Pyramid: Smith  (mod_bp_smith)
//
// Part of Black Pyramid, shipped as a separate archive so it can be
// replaced on its own.
//
//   * "铁匠" special perk group (5% of recruits): Apprentice (tier 1,
//     +5% XP, cannot be refunded) and Smith (tier 7, requires Apprentice).
//   * A brother of level 11+ with the Smith perk (and without a crippling
//     injury) unlocks the Anvil in every weaponsmith's shop.
//   * Anvil: smelt weapons into ingots, forge a weapon from 4 ingots and a
//     schematic. Regular ingots -> regular weapon with a damage bonus that
//     depends on the smith's level; superior ingots -> famed weapon.
//   * Schematics drop from slain armed enemies (not beasts), the way BP
//     rings drop, and remember whom they were taken from.
//   * Tempering: famed weapon + 2 lindwurm blood + gold ingot -> one random
//     stat up (replaces BP's Weapon Enchant Potion recipe).
//   * Casting: gold items (weights 3/3/2/1/1/1) of weight 4 -> gold ingot
//     (replaces BP's six gold ingot recipes).
//   * Apprentice's Pouch: 4 slots (Apprentice) / 12 (Smith) for crafting
//     materials, on the character screen and next to the anvil.
//
// Language: strings go through ::Elemental.L(en, ru, _ru), the same switch the
// rest of Black Pyramid uses.
// ============================================================

::BPSmith <- {
	ID      = "mod_bp_smith",
	Version = "0.5.0",
	Name    = "黑色金字塔：铁匠",
	MH      = null
};

::BPSmith.MH <- ::Hooks.register(::BPSmith.ID, ::BPSmith.Version, ::BPSmith.Name);
::BPSmith.MH.require(
	"mod_msu >= 1.7.2",
	"mod_modular_vanilla",
	"mod_dynamic_perks",
	"mod_reforged",
	"mod_elemental_reforged"
);

// IMPORTANT: no load-order hints here, and the Late bucket.
// Modern Hooks orders mods by walking their load-order hints. Hints on other
// mods (Legacy, EIMO, DPF ...) can shuffle the order in which THOSE mods hook
// player.onSerialize / onDeserialize — and then old saves are read in a
// different order than they were written and fail to load. In the Late bucket
// everything we need (Reforged, DPF, Elemental store) already exists, and the
// order of the other mods stays exactly as it was without this mod.
::BPSmith.MH.queue(function()
{
	::include("mod_bp_smith/load");
}, ::Hooks.QueueBucket.Late);

// UI: the anvil window and the hooks on the town screen / shop window.
::Hooks.registerJS("ui/mods/bp_smith/bps_pouch.js");
::Hooks.registerJS("ui/mods/bp_smith/bps_anvil_dialog_module.js");
::Hooks.registerJS("ui/mods/bp_smith/bps_town_screen_hooks.js");
::Hooks.registerCSS("ui/mods/bp_smith/bps_anvil.css");
::Hooks.registerCSS("ui/mods/bp_smith/bps_pouch.css");
