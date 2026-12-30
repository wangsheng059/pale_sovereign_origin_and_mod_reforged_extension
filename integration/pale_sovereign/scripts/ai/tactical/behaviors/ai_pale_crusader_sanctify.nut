// T3 Priest & T4 High Priest Holy Fire Chastisement AI: targets high-threat undead/enemies and unconsumed corpse clusters.
this.ai_pale_crusader_sanctify <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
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
            if (!::PaleSovereign.Mounts.AI.isTileVisibleForAI(_entity,tile) || t.isAlliedWith(_entity)) continue;
            if (!this.m.Skill.isUsableOn(tile))
                continue;
            local score = 60.0 + (1.0 - t.getHitpointsPct()) * 40.0;
            if (::Elemental.enabled())
            {
                local v=::Elemental.preview(_entity,t,this.m.Skill,0,0,t.getArmor(::Const.BodyPart.Body),28.5);
                local worth=::Elemental.previewValue(v,t);
                if (worth==0 && !this.m.Skill.isPurifiableCorpseTile(tile)) continue;
                score=worth*1.6+(v.HP>=t.getHitpoints()?35.0:0.0);
                if (!t.getSkills().hasSkill("effects.pale_crusader_sanctified")) score+=8;
            }
            else if (::PaleSovereign.isUndeadTarget(t)) score+=45.0;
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

        foreach (corpseTile in ::Tactical.Entities.getCorpses())
        {
            if (corpseTile==null || !::PaleSovereign.Mounts.AI.isTileVisibleForAI(_entity,corpseTile) || myTile.getDistanceTo(corpseTile)>this.m.Skill.getMaxRange() ||
                !this.m.Skill.isPurifiableCorpseTile(corpseTile) || !this.m.Skill.isUsableOn(corpseTile)) continue;
            local value=40.0;
            if (this.m.Skill.m.IsHighPriest) for(local dir=0;dir<6;++dir)
                if (corpseTile.hasNextTile(dir) && this.m.Skill.isPurifiableCorpseTile(corpseTile.getNextTile(dir))) value+=22;
            if (value>bestScore) {bestScore=value;bestTile=corpseTile;}
        }
        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return ::Const.AI.Behavior.Score.PaleCrusaderSanctify * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
