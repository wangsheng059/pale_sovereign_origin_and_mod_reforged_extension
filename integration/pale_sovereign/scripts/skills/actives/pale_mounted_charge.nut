// 骑兵冲锋。规则在 pale_sovereign/mounts_charge.nut，本技能负责资格、费用、选目标和说明。
this.pale_mounted_charge <- ::inherit("scripts/skills/skill", {
    m = {
        PreferredLanding = null     // 界面模块可指定落点（格子 ID），null 时取评分最高的方案
    },

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.ChargeID;
        this.m.Name = "骑兵冲锋";
        this.m.Description = "催动坐骑撞击敌人，并借冲势挥出主手近战武器。";
        this.m.Icon = "skills/pale_mounted_charge.png";
        this.m.IconDisabled = "skills/pale_mounted_charge_sw.png";
        this.m.Overlay = "pale_mounted_charge";
        this.m.SoundOnUse = ["sounds/combat/dlc2/lunge_move_01.wav", "sounds/combat/dlc2/lunge_move_02.wav", "sounds/combat/dlc2/lunge_move_03.wav", "sounds/combat/dlc2/lunge_move_04.wav"];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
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
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 25;
        this.m.MinRange = 2;
        this.m.MaxRange = 5;
        this.m.MaxLevelDifference = 4;
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
    }

    function getState()
    {
        return ::PaleSovereign.Mounts.getState(this.getContainer().getActor());
    }

    // 双端计费：行动点与坐骑疲劳走 M.chargeCost，技能自身 FatigueCost 返还骑手主手 1 技能的实时疲劳
    function getChargeCost()
    {
        return ::PaleSovereign.Mounts.chargeCost(this.getState(), this.getContainer().getActor());
    }

    function getActionPointCost()
    {
        return this.isHidden() ? this.m.ActionPointCost : this.getChargeCost().AP;
    }

    function getFatigueCost()
    {
        return this.isHidden() ? 0 : this.getChargeCost().RiderFatigue;
    }

    function getMountFatigueCost()
    {
        if (this.isHidden())
            return 0;
        return this.getChargeCost().MountFatigue;
    }

    function getMaxRange()
    {
        return this.isHidden() ? this.m.MaxRange : ::PaleSovereign.Mounts.chargeRange(this.getState()) + 1;
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding || state.Family.Charge == null;
    }

    function isUsable()
    {
        return !this.isHidden() && this.skill.isUsable() && ::PaleSovereign.Mounts.getChargeBlock(this.getContainer().getActor()) == null;
    }

    function getPlans( _targetTile, _origin = null )
    {
        return ::PaleSovereign.Mounts.planCharge(this.getContainer().getActor(), _targetTile, _origin);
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
        local actor = this.getContainer().getActor();
        if (this.m.IsVisibleTileNeeded && actor != null && actor.isAlliedWithPlayer() && !_targetTile.IsVisibleForPlayer)
            return false;
        // Bypass vanilla straight-ray projectile hasLineOfSightTo so 60-deg turning charges and
        // Spectral Phase Charge (phasing through up to 2 front-line blockers) validate against the real charge corridor.
        local prevVis = this.m.IsVisibleTileNeeded;
        this.m.IsVisibleTileNeeded = false;
        local baseOk = false;
        try { baseOk = this.skill.onVerifyTarget(_originTile, _targetTile); }
        catch (e) { this.m.IsVisibleTileNeeded = prevVis; throw e; }
        this.m.IsVisibleTileNeeded = prevVis;
        return baseOk && this.getPlan(_targetTile, _originTile) != null;
    }

    // Authoritative weapon-phase hitchance at the selected landing tile (shared with Charge Preview HUD).
    function getHitchance( _targetEntity )
    {
        return this.MV_getHitchance(_targetEntity);
    }

    function MV_getHitchance( _targetEntity, _considerDiversion = true, _propertiesForUse = null, _propertiesForDefense = null )
    {
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAttackable())
            return 0;
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return 0;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return 0;
        local plan = _targetEntity.isPlacedOnMap() ? this.getPlan(_targetEntity.getTile()) : null;
        return ::PaleSovereign.Mounts.getChargeWeaponHitchance(actor, _targetEntity, plan);
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts, ret = this.getDefaultUtilityTooltip(), actor = this.getContainer().getActor(), state = this.getState();
        if (this.isHidden())
            return ret;
        local rules = state.Family.Charge, range = M.chargeRange(state), nextID = 10;
        local line = function( _icon, _text ) { ret.push({ id = nextID++, type = "text", icon = _icon, text = _text }); };
        local parts = "";
        local speedVal = 0;
        for (local i = 2; i <= range; ++i)
        {
            local ram = M.ram(M.ramInput(actor, state, i, false, false));
            speedVal = ram.Speed;
            parts += (parts == "" ? "" : "，") + i + " 格 " + ::MSU.Text.colorPositive("" + ram.Total);
        }
        line("ui/icons/action_points.png", "行动点 = 主手 1 技能 + 1（最少 " + rules.AP + "，最多 " + M.ChargeAPMax + "），不受骑乘附加影响");
        if (!this.m.SpectralPhase) line("ui/icons/initiative.png", "编队冲锋：选中技能后可指挥至少三名相连的地骑或腾空骑手，按主动值连续出击，各自付费。");
        local mountFatCost = this.getMountFatigueCost();
        line("ui/icons/fatigue.png", "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + mountFatCost) + " 点（骑手另耗 10 + 主手 1 技能疲劳）");
        line("ui/icons/regular_damage.png", "冲撞必中身体：" + parts + " 点伤害" + (speedVal > 0 ? ("（跑满时含冲速 +" + speedVal + "）") : ""));
        line("ui/icons/special.png", "实体总质量 " + M.getEntityMass(actor) + "（人马、装备与鞍甲），按 " + M.RamMassPct[M.hasPerk(actor,"Hooves") ? 1 : 0] + "% 计入冲撞。质量项与冲速按跑动格数占最远距离的比例计算。");
        line("ui/icons/special.png", "正面冲撞保留攻方有效质量占双方总有效质量的比例，等质量时为 50%。侧背冲锋时抗性减半，正背冲锋时忽略抗性。武器伤害另算。战斗锻造使自身头甲与身甲在冲锋质量中额外 +35%，攻守均生效。盾墙或稳住阵线使守方有效质量 +35%。");
        if (M.hasWheelBonus(state))
            line("ui/icons/special.png", "回马：本次冲锋距离按 +1 格计");
        line("ui/icons/melee_skill.png", "落点后免费衔接一次主手攻击");
        local mainWep = M.getMainhandMelee(actor);
        if (M.isLance(mainWep))
        {
            local sRange = M.getLanceShieldDamageRange(mainWep);
            line("ui/icons/special.png", "骑枪夹枪冲刺：每跑 1 格武器段伤害 " + ::MSU.Text.colorPositive("+" + M.LanceChargeDmgPerTile + "%")
                + "、穿甲伤害比例 " + ::MSU.Text.colorPositive("+" + M.LanceChargeDirectPerTile + "%")
                + "、护甲伤害 " + ::MSU.Text.colorPositive("+" + M.LanceChargeArmorPerTile + "%")
                + "；被盾牌格挡造成 " + ::MSU.Text.colorDamage(sRange[0] + "–" + sRange[1]) + " 点盾伤");
        }
        local effects = [];
        if (rules.Stagger) effects.push("踉跄");
        if (rules.Push == 1) effects.push("击退 1 格");
        if (rules.Push == 2) effects.push("击退 2 格（撞停击晕 1 回合）");
        if (rules.Bleed) effects.push("流血 2 回合（" + M.WolfBleed[state.Mount.Tier] + " 点/回合）");
        if (rules.Chill) effects.push("墓森骨寒");
        if (rules.ArmorDamageMult != 1.0) effects.push("护甲伤害 +" + ::Math.round((rules.ArmorDamageMult - 1.0) * 100) + "%");
        local text = "";
        foreach (effect in effects)
            text += (text == "" ? "" : "，") + effect;
        if (text != "")
            line("ui/icons/special.png", "武器命中附加：" + text);
        line("ui/icons/special.png", rules.Turn == "none" ? "仅限直线冲锋" : (rules.Turn == "last" ? "直线冲锋，末步可转向 60°（距离伤害降一档）" : "途中可转向 60° 一次"));
        if (rules.IgnorePushback)
            line("ui/icons/special.png", "受矛墙伤害但不被击退");
        else if (rules.IgnoreSpearwall)
            line("ui/icons/special.png", "无视控制区与矛墙");
        local block = M.getChargeBlock(actor);
        if (block == null)
        {
            local cdTurns = ::Math.max(1, M.chargeCooldownOf(state, actor) - 1);
            line("ui/icons/action_points.png", "冷却 " + cdTurns + " 回合" + (M.hasPerk(actor, "Combat") ? "（骑战 −1）" : ""));
        }
        else
            line("ui/tooltips/warning.png", ::MSU.Text.colorNegative("不能冲锋：" + block));
        return ret;
    }

    // Right-side enemy tooltip keeps only the clean hitchance line; full charge breakdown lives in left .pale-charge-hud.
    function getHitFactors( _targetTile )
    {
        return [];
    }

    function onTargetSelected( _targetTile )
    {
        local plan = _targetTile.IsOccupiedByActor ? this.getPlan(_targetTile) : null;
        if (plan == null)
            return;
        foreach (tile in plan.Path)
            ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, tile, tile.Pos.X, tile.Pos.Y);
    }

    // Both charge variants enter onUse after the game has paid rider fatigue.
    function getPaidPlan( _targetTile )
    {
        local M = ::PaleSovereign.Mounts, previous = M.IsChargePaid;
        M.IsChargePaid = true;
        local plan = null, error = null;
        try { plan = this.getPlan(_targetTile); }
        catch (e) { error = e; }
        M.IsChargePaid = previous;
        this.m.PreferredLanding = null;
        if (error != null) throw error;
        return plan;
    }

    function onUse( _user, _targetTile )
    {
        local M = ::PaleSovereign.Mounts;
        local plan = this.getPaidPlan(_targetTile);
        return plan != null && M.startCharge(this, _user, plan);
    }
});
