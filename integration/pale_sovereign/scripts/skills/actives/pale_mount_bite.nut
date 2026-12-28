// Wolf family active skill: Bite (撕咬).
// 3 AP, 10 Fatigue, 20-40 + Tier*10 damage (T1 30-50, T2 40-60, T3 50-70, T4 60-80), 1/turn (2/turn for frenzied_direwolf).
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
        this.m.Description = "驱使座狼扑咬相邻敌人。";
        this.m.Icon = "skills/pale_mount_bite.png";
        this.m.IconDisabled = "skills/pale_mount_bite_sw.png";
        this.m.Overlay = "pale_mount_bite";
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
        this.m.InjuriesOnBody = ::Const.Injury.CuttingAndPiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.CuttingAndPiercingHead;
        this.m.DirectDamageMult = 0.25;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.MaxLevelDifference = 1;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DamageType.add(::Const.Damage.DamageType.Cutting);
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
        return { Min = 20 + tier * 10, Max = 40 + tier * 10 };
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
        return 0;
    }

    function getMountFatigueCost()
    {
        return ::PaleSovereign.Mounts.MountFatBite;
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local actor = this.getRider();
        if (actor == null || actor.getCurrentProperties().IsStunned)
            return false;
        if (::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < this.getMountFatigueCost())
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

        local mFat = this.getMountFatigueCost();
        ret.push({
            id = 9,
            type = "text",
            icon = "ui/icons/fatigue.png",
            text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + mFat) + " 点（骑手 0 疲劳）"
        });
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/regular_damage.png",
            text = "造成 [color=" + ::Const.UI.Color.DamageValue + "]" + bounds.Min + " - " + bounds.Max + "[/color] 点伤害（护甲伤害 70%，穿甲 " + (::PaleSovereign.Mounts.Traits.of(this.getRider(),"wolf_rabid_fangs")?"31%":"25%") + "）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "每回合限 " + maxUses + " 次（剩余 " + leftNormal + " 次），不受骑乘触及距离与行动点加价影响"
        });
        if (state != null)
        {
            if (state.Mount.ID == "undead_direwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "寒牙：命中令目标主动值 −20（1 回合）" });
            else if (state.Mount.ID == "tamed_direwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "嗜血：对流血目标伤害 +25%" });
            else if (state.Mount.ID == "frenzied_hellwolf")
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "冥牙：冲锋或撕咬击杀后获 1 次 0 行动点免费撕咬（仍耗坐骑疲劳，不可连锁）" });
        }
        local actor = this.getRider();
        if (actor != null && ::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + ::PaleSovereign.Mounts.mountTiredText(actor, mFat)) });
        else if (this.hasFreeBiteAvailable())
            ret.push({ id = 13, type = "text", icon = "ui/icons/action_points.png", text = ::MSU.Text.colorPositive("免费撕咬就绪：0 行动点（耗坐骑 " + mFat + " 疲劳）") });
        else if (leftNormal <= 0)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("本回合次数已用尽") });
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
        local tr=::PaleSovereign.Mounts.Traits, a=this.getRider();
        if (tr.of(a,"wolf_pack_bond") && tr.withPack(a)) _properties.DamageTotalMult*=1.08;
        if (tr.of(a,"wolf_rabid_fangs"))
        {
            _properties.DamageDirectAdd+=0.06;
            if (_targetEntity!=null && (tr.bleeding(_targetEntity) || _targetEntity.getSkills().hasSkill("effects.pale_mounted_bleed"))) _properties.DamageTotalMult*=1.06;
        }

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
        local wasBleeding = wasAlive && (target.getSkills().hasSkill("effects.bleeding") || target.getSkills().hasSkill("effects.pale_mounted_bleed"));
        local usingFree = this.hasFreeBiteAvailable();
        ::PaleSovereign.Mounts.addMountFatigue(_user, this.getMountFatigueCost());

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

        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);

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

        if (hit && "PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("mount_bite", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile, {
                MountID = state.Mount != null ? state.Mount.ID : "",
                TargetBleeding = wasBleeding
            });
        }

        local killed = wasAlive && (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying());
        if (killed && !usingFree && state.Mount.ID == "frenzied_hellwolf")
            this.grantFreeBite();

        this.m.IsExecutingFreeBite = false;
        _user.getSkills().update();
        return hit;
    }
});
