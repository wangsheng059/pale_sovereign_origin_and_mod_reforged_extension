// Airborne stance status effect (V4.0 Flight Engine).
this.pale_airborne_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.pale_airborne";
        this.m.Name = "高空飞行";
        this.m.Description = "翱翔于战场高空，无视地面控制区与障碍地形，但展翼暴露于远程火力与投网之下。";
        this.m.Icon = "skills/pale_airborne.png";
        this.m.IconDisabled = "skills/pale_airborne.png";
        this.m.IconMini = "pale_airborne_mini";
        this.m.Overlay = "pale_airborne";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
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
        local actor = this.getActorSafe();
        return actor == null || !("Flight" in ::PaleSovereign) || !::PaleSovereign.Flight.isAirborne(actor);
    }

    function onUpdate( _properties )
    {
        if (!("Flight" in ::PaleSovereign))
            return;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || !F.isAirborne(actor))
            return;

        local M = ::PaleSovereign.Mounts;
        local fState = F.getState(actor);
        if (fState != null)
            fState.BaseImmuneToZoC = _properties.IsImmuneToZoneOfControl;

        // Airborne units ignore ground C++ tile ZoC bitmasks; air-to-air disengagement AoO uses BaseImmuneToZoC.
        _properties.IsImmuneToZoneOfControl = true;
        _properties.Vision += 3;

        // Total stance RDef penalty aloft is strictly -20 (pale_mounted_racial already subtracts -10 when mounted).
        if (M.isMounted(actor))
            _properties.RangedDefense -= 10;
        else
            _properties.RangedDefense -= 20;

        // Giant Bat family ignores night vision & ranged penalty.
        if (F.getFlyerFamilyID(actor) == "giant_bat")
            _properties.IsAffectedByNight = false;

        // Fixed airborne movement table: 2 AP / 3 Fatigue per tile, up to 3 elevation levels, no terrain/level modifiers.
        _properties.MovementAPCostAdditional = 0;
        _properties.MovementAPCostMult = 1.0;
        _properties.MovementFatigueCostAdditional = 0;
        _properties.MovementFatigueCostMult = 1.0;
        F.applyAirborneMovementCosts(actor);

        // Solo flyers never exhaust aloft: hover cost is subtracted from FatigueRecoveryRate (min 0);
        // undead / construct solo flyers use FatigueEffectMult = 1.0 so movement & skills still consume fatigue.
        if (F.isSoloFlyer(actor))
        {
            if (_properties.FatigueEffectMult == 0 || actor.getFlags().has("undead"))
                _properties.FatigueEffectMult = 1.0;
            local hoverCost = F.getHoverFatigue(actor);
            _properties.FatigueRecoveryRate = ::Math.max(0, _properties.FatigueRecoveryRate - hoverCost);
        }
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local actor = this.getActorSafe();
        if (actor == null || !("Flight" in ::PaleSovereign))
            return ret;
        local F = ::PaleSovereign.Flight;
        local hoverCost = F.getHoverFatigue(actor);
        local nextID = 10;
        ret.push({ id = nextID++, type = "text", icon = "ui/icons/vision.png", text = ::MSU.Text.colorPositive("+3") + " 视野" });
        if (F.isFlyingRider(actor))
            ret.push({ id = nextID++, type = "text", icon = "ui/icons/ranged_defense.png", text = "额外 " + ::MSU.Text.colorNegative("−10") + " 远程防御（含骑乘共 −20）" });
        else
            ret.push({ id = nextID++, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorNegative("−20") + " 远程防御" });
        ret.push({ id = nextID++, type = "text", icon = "ui/icons/action_points.png", text = "空中移动每格固定 [b]2[/b] 行动点、[b]3[/b] 疲劳（无视地形与最多 3 层高差）" });
        if (F.isFlyingRider(actor))
        {
            local turnsLeft = F.getHoverTurnsLeft(actor);
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/icons/fatigue.png",
                text = "滞空费每回合 " + ::MSU.Text.colorNegative("" + hoverCost) + " 点坐骑疲劳（空中不自动回气，剩余可滞空 [b]" + (turnsLeft == null ? 0 : turnsLeft) + "[/b] 回合）"
            });
        }
        else
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/icons/fatigue.png",
                text = "滞空费折抵每回合疲劳恢复 " + ::MSU.Text.colorNegative("−" + hoverCost) + "（最低为 0，天生飞行生物不会因疲劳迫降）"
            });
        }
        local lock = F.getStanceLockState(actor);
        if (lock != null && lock.LandLockLeft > 0)
            ret.push({ id = nextID++, type = "text", icon = "ui/tooltips/warning.png", text = "刚起飞，还需 " + ::MSU.Text.colorNegative("" + lock.LandLockLeft) + " 回合才能主动落地" });
        return ret;
    }
});
