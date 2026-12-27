// ============================================================
// Elemental Reforged — SpecialPerkGroup: Предрасположенность к огню
//
// ──── ИЗМЕНЕНО v3 ────────────────────────────────────────────
// Общий шанс «получить какую-нибудь стихийную ветку» = 10%.
// Если выпало — случайно выбирается ОДНА из трёх стихий, остальные
// две гарантированно НЕ выпадают. Это решает проблему v2, где каждая
// стихия ролилась независимо с 10% → effective ~27% + редкие
// «двойные стихии» на одном брате.
//
// Реализация — lazy pre-roll на акторе:
//   actor.m.BP_ElemBranchPick ∈ {-1, 0, 1, 2}
//     -1 = ветка не выпала (90%)
//      0 = Fire    (3.33%)
//      1 = Ice     (3.33%)
//      2 = Thunder (3.33%)
//
// Все три pg_elem_* читают одно и то же поле и каждая возвращает
// мультипликатор 1.0 только для своего значения. Кто из трёх первым
// вызовется DPF — тот делает ролл, остальные потом используют
// готовый результат. То же поле читает register_traits.nut для
// выдачи affinity-перка (1:1 со стихией ветки).
//
// Содержит ОБА огненных навыка:
//   Tier 6: perk.elem_fire_synergy
//   Tier 7: perk.elem_mastery
// Исключение мастера меча сохранено.
// ============================================================

this.pg_elem_fire <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
    m = {},
    function create()
    {
        this.special_perk_group.create();
        this.m.ID     = "pg.elem.fire";
        this.m.Name   = ::Elemental.L("Fire Affinity", "Предрасположенность к огню", "火焰倾向");
        this.m.Icon   = "ui/perks/perk_500.png";
        this.m.Chance = 100;
        this.m.Tree = [
            [],
            [],
            [],
            [],
            [],
            ["perk.elem_fire_synergy"],   // tier 6
            ["perk.elem_mastery"]          // tier 7
        ];
    }

    function getSelfMultiplier( _perkTree )
    {
        local actor = _perkTree.getActor();
        if (actor == null) return 0;

        // Background-исключение мастера меча — ДО ролла, чтобы он
        // не «тратил» свой шанс и не получал потом affinity.
        local bg = actor.getBackground();
        if (bg == null) return 0;
        local bgID = bg.getID();
        if (bgID == "background.swordmaster" || bgID == "background.rf_renowned_swordmaster") return 0;

        // Общий lazy pre-roll: 10% что выпадет стихия, и если да,
        // случайно одна из трёх. Кешируется на акторе, поэтому ice
        // и thunder при последующих вызовах прочтут тот же выбор.
        if (!("BP_ElemBranchPick" in actor.m))
        {
            actor.m.BP_ElemBranchPick <- (::Math.rand(1, 100) <= 10)
                ? ::Math.rand(0, 2)
                : -1;
        }

        return (actor.m.BP_ElemBranchPick == 0) ? 1.0 : 0.0;
    }
});
