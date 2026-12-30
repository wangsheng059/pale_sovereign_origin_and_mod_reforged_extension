// 骑乘状态。数据在 actor.m.PaleMountState，本技能只负责把它映射成属性、费用和回合事件。
// 坠马后不移除自己，只是失效：坠马发生在伤害流程里，那时增删技能不安全。
this.pale_mounted_racial <- ::inherit("scripts/skills/skill", {
    m = {
        AppliedReach = 0,
        AppliedDefense = 0
    },

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.RacialID;
        this.m.Name = "骑乘";
        this.m.Description = "骑乘坐骑作战。";
        this.m.Icon = "skills/pale_mounted_status.png";
        this.m.IconDisabled = "skills/pale_mounted_status.png";
        this.m.Type = ::Const.SkillType.Racial | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
        this.m.IsSerialized = false;
    }

    function getRider()
    {
        local container = this.getContainer();
        return container == null || ::MSU.isNull(container) ? null : container.getActor();
    }

    // 仍在马上时返回状态表，否则 null
    function getRide()
    {
        local actor = this.getRider();
        local state = actor == null ? null : ::PaleSovereign.Mounts.getState(actor);
        return state != null && state.Riding ? state : null;
    }

    function isHidden()
    {
        return this.getRide() == null;
    }

    function getName()
    {
        local state = this.getRide();
        if (state == null)
            return this.m.Name;
        return "骑乘：" + state.Mount.Name + (::PaleSovereign.Mounts.isLight(this.getRider()) ? "（轻骑兵）" : "（重骑兵）");
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip(), M = ::PaleSovereign.Mounts, state = this.getRide();
        if (state == null)
            return ret;
        local actor = this.getRider(), record = state.Record, nextID = 11;
        local line = function( _icon, _text ) { ret.push({ id = nextID++, type = "text", icon = _icon, text = _text }); };
        ret.push({ id = 8, type = "progressbar", icon = "ui/icons/health.png", value = record.Dur, valueMax = record.DurMax, text = "" + record.Dur + " / " + record.DurMax, style = "hitpoints-slim" });
        local armor = M.getArmorDef(state);
        if (armor != null)
            ret.push({ id = 9, type = "progressbar", icon = "ui/icons/armor_body.png", value = record.ArmorVal, valueMax = armor.Armor, text = "" + record.ArmorVal + " / " + armor.Armor, style = "armor-body-slim" });
        ret.push({ id = 10, type = "progressbar", icon = "ui/icons/fatigue.png", value = state.MountFat, valueMax = state.MountFatMax, text = "坐骑疲劳 " + state.MountFat + " / " + state.MountFatMax, style = "fatigue-slim" });

        local weight = M.getWeight(actor);
        if (M.getEffectiveMountProps(record.Mount).Light == "always")
            line("ui/icons/bag.png", "轻骑兵（" + state.Family.Name + "固定轻骑，甲重 " + weight + " / " + M.WeightLimit + "）");
        else if (M.getEffectiveMountProps(record.Mount).Light == "never")
            line("ui/icons/bag.png", "重骑兵（" + state.Family.Name + "固定重骑）");
        else if (M.isLight(actor))
            line("ui/icons/bag.png", "轻骑兵（甲重 " + weight + " / " + M.WeightLimit + "，无甲或轻鞍甲）");
        else
            line("ui/icons/bag.png", "重骑兵（" + (weight > M.WeightLimit ? "甲重 " + weight + " / " + M.WeightLimit : "披挂" + (armor == null ? "" : M.ArmorClasses[armor.Class].Name) + "型鞍甲") + "）");
        if (M.isLight(actor))
            line("ui/icons/action_points.png", "每回合前 2 格移动各返还 " + ::MSU.Text.colorPositive("1") + " 行动点（最低 1 点/格）");

        line("ui/icons/rf_reach.png", "主手近战触及 " + ::MSU.Text.colorPositive("+" + this.m.AppliedReach));
        if (state.Enemies >= 2 && this.m.AppliedDefense != 0 || this.m.AppliedDefense > 0)
            line("ui/icons/melee_defense.png", (state.Enemies >= 2 ? "陷阵（" + state.Enemies + " 邻敌）：近战防御 " : "近战防御 ") + (this.m.AppliedDefense > 0 ? ::MSU.Text.colorPositive("+" + this.m.AppliedDefense) : ::MSU.Text.colorNegative("" + this.m.AppliedDefense)));
        local baseRDef = "RangedDefense" in state.Family ? state.Family.RangedDefense : -10;
        local rDef = baseRDef + M.Traits.sumStat(record, "RangeDef");
        line("ui/icons/ranged_defense.png", "远程防御 " + (rDef > 0 ? ::MSU.Text.colorPositive("+" + rDef) : ::MSU.Text.colorNegative("" + rDef)) + "，移动仅耗坐骑疲劳（骑手 0 耗）");
        M.Traits.appendTooltip(record,ret);
        local loadWeight = M.getLoadWeight(actor);
        local initDelta = state.Family.Initiative + (armor == null ? 0 : armor.Initiative)+M.Traits.initiative(record,armor);
        local airborne = "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor);
        line("ui/icons/fatigue.png", "坐骑疲劳恢复 " + ::MSU.Text.colorPositive("" + state.MountFatRec) + "/回合（总负重 " + loadWeight + "；" + (airborne ? "空中「深呼吸」不回坐骑疲劳" : "使用「深呼吸」时人马疲劳同减半") + "）");
        if (initDelta != 0)
            line("ui/icons/initiative.png", "主动值 " + (initDelta > 0 ? ::MSU.Text.colorPositive("+" + initDelta) : ::MSU.Text.colorNegative("" + initDelta)));
        line("ui/icons/action_points.png", "武器技能 " + ::MSU.Text.colorNegative("+1") + " 行动点" + (M.hasPerk(actor, "Combat") ? "（骑战免主手近战）" : "") + (state.Family.RangedTaxFree ? "（远程免除）" : (M.hasPerk(actor, "Archery") ? "（骑射免主手远程）" : "")));
        if (M.hasPerk(actor, "Archery"))
            line("ui/icons/ranged_skill.png", "远程命中 " + ::MSU.Text.colorPositive("+" + M.ArcheryHit) + "%（骑射）");
        line("ui/icons/ranged_skill.png", "骑乘远程命中 " + ::MSU.Text.colorNegative("" + M.Traits.jolt(record,state.Family,false)) + "%，本回合移动后改为 " + ::MSU.Text.colorNegative("" + M.Traits.jolt(record,state.Family,true,::PaleSovereign.Flight.isAirborne(actor))) + "%");
        line("ui/icons/fatigue.png", "主手远程攻击疲劳消耗 " + ::MSU.Text.colorNegative("+" + M.ShotFatigue + "%"));
        line("ui/icons/health.png", "身体物理伤害 " + ::MSU.Text.colorPositive("" + M.shareOf(state.Family.ID, state.Rider, state.Record.Mount,state.Record) + "%") + " 由坐骑分担");
        local pull = M.pullRule(state);
        line("ui/icons/special.png", "遭钩拉/击退：耐久 ≥ " + pull.Threshold + "% 稳住并损 " + pull.Loss + " 耐久，否则坠马");
        foreach (text in state.Mount.TraitText)
            line("ui/icons/special.png", text);
        return ret;
    }

    function onAdded()
    {
        local state = this.getRide();
        if (state == null)
            return;
        ::PaleSovereign.Mounts.applyMovement(this.getRider(), state);
        if (state.Family.Charge != null)
            this.getContainer().add(::new("scripts/skills/actives/pale_mounted_charge"));
    }

    function onRemoved()
    {
        this.getContainer().removeByID(::PaleSovereign.Mounts.ChargeID);
    }

    function onCombatStarted()
    {
        local M = ::PaleSovereign.Mounts, actor = this.getRider(), state = this.getRide();
        if (state == null)
            return;
        // 灵体种族技能会在开战时重写移动表，它的次序在前，这里再覆盖一次
        M.applyMovement(actor, state);
        M.refreshDurabilityMax(actor);
        M.refreshMountFatigue(actor);
        state.MountFat = 0;
        state.Turn = M.newTurnState();
        state.Turn.StartTile = actor.isPlacedOnMap() ? actor.getTile() : null;
        M.registerRider(actor);
    }

    // 疲劳只在战斗里算，打完清零，免得大地图上还显示“太累”
    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        local state = this.getRide();
        if (state != null)
            state.MountFat = 0;
    }

    function onTurnStart()
    {
        local M = ::PaleSovereign.Mounts, actor = this.getRider(), state = M.getState(actor);
        if (state == null)
            return;
        if (state.Riding)
        {
            M.refreshMountFatigue(actor);
            M.recoverMountFatigue(actor);
        }
        state.Turn = M.newTurnState();
        state.Turn.StartTile = actor.getTile();
        state.Exposed = false;
        state.Locked = false;
    }

    function onUpdate( _properties )
    {
        this.m.AppliedReach = 0;
        this.m.AppliedDefense = 0;
        local state = this.getRide();
        if (state == null)
            return;
        local M = ::PaleSovereign.Mounts, actor = this.getRider(), bonus = M.getMountedBonus(actor);
        state.Enemies = bonus.Enemies;
        if (M.getMainhandMelee(actor) != null)
            this.m.AppliedReach = bonus.Reach;
        this.m.AppliedDefense = bonus.Defense;
        _properties.Reach += this.m.AppliedReach;
        _properties.MeleeDefense += this.m.AppliedDefense;
        _properties.RangedDefense += "RangedDefense" in state.Family ? state.Family.RangedDefense : -10;
        _properties.MovementFatigueCostAdditional -= M.MountFatStepRelief;
        M.refreshMountFatigue(actor);
        local armor = M.getArmorDef(state);
        _properties.Initiative += state.Family.Initiative + (armor == null ? 0 : armor.Initiative);
        M.Traits.rider(actor,state,_properties,armor);
        if (state.Rider == "spectral")
            _properties.IsImmuneToKnockBackAndGrab = true;
    }

    // 骑乘税放在所有减费之后，此时已是 0 行动点的技能免税
    function onAfterUpdate( _properties )
    {
        local state = this.getRide();
        if (state == null)
            return;
        foreach (skill in ::PaleSovereign.Mounts.getTaxedSkills(this.getRider(), state))
            if (skill.m.ActionPointCost > 0)
                skill.m.ActionPointCost += 1;
        ::PaleSovereign.Mounts.applyShotFatigue(this.getRider());
    }

    // 攻击前按当下站位重算触及：陷阵、惊马、拒马、持矛对骑、非主手近战
    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        local state = this.getRide();
        if (state == null || _skill == null || !_skill.isAttack())
            return;
        local M = ::PaleSovereign.Mounts, actor = this.getRider(), attack = M.describeAttack(_skill, actor), reach = 0;
        if (attack.Slot == "main" && attack.Melee && !(_targetEntity != null && M.ignoresMountReach(_skill, actor, _targetEntity)))
            reach = M.getMountedBonus(actor).Reach;
        _properties.Reach += reach - this.m.AppliedReach;
    }

    function onBeingAttacked( _attacker, _skill, _properties )
    {
        local state = this.getRide();
        if (state == null)
            return;
        local M = ::PaleSovereign.Mounts, actor = this.getRider(), bonus = M.getMountedBonus(actor, M.isBracing(_attacker));
        _properties.Reach += (M.getMainhandMelee(actor) != null ? bonus.Reach : 0) - this.m.AppliedReach;
        _properties.MeleeDefense += bonus.Defense - this.m.AppliedDefense;
    }

    function onBeforeAnySkillExecuted( _skill, _targetTile, _targetEntity, _forFree )
    {
        local M = ::PaleSovereign.Mounts, actor = this.getRider(), state = M.getState(actor);
        if (state == null || !(_skill.getID() in M.SkillRules) || !M.SkillRules[_skill.getID()].Disengage)
            return;
        if (actor.getTile().hasZoneOfControlOtherThan(actor.getAlliedFactions()))
            state.Turn.Disengaged = true;
    }

    function onBeforeDamageReceived(_attacker,_skill,_hitInfo,_properties)
    {
        local st=this.getRide();
        if (st!=null) ::PaleSovereign.Mounts.Traits.statusDamage(st.Record,_skill,_properties);
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        ::PaleSovereign.Mounts.Traits.onHit(this.getRider(),_skill,_targetEntity);
        local charge = ::PaleSovereign.Mounts.Battle.Charge;
        if (charge != null && charge.Phase == "weapon" && ::MSU.isEqual(charge.Rider, this.getRider()) && ::MSU.isEqual(charge.Target, _targetEntity))
            charge.WeaponHit = true;
    }

    // 投网评分：冲锋就绪的骑兵更值得网，已冲完又陷在人堆里的不急
    function getQueryTargetValueMult( _entity, _target, _skill )
    {
        local state = this.getRide();
        if (state == null || _skill == null || _skill.getID() != "actives.throw_net" && _skill.getID() != "actives.rf_net_pull" || !::MSU.isEqual(_target, this.getRider()))
            return 1.0;
        if (state.Family.Charge != null && ::PaleSovereign.Mounts.chargeCooldownLeft(state) == 0)
            return 1.5;
        return state.Enemies >= 2 ? 0.6 : 1.0;
    }
});
