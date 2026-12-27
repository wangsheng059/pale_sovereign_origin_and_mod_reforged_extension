// ================================================================
// Ghoul Boss — Phase Manager (passive status effect)
//
// Phase 1 (HP > 50%): Rampage — pure melee with claws
// Phase 2 (HP <= 50%): Hunger — gruesome feast, swallow, devour allies
// ================================================================

this.ghoul_boss_phases_skill <- this.inherit("scripts/skills/skill", {
    m = {
        Phase = 1
    },

    function create()
    {
        this.m.ID = "effects.ghoul_boss_phases";
        this.m.Name = "食尸鬼领主";
        this.m.Description = "食尸鬼领主越虚弱，饥饿感就越强烈。";
        this.m.Icon = "skills/status_effect_10.png";
        this.m.IconMini = "status_effect_10_mini";
        this.m.Type = this.Const.SkillType.StatusEffect;
        this.m.Order = this.Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function getPhase()
    {
        return this.m.Phase;
    }

    function onNewRound()
    {
        local actor = this.getContainer().getActor();
        if (!actor.isAlive() || actor.isDying()) return;
        if (this.Tactical.Entities.isEnemyRetreating()) return;

        local hp    = actor.getHitpoints();
        local hpMax = actor.getHitpointsMax();

        if (hp > hpMax * 0.50)
        {
            this.m.Phase = 1;
        }
        else
        {
            if (this.m.Phase < 2)
            {
                this.m.Phase = 2;
                this.logInfo("black_pyramid | Ghoul boss entered HUNGER phase (HP <= 50%)");
            }
        }
    }

    function getTooltip()
    {
        local phaseNames = ["", "狂暴", "饥饿"];
        local phaseDescs = [
            "",
            "食尸鬼领主以野蛮的狂怒发起攻击。",
            "负伤而饥饿的野兽吞噬着眼前的一切。"
        ];
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = "阶段：" + phaseNames[this.m.Phase] + "\n" + phaseDescs[this.m.Phase] }
        ];
    }
});
