// ================================================================
// ai_bp_spider_spawn — AI Behavior для спавна паучков маткой.
//
// Построен по образцу Reforged ai_rf_hold_steady / ai_rf_ancestral_summons:
//   onEvaluate — решает, СТОИТ ЛИ сейчас спавнить (и с каким счётом),
//   onExecute  — собственно использует скилл (skill.use()).
//
// Это НАСТОЯЩАЯ интеграция в tactical AI: движок сам вызывает onEvaluate
// у всех behaviors актёра в его ход, выбирает наибольший счёт и исполняет.
// Никакого agent.onUpdate()-хака.
//
// Скилл (spider_boss_web_spawn) — self-targeted (использует на свой тайл).
// Спавн происходит синхронно в skill.onUse, поэтому паучки появляются
// вокруг матки в момент её действия (не с задержкой, не «позади»).
// ================================================================
this.ai_bp_spider_spawn <- this.inherit("scripts/ai/tactical/behavior", {
    m = {
        PossibleSkills = ["actives.spider_boss_web_spawn"],
        Skill = null
    },

    function create()
    {
        this.m.ID = this.Const.AI.Behavior.ID.BP_SpiderSpawn;
        this.m.Order = this.Const.AI.Behavior.Order.BP_SpiderSpawn;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        local score = this.getProperties().BehaviorMult[this.m.ID];

        // Отсечка по AP — если совсем мало, ход всё равно закончится.
        if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP)
        {
            this.logInfo("black_pyramid | ai_bp_spider_spawn: AP too low (" + _entity.getActionPoints() + ")");
            return this.Const.AI.Behavior.Score.Zero;
        }

        // ВАЖНО: НЕ отсекаем по Fleeing. В DEATH THROES (HP<=50%) мораль матки
        // часто проседает до паники, и прежняя проверка Fleeing глушила спавн
        // красных пауков. Матка-босс плодит потомство даже в агонии.

        // selectSkill сам проверит skill.isUsable() + isAffordable().
        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
        {
            this.logInfo("black_pyramid | ai_bp_spider_spawn: selectSkill null (isUsable/isAffordable failed)");
            return this.Const.AI.Behavior.Score.Zero;
        }

        if (!this.m.Skill.bpHasFreeTile(_entity))
        {
            this.logInfo("black_pyramid | ai_bp_spider_spawn: no free adjacent tile");
            return this.Const.AI.Behavior.Score.Zero;
        }

        score = score * this.getFatigueScoreMult(this.m.Skill);

        this.logInfo("black_pyramid | ai_bp_spider_spawn: EVALUATED, score "
            + (this.Const.AI.Behavior.Score.BP_SpiderSpawn * score));

        return this.Const.AI.Behavior.Score.BP_SpiderSpawn * score;
    }

    function onExecute( _entity )
    {
        // Первый прогон — навести камеру на матку
        if (this.m.IsFirstExecuted)
        {
            this.getAgent().adjustCameraToTarget(_entity.getTile());
            this.m.IsFirstExecuted = false;
            return false;
        }

        // Скилл targeted (range 1) — целим в свободный соседний тайл.
        // Сам спавн в onUse раскидывает паучков вокруг матки независимо
        // от конкретной целевой клетки.
        local targetTile = this.m.Skill._getFreeTile(_entity);
        if (targetTile == null)
        {
            this.m.Skill = null;
            return true;
        }

        this.m.Skill.use(targetTile);

        if (!_entity.isHiddenToPlayer())
        {
            this.getAgent().declareAction();
            this.getAgent().declareEvaluationDelay(1000);
        }

        this.m.Skill = null;
        return true;
    }
});
