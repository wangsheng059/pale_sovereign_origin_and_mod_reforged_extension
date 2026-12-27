::include("mod_undead_curse/lang");
::include("mod_undead_curse/config");
::include("mod_undead_curse/core");
::include("mod_undead_curse/perk_defs");
::include("mod_undead_curse/minions");
::include("mod_undead_curse/hooks/bite_tracker");
::include("mod_undead_curse/hooks/actor");
::include("mod_undead_curse/hooks/skill");
::include("mod_undead_curse/hooks/barber");
::include("mod_undead_curse/hooks/naked");
::include("mod_undead_curse/hooks/mummy_perks");
::include("mod_undead_curse/hooks/morale");
::include("mod_undead_curse/hooks/ui_bars");
::include("mod_undead_curse/hooks/fallen_raise");
::include("mod_undead_curse/hooks/bone_pile");
::include("mod_undead_curse/hooks/dead_kin");
::include("mod_undead_curse/hooks/undead_death");
::include("mod_undead_curse/hooks/undead_background");
// Интеграция с Legacy (подъём павшего у могилы) — только если Legacy установлен.
if (::Hooks.hasMod("mod_legacy")) ::include("mod_undead_curse/hooks/legacy_graves");
// Бой с восставшим из разграбленной могилы (Legacy: Graves 1.7+, снаряжение в могилах).
if (::Hooks.hasMod("mod_legacy")) ::include("mod_undead_curse/hooks/grave_revenant");
// 0.31.1: особые события (зиккурат, «Вернувшийся») — регистрация в менеджере событий.
::include("mod_undead_curse/hooks/special_events");
// Отладочные клавиши (тестовое заражение, превращение, события у костра).
// Ctrl+Shift+3 в бою — сделать активного бойца скелетом (для тестов цепочки зиккурата).
// Отключено к релизу — раскомментировать для отладки:
// ::include("mod_undead_curse/debug");
