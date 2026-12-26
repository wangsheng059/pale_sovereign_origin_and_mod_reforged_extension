// Solo Wyvern Grounded Reach Skill: (5 AP, ground-only range 1-2; Young 34-50 28%/85%, Adult 48-68 32%/95% + pale_wyvern_poison_effect)
this.pale_wyvern_tail_sting <- ::inherit("scripts/skills/skill", {
    m = {
        IsAdult = false
    },

    function create()
    {
        this.m.ID = "actives.pale_wyvern_tail_sting";
        this.m.Name = "尾刺";
        this.m.Description = "落地时甩出末端带毒钩的长尾刺向 1–2 格内的敌人，命中后注入【双足飞龙剧毒】。";
        this.m.Icon = "skills/pale_wyvern_tail_sting.png";
        this.m.IconDisabled = "skills/pale_wyvern_tail_sting_sw.png";
        this.m.Overlay = "pale_wyvern_tail_sting";
        this.m.SoundOnUse = [
            "sounds/enemies/lindwurm_tail_slam_01.wav",
            "sounds/enemies/lindwurm_tail_slam_02.wav",
            "sounds/enemies/lindwurm_tail_slam_03.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/impale_01.wav",
            "sounds/combat/impale_02.wav",
            "sounds/combat/impale_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 4;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DirectDamageMult = 0.28;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 14;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ground_only");
        }
    }

    function setAdult( _v )
    {
        this.m.IsAdult = _v;
        this.m.DirectDamageMult = _v ? 0.32 : 0.28;
        this.m.FatigueCost = _v ? 16 : 14;
    }

    function isUsable()
    {
        local actor = this.getContainer().getActor();
        if (actor != null && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor))
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/vision.png",
            text = "攻击距离为 " + ::MSU.Text.colorPositive("2") + " 格（仅限地面使用）"
        });
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/special.png",
            text = "命中施加 3 回合【双足飞龙剧毒】（每回合 10 点毒伤，主动值 −10）"
        });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        // Override pale_wyvern_bite's passive onUpdate stats so tail sting uses its own exact damage bounds.
        if (this.m.IsAdult)
        {
            _properties.DamageRegularMin = _properties.DamageRegularMin - 62 + 48;
            _properties.DamageRegularMax = _properties.DamageRegularMax - 88 + 68;
            _properties.DamageArmorMult = (_properties.DamageArmorMult / 1.20) * 0.95;
        }
        else
        {
            _properties.DamageRegularMin = _properties.DamageRegularMin - 46 + 34;
            _properties.DamageRegularMax = _properties.DamageRegularMax - 64 + 50;
            _properties.DamageArmorMult = (_properties.DamageArmorMult / 1.05) * 0.85;
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (!_targetEntity.getCurrentProperties().IsImmuneToPoison)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_wyvern_poison_effect"));
        }
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectThrust);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
