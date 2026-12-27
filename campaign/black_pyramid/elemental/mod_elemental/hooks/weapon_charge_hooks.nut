// ============================================================
// Elemental Reforged — Weapon Charge hooks
//  • skill.use       → новый токен атаки (AoE: считаем макс. попадание)
//  • tactical_state  → сброс всех зарядов в начале/конце боя
// ============================================================

::Elemental.HooksMod.hook("scripts/skills/skill", function(q) {
    q.use = @(__original) function( _targetTile, _forFree = false )
    {
        if (this.isAttack())
        {
            try {
                local c = this.getContainer();
                if (c != null) ::Elemental.Charge.beginAttack(c.getActor(), this.m.IsWeaponSkill);
            } catch(e) {}
        }
        return __original(_targetTile, _forFree);
    }
});

::Elemental.HooksMod.hook("scripts/states/tactical_state", function(q) {
    q.onInit = @(__original) function()
    {
        ::Elemental.Charge.reset();
        return __original();
    }
    q.onFinish = @(__original) function()
    {
        ::Elemental.Charge.reset();
        return __original();
    }
});
