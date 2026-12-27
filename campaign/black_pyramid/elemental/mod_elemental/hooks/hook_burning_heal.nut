// ============================================================
// Elemental Reforged — Hook: actor.setHitpoints
//
// Горение снижает входящее лечение на 30%.
// Работает с любым источником: регенерация Шратов/Гулей,
// Flesh on Bones (Hackflow), Holy Water, мировая карта.
//
// Reforged НЕ хукает setHitpoints — безопасно.
// ============================================================

::Elemental.HooksMod.hook("scripts/entity/tactical/actor", function(q) {

    q.setHitpoints = @(__original) function( _value )
    {
        // Если нового значения нет или актор мёртв — просто прокидываем
        if (_value <= 0 || !this.isAlive())
            return __original(_value);

        local currentHP = this.getHitpoints();

        // Нас интересует только лечение (новое > текущего)
        if (_value <= currentHP)
            return __original(_value);

        // Проверяем наличие Горения
        local burning = this.getSkills().getSkillByID("effects.elem_burning");
        if (burning == null)
            return __original(_value);

        // Считаем размер лечения и режем его
        local healAmount = _value - currentHP;
        local cfg = ::Elemental.Config.Element;
        local reducedHeal = ::Math.round(healAmount * cfg.BurningHealReduce);

        if (reducedHeal < healAmount)
        {
            local blocked = healAmount - reducedHeal;
            local newValue = currentHP + reducedHeal;

            try {
                if (!this.isHiddenToPlayer())
                {
                    ::Tactical.EventLog.log(::Elemental.L(
                        ::Const.UI.getColorizedEntityName(this)
                        + "'s [color=#D14116]Burning[/color] blocks [color=#D14116]"
                        + blocked + "[/color] healing",
                        ::Const.UI.getColorizedEntityName(this)
                        + "的[color=#D14116]燃烧[/color]状态阻止了[color=#D14116]"
                        + blocked + "[/color]点治疗效果"
                    ));
                }
            } catch(e) {}

            return __original(newValue);
        }

        return __original(_value);
    };
});
