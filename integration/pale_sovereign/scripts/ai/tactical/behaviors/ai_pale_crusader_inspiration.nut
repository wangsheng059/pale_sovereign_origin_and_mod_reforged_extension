// T4 Paladin Exemplar Holy Inspiration AI: restores 20 Fatigue & Holy Prayer to fatigued or wavering nearby elite ally.
this.ai_pale_crusader_inspiration <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PaleTargetID = -1, PaleAlly = false,
        PossibleSkills = ["actives.pale_crusader_inspiration"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderInspiration;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderInspiration;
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
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || ::MSU.isEqual(a, _entity))
                continue;
            local tile = a.getTile();
            if (!this.m.Skill.isUsableOn(tile) || a.getSkills().hasSkill("effects.pale_crusader_holy_prayer"))
                continue;
            local fatPct = a.getFatiguePct();
            local lowMorale = a.getMoraleState() != ::Const.MoraleState.Ignore && a.getMoraleState() < ::Const.MoraleState.Steady;
            local extra = ::PaleSovereign.Mounts.AI.prayerFollowUp(a);
            if (fatPct < 0.45 && !lowMorale && !extra)
                continue;
            local score = fatPct * 80.0 + (lowMorale ? 45.0 : 0.0) + a.getBaseProperties().MeleeSkill * 0.3;
            if (extra) score+=88;
            if (_entity.getFlags().has("PaleCrusaderBoss"))
            {
                if (lowMorale && tile.hasZoneOfControlOtherThan(a.getAlliedFactions())) score+=48;
                if (!a.isTurnDone() && !a.getCurrentProperties().IsStunned && fatPct>=0.70) score+=34;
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
        return ::Const.AI.Behavior.Score.PaleCrusaderInspiration * this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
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
