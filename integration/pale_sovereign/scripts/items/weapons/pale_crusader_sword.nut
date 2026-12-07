// Consecrated Crusader weapon: 祝圣圣殿长剑
this.pale_crusader_sword <- ::inherit("scripts/items/weapons/noble_sword", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.noble_sword.create();
        this.m.ID = "weapon.pale_crusader_sword";
        this.m.Name = "祝圣圣殿长剑";
        this.m.Description = "剑脊镌刻圣廷铭文的精钢单手长剑，重心极佳，出剑凌厉精准。";
        this.m.IconLarge = "pale/pc_sword_140.png";
        this.m.Icon = "pale/pc_sword_70.png";
        this.m.ArmamentIcon = "icon_pc_sword";
        this.m.Value = 2600;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.StaminaModifier = -8;
        this.m.RegularDamage = 48;
        this.m.RegularDamageMax = 56;
        this.m.DirectDamageMult = 0.25;
        this.m.ArmorDamageMult = 0.9;
        this.m.AdditionalAccuracy = 5;
        this.m.ChanceToHitHead = 10;
        this.m.FatigueOnSkillUse = 0;
        this.m.Reach = 4;
    }

    function getTooltip()
    {
        local ret = this.noble_sword.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.noble_sword.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.noble_sword.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.noble_sword.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.noble_sword.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
