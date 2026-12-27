// ============================================================
// Elemental Reforged — Phase 4: Hook vanilla chilled_effect
//
// Ванильный озноб (Frost Unhold) — дебаф, не урон.
// Не проходит через onDamageReceived, поэтому хукаем отдельно.
//
// Сродство ко льду: 50% шанс полностью сопротивляться.
// Фобия льда: +1 ход длительности.
// ============================================================

::Elemental.HooksMod.hook("scripts/skills/effects/chilled_effect", function(q) {

    q.onAdded = @(__original) function()
    {
        local actor = this.getContainer().getActor();

        // ── Сродство ко льду: 50% шанс сопротивляться полностью ──
        try {
            local props = actor.getCurrentProperties();
            if ("Elem_IceResist" in props && props.Elem_IceResist > 0)
            {
                if (::Math.rand(1, 100) <= 50)
                {
                    if (!actor.isHiddenToPlayer())
                    {
                        ::Tactical.EventLog.log(
                            ::Const.UI.getColorizedEntityName(actor)
                            + ::Elemental.L(
                                "因寒冰亲和而[color=#B0D3D4]抵抗了寒意[/color]",
                                "因寒冰亲和而[color=#B0D3D4]抵抗了寒意[/color]")
                        );
                    }
                    this.removeSelf();
                    return;
                }
            }
        } catch(e) {}

        // Вызываем оригинал (устанавливает длительность, спрайт и т.д.)
        __original();

        // ── Фобия льда: +1 ход длительности ──────────────────
        try {
            if (actor.getSkills().hasSkill("trait.elem_fear_ice"))
            {
                this.m.TurnsLeft += 1;
                if (!actor.isHiddenToPlayer())
                {
                    ::Tactical.EventLog.log(
                        ::Const.UI.getColorizedEntityName(actor)
                        + ::Elemental.L(
                            "[color=#B0D3D4]因恐惧寒冷而颤抖！[/color]冰冻效果延长1回合。",
                            "[color=#B0D3D4]因恐惧寒冷而颤抖！[/color]冰冻效果延长1回合。")
                    );
                }
            }
        } catch(e) {}
    };
});
