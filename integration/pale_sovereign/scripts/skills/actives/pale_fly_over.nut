// Active skill: Fly Over (飞越) — Straight 1–4 tile airborne traversal over obstacles/units, 0 cooldown.
this.pale_fly_over <- ::inherit("scripts/skills/skill", {
    m = {
        PendingCost = null
    },

    function create()
    {
        this.m.ID = "actives.pale_fly_over";
        this.m.Name = "飞越";
        this.m.Description = "沿直线飞越最多 4 格内的下方单位、矮墙、拒马、水域或断崖，停留在目标格上空。";
        this.m.Icon = "skills/pale_fly_over.png";
        this.m.IconDisabled = "skills/pale_fly_over_sw.png";
        this.m.Overlay = "pale_fly_over";
        this.m.SoundOnUse = [
            "sounds/combat/dlc2/lunge_move_01.wav",
            "sounds/combat/dlc2/lunge_move_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 7;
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
        this.m.ActionPointCost = 2;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 4;
        this.m.MaxLevelDifference = 9;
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

    function getMinStepCost()
    {
        if (!("Flight" in ::PaleSovereign))
            return { AP = 2, RiderFatigue = 3, MountFatigue = 0 };
        return ::PaleSovereign.Flight.getFlyOverCost(this.getActorSafe(), 1);
    }

    function getCostForTile( _targetTile )
    {
        local actor = this.getActorSafe();
        if (actor == null || _targetTile == null || !actor.isPlacedOnMap() || !("Flight" in ::PaleSovereign))
            return this.getMinStepCost();
        local dist = actor.getTile().getDistanceTo(_targetTile);
        return ::PaleSovereign.Flight.getFlyOverCost(actor, ::Math.max(1, dist));
    }

    function getActionPointCost()
    {
        if (this.m.PendingCost != null)
            return this.m.PendingCost.AP;
        return this.getMinStepCost().AP;
    }

    function getFatigueCost()
    {
        if (this.m.PendingCost != null)
            return this.m.PendingCost.RiderFatigue;
        return this.getMinStepCost().RiderFatigue;
    }

    function getMountFatigueCost( _dist = 1 )
    {
        if (!("Flight" in ::PaleSovereign))
            return 0;
        return ::PaleSovereign.Flight.getFlyOverCost(this.getActorSafe(), _dist).MountFatigue;
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return !F.isEnabled() || actor == null || !F.isAirborne(actor);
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
        local minCost = this.getMinStepCost();
        if (minCost.MountFatigue > 0)
        {
            local mState = ::PaleSovereign.Mounts.getState(actor);
            if (mState == null || mState.MountFat + minCost.MountFatigue > mState.MountFatMax)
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
        if (actor == null || !F.isAirborne(actor))
            return false;
        local p = actor.getCurrentProperties();
        if (p.IsRooted || p.IsStunned)
            return false;
        local path = F.traceFlyOverPath(_originTile, _targetTile, actor);
        if (path == null)
            return false;
        local cost = F.getFlyOverCost(actor, path.len());
        if (actor.getActionPoints() < cost.AP)
            return false;
        if (cost.RiderFatigue > 0 && actor.getFatigue() + cost.RiderFatigue > actor.getFatigueMax())
            return false;
        if (cost.MountFatigue > 0)
        {
            local mState = ::PaleSovereign.Mounts.getState(actor);
            if (mState == null || mState.MountFat + cost.MountFatigue > mState.MountFatMax)
                return false;
        }
        return true;
    }

    function onTargetSelected( _targetTile )
    {
        local actor = this.getActorSafe();
        if (actor == null || !actor.isPlacedOnMap() || _targetTile == null || !("Flight" in ::PaleSovereign))
            return;
        local path = ::PaleSovereign.Flight.traceFlyOverPath(actor.getTile(), _targetTile, actor);
        if (path == null)
            return;
        foreach (tile in path)
            ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, tile, tile.Pos.X, tile.Pos.Y);
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local actor = this.getActorSafe();
        local isRider = actor != null && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingRider(actor);
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/action_points.png",
            text = "直线 [b]1–4[/b] 格：每格消耗 [b]2[/b] 行动点与 [b]3[/b] " + (isRider ? "坐骑疲劳" : "疲劳") + "（轻骑保留每回合前 2 步 −1 行动点）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "途中可飞越地面/友方单位、矮墙、拒马、水域与断崖（不可穿过敌方空中单位），落点须为空且可盘旋；零冷却"
        });
        return ret;
    }

    function use( _targetTile, _forFree = false )
    {
        local cost = !_forFree && _targetTile != null ? this.getCostForTile(_targetTile) : null;
        this.m.PendingCost = cost;
        local ok = this.skill.use(_targetTile, _forFree);
        this.m.PendingCost = null;
        return ok;
    }

    function onUse( _user, _targetTile )
    {
        local F = ::PaleSovereign.Flight;
        local path = F.traceFlyOverPath(_user.getTile(), _targetTile, _user);
        if (path == null)
            return false;
        local cost = F.getFlyOverCost(_user, path.len());
        if (this.m.PendingCost != null && cost.MountFatigue > 0)
            ::PaleSovereign.Mounts.addMountFatigue(_user, cost.MountFatigue);
        return F.executeFlyOver(_user, _targetTile, false);
    }
});
