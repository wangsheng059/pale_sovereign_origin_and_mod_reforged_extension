// MSU mod object (keybinds for the debug keys).
::BPSmith.Mod <- ::MSU.Class.Mod(::BPSmith.ID, ::BPSmith.Version, ::BPSmith.Name);

::include("mod_bp_smith/config");
::include("mod_bp_smith/strings");
::include("mod_bp_smith/core");
::include("mod_bp_smith/temper");
::include("mod_bp_smith/growth");
::include("mod_bp_smith/pouch");
// ::include("mod_bp_smith/pouch_debug");   // pouch report in log.html (after load, before save, Ctrl+Shift+5)

::include("mod_bp_smith/hooks/forged_weapon");
::include("mod_bp_smith/hooks/schematic_drop");
::include("mod_bp_smith/hooks/town_screen");

// DEBUG keys (Ctrl+Shift+1/2/3/4 on the world map) — off for release.
// Uncomment to test again: 1 = Smith group to a random brother, 2 = free perks,
// 3 = test materials into the stash, 4 = random brother -> smith (level 11) with a filled pouch.
// ::include("mod_bp_smith/debug");

// Perk defs + special perk group: after DPF's VeryLate bucket (same as Elemental).
::Reforged.QueueBucket.AfterHooks.push(function() {
	::include("mod_bp_smith/perks");
});

::logInfo("Black Pyramid: Smith " + ::BPSmith.Version + " loaded.");
