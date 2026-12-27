// ============================================================
// Elemental Reforged — SpecialPerkGroup: Предрасположенность к холоду
//
// ──── ИЗМЕНЕНО v3 ────────────────────────────────────────────
// См. подробный комментарий в pg_elem_fire.nut.
// Эта ветка выпадает, если общий ролл (10%) выбрал индекс 1.
// ============================================================

this.pg_elem_ice <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
    m = {},
    function create()
    {
        this.special_perk_group.create();
        this.m.ID     = "pg.elem.ice";
        this.m.Name   = ::Elemental.L("Ice Affinity", "Предрасположенность к холоду", "寒冰倾向");
        this.m.Icon   = "ui/perks/perk_501.png";
        this.m.Chance = 100;
        this.m.Tree = [
            [],
            [],
            [],
            [],
            [],
            ["perk.elem_ice_synergy"],     // tier 6
            ["perk.elem_mastery"]           // tier 7
        ];
    }

    function getSelfMultiplier( _perkTree )
    {
        local actor = _perkTree.getActor();
        if (actor == null) return 0;

        local bg = actor.getBackground();
        if (bg == null) return 0;
        local bgID = bg.getID();
        if (bgID == "background.swordmaster" || bgID == "background.rf_renowned_swordmaster") return 0;

        if (!("BP_ElemBranchPick" in actor.m))
        {
            actor.m.BP_ElemBranchPick <- (::Math.rand(1, 100) <= 10)
                ? ::Math.rand(0, 2)
                : -1;
        }

        return (actor.m.BP_ElemBranchPick == 1) ? 1.0 : 0.0;
    }
});
