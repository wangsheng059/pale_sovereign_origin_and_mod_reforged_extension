// T4 Paladin Exemplar & Boss Grandmaster Holy Smite AI (consumes 2 Holy Wrath stacks on adjacent priority enemy).
this.ai_pale_crusader_holy_smite <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
        PossibleSkills = ["actives.pale_crusader_holy_smite"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderHolySmite;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderHolySmite;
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
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d))
                continue;
            local tile = myTile.getNextTile(d);
            if (!tile.IsOccupiedByActor || !::PaleSovereign.Mounts.AI.isTileVisibleForAI(_entity,tile) || !this.m.Skill.isUsableOn(tile))
                continue;
            local t = tile.getEntity();
            local score = this.queryTargetValue(_entity, t, this.m.Skill) * 100.0;
            if (::PaleSovereign.isUndeadTarget(t))
                score += 45.0;
            if (_entity.getFlags().has("PaleCrusaderBoss"))
            {
                if (t.getHitpoints()<=(::PaleSovereign.isUndeadTarget(t)?20:16)) score+=55;
                if (!t.isTurnDone() && !t.getCurrentProperties().IsStunned && !t.getSkills().hasSkill("effects.staggered")) score+=29;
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
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return ::Const.AI.Behavior.Score.PaleCrusaderHolySmite * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
