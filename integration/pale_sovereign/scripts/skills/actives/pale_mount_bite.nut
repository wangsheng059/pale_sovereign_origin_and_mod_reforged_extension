// Wolf family active skill: Bite (撕咬).
// 3 AP, 10 Fatigue, 10-20 + Tier*5 damage, 1/turn (2/turn for frenzied_direwolf).
// IsWeaponSkill = false: no +1 AP mount tax and no mount reach bonus.
// Specials: undead_direwolf (-20 Init 1t), tamed_direwolf (+25% dmg vs bleeding),
// frenzied_hellwolf (max 1 free 0-AP bite this turn after charge or non-free bite kill; still costs Fatigue).
this.pale_mount_bite <- ::inherit("scripts/skills/skill", {
    m = {
        UsesThisTurn = 0,
        FreeBiteReady = false,
        FreeBiteUsedRound = -1,
        IsExecutingFreeBite = false
    },

    function create()
    {
        this.m.ID = "actives.pale_mount_bite";
        this.m.Name = "撕咬";
        this.m.Description = "驱使座狼猛扑啃咬相邻敌人。不计入武器行动点惩罚，也不享受骑乘触及加成。";
        this.m.Icon = "skills/active_61.png";
        this.m.IconDisabled = "skills/active_61_sw.png";
        this.m.Overlay = "active_61";
        this.m.SoundOnUse = [
            "sounds/enemies/wolf_bite_01.wav",
            "sounds/enemies/wolf_bite_02.wav",
            "sounds/enemies/wolf_bite_03.wav",
            "sounds/enemies/wolf_bite_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 10;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = true;
        this.m.InjuriesOnBody = ::Const.Injury.CuttingBody;
        this.m.InjuriesOnHead = ::Const.Injury.CuttingHead;
        this.m.DirectDamageMult = 0.25;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.MaxLevelDifference = 1;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DamageType.add(::Const.Damage.DamageType.Cutting);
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

    function getMaxNormalUses()
    {
        local state = this.getState();
        if (state == null || !state.Riding)
            return 1;
        return state.Mount.ID == "frenzied_direwolf" ? 2 : 1;
    }

    function getDamageBounds()
    {
        local state = this.getState();
        local tier = state != null ? state.Mount.Tier : 1;
        return { Min = 10 + tier * 5, Max = 20 + tier * 5 };
    }

    function hasFreeBiteAvailable()
    {
        local state = this.getState();
        if (state == null || !state.Riding || state.Mount.ID != "frenzied_hellwolf")
            return false;
        local round = ::Tactical.isActive() ? ::Time.getRound() : -1;
        if (this.m.FreeBiteUsedRound == round)
            return false;
        if ("HellwolfFreeUsedRound" in state && state.HellwolfFreeUsedRound == round)
            return false;
        return this.m.FreeBiteReady;
    }

    function grantFreeBite()
    {
        local state = this.getState();
        if (state == null || !state.Riding || state.Mount.ID != "frenzied_hellwolf")
            return;
        local round = ::Tactical.isActive() ? ::Time.getRound() : -1;
        if (this.m.FreeBiteUsedRound == round)
            return;
        if ("HellwolfFreeUsedRound" in state && state.HellwolfFreeUsedRound == round)
            return;
        this.m.FreeBiteReady = true;
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding || state.Family.ID != "wolf";
    }

    function getActionPointCost()
    {
        if (this.hasFreeBiteAvailable())
            return 0;
        return this.m.ActionPointCost;
    }

    function getFatigueCost()
    {
        return this.m.FatigueCost;
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local actor = this.getRider();
        if (actor == null || actor.getCurrentProperties().IsStunned)
            return false;
        local canNormal = this.m.UsesThisTurn < this.getMaxNormalUses();
        local canFree = this.hasFreeBiteAvailable();
        if (!canNormal && !canFree)
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local state = this.getState();
        local bounds = this.getDamageBounds();
        local maxUses = this.getMaxNormalUses();
        local leftNormal = ::Math.max(0, maxUses - this.m.UsesThisTurn);

        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/regular_damage.png",
            text = "造成 [color=" + ::Const.UI.Color.DamageValue + "]" + bounds.Min + " - " + bounds.Max + "[/color] 点伤害（护甲伤害 70%，穿甲 25%）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "每回合可使用 " + maxUses + " 次（本回合剩余 " + leftNormal + " 次）；不受骑乘 +1 行动点惩罚，不享受骑乘触及加成"
        });
        if (state != null)
        {
            if (state.Mount.ID == "undead_direwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "寒牙：命中后使目标主动值 −20，持续 1 回合" });
            else if (state.Mount.ID == "tamed_direwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "嗜血：对正在流血的目标伤害 +25%" });
            else if (state.Mount.ID == "frenzied_direwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "狂猎：每回合可使用 2 次（每次仍耗 3 行动点）" });
            else if (state.Mount.ID == "frenzied_hellwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "狂暴冥狼：冲锋或撕咬击杀后，本回合额外获得 1 次 0 行动点免费撕咬（仍耗疲劳，不可连锁）" });
        }
        if (this.hasFreeBiteAvailable())
            ret.push({ id = 13, type = "text", icon = "ui/icons/action_points.png", text = ::MSU.Text.colorPositive("免费撕咬就绪：本次消耗 0 行动点（仍耗 10 疲劳）") });
        else if (leftNormal <= 0)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("本回合已用尽撕咬次数") });
        return ret;
    }

    function onCombatStarted()
    {
        this.m.UsesThisTurn = 0;
        this.m.FreeBiteReady = false;
        this.m.FreeBiteUsedRound = -1;
        this.m.IsExecutingFreeBite = false;
    }

    function onTurnStart()
    {
        this.m.UsesThisTurn = 0;
        this.m.FreeBiteReady = false;
        this.m.IsExecutingFreeBite = false;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;

        local actor = this.getRider();
        if (actor == null)
            return;

        // Strip equipped mainhand weapon's passive onUpdateProperties contribution so mount bite uses pure wolf stats.
        local weapon = actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (weapon != null && weapon != -1 && weapon.isItemType(::Const.Items.ItemType.Weapon))
        {
            _properties.DamageRegularMin -= weapon.m.RegularDamage;
            _properties.DamageRegularMax -= weapon.m.RegularDamageMax;
            if (weapon.m.ArmorDamageMult > 0.0)
                _properties.DamageArmorMult /= weapon.m.ArmorDamageMult;
            _properties.DamageDirectAdd -= weapon.m.DirectDamageAdd;
            _properties.HitChance[::Const.BodyPart.Head] -= weapon.m.ChanceToHitHead;
        }

        local bounds = this.getDamageBounds();
        _properties.DamageRegularMin += bounds.Min;
        _properties.DamageRegularMax += bounds.Max;
        _properties.DamageArmorMult *= 0.7;

        local state = this.getState();
        if (state != null && state.Mount.ID == "tamed_direwolf" && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local targetSkills = _targetEntity.getSkills();
            if (targetSkills.hasSkill("effects.bleeding") || targetSkills.hasSkill("effects.pale_mounted_bleed"))
                _properties.DamageTotalMult *= 1.25;
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        local state = this.getState();
        if (state != null && state.Mount.ID == "undead_direwolf")
        {
            if ("Content" in ::PaleSovereign.Mounts && "applyMountStatus" in ::PaleSovereign.Mounts.Content)
                ::PaleSovereign.Mounts.Content.applyMountStatus(_targetEntity, "mount_frost_fang");
        }
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || !_targetTile.IsOccupiedByActor)
            return false;

        local target = _targetTile.getEntity();
        local wasAlive = target != null && target.isAlive() && !target.isDying();
        local usingFree = this.hasFreeBiteAvailable();

        if (usingFree)
        {
            local round = ::Time.getRound();
            this.m.FreeBiteReady = false;
            this.m.FreeBiteUsedRound = round;
            state.HellwolfFreeUsedRound <- round;
            this.m.IsExecutingFreeBite = true;
        }
        else
        {
            this.m.UsesThisTurn += 1;
            this.m.IsExecutingFreeBite = false;
        }

        local hit = false;
        try
        {
            hit = this.attackEntity(_user, target);
        }
        catch (e)
        {
            this.m.IsExecutingFreeBite = false;
            throw e;
        }

        local killed = wasAlive && (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying());
        if (killed && !usingFree && state.Mount.ID == "frenzied_hellwolf")
            this.grantFreeBite();

        this.m.IsExecutingFreeBite = false;
        _user.getSkills().update();
        return hit;
    }
});
