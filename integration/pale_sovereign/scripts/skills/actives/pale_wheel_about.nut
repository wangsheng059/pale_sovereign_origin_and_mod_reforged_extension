// Wheel About (回马): disengage 1-2 tiles outside enemy ZoC without triggering AoO;
// next charge before the end of the next round counts +1 virtual distance tier (capped at family max).
// Light cavalry (including Spider): 3 AP / 18 Fat; Heavy cavalry: 4 AP / 22 Fat.
// Staggered or Spider mount: max range 1.
this.pale_wheel_about <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.WheelID;
        this.m.Name = "回马";
        this.m.Description = "拨转马头从缠斗中抽身，为下次冲锋拉开距离。";
        this.m.Icon = "skills/pale_wheel_about.png";
        this.m.IconDisabled = "skills/pale_wheel_about_sw.png";
        this.m.Overlay = "pale_wheel_about";
        this.m.SoundOnUse = ["sounds/combat/footwork_01.wav"];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.Any;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 3;
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function getRider()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function getState()
    {
        local actor = this.getRider();
        return actor == null ? null : ::PaleSovereign.Mounts.getState(actor);
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding;
    }

    function isLight()
    {
        local actor = this.getRider();
        return this.isHidden() || actor == null || ::PaleSovereign.Mounts.isLight(actor);
    }

    function getActionPointCost()
    {
        return this.isLight() ? 3 : 4;
    }

    function getFatigueCost()
    {
        return 0;
    }

    function getMountFatigueCost()
    {
        local M = ::PaleSovereign.Mounts;
        return (this.isLight() ? M.MountFatWheelLight : M.MountFatWheelHeavy)+M.Traits.costDelta(this.getRider(),"Wheel");
    }

    function getMaxRange()
    {
        local actor = this.getRider();
        if (this.isHidden() || actor == null)
            return 2;
        return actor.getSkills().hasSkill("effects.staggered") ? 1 : this.getState().Family.WheelRange;
    }

    function getBlock()
    {
        local actor = this.getRider(), state = this.getState();
        if (actor == null || state == null)
            return "无法使用";
        local properties = actor.getCurrentProperties();
        if (properties.IsRooted)
            return "被网住";
        if (properties.IsStunned)
            return "被击晕";
        if (state.Turn.Charged)
            return "本回合已冲锋";
        if (state.Turn.Wheeled)
            return "本回合已用过";
        if (state.Turn.Disengaged)
            return "本回合已主动脱离接战";
        if (actor.isPlacedOnMap() && ::PaleSovereign.Mounts.countAdjacentEnemies(actor) >= 4)
            return "被 4 名以上敌人围住";
        local mFat = this.getMountFatigueCost();
        if (::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            return ::PaleSovereign.Mounts.mountTiredText(actor, mFat);
        return null;
    }

    function isUsable()
    {
        return !this.isHidden() && this.skill.isUsable() && this.getBlock() == null;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({ id = 9, type = "text", icon = "ui/icons/fatigue.png", text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + this.getMountFatigueCost()) + " 点（骑手 0 疲劳）" });
        ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "移至 " + this.getMaxRange() + " 格内敌方控制区外空格，不触发借机攻击" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "下回合结束前，下次冲锋距离按 +1 格计（不超过该坐骑种类的上限）" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "不可与冲锋或脱离技能同回合使用；不触发轻骑行动点返还" });
        local block = this.isHidden() ? null : this.getBlock();
        if (block != null)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + block) });
        return ret;
    }

    function canEnter( _from, _to )
    {
        if (_to == null || !_to.IsEmpty)
            return false;
        local terrain = ::Const.Tactical.TerrainType;
        if (_to.Type == terrain.Impassable || _to.Type == terrain.DeepWater)
            return false;
        local actor = this.getRider();
        local maxLevels = actor != null ? ::Math.max(1, actor.m.MaxTraversibleLevels) : 1;
        return ::Math.abs(_to.Level - _from.Level) <= maxLevels;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        local actor = this.getRider();
        if (actor == null || _originTile == null || _targetTile == null)
            return false;
        if (actor.isPlayerControlled() && !_targetTile.IsVisibleForPlayer)
            return false;
        if (!_targetTile.IsEmpty || _targetTile.hasZoneOfControlOtherThan(actor.getAlliedFactions()))
            return false;
        local distance = _originTile.getDistanceTo(_targetTile);
        local maxRange = this.getMaxRange();
        if (distance < 1 || distance > maxRange)
            return false;
        if (distance == 1)
            return this.canEnter(_originTile, _targetTile);
        if (distance != 2)
            return false;
        for (local i = 0; i < 6; ++i)
        {
            if (!_originTile.hasNextTile(i))
                continue;
            local middle = _originTile.getNextTile(i);
            if (middle.getDistanceTo(_targetTile) == 1 && this.canEnter(_originTile, middle) && this.canEnter(middle, _targetTile))
                return true;
        }
        return false;
    }

    function onUse( _user, _targetTile )
    {
        local M = ::PaleSovereign.Mounts, state = this.getState();
        if (state == null || !state.Riding)
            return false;
        local originTile = _user.isPlacedOnMap() ? _user.getTile() : null;
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            local airborne = "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(_user);
            local isUndead = state.Mount != null && ("Undead" in state.Mount && state.Mount.Undead);
            local famID = state.Family != null ? state.Family.ID : "";
            ::PaleSovereign.playFlightSkillFX("wheel_about", originTile, _targetTile, {
                Airborne = airborne,
                IsUndead = isUndead,
                FamilyID = famID
            });
        }
        state.Turn.Wheeled = true;
        state.Turn.OwnTile = _targetTile;
        state.WheelUntil = ::Time.getRound() + 1;
        M.addMountFatigue(_user, this.getMountFatigueCost());
        state.OwnTeleport = true;
        M.Battle.FreeMove = _user.getID();
        _user.setCurrentMovementType(::Const.Tactical.MovementType.Default);
        ::Tactical.getNavigator().teleport(_user, _targetTile, function( _entity, _tag )
        {
            M.Battle.FreeMove = null;
            state.OwnTeleport = false;
            M.refreshRiders();
            M.emit("rider.wheeled", { Actor = _entity, State = state });
        }, null, false);
        return true;
    }
});
