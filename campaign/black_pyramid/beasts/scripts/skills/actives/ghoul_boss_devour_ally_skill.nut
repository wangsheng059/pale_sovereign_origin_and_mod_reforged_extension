// ================================================================
// Ghoul Boss — Devour Ally
// The desperate boss devours a living allied ghoul to heal itself.
// Effect is similar to Gruesome Feast: full heal, remove injuries.
// Available only in Phase 3 (HP < 33%).
// The allied ghoul is killed instantly.
// ================================================================

this.ghoul_boss_devour_ally_skill <- this.inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.ghoul_boss_devour_ally";
        this.m.Name = "同类相食";
        this.m.Description = "走投无路之下，野兽转而对同类下口，吞食一名盟友来治愈伤势。";
        this.m.Icon = "skills/active_40.png";
        this.m.IconDisabled = "skills/active_40.png";
        this.m.Overlay = "active_40";
        this.m.SoundOnUse = [
            "sounds/enemies/gruesome_feast_01.wav",
            "sounds/enemies/gruesome_feast_02.wav",
            "sounds/enemies/gruesome_feast_03.wav"
        ];
        this.m.Type = this.Const.SkillType.Active;
        this.m.Order = this.Const.SkillOrder.UtilityTargeted + 1;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingActorPitch = true;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 15;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        // НЕ Hidden — иначе AI selectSkill его не выберет (проверено на пауке:
        // с IsHidden=true скилл всегда отвергался "selectSkill returned null").
        this.m.IsHidden = false;
        this.m.AIBehaviorID = this.Const.AI.Behavior.ID.BP_GhoulDevour;
    }

    function isUsable()
    {
        local actor = this.getContainer().getActor();
        if (actor == null || !actor.isAlive() || actor.isDying()) return false;
        local props = actor.getCurrentProperties();
        if (props.IsStunned || props.IsRooted) return false;
        if (actor.getSkills().getSkillByID("effects.sleeping") != null) return false;
        if (actor.getHitpoints() >= actor.getHitpointsMax()) return false;
        return this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile)) return false;

        local entity = _targetTile.getEntity();
        if (entity == null) return false;
        if (!entity.isAlive() || entity.isDying()) return false;

        local user = this.getContainer().getActor();

        // Must be an allied ghoul, not itself
        if (entity.getID() == user.getID()) return false;
        if (!entity.isAlliedWith(user)) return false;
        if (!entity.getFlags().has("ghoul")) return false;

        return true;
    }

    function onUse( _user, _targetTile )
    {
        local victim = _targetTile.getEntity();

        // Blood splatter on the tile
        for (local i = 0; i < this.Const.CorpsePart.len(); i++)
        {
            _targetTile.spawnDetail(this.Const.CorpsePart[i]);
        }

        local myTile = _user.getTile();
        for (local n = 2; n != 0; n--)
        {
            local decal = this.Const.BloodDecals[this.Const.BloodType.Red][
                this.Math.rand(0, this.Const.BloodDecals[this.Const.BloodType.Red].len() - 1)
            ];
            myTile.spawnDetail(decal);
        }

        // Feast particles
        if (_targetTile.IsVisibleForPlayer && this.Const.Tactical.GruesomeFeastParticles.len() != 0)
        {
            for (local i = 0; i < this.Const.Tactical.GruesomeFeastParticles.len(); i++)
            {
                this.Tactical.spawnParticleEffect(false,
                    this.Const.Tactical.GruesomeFeastParticles[i].Brushes,
                    _targetTile,
                    this.Const.Tactical.GruesomeFeastParticles[i].Delay,
                    this.Const.Tactical.GruesomeFeastParticles[i].Quantity,
                    this.Const.Tactical.GruesomeFeastParticles[i].LifeTimeQuantity,
                    this.Const.Tactical.GruesomeFeastParticles[i].SpawnRate,
                    this.Const.Tactical.GruesomeFeastParticles[i].Stages);
            }
        }

// Уничтожаем союзника с задержкой (как gruesome_feast): прямой kill() во время
        // AI-хода ломает UI, поэтому откладываем на виртуальный тик.
        // ВАЖНО: НЕ снимаем жертву с карты (removeFromMap) до kill(). Нахцерер в
        // onDeath делает `if (_tile == null) return` — если убить существо, уже
        // снятое с карты, его смерть не дообрабатывается и боец НЕ вычитается из
        // отряда: съеденный нахцерер остаётся "живым" для мира и всплывает новым
        // отрядом после боя. Оставляем жертву на тайле до самого kill(), чтобы
        // смерть прошла штатно (труп + вычет из отряда). Если отложенный kill по
        // краю не сработает — жертва просто останется обычным врагом на карте, а
        // не фантомом вне её.
        this.Time.scheduleEvent(this.TimeUnit.Virtual, 300, function(_tag) {
            local v = _tag.Victim, boss = _tag.Boss;
            if (!::Tactical.isActive() || v == null || ::MSU.isNull(v) || !v.isAlive() || v.isDying()
                || !v.isPlacedOnMap() || ::Tactical.getNavigator().isTravelling(v)) return;
            if (boss == null || ::MSU.isNull(boss) || !boss.isAlive() || boss.isDying() || !boss.isPlacedOnMap())
                boss = null;
            v.kill(boss, null, ::Const.FatalityType.Disemboweled);
        }, { Victim = victim, Boss = _user });

        // Heal boss to full, remove injuries
        _user.setHitpoints(_user.getHitpointsMax());
        local injuries = _user.getSkills().getAllSkillsOfType(this.Const.SkillType.Injury);
        foreach (inj in injuries)
        {
            inj.removeSelf();
        }
        _user.onUpdateInjuryLayer();

        // Morale boost
        _user.checkMorale(1, 20);

        this.logInfo("black_pyramid | Ghoul boss cannibalized ally: " + victim.getName()
            + " | HP restored to " + _user.getHitpoints() + "/" + _user.getHitpointsMax());
        return true;
    }
});
