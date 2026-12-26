// Solo Gryphon Secondary Grounded Melee Skill: (5 AP, ground-only; 52-74 dmg, 38% direct, 135% armor, +15% chance to hit head)
this.pale_gryphon_beak <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_gryphon_beak";
        this.m.Name = "重啄";
        this.m.Description = "狮鹫收拢双翼蓄力，以坚逾精铁的鹰喙自上而下猛凿猎物头盔与胸甲。";
        this.m.Icon = "skills/pale_gryphon_beak.png";
        this.m.IconDisabled = "skills/pale_gryphon_beak_sw.png";
        this.m.Overlay = "pale_gryphon_beak";
        this.m.SoundOnUse = [
            "sounds/combat/strike_down_01.wav",
            "sounds/combat/strike_down_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/strike_down_hit_01.wav",
            "sounds/combat/strike_down_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 2;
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
        this.m.DirectDamageMult = 0.38;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 14;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ground_only");
        }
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
            icon = "ui/icons/chance_to_hit_head.png",
            text = "命中头部几率 " + ::MSU.Text.colorPositive("+15%")
        });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        _properties.DamageRegularMin = _properties.DamageRegularMin - 56 + 52;
        _properties.DamageRegularMax = _properties.DamageRegularMax - 82 + 74;
        _properties.DamageArmorMult = (_properties.DamageArmorMult / 1.10) * 1.35;
        _properties.HitChance[::Const.BodyPart.Head] += 15;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectThrust);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
