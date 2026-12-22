// 亡骑冲锋。规则在 pale_sovereign/mounts_charge.nut，本技能负责资格、费用、选目标和说明。
this.pale_mounted_charge <- ::inherit("scripts/skills/skill", {
    m = {
        PreferredLanding = null     // 界面模块可指定落点（格子 ID），null 时取评分最高的方案
    },

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.ChargeID;
        this.m.Name = "亡骑冲锋";
        this.m.Description = "催动坐骑冲向敌人，先以坐骑冲撞，再借势挥出武器。冲锋后本回合不能再移动。";
        this.m.Icon = "skills/active_52.png";
        this.m.IconDisabled = "skills/active_52_sw.png";
        this.m.Overlay = "active_52";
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
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = true;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 25;
        this.m.MinRange = 2;
        this.m.MaxRange = 5;
        this.m.MaxLevelDifference = 4;
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
    }

    function getState()
    {
        return ::PaleSovereign.Mounts.getState(this.getContainer().getActor());
    }

    // 固定计费：不吃减费，也不另收骑乘税
    function getChargeCost()
    {
        local M = ::PaleSovereign.Mounts, weapon = M.getMainhandMelee(this.getContainer().getActor());
        return M.chargeCost(this.getState(), weapon != null && weapon.isItemType(::Const.Items.ItemType.TwoHanded));
    }

    function getActionPointCost()
    {
        return this.isHidden() ? this.m.ActionPointCost : this.getChargeCost().AP;
    }

    function getFatigueCost()
    {
        return this.isHidden() ? this.m.FatigueCost : this.getChargeCost().Fatigue;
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
        return this.skill.onVerifyTarget(_originTile, _targetTile) && this.getPlan(_targetTile, _originTile) != null;
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts, ret = this.getDefaultUtilityTooltip(), actor = this.getContainer().getActor(), state = this.getState();
        if (this.isHidden())
            return ret;
        local rules = state.Family.Charge, range = M.chargeRange(state), positive = ::MSU.Text.colorPositive;
        local line = function( _icon, _text ) { ret.push({ id = 10, type = "text", icon = _icon, text = _text }); };
        local parts = "";
        for (local i = 2; i <= range; ++i)
        {
            local ram = M.ram(M.ramInput(actor, state, i, false, false));
            parts += (parts == "" ? "" : "，") + i + " 格 " + positive("" + ram.Total);
        }
        line("ui/icons/regular_damage.png", "冲撞必中，打身体：" + parts + " 点伤害");
        if (M.hasWheelBonus(state))
            line("ui/icons/special.png", "回马：这次冲锋按多跨 1 格计算");
        line("ui/icons/melee_skill.png", "随后用主手武器攻击一次，不另花行动点");
        local effects = [];
        if (rules.Stagger) effects.push("踉跄");
        if (rules.Push == 1) effects.push("击退 1 格");
        if (rules.Push == 2) effects.push("击退 2 格，撞上障碍则击晕 1 回合");
        if (rules.Bleed) effects.push("流血 2 回合，每回合 " + M.WolfBleed[state.Mount.Tier] + " 点");
        if (rules.Chill) effects.push("墓森骨寒");
        if (rules.ArmorDamageMult != 1.0) effects.push("对护甲伤害 +30%");
        local text = "";
        foreach (effect in effects)
            text += (text == "" ? "" : "，") + effect;
        if (text != "")
            line("ui/icons/special.png", "武器命中时：" + text);
        line("ui/icons/special.png", rules.Turn == "none" ? "只能直线冲锋" : (rules.Turn == "last" ? "直线冲锋，最后一步可以转向 60°（距离伤害降一档）" : "途中可以转向 60° 一次"));
        if (rules.IgnorePushback)
            line("ui/icons/special.png", "受到矛墙伤害，但不会被打回");
        else if (rules.IgnoreSpearwall)
            line("ui/icons/special.png", "不受控制区和矛墙影响");
        local block = M.getChargeBlock(actor);
        if (block == null)
            line("ui/icons/action_points.png", "就绪（使用后隔 2 回合）");
        else
            line("ui/tooltips/warning.png", ::MSU.Text.colorNegative("不能冲锋：" + block));
        return ret;
    }

    // 目标预览：路径、冲撞伤害、沿途反应
    function getHitFactors( _targetTile )
    {
        local ret = [], plan = _targetTile.IsOccupiedByActor ? this.getPlan(_targetTile) : null;
        if (plan == null)
            return ret;
        local M = ::PaleSovereign.Mounts, actor = this.getContainer().getActor(), positive = "ui/tooltips/positive.png", negative = "ui/tooltips/negative.png";
        local add = function( _icon, _text ) { ret.push({ icon = _icon, text = _text }); };
        add(positive, "冲撞 " + plan.Ram.Total + "（距离 " + plan.Ram.Distance + "、坐骑 " + plan.Ram.Tier + "、重量 " + plan.Ram.Weight + "）");
        add("ui/icons/special.png", "跨过 " + plan.Distance + " 格" + (plan.Turned ? "，转向 60°" : ""));
        if (plan.Startled)
            add(negative, "骆驼惊马，距离伤害减半");
        if (plan.Brace)
            add(negative, "可能被迎刺，命中后冲撞降为 " + plan.Braced.Total);
        if (plan.Hazard > 0)
            add(negative, "落点有 " + plan.Hazard + " 道矛墙");
        if (plan.Zones > 0)
            add(negative, "途经 " + plan.Zones + " 格敌方控制区");
        if (plan.Pincer)
            add(positive, "夹击：武器命中 +5%");
        local others = M.countHostilesAround(actor, plan.Landing);
        if (others >= 2)
            add(negative, "落点相邻 " + others + " 名敌人，会陷阵");
        if (M.isMounted(_targetTile.getEntity()))
        {
            local record = M.getState(_targetTile.getEntity()).Record;
            add("ui/icons/health.png", "坐骑耐久 " + record.Dur + " / " + record.DurMax + (record.ArmorVal > 0 ? "，鞍甲 " + record.ArmorVal : ""));
        }
        return ret;
    }

    function onTargetSelected( _targetTile )
    {
        local plan = _targetTile.IsOccupiedByActor ? this.getPlan(_targetTile) : null;
        if (plan == null)
            return;
        foreach (tile in plan.Path)
            ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, tile, tile.Pos.X, tile.Pos.Y);
    }

    function onUse( _user, _targetTile )
    {
        local plan = this.getPlan(_targetTile);
        this.m.PreferredLanding = null;
        return plan != null && ::PaleSovereign.Mounts.startCharge(this, _user, plan);
    }
});
