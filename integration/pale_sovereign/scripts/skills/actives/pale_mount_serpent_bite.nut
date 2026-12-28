// Serpent family active skill: Venomous Fang Lunge (毒牙突咬).
// 3 AP, 0 rider fatigue / 12 mount fatigue, range 1-2 tiles, 1/turn.
// Damage: T2 35-55, T3+ 45-65; 35% direct damage, 90% armor damage.
// IsWeaponSkill = false: no +1 AP mount tax and no mount reach bonus.
// On hit against non-poison-immune targets: applies 2-turn mount_serpent_venom (10 poison dmg/turn, -15 Init).
this.pale_mount_serpent_bite <- ::inherit("scripts/skills/skill", {
    m = {
        UsesThisTurn = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_mount_serpent_bite";
        this.m.Name = "毒牙突咬";
        this.m.Description = "驱使巨蛇探颈突咬 1–2 格内敌人，命中注入冥蛇剧毒。";
        this.m.Icon = "skills/pale_mount_serpent_bite.png";
        this.m.IconDisabled = "skills/pale_mount_serpent_bite_sw.png";
        this.m.Overlay = "pale_mount_serpent_bite";
        this.m.SoundOnUse = [
            "sounds/enemies/dlc6/snake_attack_01.wav",
            "sounds/enemies/dlc6/snake_attack_02.wav",
            "sounds/enemies/dlc6/snake_attack_03.wav",
            "sounds/enemies/dlc6/snake_attack_04.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/enemies/dlc6/snake_attack_hit_01.wav",
            "sounds/enemies/dlc6/snake_attack_hit_02.wav",
            "sounds/enemies/dlc6/snake_attack_hit_03.wav",
            "sounds/enemies/dlc6/snake_attack_hit_04.wav"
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
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        this.m.DirectDamageMult = 0.35;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 1;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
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

    function getDamageBounds()
    {
        local state = this.getState();
        local tier = state != null ? state.Mount.Tier : 2;
        return tier >= 3 ? { Min = 45, Max = 65 } : { Min = 35, Max = 55 };
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding || state.Family.ID != "serpent";
    }

    function getActionPointCost()
    {
        return this.m.ActionPointCost;
    }

    function getFatigueCost()
    {
        return 0;
    }

    function getMountFatigueCost()
    {
        return ::PaleSovereign.Mounts.MountFatSerpentBite;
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
        if (this.m.UsesThisTurn >= 1)
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local bounds = this.getDamageBounds();
        local mFat = this.getMountFatigueCost();
        local left = ::Math.max(0, 1 - this.m.UsesThisTurn);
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
            text = "1–2 格造成 [color=" + ::Const.UI.Color.DamageValue + "]" + bounds.Min + " - " + bounds.Max + "[/color] 点伤害（护甲伤害 90%，穿甲伤害比例 35%）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "命中非毒免目标施加 2 回合【冥蛇蚀毒】（每回合 " + (::PaleSovereign.Mounts.Traits.of(this.getRider(),"serpent_full_gland")?"12 点毒伤，主动值 −19":"10 点毒伤，主动值 −15") + "）"
        });
        ret.push({
            id = 12,
            type = "text",
            icon = "ui/icons/special.png",
            text = "每回合限 1 次（剩余 " + left + " 次），不受骑乘触及距离与行动点加价影响"
        });
        local actor = this.getRider();
        if (actor != null && ::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + ::PaleSovereign.Mounts.mountTiredText(actor, mFat)) });
        else if (left <= 0)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("本回合次数已用尽") });
        return ret;
    }

    function onCombatStarted()
    {
        this.m.UsesThisTurn = 0;
    }

    function onTurnStart()
    {
        this.m.UsesThisTurn = 0;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        local actor = this.getRider();
        if (actor == null)
            return;

        // Strip equipped mainhand weapon's passive onUpdateProperties contribution so serpent bite uses pure mount stats.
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
        _properties.DamageArmorMult *= 0.90;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (_targetEntity.getCurrentProperties().IsImmuneToPoison)
            return;
        if ("Content" in ::PaleSovereign.Mounts && "applyMountStatus" in ::PaleSovereign.Mounts.Content)
            ::PaleSovereign.Mounts.Content.applyMountStatus(_targetEntity, "mount_serpent_venom",::PaleSovereign.Mounts.Traits.of(this.getRider(),"serpent_full_gland"));
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || !_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        ::PaleSovereign.Mounts.addMountFatigue(_user, this.getMountFatigueCost());
        this.m.UsesThisTurn += 1;
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectThrust);
        local hit = this.attackEntity(_user, target);
        if (hit && "PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("mount_serpent_bite", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        _user.getSkills().update();
        return hit;
    }
});
