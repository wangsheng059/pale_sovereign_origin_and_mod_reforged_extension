// Consecrated Crusader weapon: 苦修三节铁链枷
this.pale_crusader_flail <- ::inherit("scripts/items/weapons/three_headed_flail", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 4
    },

    function create()
    {
        this.three_headed_flail.create();
        this.m.ID = "weapon.pale_crusader_flail";
        this.m.Name = "苦修三节铁链枷";
        this.m.Description = "挂有三枚刻经精铁坠头的圣战链枷，挥舞时如狂风暴雨般绕过盾牌砸碎头颅。";
        this.m.IconLarge = "pale/pc_flail_140.png";
        this.m.Icon = "pale/pc_flail_70.png";
        this.m.ArmamentIcon = "icon_pc_flail";
        this.m.Value = 2100;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.StaminaModifier = -12;
        this.m.RegularDamage = 35;
        this.m.RegularDamageMax = 75;
        this.m.DirectDamageMult = 0.35;
        this.m.ArmorDamageMult = 1.05;
        this.m.AdditionalAccuracy = 0;
        this.m.ChanceToHitHead = 20;
        this.m.FatigueOnSkillUse = 0;
        this.m.Reach = 4;
    }

    function getTooltip()
    {
        local ret = this.three_headed_flail.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.three_headed_flail.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.three_headed_flail.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.three_headed_flail.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.three_headed_flail.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
