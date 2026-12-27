// Active skill: Beast Charge / Pounce — Solo flyer unified charge (Grounded 6 AP / 2-3 tiles; Airborne 7 AP / 2-4 tiles).
this.pale_beast_charge <- ::inherit("scripts/skills/skill", {
    m = {
        PreferredLanding = null
    },

    function create()
    {
        this.m.ID = "actives.pale_beast_charge";
        this.m.Name = "猛扑";
        this.m.Description = "振翼扑向敌人，以身躯猛烈冲撞并衔接一次利爪或尖喙撕咬；从高空俯冲地面目标威力更强，但扑击后必须落回地面。";
        this.m.Icon = "skills/pale_beast_charge.png";
        this.m.IconDisabled = "skills/pale_beast_charge_sw.png";
        this.m.Overlay = "pale_beast_charge";
        this.m.SoundOnUse = [
            "sounds/combat/dlc2/lunge_move_01.wav",
            "sounds/combat/dlc2/lunge_move_02.wav",
            "sounds/combat/dlc2/lunge_move_03.wav",
            "sounds/combat/dlc2/lunge_move_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 1;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = true;
        this.m.IsVisibleTileNeeded = true;
        this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
        this.m.ActionPointCost = 6;
        this.m.FatigueCost = 20;
        this.m.MinRange = 2;
        this.m.MaxRange = 5;
        this.m.MaxLevelDifference = 9;
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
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

    function getActionPointCost()
    {
        local actor = this.getActorSafe();
        if (actor != null && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isAirborne(actor))
            return 7;
        return 6;
    }

    function getFatigueCost()
    {
        return 20;
    }

    function getMaxRange()
    {
        if (!("Flight" in ::PaleSovereign))
            return 4;
        local actor = this.getActorSafe();
        if (actor == null)
            return 4;
        return ::PaleSovereign.Flight.getBeastChargeRange(actor) + 1;
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return !F.isEnabled() || actor == null || !F.isSoloFlyer(actor);
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return actor != null && this.skill.isUsable() && F.getBeastChargeBlock(actor) == null;
    }

    function getPlans( _targetTile, _origin = null )
    {
        local actor = this.getActorSafe();
        if (actor == null || !("Flight" in ::PaleSovereign))
            return [];
        return ::PaleSovereign.Flight.planBeastCharge(actor, _targetTile, _origin);
    }

    function getPlan( _targetTile, _origin = null )
    {
        local plans = this.getPlans(_targetTile, _origin);
        if (this.m.PreferredLanding != null)
            foreach (plan in plans)
                if (plan.Landing.ID == this.m.PreferredLanding)
                    return plan;
        return plans.len() == 0 ? null : plans[0];
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (_originTile == null || _targetTile == null)
            return false;
        local actor = this.getActorSafe();
        if (actor == null)
            return false;
        if (this.m.IsVisibleTileNeeded && actor.isAlliedWithPlayer() && !_targetTile.IsVisibleForPlayer)
            return false;
        local prevVis = this.m.IsVisibleTileNeeded;
        local prevLvl = this.m.MaxLevelDifference;
        this.m.IsVisibleTileNeeded = false;
        this.m.MaxLevelDifference = 9;
        local baseOk = this.skill.onVerifyTarget(_originTile, _targetTile);
        this.m.IsVisibleTileNeeded = prevVis;
        this.m.MaxLevelDifference = prevLvl;
        return baseOk && this.getPlan(_targetTile, _originTile) != null;
    }

    function getHitchance( _targetEntity )
    {
        return this.MV_getHitchance(_targetEntity);
    }

    function MV_getHitchance( _targetEntity, _considerDiversion = true, _propertiesForUse = null, _propertiesForDefense = null )
    {
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAttackable() || !("Flight" in ::PaleSovereign))
            return 0;
        local actor = this.getActorSafe();
        if (actor == null)
            return 0;
        local plan = _targetEntity.isPlacedOnMap() ? this.getPlan(_targetEntity.getTile()) : null;
        return ::PaleSovereign.Flight.getBeastChargeHitchance(actor, _targetEntity, plan);
    }

    function getHitFactors( _targetTile )
    {
        local p = _targetTile == null ? null : this.getPlan(_targetTile);
        if (p == null) return [];
        local pct = p.Ram.MassModPct, text = "猛扑冲撞 " + p.Ram.Total;
        if (pct != 0)
        {
            local label = ::PaleSovereign.Mounts.collisionText(pct);
            text += " · " + (pct > 0 ? ::MSU.Text.colorPositive(label) : ::MSU.Text.colorNegative(label));
        }
        if (p.Hazard && p.IgnorePushback) text += p.ChargeMode == "dive" ? " · 矛墙 2.00 倍伤害，不会被逼退" : " · 受矛墙伤害，不会被逼退";
        if (p.Brace) text += " · 迎刺命中后 " + p.Braced.Total;
        return [{ icon = "ui/icons/regular_damage.png", text = text }];
    }

    function onTargetSelected( _targetTile )
    {
        local plan = _targetTile != null && _targetTile.IsOccupiedByActor ? this.getPlan(_targetTile) : null;
        if (plan == null)
            return;
        foreach (tile in plan.Path)
            ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, tile, tile.Pos.X, tile.Pos.Y);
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
        if (F.resistsWallRepel(actor,"ground"))
            ret.push({ id = 87, type = "text", icon = "ui/icons/special.png", text = "俯冲和落地猛扑均不会被矛墙逼退，仍承受矛墙伤害（俯冲 2.00 倍）。" });
        local range = F.getBeastChargeRange(actor);
        local aloft = F.isAirborne(actor);
        local nextID = 10;
        ret.push({
            id = nextID++,
            type = "text",
            icon = "ui/icons/regular_damage.png",
            text = aloft
                ? "高空猛扑（[b]2–" + range + "[/b] 格）：空对空冲撞倍率 [b]1.00x[/b]，空对地俯冲倍率 [b]" + F.formatMult(F.getSizeValue(actor) <= 3 ? 1.0 : 1.2) + "[/b]（俯冲落地后进入 2 回合姿态锁）"
                : "地面猛扑（[b]2–" + range + "[/b] 格）：助跑受限，冲撞倍率 [b]" + F.formatMult(F.getRamMult(F.getFlyerFamilyID(actor), "grounded")) + "[/b]（不可扑击空中目标）"
        });
        ret.push({
            id = nextID++,
            type = "text",
            icon = "ui/icons/melee_skill.png",
            text = "冲撞必中躯干，落点后免费衔接一次天生近战撕咬/爪击（冷却 [b]2[/b] 回合）"
        });
        if (aloft && !F.canDiveChargeThisTurn(actor))
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("本回合刚起飞，下回合才能对地面目标发动俯冲（仍可空对空猛扑）")
            });
        }
        local block = F.getBeastChargeBlock(actor);
        if (block != null)
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("不能猛扑：" + block)
            });
        }
        return ret;
    }

    function onUse( _user, _targetTile )
    {
        local M = ::PaleSovereign.Mounts, paid = M.IsChargePaid, plan = null;
        M.IsChargePaid = true;
        try { plan = this.getPlan(_targetTile); }
        catch (e) { M.IsChargePaid = paid; throw e; }
        M.IsChargePaid = paid;
        this.m.PreferredLanding = null;
        return plan != null && ::PaleSovereign.Flight.startBeastCharge(this, _user, plan);
    }
});
