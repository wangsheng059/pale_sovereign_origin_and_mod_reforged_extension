// Consecrated Crusader weapon: 净世圣剑
this.pale_crusader_greatsword <- ::inherit("scripts/items/weapons/greatsword", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.greatsword.create();
        this.m.ID = "weapon.pale_crusader_greatsword";
        this.m.Name = "净世圣剑";
        this.m.Description = "圣光裁决骑士挥舞的宽刃双手圣剑，刃身流转着凛冽寒芒，横扫千军。";
        this.m.IconLarge = "pale/pc_greatsword_140.png";
        this.m.Icon = "pale/pc_greatsword_70.png";
        this.m.ArmamentIcon = "icon_pc_greatsword";
        this.m.Value = 4500;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.StaminaModifier = -14;
        this.m.RegularDamage = 95;
        this.m.RegularDamageMax = 120;
        this.m.DirectDamageMult = 0.35;
        this.m.ArmorDamageMult = 1.25;
        this.m.AdditionalAccuracy = 5;
        this.m.ChanceToHitHead = 10;
        this.m.FatigueOnSkillUse = -2;
        this.m.Reach = 6;
    }

    function getTooltip()
    {
        local ret = this.greatsword.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.greatsword.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.greatsword.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.greatsword.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.greatsword.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
