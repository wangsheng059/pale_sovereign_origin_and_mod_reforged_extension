// T4 High Priest & Boss Cardinal priority emergency heal (< 65% HP Crusader elites).
this.ai_pale_crusader_redemption <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PossibleSkills = ["actives.pale_crusader_redemption"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderRedemption;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderRedemption;
        this.m.IsThreaded = true;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        this.m.TargetTile = null;
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing)
            return ::Const.AI.Behavior.Score.Zero;
        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return ::Const.AI.Behavior.Score.Zero;

        yield null;
        local bestTile = null;
        local bestScore = -1.0;
        foreach (a in this.getAgent().getKnownAllies())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            local tile = a.getTile();
            if (a.getHitpointsPct() >= 0.65 || !this.m.Skill.isUsableOn(tile))
                continue;
            local missing = a.getHitpointsMax() - a.getHitpoints();
            local score = missing * 1.5 + a.getXPValue() * 0.12;
            if (a.getSkills().hasSkill("effects.bleeding") || a.getSkills().hasSkill("effects.poison"))
                score += 35.0;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = tile;
            }
        }
        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        return ::Const.AI.Behavior.Score.PaleCrusaderRedemption * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
    }

    function onExecute( _entity )
    {
        if (this.m.TargetTile == null || this.m.Skill == null)
            return true;

        if (this.m.IsFirstExecuted)
        {
            if (this.m.TargetTile.IsVisibleForPlayer && _entity.isHiddenToPlayer())
            {
                _entity.setDiscovered(true);
                _entity.getTile().addVisibilityForFaction(::Const.Faction.Player);
            }
            this.getAgent().adjustCameraToTarget(this.m.TargetTile);
            this.m.IsFirstExecuted = false;
            return false;
        }

        if (this.m.Skill.use(this.m.TargetTile))
        {
            if (!_entity.isHiddenToPlayer() || this.m.TargetTile.IsVisibleForPlayer)
            {
                this.getAgent().declareAction();
                this.getAgent().declareEvaluationDelay();
            }
        }
        this.m.Skill = null;
        this.m.TargetTile = null;
        return true;
    }

});
