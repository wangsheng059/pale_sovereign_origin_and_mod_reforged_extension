// T4 High Priest & Boss Cardinal priority emergency heal (< 65% HP Crusader elites).
this.ai_pale_crusader_redemption <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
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
            local effective=::Math.minf(41.5,missing.tofloat());
            if (::Elemental.enabled())
            {
                local holyEff=::Elemental.has(a,"effects.elem_holy_burn") ? a.getSkills().getSkillByID("effects.elem_holy_burn") : null;
                if (holyEff!=null && holyEff.m.Layers.len()>=2) continue;
                if (holyEff!=null && holyEff.m.Layers.len()>=1) effective*=0.50;
                else if (::Elemental.has(a,"effects.elem_burning")) effective*=0.65;
            }
            local score=effective*1.5+a.getXPValue()*0.12;
            if (::Elemental.enabled())
                score+=::Math.min(2,::Elemental.candidates(_entity,a,1,true,true).len())*::Math.minf(12.0,effective*0.3)*0.5;
            if (_entity.getFlags().has("PaleCrusaderBoss"))
            {
                local exposed=tile.hasZoneOfControlOtherThan(a.getAlliedFactions());
                if (a.getHitpointsPct()<=0.30 && exposed) score+=135;
                if (a.getHitpoints()<=32) score+=80;
                if (!a.isTurnDone() && a.getFatiguePct()>0.75) score+=25;
                if (a.getSkills().hasSkill("effects.spider_poison") || a.getSkills().hasSkill("effects.goblin_poison")) score+=35;
            }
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
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return (_entity.getFlags().has("PaleCrusaderBoss") && bestScore>=220?1.7:1.0) * ::Const.AI.Behavior.Score.PaleCrusaderRedemption * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
