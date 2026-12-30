// T3 Paladin Baptism of Mercy AI: prioritizes cleansing debuffed adjacent/2-tile ally, else applies Holy Baptism burn to undead.
this.ai_pale_crusader_mercy <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
        PossibleSkills = ["actives.pale_crusader_mercy"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderMercy;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderMercy;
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
            if (!this.m.Skill.isUsableOn(tile))
                continue;
            local sk = a.getSkills();
            local debuffs = 0;
            foreach (id in ["effects.bleeding", "effects.spider_poison", "effects.goblin_poison", "effects.poison", "effects.sleeping", "effects.dazed", "effects.rf_dazed"])
            {
                if (sk.hasSkill(id))
                    ++debuffs;
            }
            if (debuffs > 0)
            {
                local score = 80.0 + debuffs * 40.0 + (1.0 - a.getHitpointsPct()) * 30.0;
                if (score > bestScore)
                {
                    bestScore = score;
                    bestTile = tile;
                }
            }
        }

        if (bestTile == null && _entity.getActionPoints() == 4)
        {
            foreach (op in this.getAgent().getKnownOpponents())
            {
                local t = op.Actor;
                if (t == null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || !t.isPlacedOnMap() || !::PaleSovereign.isUndeadTarget(t))
                    continue;
                local tile = t.getTile();
            if (!::PaleSovereign.Mounts.AI.isTileVisibleForAI(_entity,tile) || t.isAlliedWith(_entity)) continue;
                if (!this.m.Skill.isUsableOn(tile) || t.getSkills().hasSkill("effects.pale_crusader_baptism_burn"))
                    continue;
                local score = 55.0 + (::PaleSovereign.isGhost(t) ? 45.0 : 0.0);
                if (score > bestScore)
                {
                    bestScore = score;
                    bestTile = tile;
                }
            }
        }

        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return ::Const.AI.Behavior.Score.PaleCrusaderMercy * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
