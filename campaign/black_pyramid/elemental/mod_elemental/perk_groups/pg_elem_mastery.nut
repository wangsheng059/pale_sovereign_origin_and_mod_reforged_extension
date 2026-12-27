// ============================================================
// Elemental Reforged — SpecialPerkGroup: Владение стихий (DEPRECATED)
//
// ──── ИЗМЕНЕНО v2 — НЕЙТРАЛИЗОВАН ДЛЯ СОВМЕСТИМОСТИ С СЕЙВАМИ ────
// Эта ветка больше НЕ назначается новым братьям. Мастерство теперь
// лежит внутри каждой стихийной ветки (pg.elem.fire/ice/thunder)
// на tier 7.
//
// Сам класс/ID сохранён, файл не удалён и регистрация в
// mod_elemental_reforged.nut оставлена в покое — это нужно, чтобы
// старые сейвы, на которых эта ветка уже привязана к persistent
// данным брата, корректно загружались. Просто getSelfMultiplier
// возвращает 0 — ветка не выпадает у НОВЫХ братьев. Старые братья,
// у которых она уже была назначена, ничего не теряют:
// perk.elem_mastery в их слоте остаётся доступным, как раньше.
// ============================================================

this.pg_elem_mastery <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
    m = {},
    function create()
    {
        this.special_perk_group.create();
        this.m.ID     = "pg.elem.mastery";
        this.m.Name   = ::Elemental.L("Elemental Mastery", "Владение стихией", "元素精通");
        this.m.Icon   = "ui/perks/perk_553.png";
        this.m.Chance = 100;
        this.m.Tree = [
            [],
            [],
            [],
            [],
            [],
            [],
            ["perk.elem_mastery"]
        ];
    }

    function getSelfMultiplier( _perkTree )
    {
        // DEPRECATED: mastery теперь лежит в каждой стихийной ветке.
        // Возвращаем 0, чтобы новым братьям ветка не назначалась.
        // Сам класс сохранён, чтобы старые сейвы не крашились.
        return 0;
    }
});
