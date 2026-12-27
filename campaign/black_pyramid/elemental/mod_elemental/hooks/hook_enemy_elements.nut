// ============================================================
// Elemental Reforged — Enemy Elements
//
// Хукаем tactical_entity_manager.setupEntity — вызывается
// ПОСЛЕ установки всех скиллов/флагов актора (в том числе
// после setupEntity'а Black Pyramid который ставит BP-флаги).
//
// 4B: Чемпионы с именным элементным оружием → 30% шанс
//     получить синергию + владение.
//
// ─── ИЗМЕНЕНО (стихийный гейт боссов отключён) ─────────────
// Phase 4C (BP-боссы получают случайную стихию + суффикс
// " (порождение огня/льда/молнии)") УБРАНА. Механика
// глючила: суффиксы и скрытые перки на боссах-зверях
// конфликтовали с tooltip'ами Reforged, AI боссов
// и расчётом урона. Bosсы больше не превращаются в
// порождения стихий — остаются обычными BP-чемпионами.
// Phase 4B (синергия для людей с именным элементным оружием)
// сохранена — на бестий-боссов она не влияет.
//
// NOTE: Используем mods_hookNewObject — это стандартный способ
// хукать tactical_entity_manager, им же пользуется BP.
// ============================================================

::mods_hookNewObject("entity/tactical/tactical_entity_manager", function(o)
{
    local _original = o.setupEntity;

    o.setupEntity = function( _e, _t )
    {
        _original(_e, _t);

        // Guard — mod must be initialized
        try {
            if (!("Elemental" in ::getroottable())) return;
            if (::Elemental.Mod == null) return;
        } catch(e) { return; }

        if (_e == null || !_e.isAlive()) return;
        if (_e.isPlayerControlled()) return;

        // Избегаем повторной обработки
        if (_e.getFlags().has("Elem_EnemyProcessed")) return;
        _e.getFlags().add("Elem_EnemyProcessed");

        local cfg = ::Elemental.Config;

        // ══════════════════════════════════════════════════════
        // Phase 4B: Чемпионы с элементным именным оружием
        // ══════════════════════════════════════════════════════
        try {
            local weapon = _e.getMainhandItem();
            if (weapon != null)
            {
                local eData = ::Elemental.getWeaponElementalData(weapon);
                local firstElem = null;
                foreach (k, v in eData.Damages)
                {
                    firstElem = k;
                    break;
                }

                if (firstElem != null
                    && ::Math.rand(1, 100) <= cfg.EnemyScaling.EliteChanceChampion)
                {
                    local synID = "perk.elem_" + firstElem.tolower() + "_synergy";
                    local synScript = "scripts/skills/perks/perk_elem_"
                        + firstElem.tolower() + "_synergy";

                    if (!_e.getSkills().hasSkill(synID))
                        _e.getSkills().add(::new(synScript));
                    if (!_e.getSkills().hasSkill("perk.elem_mastery"))
                        _e.getSkills().add(::new("scripts/skills/perks/perk_elem_mastery"));

                    ::logInfo("Elemental 4B: Champion " + _e.getName()
                        + " gained " + firstElem + " synergy+mastery");
                }
            }
        } catch(e) { ::logInfo("Elemental 4B error: " + e); }

        // ══════════════════════════════════════════════════════
        // Phase 4C — DISABLED.
        // Превращение BP-боссов в "порождения стихий" удалено
        // как нестабильное. См. комментарий в шапке файла.
        // ══════════════════════════════════════════════════════
    };
});
