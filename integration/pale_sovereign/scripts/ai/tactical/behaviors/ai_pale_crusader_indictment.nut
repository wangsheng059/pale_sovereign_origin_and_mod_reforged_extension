// Order = 18 (runs BEFORE AttackBow & Reload): 0-AP "诉罪" prioritizing Mentor (1500) > Necromancer (1000) > Elites (200+).
this.ai_pale_crusader_indictment <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        TargetTile = null,
        PossibleSkills = ["actives.pale_crusader_indictment"],
        Skill = null
    },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleCrusaderIndictment;
        this.m.Order = ::Const.AI.Behavior.Order.PaleCrusaderIndictment;
        this.m.IsThreaded = true;
        this.behavior.create();
    }

    function isNecroOrMentor( _t )
    {
        if (_t == null || ::MSU.isNull(_t))
            return 0;
        if (::PaleSovereign.isChief(_t))
            return 2; // Mentor
        try
        {
            if (_t.getType() == ::Const.EntityType.Necromancer)
                return 1;
        }
        catch (e) {}
        try
        {
            local bg = _t.getBackground();
            if (bg != null)
            {
                if (bg.getID() == "background.pale_necromancer")
                    return 2;
                if (bg.getID() == "background.bgp_necromancer")
                    return 1;
            }
        }
        catch (e2) {}
        local sk = _t.getSkills();
        if (sk != null && (sk.hasSkill("actives.bgp_necro_raise") || sk.hasSkill("actives.bgp_necro_raise_dead") || sk.hasSkill("actives.raise_undead")))
            return 1;
        return 0;
    }

    function canFollowUpOnTarget( _entity, _target, _allies )
    {
        local myTile = _entity.getTile();
        local tTile = _target.getTile();
        local dist = myTile.getDistanceTo(tTile);

        // Gate 1: Caster himself can shoot the target this turn (loaded crossbow or >= 6 AP to reload+shoot, and within weapon range).
        local mh = _entity.getMainhandItem();
        if (mh != null && mh.isItemType(::Const.Items.ItemType.RangedWeapon))
        {
            local loaded = !("isLoaded" in mh) || mh.isLoaded();
            local apNeeded = loaded ? 3 : 6;
            local maxR = mh.getRangeMax();
            if (_entity.getActionPoints() >= apNeeded && dist <= maxR && myTile.hasLineOfSightTo(tTile, _entity.getCurrentProperties().getVision()))
                return 2; // Direct personal shot ready!
        }

        // Gate 2: At least 1 Crusader ally is engaged with or within 6 tiles of the target.
        foreach (a in _allies)
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || ::MSU.isEqual(a, _entity) || !a.isPlacedOnMap())
                continue;
            if (a.getTile().getDistanceTo(tTile) <= 6)
                return 1;
        }
        return 0;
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
        local allies = this.getAgent().getKnownAllies();
        local opponents = this.getAgent().getKnownOpponents();

        local bestTile = null;
        local bestScore = -1.0;

        foreach (op in opponents)
        {
            local t = op.Actor;
            if (t == null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || !t.isPlacedOnMap())
                continue;
            local tTile = t.getTile();
            local dist = myTile.getDistanceTo(tTile);
            if (dist < 1 || dist > 8 || !this.m.Skill.isUsableOn(tTile))
                continue;

            local existing = t.getSkills().getSkillByID("effects.pale_crusader_indicted");
            if (existing != null && existing.m.TurnsLeft >= 1)
                continue;

            local follow = this.canFollowUpOnTarget(_entity, t, allies);
            if (follow == 0)
                continue;

            local necroKind = this.isNecroOrMentor(t);
            local score = 0.0;
            if (necroKind == 2)
                score = 1500.0;
            else if (necroKind == 1)
                score = 1000.0;
            else
            {
                score = 200.0;
                if (t.getFlags().has("BGP_Guard") || ::PaleSovereign.isChampionActor(t))
                    score += 120.0;
                else if (::PaleSovereign.isSoulbound(t) || ::PaleSovereign.isGhost(t) || ::PaleSovereign.isUndead(t))
                    score += 80.0;
                score += ::Math.max(0, t.getCurrentProperties().getMeleeDefense()) * 2.0;
            }

            if (follow == 2)
                score += 200.0;
            score -= dist * 8.0;

            if (score > bestScore)
            {
                bestScore = score;
                bestTile = tTile;
            }
        }

        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        this.m.TargetTile = bestTile;
        local mult = this.getProperties().BehaviorMult[this.m.ID] * this.getFatigueScoreMult(this.m.Skill);
        // High score ensures 0-AP Indictment fires immediately before AttackBow.
        return ::Const.AI.Behavior.Score.PaleCrusaderIndictment * mult * (bestScore >= 1000.0 ? 4.0 : 2.2);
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
