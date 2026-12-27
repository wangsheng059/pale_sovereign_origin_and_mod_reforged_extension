// ================================================================
// Spider Boss — Phase Manager (passive status effect)
//
// Phase 1 (HP > 50%): Matriarch — spawns amber spiderlings (2/turn)
// Phase 2 (HP <= 50%): Death Throes — spawns elite red spiders (1/turn)
// ================================================================

this.spider_boss_phases_skill <- this.inherit("scripts/skills/skill", {
    m = {
        Phase = 1,
        EliteSpawnsLeft = 0
    },

    function create()
    {
        this.m.ID = "effects.spider_boss_phases";
        this.m.Name = "蛛后";
        this.m.Description = "蜘蛛之王后。受到伤害时，她的行为会随之改变。";
        this.m.Icon = "skills/status_effect_55.png";
        // ВАЖНО: IconMini обязательно для статус-эффектов. Без него Reforged
        // tooltip hook падает на text.replace() при наведении на босса.
        this.m.IconMini = "status_effect_55_mini";
        this.m.Type = this.Const.SkillType.StatusEffect;
        this.m.Order = this.Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        // FIX: скрыто из UI. AI зовёт логику фаз через прямые вызовы getPhase()/
        // onEliteSpawned() — её скрытие в UI не влияет на работу. Когда скилл
        // был виден, при определённых атаках по боссу (через Reforged-ovskill-
        // pipeline) tooltip падал на text.replace и роняло весь UI.
        this.m.IsHidden = true;
    }

    function getPhase()
    {
        return this.m.Phase;
    }

    function getEliteSpawnsLeft()
    {
        return this.m.EliteSpawnsLeft;
    }

    function onEliteSpawned()
    {
        if (this.m.EliteSpawnsLeft > 0)
            this.m.EliteSpawnsLeft--;
    }

    function onNewRound()
    {
        local actor = this.getContainer().getActor();
        if (this.Tactical.Entities.isEnemyRetreating()) return;
        if (!actor.isAlive() || actor.isDying()) return;

        local hp    = actor.getHitpoints();
        local hpMax = actor.getHitpointsMax();

        // Порог входа в DEATH THROES поднят с 50% до 60%, чтобы матка раньше
        // начинала плодить красных и успевала навязать бой.
        if (hp > hpMax * 0.60)
        {
            this.m.Phase = 1;
        }
        else
        {
            if (this.m.Phase < 2)
            {
                this.m.Phase = 2;
                // Лимит элитных за бой увеличен до 6 (теперь спавнит по 1-2 за ход,
                // одного-двух мало, чтобы матка могла переломить бой).
                this.m.EliteSpawnsLeft = 6;
                this.logInfo("black_pyramid | Spider boss entered DEATH THROES phase (HP <= 60%) — 6 elite spawns ready");
            }
        }
    }

    // Полный getTooltip с гарантированно строковым text во всех записях
    // (без него default-тултип может вернуть запись с text=null,
    //  на которой Reforged tooltip hook падает).
    function getTooltip()
    {
        local phaseNames = ["", "蛛后", "垂死挣扎"];
        local phaseDescs = [
            "",
            "蛛后吐丝织网，投下蛛茧。一只幼蛛从中爬出（每回合最多2只）。",
            "成年的红蜘蛛从蛛后的伤口里爬出来（每回合1-2只，每场战斗共6只）。她战斗到最后一刻。"
        ];
        local phaseIdx = this.m.Phase;
        if (phaseIdx < 1) phaseIdx = 1;
        if (phaseIdx > 2) phaseIdx = 2;

        return [
            { id = 1, type = "title",       text = this.getName() },
            { id = 2, type = "description", text = "阶段：" + phaseNames[phaseIdx] + "\n" + phaseDescs[phaseIdx] }
        ];
    }
});
