// Active skill: Take Off (起飞) — 2 AP + dynamic mount/self takeoff fatigue, 2-turn stance lock.
this.pale_take_off <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_take_off";
        this.m.Name = "起飞";
        this.m.Description = "振翼攀升至高空飞行姿态，脱离地面阻碍与控制区。起飞后 2 回合内不可主动落地，且起飞当回合不可发动高空俯冲。";
        this.m.Icon = "skills/pale_take_off.png";
        this.m.IconDisabled = "skills/pale_take_off_sw.png";
        this.m.Overlay = "pale_take_off";
        this.m.SoundOnUse = [
            "sounds/combat/dlc2/lunge_move_01.wav",
            "sounds/combat/dlc2/lunge_move_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 4;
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

    function getFatigueCost()
    {
        if (!("Flight" in ::PaleSovereign))
            return 0;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || F.isFlyingRider(actor))
            return 0;
        return F.getTakeOffFatigue(actor);
    }

    function getMountFatigueCost()
    {
        if (!("Flight" in ::PaleSovereign))
            return 0;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || !F.isFlyingRider(actor))
            return 0;
        return F.getTakeOffFatigue(actor);
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return !F.isEnabled() || actor == null || !F.isFlyer(actor) || F.isAirborne(actor);
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return actor != null && F.getTakeOffBlock(actor) == null && this.skill.isUsable();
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
        if (F.isFlyingRider(actor))
        {
            local mFat = F.getTakeOffFatigue(actor);
            local hoverTurns = F.getPostTakeOffHoverTurns(actor);
            local hoverCost = F.getHoverFatigue(actor);
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/icons/fatigue.png",
                text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + mFat) + " 点（滞空费 " + hoverCost + " 点/回合，预计起飞后可滞空 [b]" + hoverTurns + "[/b] 回合）"
            });
        }
        else
        {
            local hoverCost = F.getHoverFatigue(actor);
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/icons/fatigue.png",
                text = "升空后每回合滞空费折抵疲劳恢复 " + ::MSU.Text.colorNegative("−" + hoverCost) + "（最低为 0）"
            });
        }
        ret.push({
            id = nextID++,
            type = "text",
            icon = "ui/icons/special.png",
            text = "起飞后 [b]2[/b] 回合内不可主动落地，且起飞当回合不可发动对地俯冲"
        });

        local groundThreats = F.countGroundAdjacentZoCEnemies(actor);
        if (groundThreats >= 1 && groundThreats <= 2)
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("脱离地面敌军控制区，起飞时将承受 1 次地面借机攻击")
            });
        }

        local block = F.getTakeOffBlock(actor);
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
        return ::PaleSovereign.Flight.performTakeOff(_user, {
            IgnoreGroundBlock = false,
            SkipGroundAoO = false,
            PayMountFatigue = true,
            CooldownTurns = 2
        });
    }
});
