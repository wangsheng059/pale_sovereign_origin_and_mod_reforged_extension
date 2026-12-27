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
    "actives.gore",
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
    if (_hitInfo != null && "DamageType" in _hitInfo && _hitInfo.DamageType == ::Const.Damage.DamageType.Burning)
        return "Fire";
    if (_skill == null) return null;
    local id = null;
    try { id = _skill.getID(); }
    catch (err) { try { id = _skill.m.ID; } catch (noID) { return null; } }
    return id == null ? null : ::Elemental.skillElement(_attacker, id, _hitInfo);
};

// Use the same classification for actual hits, previews and Plan B's per-skill metadata.
// Enchantment and boss procs are separate calls to applyElementalEffect, not the weapon blow.
::Elemental.skillElement <- function( _attacker, _id, _hitInfo = null )
{
    if (_id == "actives.slash_lightning")
    {
        // Only delayed arcs use the independent, armor-ignoring packet. The blade
        // travels through Modular Vanilla's attackEntity and carries its use properties.
        if (_hitInfo == null || ("MV_PropertiesForUse" in _hitInfo && _hitInfo.MV_PropertiesForUse != null)
            || ("PaleMountPhysical" in _hitInfo && _hitInfo.PaleMountPhysical)
            || !("DamageDirect" in _hitInfo) || _hitInfo.DamageDirect < 1.0
            || ("DamageArmor" in _hitInfo && _hitInfo.DamageArmor > 0))
            return null;
    }
    if (_id in ::Elemental.VanillaElementMap)
        return ::Elemental.VanillaElementMap[_id];

    // Other users of Gore are physical, including attacks with the same skill ID.
    if (::Elemental.IjirokSkillIDs.find(_id) != null && _attacker != null)
    {
        try { if (_attacker.getType() == ::Const.EntityType.TricksterGod) return "Ice"; }
        catch (noType) {}
    }
    return null;
};
