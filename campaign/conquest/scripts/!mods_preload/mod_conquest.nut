::Conquest <- {
	ID = "mod_conquest",
	Name = "Conquest",
	Version = "1.1.0",
	BuyPriceMult = 0.8,   // в своих городах покупка дешевле
	SellPriceMult = 1.1,  // и продажа выгоднее
	HiringCostMult = 0.75, // и найм дешевле
	Target = null         // WeakTableRef на поселение, которое штурмуем
};

::Conquest.HookMod <- ::Hooks.register(::Conquest.ID, ::Conquest.Version, ::Conquest.Name);
::Conquest.HookMod.require("mod_msu >= 1.2.0");

::Conquest.HookMod.queue(">mod_msu", function() {
	::Conquest.Mod <- ::MSU.Class.Mod(::Conquest.ID, ::Conquest.Version, ::Conquest.Name);
	::include("conquest/lang");
	::include("conquest/main");
	::include("conquest/transactions");
	::include("conquest/buildings");
	::include("conquest/town_buildings");
	::include("conquest/prosperity");
	::include("conquest/taxes");
	::include("conquest/siege");
	::include("conquest/hooks/settlement");
	::include("conquest/hooks/world_state");
	::include("conquest/hooks/player");
	::include("conquest/hooks/contracts");
	::include("conquest/hooks/town_screen");
	::include("conquest/settings");
	::include("conquest/keybinds");
	::include("conquest/lang_cn");
	::Hooks.registerJS("ui/mods/conquest/town_button.js");
	::Hooks.registerCSS("ui/mods/conquest/town_button.css");
});
