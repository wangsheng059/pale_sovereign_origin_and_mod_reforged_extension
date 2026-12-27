// ============================================================
// Elemental Reforged — Phase 4A: Vanilla/Reforged Element Map
//
// Определяет какие ванильные/Reforged скиллы считаются
// элементальными. Используется в actor_on_damage для
// модификации урона фобиями/сродством.
// ============================================================

// Маппинг skill ID → элемент
::Elemental.VanillaElementMap <- {
    // Лёд: Frost Unhold / Draugr aura drain
    ["effects.rf_frostbound"]    = "Ice",
    // Молния: Lich / Ancient Priest
    ["actives.lightning_storm"]  = "Thunder",
    // Молния: Lightbringer меч (цепная)
    ["actives.slash_lightning"]  = "Thunder"
};

// Скиллы Ijirok'а — проверяем EntityType отдельно
::Elemental.IjirokSkillIDs <- [
    "actives.gore_skill",
    "actives.rf_gore_zoc_skill"
];

// ──────────────────────────────────────────────────────────────
// detectVanillaElement( _attacker, _skill, _hitInfo )
//   Возвращает "Fire" / "Ice" / "Thunder" или null.
//   НЕ включает урон от нашего Elem_* оружия — только ванилла.
// ──────────────────────────────────────────────────────────────
::Elemental.detectVanillaElement <- function( _attacker, _skill, _hitInfo )
{
    // ── 1. Огонь: DamageType.Burning ─────────────────────────
    // Reforged перезаписывает onApplyFire и ставит DamageType.Burning.
    // Покрывает: fire_bomb, firelance, rf_flaming_arrows, rf_sling_fire_bomb,
    //            горящая земля (tile fire).
    // В этом случае _skill == null, _attacker == сама цель.
    try {
        if ("DamageType" in _hitInfo
            && _hitInfo.DamageType == ::Const.Damage.DamageType.Burning)
            return "Fire";
    } catch(e) {}

    if (_skill == null) return null;

    // ── 2. Прямой маппинг по skill ID ────────────────────────
    local skillID = null;
    try { skillID = _skill.m.ID; } catch(e) { return null; }
    if (skillID == null) return null;

    if (skillID in ::Elemental.VanillaElementMap)
        return ::Elemental.VanillaElementMap[skillID];

    // ── 3. Ijirok gore → Ice ─────────────────────────────────
    // gore_skill используют и Unhold-ы, поэтому проверяем EntityType.
    foreach (id in ::Elemental.IjirokSkillIDs)
    {
        if (skillID == id)
        {
            try {
                if (_attacker != null
                    && _attacker.m.Type == ::Const.EntityType.TricksterGod)
                    return "Ice";
            } catch(e) {}
        }
    }

    return null;
};
