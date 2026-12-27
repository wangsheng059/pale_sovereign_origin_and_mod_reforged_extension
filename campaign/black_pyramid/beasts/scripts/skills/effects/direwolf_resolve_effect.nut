// ================================================================
// direwolf_resolve_effect — «Воля вожака».
//
// Пассивный эффект на волке-боссе. В начале его хода:
//   - если ранен (HP <= 2/3) и НЕ в панике (не Fleeing): 50% шанс поднять
//     боевой дух на один уровень;
//   - если в панике (Fleeing): 100% шанс поднять дух на уровень (приходит
//     в себя — вожак не из тех, кто бежит).
//
// Реализовано как скрытый эффект-скилл (как mummy_miasma_aura): срабатывает
// на onTurnStart самого скилла — движок гарантированно его вызывает.
// ================================================================
this.direwolf_resolve_effect <- this.inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.direwolf_resolve";
        this.m.Name = "头狼的决心";
        this.m.Description = "头狼毫无畏惧。负伤之后，它能克服痛苦，再度振作。";
        this.m.Icon = "skills/active_141.png";
        this.m.Type = this.Const.SkillType.StatusEffect;
        this.m.Order = this.Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsHidden = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title",       text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() }
        ];
    }

    function onTurnStart()
    {
        local actor = this.getContainer().getActor();
        if (actor == null || !actor.isAlive() || actor.isDying()) return;
        if (this.Tactical.State.isScenarioMode()) return;

        local morale = actor.getMoraleState();

        // Уже на максимуме (Confident) — нечего поднимать.
        if (morale == this.Const.MoraleState.Confident) return;

        local isFleeing = (morale == this.Const.MoraleState.Fleeing);
        local hpPct = actor.getHitpoints() * 1.0 / actor.getHitpointsMax();

        local shouldRally = false;
        if (isFleeing)
        {
            // В панике — 100% приходит в себя.
            shouldRally = true;
        }
        else if (hpPct <= 0.66)
        {
            // Ранен (<= 2/3 HP) и не в панике — 50% шанс воодушевиться.
            if (this.Math.rand(1, 100) <= 50)
                shouldRally = true;
        }

        if (!shouldRally) return;

        // Поднимаем боевой дух на один уровень. checkMorale(1, 0) — штатный
        // игровой механизм: +1 уровень с нулевой сложностью проверки
        // (гарантированный успех). Надёжнее прямой арифметики с enum-состоянием.
        actor.checkMorale(1, 0);

        if (!actor.isHiddenToPlayer())
            this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(actor) + " 重整旗鼓！");

        this.logInfo("black_pyramid | Direwolf resolve: rally from morale " + morale
            + (isFleeing ? " (was fleeing, 100%)" : " (wounded, 50%)"));
    }
});
