// Active skill: Land (落地) — 2 AP / 0 Fatigue, locked for 2 turns after an active takeoff; usable during pale_rider_stunned_aloft.
this.pale_land <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_land";
        this.m.Name = "落地";
        this.m.Description = "收翼降落至当前地面格，恢复地面控制区、掩体收益与坐骑回气。主动落地后进入 2 回合姿态切换冷却。";
        this.m.Icon = "skills/pale_land.png";
        this.m.IconDisabled = "skills/pale_land_sw.png";
        this.m.Overlay = "pale_land";
        this.m.SoundOnUse = [
            "sounds/combat/dlc2/lunge_move_03.wav",
            "sounds/combat/dlc2/lunge_move_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 5;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 2;
        this.m.FatigueCost = 0;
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

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return !F.isEnabled() || actor == null || !F.isFlyer(actor) || !F.isAirborne(actor);
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || F.getLandBlock(actor) != null)
            return false;
        local riderStunned = actor.getSkills().hasSkill(F.RiderStunnedAloftID);
        local prevFlag = F.AllowWhitelistedStunSkill;
        if (riderStunned)
            F.AllowWhitelistedStunSkill = true;
        local ok = this.skill.isUsable();
        F.AllowWhitelistedStunSkill = prevFlag;
        return ok;
    }

    function use( _targetTile, _forFree = false )
    {
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        local riderStunned = actor != null && actor.getSkills().hasSkill(F.RiderStunnedAloftID);
        local prevFlag = F.AllowWhitelistedStunSkill;
        if (riderStunned)
            F.AllowWhitelistedStunSkill = true;
        local ok = this.skill.use(_targetTile, _forFree);
        F.AllowWhitelistedStunSkill = prevFlag;
        return ok;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        if (!("Flight" in ::PaleSovereign))
            return ret;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null)
            return ret;

        local nextID = 10;
        ret.push({
            id = nextID++,
            type = "text",
            icon = "ui/icons/special.png",
            text = "降落至当前地面格，恢复坐骑疲劳回复与地面交互，并进入 [b]2[/b] 回合姿态冷却"
        });
        if (F.hasWingInjury(actor))
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("当前处于翼伤状态：一旦落地，在伤势恢复到阈值以上前将无法再次起飞")
            });
        }
        if (actor.getSkills().hasSkill(F.RiderStunnedAloftID))
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("鞍上震晕期间落地将转为常规击晕并清空剩余行动点")
            });
        }
        local block = F.getLandBlock(actor);
        if (block != null)
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative(block)
            });
        }
        return ret;
    }

    function onUse( _user, _targetTile )
    {
        return ::PaleSovereign.Flight.landActor(_user, "active", null);
    }
});
