// T3 Priest & T4 High Priest Consecrated Blessing AI: cleanses debuffed allies or buffs engaged frontline elites.
this.ai_pale_crusader_blessing <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
        PossibleSkills = ["actives.pale_crusader_blessing"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderBlessing;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderBlessing;
        this.m.IsThreaded = true;
        this.behavior.create();
    }

    function countCleansableDebuffs( _a )
    {
        local sk = _a.getSkills();
        local n = 0;
        foreach (id in ["effects.bleeding", "effects.spider_poison", "effects.goblin_poison", "effects.poison", "effects.sleeping", "effects.dazed", "effects.rf_dazed", "effects.rooted", "effects.net", "effects.web"])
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
        local bestTile = null;
        local bestScore = -1.0;
        foreach (a in this.getAgent().getKnownAllies())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            local tile = a.getTile();
            if (!this.m.Skill.isUsableOn(tile))
                continue;
            local debuffs = this.countCleansableDebuffs(a);
            local hasBlessed = a.getSkills().hasSkill("effects.pale_crusader_blessed");
            local zoc = tile.getZoneOfOccupationCountOtherThan(a.getAlliedFactions());
            if (debuffs == 0 && (hasBlessed || (zoc == 0 && ::Time.getRound() < 2)))
                continue;

            local score = debuffs * 60.0 + zoc * 25.0 + a.getBaseProperties().MeleeSkill * 0.4;
            if (::Elemental.enabled() && ::Elemental.candidates(_entity,a,1,true,true).len()>0)
                score+=debuffs>0?9:6;
            if (hasBlessed)
                score -= 40.0;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = tile;
            }
        }
        if (bestTile == null || bestScore < 35.0)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        this.m.PaleTargetID = bestTile.IsOccupiedByActor ? bestTile.getEntity().getID() : -1;
        this.m.PaleAlly = bestTile.IsOccupiedByActor && bestTile.getEntity().isAlliedWith(_entity);
        return ::Const.AI.Behavior.Score.PaleCrusaderBlessing * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
