// Giant Eagle Primary Melee Skill: (4 AP, same-layer air & ground; 36-52 dmg, 30% direct, 85% armor, +15% chance to hit head)
this.pale_eagle_peck <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_eagle_peck";
        this.m.Name = "猛啄";
        this.m.Description = "山地巨鹰以锐利弯喙迅疾啄击猎物的面门与脖颈。";
        this.m.Icon = "skills/pale_eagle_peck.png";
        this.m.IconDisabled = "skills/pale_eagle_peck_sw.png";
        this.m.Overlay = "pale_eagle_peck";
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

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/chance_to_hit_head.png",
            text = "命中头部概率 " + ::MSU.Text.colorPositive("+15%")
        });
        return ret;
    }

    function onUpdate( _properties )
    {
        _properties.DamageRegularMin += 36;
        _properties.DamageRegularMax += 52;
        _properties.DamageArmorMult *= 0.85;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        _properties.HitChance[::Const.BodyPart.Head] += 15;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectThrust);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
