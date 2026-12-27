// ================================================================
// Ghoul Boss AI Agent
//
// Phase 1 (HP > 50%): Pure melee. Feast/swallow/devour disabled.
// Phase 2 (HP <= 50%):
//   Priority: gruesome feast (corpses) > swallow bro > devour ally > melee
//   Devour ally is triggered manually when no feast/swallow targets.
//   Never flees.
// ================================================================

this.ghoul_boss_agent <- this.inherit("scripts/ai/tactical/agents/ghoul_agent", {
    m = {
        DevourAllySkill = null,
        SwallowSkill    = null
    },

    function create()
    {
        this.ghoul_agent.create();

        // Base: aggressive, doesn't flee
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 14.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 2.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.1;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.1;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BP_GhoulDevour] = 2.5;

        this.m.Properties.OverallDefensivenessMult = 0.0;
        this.m.Properties.TargetPriorityFinishOpponentMult = 4.0;
        this.m.Properties.TargetPriorityHitpointsMult = 0.5;
        this.m.Properties.EngageFlankingMult = 1.5;
        this.m.Properties.PreferCarefulEngage = false;
    }

    function onAddBehaviors()
    {
        // Вызываем родительский (добавляет roam, flee, retreat, engage, break_free,
        // attack_default, gruesome_feast, attack_swallow_whole)
        this.ghoul_agent.onAddBehaviors();

        // Добавляем swallow-behavior для БОСС-скилла
        // (ai_attack_swallow_whole от ghoul_agent ищет ванильный actives.swallow_whole,
        //  нам нужен второй экземпляр для actives.ghoul_boss_swallow)
        local sw = this.new("scripts/ai/tactical/behaviors/ai_attack_swallow_whole");
        sw.m.PossibleSkills = ["actives.ghoul_boss_swallow"];
        this.addBehavior(sw);

        // Каннибализм — через настоящий AI-behavior (паттерн rf_ancestral_summons).
        this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_bp_ghoul_devour"));
    }

    function onInit()
    {
        this.ghoul_agent.onInit();
        this.m.DevourAllySkill = this.getActor().getSkills().getSkillByID("actives.ghoul_boss_devour_ally");
        this.m.SwallowSkill    = this.getActor().getSkills().getSkillByID("actives.ghoul_boss_swallow");
    }

    // Ищет союзного гуля рядом для пожирания
    function _findAdjacentAllyGhoul( _actor )
    {
        local tile = _actor.getTile();

        for (local i = 0; i < 6; i++)
        {
            if (!tile.hasNextTile(i)) continue;
            local next = tile.getNextTile(i);
            if (!next.IsOccupiedByActor) continue;
            local e = next.getEntity();
            if (e == null) continue;
            if (e.getID() == _actor.getID()) continue;
            if (!e.isAlive() || e.isDying()) continue;
            if (!e.isAlliedWith(_actor)) continue;
            if (!e.getFlags().has("ghoul")) continue;
            return e;
        }
        return null;
    }

    // Проверяет, есть ли рядом труп для Gruesome Feast
    function _hasAdjacentCorpse( _actor )
    {
        local tile = _actor.getTile();
        for (local i = 0; i < 6; i++)
        {
            if (!tile.hasNextTile(i)) continue;
            local next = tile.getNextTile(i);
            if (next.IsCorpseSpawned) return true;
        }
        return false;
    }

    // Проверяет, есть ли рядом вражеский боец для Swallow
    function _hasAdjacentEnemy( _actor )
    {
        local tile = _actor.getTile();
        for (local i = 0; i < 6; i++)
        {
            if (!tile.hasNextTile(i)) continue;
            local next = tile.getNextTile(i);
            if (!next.IsOccupiedByActor) continue;
            local e = next.getEntity();
            if (e == null) continue;
            if (e.isAlliedWith(_actor)) continue;
            if (!e.isAlive() || e.isDying()) continue;
            return true;
        }
        return false;
    }

function onUpdate()
    {
        local actor = this.getActor();
        local phasesSkill = actor.getSkills().getSkillByID("effects.ghoul_boss_phases");
        local phase = (phasesSkill != null) ? phasesSkill.getPhase() : 1;

        // Cache skills
        if (this.m.SwallowSkill == null)
            this.m.SwallowSkill = actor.getSkills().getSkillByID("actives.ghoul_boss_swallow");

        // Пожирание союзника (devour_ally) теперь авто-срабатывает в
        // ghoul_boss_devour_ally_skill.onTurnStart — здесь его НЕ вызываем
        // (DevourAllySkill.use() через agent.onUpdate движком не исполнялся).
        // Swallow продолжает работать через AI-behavior ai_attack_swallow_whole.

        // Мульты — всегда агрессивные, feast/swallow всегда включены
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 10.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 2.5;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.0;
        this.m.Properties.TargetPriorityFinishOpponentMult = 5.0;

        this.ghoul_agent.onUpdate();
    }
});
