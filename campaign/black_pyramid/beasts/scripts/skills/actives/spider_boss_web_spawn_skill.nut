// ================================================================
// Spider Boss — Web Spawn Skill (behavior-driven)
//
// Active self-targeted skill. Используется НАСТОЯЩЕЙ AI-системой через
// behavior ai_bp_spider_spawn (см. m.AIBehaviorID). Это точная копия
// паттерна Reforged rf_ancestral_summons (скилл + behavior + agent).
//
// Phase 1: спавнит до 2 паучков за ход (янтарные миньоны).
// DEATH THROES: спавнит 1 элитного красного паука за ход (всего 3 за бой).
//
// Спавн синхронный в onUse — AI явно тратит действие на способность,
// паук в этот момент не двигается, паучки появляются вокруг матки.
// ================================================================

this.spider_boss_web_spawn_skill <- this.inherit("scripts/skills/skill", {
    m = {
        SpawnsThisTurn = 0,
        SpawnTargetThisTurn = 0  // сколько решено заспавнить в этот ход (рандом 1-3)
    },

    function create()
    {
        this.m.ID = "actives.spider_boss_web_spawn";
        this.m.Name = "孵化子嗣";
        this.m.Description = "蛛后把一个蛛网茧抛到地上。片刻之后，一只幼蛛从中爬了出来。";
        this.m.Icon = "skills/active_114.png";
        this.m.IconDisabled = "skills/active_114.png";
        this.m.Overlay = "active_114";
        this.m.SoundOnUse = [
            "sounds/enemies/dlc2/giant_spider_shoot_net_hit_01.wav",
            "sounds/enemies/dlc2/giant_spider_shoot_net_hit_02.wav",
            "sounds/enemies/dlc2/giant_spider_shoot_net_hit_03.wav"
        ];
        this.m.Type = this.Const.SkillType.Active;
        this.m.Order = this.Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsHidden = false;
        this.m.IsSerialized = true;
        // Низкие затраты: один "бросок паутины" дёшев, чтобы матка успевала
        // плодить до 3 за ход и ещё иногда кусаться. Списываются в onUse
        // ОДИН раз за активацию (не за каждого паучка).
        this.m.ActionPointCost = 2;
        this.m.FatigueCost = 5;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.AIBehaviorID = this.Const.AI.Behavior.ID.BP_SpiderSpawn;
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
        this.m.SpawnsThisTurn = 0;
        this.m.SpawnTargetThisTurn = 0;
    }

    function bpHasFreeTile( _actor )
    {
        if (_actor == null || _actor.getTile() == null) return false;
        return this._getFreeTile(_actor) != null;
    }

    function isUsable()
    {
        local actor = this.getContainer().getActor();
        if (actor == null || !actor.isAlive() || actor.isDying()) return false;
        if (actor.getTile() == null) return false;

        local props = actor.getCurrentProperties();
        if (props.IsStunned || props.IsRooted) return false;
        if (actor.getSkills().getSkillByID("effects.sleeping") != null) return false;

        // Белый флаг (паника/бегство) — матка не плодит вообще, ни обычных,
        // ни красных. По дизайну: подняла белый флаг -> только спасается.
        if (actor.getMoraleState() == this.Const.MoraleState.Fleeing) return false;

        // Только вплотную: нет соседнего свободного тайла — нет спавна.
        if (this._getFreeTile(actor) == null) return false;

        local phases = actor.getSkills().getSkillByID("effects.spider_boss_phases");
        if (phases == null) return false;
        local phase = phases.getPhase();

        if (phase >= 2)
        {
            // DEATH THROES: красные пауки (рандом 1-2 за ход в onUse).
            local left = phases.getEliteSpawnsLeft();
            if (left <= 0)
            {
                this.logInfo("black_pyramid | spider skill: phase2 but EliteSpawnsLeft=0 -> not usable");
                return false;
            }
            // До 2 красных за ход.
            if (this.m.SpawnsThisTurn >= 2)
                return false;
            this.logInfo("black_pyramid | spider skill: phase2 USABLE (elite left=" + left + ")");
        }
        else
        {
            // Phase 1: лимит до 2 за ход (рандом 1-2 разыгрывается в onUse).
            if (this.m.SpawnsThisTurn >= 2) return false;
        }

        return this.skill.isUsable();
    }

    // Targeted-скилл: цель валидна, если это свободный соседний тайл.
    function onVerifyTarget( _originTile, _targetTile )
    {
        if (_targetTile == null) return false;
        if (!_targetTile.IsEmpty) return false;
        if (_targetTile.IsOccupiedByActor) return false;
        return true;
    }

    // Собирает свободные СОСЕДНИЕ тайлы (только вплотную, радиус 1).
    // Радиус НЕ расширяем: если в упор места нет — спавна нет (по ТЗ).
    function _collectFreeTiles( _actor )
    {
        local tile = _actor.getTile();
        local result = [];
        if (tile == null) return result;

        foreach (next in this.MSU.Tile.getNeighbors(tile))
        {
            if (next == null) continue;
            if (!next.IsEmpty) continue;
            if (next.IsOccupiedByActor) continue;
            if (this.Math.abs(next.Level - tile.Level) > 1) continue;
            result.push(next);
        }
        return result;
    }

    // Возвращает случайный свободный соседний тайл (или null).
    function _getFreeTile( _actor )
    {
        local candidates = this._collectFreeTiles(_actor);
        if (candidates.len() == 0) return null;
        return candidates[this.Math.rand(0, candidates.len() - 1)];
    }

    // Возвращает до _count РАЗНЫХ свободных соседних тайлов.
    function _getFreeTiles( _actor, _count )
    {
        local candidates = this._collectFreeTiles(_actor);
        for (local i = candidates.len() - 1; i > 0; i--)
        {
            local j = this.Math.rand(0, i);
            local tmp = candidates[i]; candidates[i] = candidates[j]; candidates[j] = tmp;
        }

        local result = [];
        foreach (t in candidates)
        {
            if (result.len() >= _count) break;
            result.push(t);
        }
        return result;
    }

    // Вызывается AI-behavior (ai_bp_spider_spawn.onExecute). Спавн синхронный.
    function onUse( _user, _targetTile )
    {
        local phases = _user.getSkills().getSkillByID("effects.spider_boss_phases");
        if (phases == null) return false;
        local phase = phases.getPhase();

        local spawnElite = (phase >= 2 && phases.getEliteSpawnsLeft() > 0);

        local toSpawn;
        if (spawnElite)
        {
            // DEATH THROES: рандом 1-2 красных за активацию, но не больше:
            //   - остатка лимита за ход (2),
            //   - оставшихся элитных за бой (EliteSpawnsLeft).
            local perTurnLeft = 2 - this.m.SpawnsThisTurn;
            if (perTurnLeft <= 0) return false;
            local battleLeft = phases.getEliteSpawnsLeft();
            local roll = this.Math.rand(1, 2);
            toSpawn = roll;
            if (toSpawn > perTurnLeft) toSpawn = perTurnLeft;
            if (toSpawn > battleLeft) toSpawn = battleLeft;
        }
        else
        {
            // Phase 1: рандом 1-2, но не больше остатка лимита за ход (2).
            local perTurnLeft = 2 - this.m.SpawnsThisTurn;
            if (perTurnLeft <= 0) return false;
            local roll = this.Math.rand(1, 2);
            toSpawn = roll;
            if (toSpawn > perTurnLeft) toSpawn = perTurnLeft;
        }
        if (toSpawn <= 0) return false;

        local tiles = this._getFreeTiles(_user, toSpawn);
        if (tiles.len() == 0) return false;

        // Event log
        if (!_user.isHiddenToPlayer())
            this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(_user) + " 孵出了自己的子嗣！");

        // Спавним по одному с задержкой 600мс между каждым (как в старых версиях).
        // Матка во время onUse не двигается (это её действие) — рассинхрона нет.
        local idx = 0;
        foreach (t in tiles)
        {
            local delay = idx * 600;
            local tag = {
                Boss     = _user,
                Tile     = t,
                IsElite  = spawnElite,
                Phases   = phases,
                Skill    = this
            };
            if (delay <= 0)
            {
                // первый — сразу
                this._doSpawn(tag);
            }
            else
            {
                this.Time.scheduleEvent(this.TimeUnit.Virtual, delay, this._doSpawn, tag);
            }
            idx++;
        }

        this.logInfo("black_pyramid | Spider boss web spawn used (phase " + phase
            + ", rolled " + tiles.len() + (spawnElite ? " ELITE" : " spiderling(s)") + ")");
        return true;
    }

    // Спавн одного существа (вызывается сразу или по таймеру).
    function _doSpawn( _tag )
    {
        local boss = _tag.Boss;
        if (boss == null || !boss.isAlive() || boss.isDying()) return;

        local t = _tag.Tile;
        // Тайл мог занятьcя за время задержки — проверяем заново.
        if (t == null || !t.IsEmpty || t.IsOccupiedByActor)
        {
            // ищем запасной свободный тайл
            t = _tag.Skill._getFreeTile(boss);
            if (t == null) return;
        }

        // Звук на каждого
        if (_tag.Skill.m.SoundOnUse.len() > 0)
            this.Sound.play(_tag.Skill.m.SoundOnUse[this.Math.rand(0, _tag.Skill.m.SoundOnUse.len() - 1)],
                this.Const.Sound.Volume.Skill, boss.getPos());

        // Партиклы паутины
        if (t.IsVisibleForPlayer && this.Const.Tactical.RaiseUndeadParticles.len() != 0)
        {
            for (local i = 0; i < this.Const.Tactical.RaiseUndeadParticles.len(); i++)
            {
                this.Tactical.spawnParticleEffect(true,
                    this.Const.Tactical.RaiseUndeadParticles[i].Brushes, t,
                    this.Const.Tactical.RaiseUndeadParticles[i].Delay,
                    this.Const.Tactical.RaiseUndeadParticles[i].Quantity,
                    this.Const.Tactical.RaiseUndeadParticles[i].LifeTimeQuantity,
                    this.Const.Tactical.RaiseUndeadParticles[i].SpawnRate,
                    this.Const.Tactical.RaiseUndeadParticles[i].Stages);
            }
        }

        if (_tag.IsElite)
        {
            if (_tag.Phases.getEliteSpawnsLeft() <= 0) return;
            _tag.Skill._spawnEliteSpider(boss, t);
            _tag.Phases.onEliteSpawned();
        }
        else
        {
            _tag.Skill._spawnSpiderling(boss, t);
        }
        _tag.Skill.m.SpawnsThisTurn++;
    }

    function _spawnSpiderling( _boss, _tile )
    {
        if (!_tile.IsEmpty) return;

        local entity;
        try
        {
            entity = this.Tactical.spawnEntity("scripts/entity/tactical/enemies/spider", _tile.Coords);
        }
        catch (e)
        {
            this.logError("black_pyramid | Spider spawnEntity error: " + e);
            if (!_tile.IsEmpty && _tile.getEntity() != null) entity = _tile.getEntity();
            else return;
        }
        if (entity == null) return;

        entity.setFaction(_boss.getFaction());

        local amberColor = this.createColor("#ffe680");
        foreach (spriteName in ["body", "head", "legs_back", "legs_front"])
        {
            local spr = entity.getSprite(spriteName);
            spr.Color = amberColor;
            spr.Alpha = 190;
        }

        entity.setSize(this.Math.rand(55, 65) * 0.01);

        local p = entity.getBaseProperties();
        p.Hitpoints        = 25;
        p.MeleeSkill       = 40;
        p.MeleeDefense     = 10;
        p.DamageDirectMult *= 0.4;
        p.Bravery          = 200;

        entity.getFlags().add("isSpiderlingMinion");
        this.logInfo("black_pyramid | Spider boss spawned spiderling");
    }

    function _spawnEliteSpider( _boss, _tile )
    {
        if (!_tile.IsEmpty) return;

        local entity;
        try
        {
            entity = this.Tactical.spawnEntity("scripts/entity/tactical/enemies/spider", _tile.Coords);
        }
        catch (e)
        {
            this.logError("black_pyramid | Elite spider spawnEntity error: " + e);
            if (!_tile.IsEmpty && _tile.getEntity() != null) entity = _tile.getEntity();
            else return;
        }
        if (entity == null) return;

        entity.setFaction(_boss.getFaction());
        entity.setSize(this.Math.rand(70, 85) * 0.01);

        entity.m.AIAgent = this.new("scripts/ai/tactical/agents/elite_spider_agent");
        entity.m.AIAgent.setActor(entity);

        entity.getSprite("body").setBrush("bust_spider_body_06");
        entity.getSprite("head").setBrush("bust_spider_head_06");
        entity.getSprite("legs_back").setBrush("bust_spider_legs_back_06");
        entity.getSprite("legs_front").setBrush("bust_spider_legs_front_06");
        entity.getSprite("injury").setBrush("bust_spider_06_injured");

        local p = entity.getBaseProperties();
        p.ActionPoints     = 12;
        p.Hitpoints        = 300;
        p.MeleeSkill       = 85;
        p.MeleeDefense     = 40;
        p.DamageDirectMult *= 1.8;
        p.Bravery          = 300;

        entity.m.ActionPoints = p.ActionPoints;

        entity.getFlags().add("isEliteSpiderMinion");
        this.logInfo("black_pyramid | Spider boss spawned elite spider");
    }
});
