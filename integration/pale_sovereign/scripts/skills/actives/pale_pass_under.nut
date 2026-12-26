// Active skill: Pass Under (从下方穿过) — Ground unit passes straight beneath 1–2 adjacent airborne units to the empty tile beyond.
this.pale_pass_under <- ::inherit("scripts/skills/skill", {
    m = {
        PendingCost = null
    },

    function create()
    {
        this.m.ID = "actives.pale_pass_under";
        this.m.Name = "从下方穿过";
        this.m.Description = "趁上方飞行单位悬停于高空，沿直线穿过连续 1–2 名空中单位下方的地面到达对侧空格。";
        this.m.Icon = "skills/pale_pass_under.png";
        this.m.IconDisabled = "skills/pale_pass_under_sw.png";
        this.m.Overlay = "pale_pass_under";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 8;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 3;
        this.m.MaxLevelDifference = 4;
    }

    function getActorSafe()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function getMinAvailablePlan()
    {
        if (!("Flight" in ::PaleSovereign))
            return null;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || !actor.isPlacedOnMap() || F.isAirborne(actor))
            return null;
        local origin = actor.getTile();
        local best = null;
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!origin.hasNextTile(dir))
                continue;
            local t1 = origin.getNextTile(dir);
            if (!t1.IsOccupiedByActor || !F.isAirborne(t1.getEntity()))
                continue;
            local plan = F.getPassUnderPlan(actor, t1);
            if (plan != null && plan.Valid && (best == null || plan.AP < best.AP))
                best = plan;
        }
        return best;
    }

    function getActionPointCost()
    {
        if (this.m.PendingCost != null)
            return this.m.PendingCost.AP;
        local best = this.getMinAvailablePlan();
        return best != null ? best.AP : 4;
    }

    function getFatigueCost()
    {
        if (this.m.PendingCost != null)
            return this.m.PendingCost.Fatigue;
        local best = this.getMinAvailablePlan();
        return best != null ? best.Fatigue : 4;
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return !F.isEnabled() || actor == null || F.isAirborne(actor) || !F.hasAdjacentAirborneUnit(actor);
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local actor = this.getActorSafe();
        if (actor == null)
            return false;
        local p = actor.getCurrentProperties();
        if (p.IsRooted || p.IsStunned)
            return false;
        local best = this.getMinAvailablePlan();
        if (best == null)
            return false;
        if (best.MountFatigue > 0)
        {
            local mState = ::PaleSovereign.Mounts.getState(actor);
            if (mState == null || mState.MountFat + best.MountFatigue > mState.MountFatMax)
                return false;
        }
        return this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (_originTile == null || _targetTile == null || !("Flight" in ::PaleSovereign))
            return false;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || F.isAirborne(actor))
            return false;
        local plan = F.getPassUnderPlan(actor, _targetTile);
        if (plan == null || !plan.Valid)
            return false;
        if (actor.getActionPoints() < plan.AP)
            return false;
        if (actor.getFatigue() + plan.Fatigue > actor.getFatigueMax())
            return false;
        if (plan.MountFatigue > 0)
        {
            local mState = ::PaleSovereign.Mounts.getState(actor);
            if (mState == null || mState.MountFat + plan.MountFatigue > mState.MountFatMax)
                return false;
        }
        return true;
    }

    function onTargetSelected( _targetTile )
    {
        local actor = this.getActorSafe();
        if (actor == null || _targetTile == null || !("Flight" in ::PaleSovereign))
            return;
        local plan = ::PaleSovereign.Flight.getPassUnderPlan(actor, _targetTile);
        if (plan == null || !plan.Valid)
            return;
        foreach (tile in plan.Path)
            ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, tile, tile.Pos.X, tile.Pos.Y);
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/action_points.png",
            text = "按途经各地面格的实际地形与高差合计结算行动点与疲劳（可点击邻格空中单位或其后方对侧空格）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "最多连续穿过 [b]2[/b] 名空中单位下方；离开起跳格若处于地面敌军控制区，仍正常触发地面借机攻击"
        });
        local best = this.getMinAvailablePlan();
        if (best == null)
        {
            ret.push({
                id = 12,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("空中单位对侧无可达地面空格")
            });
        }
        return ret;
    }

    function use( _targetTile, _forFree = false )
    {
        local actor = this.getActorSafe();
        local plan = !_forFree && actor != null && _targetTile != null && ("Flight" in ::PaleSovereign)
            ? ::PaleSovereign.Flight.getPassUnderPlan(actor, _targetTile)
            : null;
        this.m.PendingCost = (plan != null && plan.Valid) ? plan : null;
        local ok = this.skill.use(_targetTile, _forFree);
        this.m.PendingCost = null;
        return ok;
    }

    function onUse( _user, _targetTile )
    {
        local F = ::PaleSovereign.Flight;
        local plan = F.getPassUnderPlan(_user, _targetTile);
        if (plan == null || !plan.Valid)
            return false;
        if (this.m.PendingCost != null && plan.MountFatigue > 0)
            ::PaleSovereign.Mounts.addMountFatigue(_user, plan.MountFatigue);
        return F.executePassUnder(_user, plan, false);
    }
});
