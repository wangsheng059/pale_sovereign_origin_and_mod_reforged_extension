this.direwolf_warcry <- this.inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0  // ходов до следующего возможного рыка
    },

    function create()
    {
        this.m.ID = "actives.direwolf_warcry";
        this.m.Name = "头狼咆哮";
        this.m.Description = "一声震得骨头发颤的咆哮，凝聚起整个狼群。因恐惧而崩溃的友方狼群或许能重新鼓起勇气。敌人的士气会受到削弱。";
        // Иконка изначально была skills/active_wolf_warcry.png, но такого файла
        // в моде нет → пустой слот. Беру ванильную «Howl» (вой) — по смыслу та же.
        this.m.Icon = "skills/active_141.png";
        this.m.IconDisabled = "skills/active_141.png";
        this.m.Overlay = "active_141";
        this.m.SoundOnUse = [
            "sounds/enemies/wolf_idle_00.wav",
            "sounds/enemies/wolf_idle_01.wav",
            "sounds/enemies/wolf_idle_02.wav",
            "sounds/enemies/wolf_idle_03.wav",
            "sounds/enemies/wolf_idle_04.wav",
            "sounds/enemies/wolf_idle_06.wav",
            "sounds/enemies/wolf_idle_07.wav",
            "sounds/enemies/wolf_idle_08.wav",
            "sounds/enemies/wolf_idle_09.wav"
        ];
        this.m.Type = this.Const.SkillType.Active;
        this.m.Order = this.Const.SkillOrder.Any;
        this.m.IsActive = true;
        this.m.IsIgnoredAsAOO = true;
        // Конфигурация ровно как у рабочего rf_hold_steady (self-buff в Reforged):
        // НЕ Hidden (иначе AI selectSkill его не выберет), НЕ targeted, без range.
        // Используется behavior-ом на свой тайл (skill.use(self.getTile())).
        this.m.IsHidden = false;
        this.m.ActionPointCost = 2;
        this.m.FatigueCost = 10;
        // Привязка к AI-behavior ai_bp_direwolf_howl.
        this.m.AIBehaviorID = this.Const.AI.Behavior.ID.BP_DirewolfHowl;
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
        // Тикаем кулдаун в начале хода вожака.
        if (this.m.CooldownLeft > 0)
            this.m.CooldownLeft--;
    }

    function isUsable()
    {
        local user = this.getContainer().getActor();
        if (user == null || !user.isAlive() || user.isDying()) return false;
        if (user.getTile() == null) return false;
        local props = user.getCurrentProperties();
        if (props.IsStunned || props.IsRooted) return false;
        if (user.getSkills().getSkillByID("effects.sleeping") != null) return false;
        // Кулдаун: рык не чаще раза в 3 хода (иначе AI спамит его 3-4 раза за ход).
        if (this.m.CooldownLeft > 0) return false;
        return this.skill.isUsable();
    }

    // Вызывается behavior-ом ai_bp_direwolf_howl.onExecute.
    function onUse( _user, _targetTile )
    {
        if (this.m.SoundOnUse.len() > 0)
            this.Sound.play(this.m.SoundOnUse[this.Math.rand(0, this.m.SoundOnUse.len() - 1)], this.Const.Sound.Volume.Skill, _user.getPos());

        if (!_user.isHiddenToPlayer())
            this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(_user) + " 发出了可怕的咆哮！");

        local tag = { User = _user };
        this.Time.scheduleEvent(this.TimeUnit.Virtual, 300, this.onDelayedEffect, tag);
        // Кулдаун 2 хода — рык раз в 2 хода (был 3).
        this.m.CooldownLeft = 2;
        this.logInfo("black_pyramid | Direwolf champion HOWLS (behavior-driven)");
        return true;
    }

    function onDelayedEffect( _tag )
    {
        local user = _tag.User;
        local userTile = user.getTile();
        local entities = this.Tactical.Entities.getAllInstances();

        foreach (faction in entities)
        {
            foreach (a in faction)
            {
                if (a.getID() == user.getID()) continue;

                local dist = a.getTile().getDistanceTo(userTile);
                local difficulty = 14 - dist * 2;

                if (a.isAlliedWith(user))
                {
                    local moraleState = a.getMoraleState();

                    if (moraleState == this.Const.MoraleState.Fleeing)
                    {
                        // Волк поднял белый флаг — вожак рычит, он может вернуться
                        // Принудительный чек на возврат к бою (difficulty выше — легче восстановиться)
                        a.checkMorale(2, difficulty + 4);

                        if (!a.isHiddenToPlayer())
                        {
                            this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(a) + " 听见头狼的咆哮，重新鼓起了勇气！");
                        }
                    }
                    else if (moraleState <= this.Const.MoraleState.Wavering)
                    {
                        // Шатается — укрепляем дух
                        a.checkMorale(1, difficulty + 2);
                    }

                    // Всем союзникам снимаем усталость
                    if (dist <= 3)
                    {
                        a.setFatigue(this.Math.max(0, a.getFatigue() - 25));
                    }
                }
                else
                {
                    // Враги: понижаем мораль в радиусе 5
                    if (dist <= 5)
                    {
                        a.checkMorale(-1, difficulty + 5);
                    }
                }
            }
        }
    }
});
