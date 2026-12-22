// 回马：无借机脱离 1–2 格，下一次冲锋按多跨 1 格算距离伤害。
this.pale_wheel_about <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.WheelID;
        this.m.Name = "回马";
        this.m.Description = "拨转马头，从缠斗中抽身，为下一次冲锋拉开距离。";
        this.m.Icon = "skills/active_100.png";
        this.m.IconDisabled = "skills/active_100_sw.png";
        this.m.Overlay = "active_100";
        this.m.SoundOnUse = ["sounds/combat/footwork_01.wav"];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.Any;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 15;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 2;
    }

    function getState()
    {
        return ::PaleSovereign.Mounts.getState(this.getContainer().getActor());
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding;
    }

    function isLight()
    {
        return this.isHidden() || ::PaleSovereign.Mounts.isLight(this.getContainer().getActor());
    }

    function getActionPointCost()
    {
        return this.isLight() ? 3 : 4;
    }

    function getFatigueCost()
    {
        return this.isLight() ? 15 : 20;
    }

    function getMaxRange()
    {
        local actor = this.getContainer().getActor();
        return this.isHidden() ? 2 : (actor.getSkills().hasSkill("effects.staggered") ? 1 : this.getState().Family.WheelRange);
    }

    function getBlock()
    {
        local actor = this.getContainer().getActor(), state = this.getState(), properties = actor.getCurrentProperties();
        if (properties.IsRooted)
            return "被网住";
        if (properties.IsStunned)
            return "被击晕";
        if (state.Turn.Charged || state.Locked)
            return "本回合已冲锋";
        if (state.Turn.Wheeled)
            return "本回合已用过";
        if (state.Turn.Disengaged)
            return "本回合已主动脱离接战";
        if (actor.isPlacedOnMap() && ::PaleSovereign.Mounts.countAdjacentEnemies(actor) >= 4)
            return "被 4 名以上敌人围住";
        return null;
    }

    function isUsable()
    {
        return !this.isHidden() && this.skill.isUsable() && this.getBlock() == null;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "移动到 " + this.getMaxRange() + " 格内、敌方控制区外的空格，不受借机攻击，不能穿过单位和障碍" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "到下一回合结束前，下一次冲锋按多跨 1 格计算距离伤害" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "与冲锋、回避步法不能在同一回合使用" });
        local block = this.isHidden() ? null : this.getBlock();
        if (block != null)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + block) });
        return ret;
    }

    function canEnter( _from, _to )
    {
        return _to.IsEmpty && ::Math.abs(_to.Level - _from.Level) <= 1;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!_targetTile.IsEmpty || _targetTile.hasZoneOfControlOtherThan(this.getContainer().getActor().getAlliedFactions()))
            return false;
        local distance = _originTile.getDistanceTo(_targetTile);
        if (distance == 1)
            return this.canEnter(_originTile, _targetTile);
        if (distance != 2)
            return false;
        for (local i = 0; i < 6; ++i)
            if (_originTile.hasNextTile(i))
            {
                local middle = _originTile.getNextTile(i);
                if (middle.getDistanceTo(_targetTile) == 1 && this.canEnter(_originTile, middle) && this.canEnter(middle, _targetTile))
                    return true;
            }
        return false;
    }

    function onUse( _user, _targetTile )
    {
        local M = ::PaleSovereign.Mounts, state = this.getState();
        state.Turn.Wheeled = true;
        state.Turn.OwnTile = _targetTile;
        state.WheelUntil = ::Time.getRound() + 1;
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
