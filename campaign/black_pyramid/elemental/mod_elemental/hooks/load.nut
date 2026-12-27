// ============================================================
// Elemental Reforged — Hook Loader
// ============================================================

// Core damage system
::include("mod_elemental/core/apply_elemental_effect");

// Weapon charge: стаки стихии копятся на оружии
::include("mod_elemental/core/weapon_charge");
::include("mod_elemental/hooks/weapon_charge_hooks");

// Phase 4A: Vanilla/Reforged element detection
::include("mod_elemental/core/vanilla_element_map");

// Config helpers
::include("mod_elemental/config/naming");

// v4: named elemental weapons — element lives in the weapon NAME (no flags)
::include("mod_elemental/core/elem_named");

// Combat hooks
::include("mod_elemental/hooks/actor_on_damage");
::include("mod_elemental/hooks/weapon_tooltip");
::include("mod_elemental/hooks/gear_tooltip");
::include("mod_elemental/hooks/named_weapon_randomize");
::include("mod_elemental/hooks/named_gear_randomize");

// Phase 3: Elemental triggers (Deflagration / Thunderbolt / Chain Lightning)
::include("mod_elemental/core/elemental_triggers");

// Phase 4B+4C: Enemy elements (champions + BP bosses)
::include("mod_elemental/hooks/hook_enemy_elements");

// Phase 4: Vanilla chilled_effect interaction
::include("mod_elemental/hooks/hook_chilled_effect");

// Burning heal reduction (setHitpoints hook)
::include("mod_elemental/hooks/hook_burning_heal");

// Traits (elemental fears + affinity)
::include("mod_elemental/hooks/register_traits");

::logInfo("Elemental Reforged: Phase 4 hooks loaded.");

// World-level elemental store (Option A) — BEFORE item_serialize,
// since item_serialize calls the store's functions.
::include("mod_elemental/hooks/elem_store");

::include("mod_elemental/hooks/item_serialize");

// Strip literal color markup from localized item tooltips.
::include("mod_elemental/hooks/tooltip_color_markup");

// Previous owner of named items (uses the store above for saving).
::include("mod_elemental/hooks/named_prev_owner");

// Diagnostics: elemental weapon audit (read-only, writes to log.html).
::include("mod_elemental/hooks/audit_log");
