// Frost Eagle / Draugr Frost Raven Primary Melee Skill: (4 AP, same-layer; Frost Eagle 38-54 32%/85% +15% head; Frost Raven 28-42 25%/75%)
this.pale_frost_peck <- ::inherit("scripts/skills/skill", {
    m = {
        IsFrostRaven = false
    },

    function create()
    {
        this.m.ID = "actives.pale_frost_peck";
        this.m.Name = "寒啄";
        this.m.Description = "凝结寒霜的尖喙凌厉啄击目标，刺骨阴寒随着创口直透骨髓。";
        this.m.Icon = "skills/pale_frost_peck.png";
        this.m.IconDisabled = "skills/pale_frost_peck_sw.png";
        this.m.Overlay = "pale_frost_peck";
        this.m.SoundOnUse = [
            "sounds/combat/puncture_01.wav",
            "sounds/combat/puncture_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/puncture_hit_01.wav",
            "sounds/combat/puncture_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DirectDamageMult = 0.30;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 8;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "same_layer");
        }
    }

    function setFrostRaven( _v )
    {
        this.m.IsFrostRaven = _v;
        this.m.DirectDamageMult = _v ? 0.25 : 0.30;
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        if (!this.m.IsFrostRaven)
        {
            ret.push({
                id = 7,
                type = "text",
                icon = "ui/icons/chance_to_hit_head.png",
                text = "命中头部概率 " + ::MSU.Text.colorPositive("+15%")
            });
        }
        return ret;
    }

    function onUpdate( _properties )
    {
        if (this.m.IsFrostRaven)
        {
            _properties.DamageRegularMin += 28;
            _properties.DamageRegularMax += 42;
            _properties.DamageArmorMult *= 0.75;
        }
        else
        {
            _properties.DamageRegularMin += 38;
            _properties.DamageRegularMax += 54;
            _properties.DamageArmorMult *= 0.95;
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill == null || _skill.getID() != "actives.pale_beast_charge")
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (this.m.IsFrostRaven)
        {
            local deb = ::new("scripts/skills/effects/pale_frost_raven_chill_effect");
            deb.configurePounceDebuff();
            _targetEntity.getSkills().add(deb);
        }
        else
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_frost_unbalance_effect"));
        }
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        if (!this.m.IsFrostRaven)
        {
            _properties.HitChance[::Const.BodyPart.Head] += 15;
        }
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectThrust);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
