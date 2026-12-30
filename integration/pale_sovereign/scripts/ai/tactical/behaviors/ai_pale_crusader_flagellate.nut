// T2 Penitent Monk self-buff AI: Flagellate (2 AP / 0 Fat) when fatigued >= 45%, bleeding/poisoned, or entering melee without Fervor.
this.ai_pale_crusader_flagellate <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        PossibleSkills = ["actives.pale_crusader_flagellate"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderFlagellate;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderFlagellate;
        this.m.IsThreaded = true;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing || _entity.getHitpoints() <= 24)
            return ::Const.AI.Behavior.Score.Zero;
        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return ::Const.AI.Behavior.Score.Zero;

        yield null;
        local sk = _entity.getSkills();
        local hasDebuff = sk.hasSkill("effects.bleeding") || sk.hasSkill("effects.poison") || sk.hasSkill("effects.spider_poison") || sk.hasSkill("effects.goblin_poison");
        local hasFervor = sk.hasSkill("effects.pale_crusader_flagellate_fervor");
        local fatPct = _entity.getFatiguePct();

        local nearEnemy = false;
        local myTile = _entity.getTile();
        foreach (op in this.getAgent().getKnownOpponents())
        {
            if (op.Actor != null && !::MSU.isNull(op.Actor) && op.Actor.isAlive() && op.Actor.isPlacedOnMap()
                && ::PaleSovereign.Mounts.AI.isTileVisibleForAI(_entity,op.Actor.getTile()) && myTile.getDistanceTo(op.Actor.getTile()) <= 3)
            {
                nearEnemy = true;
                break;
            }
        }

        if (!hasDebuff && fatPct < 0.45 && (hasFervor || !nearEnemy))
            return ::Const.AI.Behavior.Score.Zero;

        return ::Const.AI.Behavior.Score.PaleCrusaderFlagellate * this.getProperties().BehaviorMult[this.m.ID];
    }

    function onExecute( _entity )
    {
        if (this.m.Skill == null)
            return true;
        if (this.m.IsFirstExecuted)
        {
            this.getAgent().adjustCameraToTarget(_entity.getTile());
            this.m.IsFirstExecuted = false;
            return false;
        }
        if (this.m.Skill.use(_entity.getTile()))
        {
            if (!_entity.isHiddenToPlayer())
            {
                this.getAgent().declareAction();
                this.getAgent().declareEvaluationDelay();
            }
        }
        this.m.Skill = null;
        return true;
    }
});
