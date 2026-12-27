// ============================================================
// Elemental Reforged — Traits + Affinity + Fear
//
// Порядок setStartValuesEx (вызывается при создании актора):
//
//   1. 15% → случайная стихийная фобия (не более одной).
//      Фобия берётся первой — она исключает affinity к той же стихии.
//
//   2. Affinity — ПРИВЯЗАН К СТИХИЙНОЙ ВЕТКЕ ПЕРКОВ (1:1).
//      ──── ИЗМЕНЕНО v3 ─────────────────────────────────────
//      Раньше: 25% бросок поверх наличия ветки в дереве.
//      В v2 моей правки: 10% per element independent (баг — 30% total).
//      Теперь: общий ролл 10% и одна из трёх стихий случайно
//      делается ОДИН РАЗ на актора, и его результат:
//         (а) определяет, какая pg_elem_* ветка выпадет в дерево
//             (см. lazy pre-roll в pg_elem_fire.getSelfMultiplier);
//         (б) определяет, какой affinity-перк брат МОЖЕТ получить
//             врождённым (см. ниже — отдельный 10% ролл).
//      Поле кеширования: actor.m.BP_ElemBranchPick ∈ {-1, 0, 1, 2}.
//      Здесь мы ТОЛЬКО ЧИТАЕМ это поле (с fallback-роллом, если DPF
//      по какой-то причине ещё не дёргался).
//
//      ──── ИЗМЕНЕНО v3.2 ───────────────────────────────────
//      Раньше affinity выдавался 1:1 вместе с веткой (100% при
//      наличии ветки) — из-за этого «Сродство к стихии» почти
//      всегда падало вместе с навыками стихии. Теперь affinity —
//      это ОТДЕЛЬНЫЙ ролл 10% поверх наличия ветки: среди братьев
//      с предрасположенностью лишь каждый десятый получает
//      врождённый affinity-перк к своей стихии. Affinity по-прежнему
//      даётся только стихии ветки и не выдаётся, если боец боится
//      этой стихии. Ролл кешируется в actor.m.BP_ElemAffinityRoll.
//
//      Шансы:
//        ветка любая            = 10%
//        affinity | есть ветка  = 10%
//        affinity всего         ≈ 1%  (~0.33% на конкретную стихию)
//
// Видимость синергий и мастери управляется SpecialPerkGroup.roll()
// (DPF-native механизм) — отдельный хук не нужен.
// ============================================================

::Elemental.HooksMod.hook("scripts/entity/tactical/player", function(q)
{
    q.setStartValuesEx = @(__original) { function setStartValuesEx( _backgrounds, _addTraits = true )
    {
        __original(_backgrounds, _addTraits);

        if (!_addTraits) return;

        // ── 1. Стихийная фобия (15%, не более одной) — ПЕРВОЙ ─
        local fearedElement = null;
        foreach (s in this.getSkills().m.Skills)
        {
            if (s.isGarbage()) continue;
            if (s.getID() == "trait.elem_fear_fire")    { fearedElement = "Fire";    break; }
            if (s.getID() == "trait.elem_fear_ice")     { fearedElement = "Ice";     break; }
            if (s.getID() == "trait.elem_fear_thunder") { fearedElement = "Thunder"; break; }
        }

        if (fearedElement == null && ::Math.rand(1, 100) <= 15)
        {
            local bgID = this.getBackground().getID();
            // Исключения по бэкграундам (нелепые сочетания)
            local excluded = {
                Fire    = ["background.monk"],
                Thunder = ["background.anatomist"],
                Ice     = ["background.wildman", "background.barbarian", "background.slave_barbarian"]
            };

            local fearPool = [];
            foreach (entry in [
                ["Fire",    "scripts/skills/traits/trait_elem_fear_fire"],
                ["Ice",     "scripts/skills/traits/trait_elem_fear_ice"],
                ["Thunder", "scripts/skills/traits/trait_elem_fear_thunder"]
            ])
            {
                local isExcluded = false;
                foreach (exBg in excluded[entry[0]])
                {
                    if (bgID == exBg) { isExcluded = true; break; }
                }
                if (!isExcluded) fearPool.push(entry);
            }

            if (fearPool.len() > 0)
            {
                local pick = fearPool[::Math.rand(0, fearPool.len() - 1)];
                try
                {
                    local trait = ::new(pick[1]);
                    this.getSkills().add(trait);
                    fearedElement = pick[0];
                    ::logInfo("Elemental Reforged: fear trait (" + pick[0] + ") → " + this.getName());
                }
                catch (e)
                {
                    ::logError("Elemental Reforged: failed to add fear trait — " + e);
                }
            }
        }

        // ── 2. Affinity (привязано к стихийной ветке, 1:1) ──
        // Сначала гарантируем, что pre-roll сделан. Обычно его уже
        // выполнила pg_elem_*.getSelfMultiplier во время построения
        // дерева внутри __original выше; на всякий случай — fallback.
        // Swordmaster исключаем здесь же, чтобы не получил affinity
        // даже если по какой-то причине DPF ему перк выдал.
        local bgID = this.getBackground().getID();
        local isSwordmaster = (bgID == "background.swordmaster"
                            || bgID == "background.rf_renowned_swordmaster");

        if (!isSwordmaster && !("BP_ElemBranchPick" in this.m))
        {
            this.m.BP_ElemBranchPick <- (::Math.rand(1, 100) <= 10)
                ? ::Math.rand(0, 2)
                : -1;
        }

        if (!isSwordmaster && ("BP_ElemBranchPick" in this.m))
        {
            local pick = this.m.BP_ElemBranchPick;
            local branchData = [
                { name = "Fire",    script = "scripts/skills/perks/perk_elem_fire_affinity",    id = "perk.elem_fire_affinity" },
                { name = "Ice",     script = "scripts/skills/perks/perk_elem_ice_affinity",     id = "perk.elem_ice_affinity" },
                { name = "Thunder", script = "scripts/skills/perks/perk_elem_thunder_affinity", id = "perk.elem_thunder_affinity" }
            ];

            if (pick >= 0 && pick <= 2)
            {
                local data = branchData[pick];
                if (data.name == fearedElement)
                {
                    ::logInfo("Elemental Reforged: " + this.getName()
                        + " — branch=" + data.name + " совпал с fear, affinity не выдан");
                }
                else if (this.getSkills().hasSkill(data.id))
                {
                    // already has — skip
                }
                else
                {
                    // ──── ИЗМЕНЕНО v3.2 ──────────────────────────────
                    // Affinity больше НЕ выдаётся 1:1 вместе со стихийной
                    // веткой. Среди братьев, получивших предрасположенность
                    // (и её навыки synergy/mastery), только 10% дополнительно
                    // получают врождённый affinity-перк к той же стихии.
                    //   P(ветка)            = 10%
                    //   P(affinity | ветка) = 10%
                    //   P(affinity всего)   ≈ 1%
                    // Ролл кешируется на акторе (BP_ElemAffinityRoll), чтобы
                    // повторный вызов setStartValuesEx не дал второй шанс.
                    // ──────────────────────────────────────────────────
                    if (!("BP_ElemAffinityRoll" in this.m))
                        this.m.BP_ElemAffinityRoll <- (::Math.rand(1, 100) <= 10);

                    if (!this.m.BP_ElemAffinityRoll)
                    {
                        ::logInfo("Elemental Reforged: " + this.getName()
                            + " — branch=" + data.name
                            + ", affinity-ролл (10%) не прошёл");
                    }
                    else
                    {
                        try
                        {
                            local affinityPerk = ::new(data.script);
                            this.getSkills().add(affinityPerk);
                            ::logInfo("Elemental Reforged: " + this.getName()
                                + " — innate affinity to " + data.name
                                + " (branch pick + 10% roll passed)");
                        }
                        catch (e)
                        {
                            ::logError("Elemental Reforged: affinity perk error — " + e);
                        }
                    }
                }
            }
        }

    } }.setStartValuesEx;
});

::logInfo("Elemental Reforged: Affinity + Fear traits hook registered (v3).");
