// Tactical opener, shield-vanguard, kiting, hazard-escape, and rescue behavior for Autopilot-controlled player brothers.
if (!("include" in ::getroottable()) && ("BGP" in ::getroottable()) && ("Autopilot" in ::BGP) && ("Frontline" in ::BGP.Autopilot) && !("frontlineEvalOpeningAndRescue" in ::BGP.Autopilot.Frontline))
{
    local _pfx = "";
    try { local _pf = ::file("rules/perks/mod_bg_unique_perks/autopilot/frontline_opening_and_rescue_eval.nut", "r"); _pf.close(); }
    catch (_e) { _pfx = "../"; }
    foreach (_sub in [
        "frontline_opening_and_rescue_eval.nut",
        "frontline_stances_and_move_eval.nut",
        "frontline_exec_modes.nut"
    ])
    {
        dofile(_pfx + "rules/perks/mod_bg_unique_perks/autopilot/" + _sub);
    }
}

this.bgp_autopilot_frontline <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        Mode = null,
        TargetTile = null,
        ReapAimTile = null,
        Skill = null,
        WeaponToEquip = null,
        IsMoving = false,
        MovedTileID = -1,
        BlockedRound = -1,
        BashedRound = -1,
        TerrainMovedRound = -1,
        OpeningMovedRound = -1,
        OpeningSettled = false,
        RangedBaitSteppedRound = -1,
        FlatRetreatDoneRound = -1,
        RangedPreStepRound = -1,
        Reach2PreStepRound = -1,
        CohesiveMovedRound = -1,
        UphillBaitRound = -1,
        KitedRound = -1,
        CasterReposRound = -1,
        PolearmMovedRound = -1,
        SafeApproachRound = -1,
        RallySteppedRound = -1,
        HybridSwapRound = -1,
        HybridSwapCount = 0,
        FailedSkillRound = -1,
        FailedSkills = null,
        SwapFailedRound = -1,
        LastRotPartnerID = -1
    },

    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.BGP_Frontline;
        this.m.Order = ::Const.AI.Behavior.Order.BGP_Frontline;
        this.behavior.create();
    }

    function onTurnStarted()
    {
        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.ReapAimTile = null;
        this.m.Skill = null;
        this.m.WeaponToEquip = null;
        this.m.IsMoving = false;
        this.m.MovedTileID = -1;
        this.m.FailedSkills = {};
        this.m.FailedSkillRound = ::Time.getRound();
        this.m.SwapFailedRound = -1;
        this.m.LastRotPartnerID = -1;
    }

    function onTurnResumed()
    {
        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.ReapAimTile = null;
        this.m.Skill = null;
        this.m.WeaponToEquip = null;
        this.m.IsMoving = false;
        this.m.MovedTileID = -1;
        this.m.FailedSkills = {};
        this.m.FailedSkillRound = ::Time.getRound();
        this.m.SwapFailedRound = -1;
        this.m.LastRotPartnerID = -1;
    }

    function isMechTargeted( _skill )
    {
        if (_skill == null) return false;
        try { return _skill.m.IsTargeted; } catch (e) { return _skill.isTargeted(); }
    }

    function isSkillFailedThisRound( _skill )
    {
        return _skill != null && this.m.FailedSkills != null
            && this.m.FailedSkillRound == ::Time.getRound()
            && (_skill.getID() in this.m.FailedSkills);
    }

    function markSkillFailedThisRound( _skill )
    {
        if (_skill == null) return;
        if (this.m.FailedSkills == null || this.m.FailedSkillRound != ::Time.getRound())
        {
            this.m.FailedSkills = {};
            this.m.FailedSkillRound = ::Time.getRound();
        }
        this.m.FailedSkills[_skill.getID()] <- true;
    }

    function onEvaluate( _entity )
    {
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return ::Const.AI.Behavior.Score.Zero;
        local sc = this._onEvaluateInner(_entity);
        return sc;
    }

    function _onEvaluateInner( _entity )
    {
        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.ReapAimTile = null;
        this.m.Skill = null;
        this.m.WeaponToEquip = null;
        this.m.IsMoving = false;

        if (::Tactical.State.isAutoRetreat() || _entity.getMoraleState() == ::Const.MoraleState.Fleeing)
            return ::Const.AI.Behavior.Score.Zero;
        if (_entity.getCurrentProperties().IsStunned) return ::Const.AI.Behavior.Score.Zero;
        local F = ::BGP.Autopilot.Frontline;
        if (_entity.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP)
        {
                return ::Const.AI.Behavior.Score.Zero;
        }
        local agent = this.getAgent();
        local barTag = "" + ::Tactical.TurnSequenceBar;
        if (!("BGP_ParityBarTag" in _entity.m) || _entity.m.BGP_ParityBarTag != barTag)
        {
            _entity.m.BGP_ParityBarTag <- barTag;
            F.applyRoleAndBagParity(_entity, agent, false);
        }
        local decision = F.shouldActorHold(_entity, agent);
        local info = decision.Info;

        local myTile = _entity.getTile();
        local inZoC = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0;
        local isShield = ::BGP.hasShield(_entity);
        // If a former ranged brother already holds a melee weapon and has 0 ranged ammo left, ensure Autopilot treats them as melee.
        if (("_autopilot" in _entity.m) && _entity.m._autopilot.ranged && !_entity.isArmedWithRangedWeapon() && !F.hasAnyRangedAmmoLeft(_entity))
        {
            _entity.m._autopilot.ranged = false;
            local wMult = "autopilot_mults" in agent ? agent.autopilot_mults : agent.m.Properties.BehaviorMult;
            if (::Const.AI.Behavior.ID.EngageMelee < wMult.len())
                wMult[::Const.AI.Behavior.ID.EngageMelee] = 1.0;
            if (::Const.AI.Behavior.ID.Disengage < wMult.len())
                wMult[::Const.AI.Behavior.ID.Disengage] = 0.35;
        }
        local isRanged = F.isRangedRole(_entity);
        local isCaster = F.isCasterRole(_entity);
        local canWait = F.canMeaningfullyWait(_entity);
        local tacticalWait = (canWait && info.Enemies.len() > 0) ? F.evaluateTacticalWait(_entity, info, agent) : null;

        if (isRanged && !inZoC && !_entity.isArmedWithRangedWeapon() && !agent.getIntentions().IsChangingWeapons
            && F.nearestLiveBacklineThreatDist(_entity, info.Enemies) > 2)
        {
            local earlyRestoreRng = F.findReequipMainWeapon(_entity, info, true);
            if (earlyRestoreRng != null)
            {
                this.m.Mode = "reequip_main";
                this.m.WeaponToEquip = earlyRestoreRng;
                return 1120.0;
            }
        }
        local scOpen = F.frontlineEvalOpeningAndRescue.call(this, _entity, F, agent, decision, info, myTile, inZoC, isShield, isRanged, isCaster, canWait, tacticalWait);
        if (scOpen != null) return scOpen;
        return F.frontlineEvalStancesAndMovement.call(this, _entity, F, agent, decision, info, myTile, inZoC, isShield, isRanged, isCaster, canWait, tacticalWait);
    }

    function onExecute( _entity )
    {
        return ::BGP.Autopilot.Frontline.frontlineOnExecute.call(this, _entity);
    }

});
