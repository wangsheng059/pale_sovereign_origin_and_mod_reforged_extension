// ИИ-агент волка-босса — Вожак стаи.
//
// Три режима поведения:
//
// ЗАЩИТА СТАИ (союзник ранен < 40% или в белом флаге):
//   Волк переключает приоритет целей на врагов рядом с этим союзником.
//   Одновременно рычит если может — поднимает мораль, демотивирует врагов.
//   LineBreaker в этот момент ниже — важнее помочь своим.
//
// ПРОРЫВ (все в порядке):
//   LineBreaker максимальный — ломится в центр строя.
//   Рычит только профилактически если кто-то шатается.
//
// ЯРОСТЬ (сам ранен < 40%):
//   Берсерк — атака и LineBreaker ещё выше, отступление минимальное.
//   Вожак не убегает, он становится опаснее.

this.direwolf_champion_agent <- this.inherit("scripts/ai/tactical/agents/direwolf_agent", {
    m = {
        WarcrySkill    = null,
        PackAllyInDanger = null   // кешируем союзника в опасности
    },

    function create()
    {
        this.direwolf_agent.create();

        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 2.4;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 9.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.2;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.4;
        // Прорыв строя — фирменная фишка вожака. Высокий мульт, чтобы AI
        // выбирал его, когда есть смысл пробиться к задней цели (стрелку).
        // Раньше LineBreaker=3.5 против AttackDefault=14 — прорыв почти не
        // выбирался (за бой 1 раз). Теперь приоритет прорыва выше укуса.
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.LineBreaker]   = 12.0;
        this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.BP_DirewolfHowl] = 2.0;

        // Любит центр строя, не фланги
        this.m.Properties.EngageFlankingMult                  = 0.5;
        this.m.Properties.EngageTargetMultipleOpponentsMult   = 2.8;
        this.m.Properties.EngageTargetAlreadyBeingEngagedMult = 1.4;
        this.m.Properties.EngageLockDownTargetMult            = 2.0;
        this.m.Properties.PreferCarefulEngage                 = false;
    }

    function onAddBehaviors()
    {
        this.direwolf_agent.onAddBehaviors();

        // Прорыв строя — ванильный ai_line_breaker behavior (как у orc_warlord).
        // Его дефолтный PossibleSkills = ["actives.line_breaker"]; пушим туда наш
        // ID, чтобы behavior увидел волчий скилл (так же Reforged пушит свои).
        local lb = this.new("scripts/ai/tactical/behaviors/ai_line_breaker");
        lb.m.PossibleSkills.push("actives.direwolf_line_breaker");
        this.addBehavior(lb);
        this.logInfo("black_pyramid | direwolf agent: ai_line_breaker ADDED (+direwolf skill)");

        // Рык вожака — через настоящий AI-behavior.
        this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_bp_direwolf_howl"));

        // Прорыв ИЗ ОКРУЖЕНИЯ — собственный behavior (ванильный ai_line_breaker
        // не прорывается «в пустоту» ради побега). Активируется при 4+ врагах
        // вплотную и явно бьёт line_breaker по врагу со свободной клеткой за ним.
        this.addBehavior(this.new("scripts/ai/tactical/behaviors/ai_bp_direwolf_escape"));
        this.logInfo("black_pyramid | direwolf agent: escape behavior ADDED");
    }

    function onInit()
    {
        this.direwolf_agent.onInit();
        this.m.WarcrySkill = this.getActor().getSkills().getSkillByID("actives.direwolf_warcry");
    }

    // Ищет союзника в опасности: ранен < 40% HP или в белом флаге,
    // и рядом с ним есть враг в ZoC.
    function _findAllyInDanger( _actor )
    {
        local entities = this.Tactical.Entities.getInstancesOfFaction(_actor.getFaction());

        foreach (e in entities)
        {
            if (e.getID() == _actor.getID()) continue;
            if (!e.isAlive() || e.isDying()) continue;

            local isFleeing  = e.getMoraleState() == this.Const.MoraleState.Fleeing;
            local isWounded  = e.getHitpoints() * 1.0 / e.getHitpointsMax() < 0.40;

            if (!isFleeing && !isWounded) continue;

            // Есть ли рядом враг который его держит?
            if (e.getTile().hasZoneOfOccupationOtherThan(e.getAlliedFactions()))
            {
                return e;
            }
        }

        return null;
    }

    // Ищет врага стоящего рядом с _ally (в ZoC дистанция 1).
    function _findThreatNearAlly( _ally )
    {
        local allyTile = _ally.getTile();
        local enemies  = this.Tactical.Entities.getInstancesOfFaction(this.Const.Faction.Enemy);
        local bestThreat = null;
        local bestScore  = 0.0;

        foreach (e in enemies)
        {
            if (!e.isAlive() || e.isDying()) continue;
            if (allyTile.getDistanceTo(e.getTile()) > 1) continue;

            // Предпочитаем того кто ближе к нам — чтобы волк мог дотянуться
            local distToWolf = this.getActor().getTile().getDistanceTo(e.getTile());
            local score = 10.0 - distToWolf;

            if (score > bestScore)
            {
                bestScore  = score;
                bestThreat = e;
            }
        }

        return bestThreat;
    }

    // Считает врагов вплотную (в 6 соседних клетках). Используется для
    // определения окружения — когда вожака зажали, он прорывается наружу.
    function _countSurroundingEnemies( _actor )
    {
        local tile = _actor.getTile();
        if (tile == null) return 0;
        local count = 0;
        for (local i = 0; i < 6; i++)
        {
            if (!tile.hasNextTile(i)) continue;
            local nt = tile.getNextTile(i);
            if (!nt.IsOccupiedByActor) continue;
            local e = nt.getEntity();
            if (e == null || !e.isAlive() || e.isDying()) continue;
            if (!e.isAlliedWith(_actor)) count++;
        }
        return count;
    }

    function onUpdate()
    {
        local actor  = this.getActor();
        local hpPct  = actor.getHitpoints() * 1.0 / actor.getHitpointsMax();
        local selfWounded = hpPct < 0.40;

        // ── Кешируем скилл рыка ─────────────────────────────────
        if (this.m.WarcrySkill == null)
        {
            this.m.WarcrySkill = actor.getSkills().getSkillByID("actives.direwolf_warcry");
        }

        // ── Ищем союзника в опасности ────────────────────────────
        local allyInDanger = this._findAllyInDanger(actor);
        this.m.PackAllyInDanger = allyInDanger;

        if (allyInDanger != null)
        {
            // ── РЕЖИМ ЗАЩИТЫ СТАИ ────────────────────────────────
            // (Рык теперь авто-срабатывает в direwolf_warcry.onTurnStart,
            //  здесь его НЕ вызываем — WarcrySkill.use() через agent.onUpdate
            //  движком не исполнялся.)

            // Переключаем Target Priority на угрозу рядом с союзником.
            // Повышаем FinishOpponent (добить/прогнать угрозу) и снижаем
            // случайность — волк целенаправленно идёт к нужному врагу.
            this.m.Properties.TargetPriorityFinishOpponentMult = 8.0;
            this.m.Properties.TargetPriorityHitpointsMult      = 0.1;
            this.m.Properties.TargetPriorityRandomMult         = 0.0;
            this.m.Properties.TargetPriorityFleeingMult        = 0.1;

            // В защите прорыв тоже полезен — пробиться к угрожающему союзнику стрелку.
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.LineBreaker]   = 8.0;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 10.0;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 3.0;

            // Хотим дотянуться до угрозы — меняем EngageRange шире
            this.m.Properties.EngageRangeMin   = 1;
            this.m.Properties.EngageRangeMax   = 3;
            this.m.Properties.EngageRangeIdeal = 1;
            this.m.Properties.EngageTargetMultipleOpponentsMult   = 1.0;
            this.m.Properties.EngageTargetAlreadyBeingEngagedMult = 2.5;
        }
        else
        {
            // ── РЕЖИМ ПРОРЫВА (все в порядке) ────────────────────
            // Проверяем, шатается ли кто-то — это влияет только на
            // приоритет LineBreaker ниже. Сам рык авто-срабатывает в
            // direwolf_warcry.onTurnStart (не через agent).
            local needsRoar = false;
            {
                local entities = this.Tactical.Entities.getInstancesOfFaction(actor.getFaction());
                foreach (e in entities)
                {
                    if (e.getID() == actor.getID()) continue;
                    if (e.getMoraleState() <= this.Const.MoraleState.Wavering)
                    {
                        needsRoar = true;
                        break;
                    }
                }
            }

            // Восстанавливаем нормальные Target Priority
            this.m.Properties.TargetPriorityFinishOpponentMult = 3.0;
            this.m.Properties.TargetPriorityHitpointsMult      = 0.25;
            this.m.Properties.TargetPriorityRandomMult         = 0.0;
            this.m.Properties.TargetPriorityFleeingMult        = 0.5;

            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.LineBreaker]   = needsRoar ? 8.0 : 12.0;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] = 9.0;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.EngageMelee]   = 2.4;

            this.m.Properties.EngageRangeMin   = 1;
            this.m.Properties.EngageRangeMax   = 1;
            this.m.Properties.EngageRangeIdeal = 1;
            this.m.Properties.EngageTargetMultipleOpponentsMult   = 2.8;
            this.m.Properties.EngageTargetAlreadyBeingEngagedMult = 1.4;
        }

        // ── ЯРОСТЬ (сам ранен) ───────────────────────────────────
        // Накладывается поверх любого режима — вожак не отступает, он злеет
        if (selfWounded)
        {
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]          = 0.1;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat]       = 0.1;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] =
                this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.AttackDefault] * 1.4;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.LineBreaker]   =
                this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.LineBreaker] * 1.5;
        }
        else
        {
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Flee]    = 0.2;
            this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.Retreat] = 0.4;
        }

        // ── ОКРУЖЕНИЕ ────────────────────────────────────────────
        // Прорыв из окружения теперь обрабатывает отдельный behavior
        // ai_bp_direwolf_escape (он напрямую бьёт line_breaker по врагу со
        // свободной клеткой за ним). Здесь мульты НЕ трогаем — ванильный буст
        // «в пустоту» не работал (17 детектов -> 2 прорыва).

        this.direwolf_agent.onUpdate();
    }
});
