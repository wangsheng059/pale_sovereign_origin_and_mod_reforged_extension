// T3 Priest & T4 High Priest Holy Fire Chastisement AI: targets high-threat undead/enemies and unconsumed corpse clusters.
this.ai_pale_crusader_sanctify <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PossibleSkills = ["actives.pale_crusader_sanctify"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderSanctify;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderSanctify;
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
        local myTile = _entity.getTile();
        local bestTile = null;
        local bestScore = -1.0;

        foreach (op in this.getAgent().getKnownOpponents())
        {
            local t = op.Actor;
            if (t == null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || !t.isPlacedOnMap())
                continue;
            local tile = t.getTile();
            if (!this.m.Skill.isUsableOn(tile))
                continue;
            local score = 60.0 + (1.0 - t.getHitpointsPct()) * 40.0;
            if (::PaleSovereign.isUndeadTarget(t))
                score += 45.0;
            if (::PaleSovereign.isGhost(t) || t.getCurrentProperties().getMeleeDefense() >= 25)
                score += 35.0;
            if (this.m.Skill.isPurifiableCorpseTile(tile))
                score += 40.0;
            if (this.m.Skill.m.IsHighPriest)
            {
                for (local d = 0; d < 6; ++d)
                {
                    if (tile.hasNextTile(d) && this.m.Skill.isPurifiableCorpseTile(tile.getNextTile(d)))
                        score += 22.0;
                }
            }
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = tile;
            }
        }

        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        return ::Const.AI.Behavior.Score.PaleCrusaderSanctify * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
