// ================================================================
// Spider Boss AI Agent — the Matriarch's Brain
//
// Three behavior modes (mirroring the Direwolf Champion pattern):
//
// MATRIARCH (Phase 1, HP > 66%):
//   Balanced. Spawns amber spiderlings each turn via web throw.
//   Engages cautiously — lets minions do the work.
//   Prefers targets already engaged by her spiderlings.
//
// FURY (Phase 2, HP 33-66%):
//   No spawning. Full aggression — attacks relentlessly.
//   Engages multiple enemies, pushes into the center.
//   Reduced retreat/flee tendency.
//
// DEATH THROES (Phase 3, HP < 33%):
//   Spawns 2 elite red spiders, then pure berserker.
//   Maximum attack priority, almost never retreats.
//   The matriarch fights to the death.
// ================================================================

this.spider_boss_agent <- this.inherit("scripts/ai/tactical/agents/spider_agent", {
    m = {
        WebSpawnSkill = null
    },

    function create()
    {
        this.spider_agent.create();

        // Base multipliers — overridden per phase in onUpdate
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 10.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 1.5;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.3;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.4;

        // Prefers targets already being attacked by her brood
        this.m.Properties.EngageTargetAlreadyBeingEngagedMult = 2.0;
        this.m.Properties.PreferCarefulEngage                 = true;

        // Множитель для нашего кастомного spawn-behavior (высокий — матка
        // охотно плодит потомство, когда может).
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BP_SpiderSpawn] = 3.0;
    }

    // Регистрируем наш кастомный behavior спавна паучков. Именно так Reforged
    // подключает rf_ancestral_summons к шаману. Движок будет сам оценивать
    // этот behavior каждый ход матки наравне с атакой/движением и исполнять,
    // когда его счёт максимален.
    function onAddBehaviors()
    {
        this.spider_agent.onAddBehaviors();
        if ("BP_SpiderSpawn" in this.Const.AI.Behavior.ID)
        {
            this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_bp_spider_spawn"));
            this.logInfo("black_pyramid | spider_boss_agent: BP_SpiderSpawn behavior ADDED");
        }
        else
        {
            this.logError("black_pyramid | spider_boss_agent: BP_SpiderSpawn ID NOT REGISTERED — behavior skipped!");
        }
    }

    function onInit()
    {
        this.spider_agent.onInit();
        this.m.WebSpawnSkill = this.getActor().getSkills().getSkillByID("actives.spider_boss_web_spawn");
    }

    function onUpdate()
    {
        local actor = this.getActor();

        // ── Determine phase ──────────────────────────────────────
        // ВНИМАНИЕ: спавн паучков теперь происходит в
        // spider_boss_web_spawn_skill.onTurnStart(), НЕ здесь. Раньше тут был
        // this.m.WebSpawnSkill.use(...), но onUpdate агента движком для
        // принятия action-решений не вызывается надёжно, поэтому спавн не работал.
        // Здесь оставлена ТОЛЬКО подстройка поведения (агрессия/бегство) по фазам.
        local phasesSkill = actor.getSkills().getSkillByID("effects.spider_boss_phases");
        local phase = (phasesSkill != null) ? phasesSkill.getPhase() : 1;

        // ── Adjust behavior based on phase ───────────────────────
        // ВНИМАНИЕ: phases_skill имеет ТОЛЬКО 2 фазы:
        //   phase 1 = MATRIARCH (HP > 50%)  — спавн янтарных паучков
        //   phase 2 = DEATH THROES (HP <= 50%) — спавн КРАСНЫХ + берсерк
        // Раньше тут была ложная "phase 2 = FURY" с BP_SpiderSpawn=0.0, из-за
        // чего в предсмертной фазе мульт спавна обнулялся и красные не появлялись.
        if (phase == 1)
        {
            // MATRIARCH: balanced, let minions work
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 10.0;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 1.2;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.3;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.4;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BP_SpiderSpawn]= 3.0;
            this.m.Properties.PreferCarefulEngage                                   = true;
            this.m.Properties.EngageTargetAlreadyBeingEngagedMult                   = 2.5;
        }
        else
        {
            // DEATH THROES (phase 2): berserker — спавнит красных и дерётся.
            // Высокий мульт спавна, чтобы матка успевала родить элитных.
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 16.0;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 2.5;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.05;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.05;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BP_SpiderSpawn]= 5.0;
            this.m.Properties.PreferCarefulEngage                                   = false;
            this.m.Properties.EngageTargetAlreadyBeingEngagedMult                   = 1.0;
        }

        this.spider_agent.onUpdate();
    }
});
