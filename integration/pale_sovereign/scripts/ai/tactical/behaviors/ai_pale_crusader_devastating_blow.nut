// AI driver for BGP 2H "毁灭一击 / 毁灭横扫" on T4 Paladin Exemplars & Boss Grandmaster Valerian.
this.ai_pale_crusader_devastating_blow <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
        PossibleSkills = [
            "actives.bgp_devastating_sweep",
            "actives.bgp_devastating_blow"
        ],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderDevastatingBlow;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderDevastatingBlow;
        this.m.IsThreaded = true;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        this.m.TargetTile = null;
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing)
            return ::Const.AI.Behavior.Score.Zero;

        local sweep = _entity.getSkills().getSkillByID("actives.bgp_devastating_sweep");
        local single = _entity.getSkills().getSkillByID("actives.bgp_devastating_blow");
        local canSweep = sweep != null && sweep.isUsable();
        local canSingle = single != null && single.isUsable();
        if (!canSweep && !canSingle)
            return ::Const.AI.Behavior.Score.Zero;

        yield null;
        local myTile = _entity.getTile();
        local bestSkill = null;
        local bestTile = null;
        local bestScore = -1.0;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d))
                continue;
            local tile = myTile.getNextTile(d);
            if (!tile.IsOccupiedByActor || !::PaleSovereign.Mounts.AI.isTileVisibleForAI(_entity,tile))
                continue;
            local t = tile.getEntity();
            if (t == null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || t.isAlliedWith(_entity))
                continue;

            if (canSweep && sweep.isUsableOn(tile))
            {
                local extra = 0.0, ai=::PaleSovereign.Mounts.AI;
                foreach (side in sweep.getSweepTiles(_entity,tile))
                {
                    if (!ai.isTileVisibleForAI(_entity,side)) continue;
                    local second=side.getEntity();
                    if (!ai.isEntityValid(second)) continue;
                    local chance=ai.getKillChance(_entity,sweep,second);
                    extra+=::Math.minf(125.0,72.0*this.queryTargetValue(_entity,second,sweep))+chance*80;
                }
                if (extra>0.0)
                {
                    local sc = this.queryTargetValue(_entity, t, sweep) * 100.0 + extra;
                    if (sc > bestScore)
                    {
                        bestScore = sc;
                        bestTile = tile;
                        bestSkill = sweep;
                    }
                }
            }
            if (canSingle && single.isUsableOn(tile))
            {
                local sc2 = this.queryTargetValue(_entity, t, single) * 100.0 + 25.0;
                if (sc2 > bestScore)
                {
                    bestScore = sc2;
                    bestTile = tile;
                    bestSkill = single;
                }
            }
        }

        if (bestTile == null || bestSkill == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.Skill = bestSkill;
        this.m.TargetTile = bestTile;
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return ::Const.AI.Behavior.Score.PaleCrusaderDevastatingBlow * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
