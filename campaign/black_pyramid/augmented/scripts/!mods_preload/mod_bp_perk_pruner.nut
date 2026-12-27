// Black Pyramid: Perk Pruner — навсегда удаляет у брата оружейные ветки Reforged
// (ближний или дальний бой), чтобы разгрузить дерево перков.
::BPPerkPruner <- {
	ID = "mod_bp_perk_pruner",
	Name = "BP特技精简",
	Version = "0.2.0",
};

::BPPerkPruner.MH <- ::Hooks.register(::BPPerkPruner.ID, ::BPPerkPruner.Version, ::BPPerkPruner.Name);
::BPPerkPruner.MH.require(["mod_msu >= 1.8.0", "mod_dynamic_perks >= 0.5.1", "mod_reforged >= 0.8.20"]);

::BPPerkPruner.MH.queue([">mod_msu", ">mod_dynamic_perks", ">mod_reforged"], function() {
	::BPPerkPruner.Mod <- ::MSU.Class.Mod(::BPPerkPruner.ID, ::BPPerkPruner.Version, ::BPPerkPruner.Name);
	::include("mod_bp_perk_pruner/load");
	::Hooks.registerJS("ui/mods/mod_bp_perk_pruner/perk_pruner.js");
	::Hooks.registerCSS("ui/mods/mod_bp_perk_pruner/perk_pruner.css");
});
