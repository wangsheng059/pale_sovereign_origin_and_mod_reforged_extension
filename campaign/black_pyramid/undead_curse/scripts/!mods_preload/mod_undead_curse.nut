::UndeadCurse <- {
	ID = "mod_undead_curse",
	Name = "亡灵诅咒",
	Version = "0.32.0",
	Const = {},
};

::UndeadCurse.MH <- ::Hooks.register(::UndeadCurse.ID, ::UndeadCurse.Version, ::UndeadCurse.Name);
// Black Pyramid обязателен: облик мумии (кисти тела и голов), её миазмы и звуки берутся из него.
// Hardened — необязательный: в require его нет. Если он установлен, грузимся после него
// (он переопределяет getFatigueMax/getHitpointsMax в Early-бакете, а наши хуки должны оборачивать
// уже его версии); если нет — Modern Hooks просто пропускает это условие порядка.
::UndeadCurse.MH.require([
	"mod_msu >= 1.8.0",
	"mod_dynamic_perks >= 0.5.1",
	"mod_modular_vanilla >= 0.8.6",
	"mod_reforged >= 0.8.20",
	"mod_black_pyramid",
]);

// ">mod_legacy_graves" — необязательный порядок: если Legacy установлен, его точки
// расширения у могил (RiteExtraOptions/RiteScreens) должны уже существовать к моменту,
// когда наш load.nut подписывает вариант «Положить АЭОН-диск на могилу». Если Legacy нет —
// Modern Hooks просто пропускает это условие.
::UndeadCurse.MH.queue([">mod_msu", ">mod_modular_vanilla", ">mod_reforged", ">mod_black_pyramid", ">mod_hardened", ">mod_legacy_graves"], function() {
	::UndeadCurse.Mod <- ::MSU.Class.Mod(::UndeadCurse.ID, ::UndeadCurse.Version, ::UndeadCurse.Name);
	::include("black_pyramid_local/corpses");
	::include("mod_undead_curse/load");
	::Hooks.registerJS("ui/mods/mod_undead_curse/undead_bars.js");
	::Hooks.registerCSS("ui/mods/mod_undead_curse/undead_bars.css");
});

// DPF заполняет PerkGroupIDs у описаний перков в VeryLate, поэтому группы регистрируем в AfterHooks.
::UndeadCurse.MH.queue([">mod_dynamic_perks", ">mod_reforged"], function() {
	foreach (script in ::IO.enumerateFiles("scripts/mods/mod_undead_curse/perk_groups"))
		::DynamicPerks.PerkGroups.add(::new(script));
}, ::Hooks.QueueBucket.AfterHooks);
