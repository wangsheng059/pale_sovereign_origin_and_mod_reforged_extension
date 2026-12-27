this.elite_spider_agent <- this.inherit("scripts/ai/tactical/agents/spider_agent", {
    m = {},

    function create()
    {
        this.spider_agent.create();

        // Приоритет атаки выше чем у обычного паука
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 15.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 2.0;
    }

    function onUpdate()
    {
        // Блокируем web_skill — красный паук только бьёт
        local actor = this.getActor();
        local webSkill = actor.getSkills().getSkillByID("actives.web");
        if (webSkill != null) webSkill.m.IsUsable = false;
    }
});