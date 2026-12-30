// T3 Battle Monk Cleanse Ally AI: cleanses self and adjacent ally when afflicted by bleed/poison/fly_swarm/daze/root/fear.
this.ai_pale_crusader_cleanse <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
        PossibleSkills = ["actives.pale_crusader_cleanse_ally"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderCleanse;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderCleanse;
        this.m.IsThreaded = true;
        this.behavior.create();
    }

    function countAfflictions( _a )
    {
        local sk = _a.getSkills();
        local n = 0;
        foreach (id in ["effects.bleeding", "effects.spider_poison", "effects.goblin_poison", "effects.poison", "effects.bgp_fly_swarm", "effects.dazed", "effects.rf_dazed", "effects.rooted", "effects.net", "effects.web", "effects.horrified", "effects.rf_grieving_malaise", "effects.pale_wail_shaken", "effects.pale_daunted"])
        {
            if (sk.hasSkill(id))
                ++n;
        }
        return n;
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
        local selfDebuffs = this.countAfflictions(_entity);
        local myTile = _entity.getTile();
        local bestTile = null;
        local bestScore = -1.0;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d))
                continue;
            local tile = myTile.getNextTile(d);
            if (!tile.IsOccupiedByActor || !this.m.Skill.isUsableOn(tile))
                continue;
            local a = tile.getEntity();
            local totalDebuffs = selfDebuffs + this.countAfflictions(a);
            if (totalDebuffs <= 0)
                continue;
            local score = totalDebuffs * 55.0 + a.getXPValue() * 0.08;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = tile;
            }
        }

        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return ::Const.AI.Behavior.Score.PaleCrusaderCleanse * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
    }

    function onExecute( _entity )
    {
        if (!::PaleSovereign.Mounts.AI.crusaderTargetValid(_entity,this.m))
        {
            this.m.TargetTile = null;
            this.m.Skill = null;
            return true;
        }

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
