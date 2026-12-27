// ================================================================
// ai_bp_ghoul_devour — AI Behavior для каннибализма гуля-босса.
// Гуль в отчаянии (ранен, нет трупов и врагов рядом) жрёт соседнего
// союзного гуля, чтобы исцелиться. Self/ally-targeted способность.
// ================================================================
this.ai_bp_ghoul_devour <- this.inherit("scripts/ai/tactical/behavior", {
    m = {
        PossibleSkills = ["actives.ghoul_boss_devour_ally"],
        Skill = null,
        TargetTile = null
    },

    function create()
    {
        this.m.ID = this.Const.AI.Behavior.ID.BP_GhoulDevour;
        this.m.Order = this.Const.AI.Behavior.Order.BP_GhoulDevour;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        this.m.TargetTile = null;
        local score = this.getProperties().BehaviorMult[this.m.ID];

        if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP)
            return this.Const.AI.Behavior.Score.Zero;

        if (_entity.getMoraleState() == this.Const.MoraleState.Fleeing)
            return this.Const.AI.Behavior.Score.Zero;

        // Жрёт своего, если HP не максимальный — даже при потере 1 HP.
        // (По задумке: гуль кидается на своих ради «жизни» существа, бой хаотичнее.)
        if (_entity.getHitpoints() >= _entity.getHitpointsMax())
            return this.Const.AI.Behavior.Score.Zero;

        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return this.Const.AI.Behavior.Score.Zero;

        local myTile = _entity.getTile();

        // Есть ли рядом труп (его выгоднее сожрать) и враг (его можно атаковать).
        local corpseNear = false;
        local enemyNear = false;
        local victimTile = null;
        for (local i = 0; i < 6; i++)
        {
            if (!myTile.hasNextTile(i)) continue;
            local nt = myTile.getNextTile(i);
            if (nt.IsCorpseSpawned) corpseNear = true;
            if (!nt.IsOccupiedByActor) continue;
            local e = nt.getEntity();
            if (e == null || !e.isAlive() || e.isDying()) continue;
            if (!e.isAlliedWith(_entity))
            {
                enemyNear = true;
            }
            else if (victimTile == null && e.getID() != _entity.getID()
                     && e.getFlags().has("ghoul") && this.m.Skill.isUsableOn(nt, myTile))
            {
                victimTile = nt;  // союзный гуль, которого можно сожрать
            }
        }

        // Некого жрать из своих — выходим.
        if (victimTile == null)
            return this.Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = victimTile;
        score = score * this.getFatigueScoreMult(this.m.Skill);

        // Базовый приоритет ВЫСОКИЙ — гуль одержим пожиранием своих, даже при
        // лёгкой ране и даже когда рядом враг (по задумке: хаотичное существо).
        local hpPctMissing = 1.0 - (_entity.getHitpoints().tofloat() / _entity.getHitpointsMax());
        local finalScore = this.Const.AI.Behavior.Score.BP_GhoulDevour * score * (3.0 + hpPctMissing);

        // Труп рядом — предпочитаем сожрать его (своего бережём): сильно снижаем
        // приоритет пожирания союзника. Это совпадает с дизайн-решением.
        if (corpseNear) finalScore *= 0.35;
        // Враг рядом — НЕ штрафуем: гуль предпочитает кинуться на своего
        // ("чаще жрать своего, хаотично"), не отвлекаясь на врага.

        this.logInfo("black_pyramid | ai_bp_ghoul_devour: EVALUATED (corpse=" + corpseNear
            + " enemy=" + enemyNear + " score=" + finalScore + ")");

        return finalScore;
    }

    function onExecute( _entity )
    {
        if (this.m.IsFirstExecuted)
        {
            this.getAgent().adjustCameraToTarget(this.m.TargetTile);
            this.m.IsFirstExecuted = false;
            return false;
        }

        if (this.m.TargetTile != null)
            this.m.Skill.use(this.m.TargetTile);

        if (!_entity.isHiddenToPlayer())
        {
            this.getAgent().declareAction();
            this.getAgent().declareEvaluationDelay(1000);
        }

        this.m.Skill = null;
        this.m.TargetTile = null;
        return true;
    }
});
