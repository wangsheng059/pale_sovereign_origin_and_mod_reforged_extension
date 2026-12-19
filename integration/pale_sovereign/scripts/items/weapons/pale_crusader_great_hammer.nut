// Consecrated Crusader weapon: 圣光裁决巨锤
this.pale_crusader_great_hammer <- ::inherit("scripts/items/weapons/two_handed_hammer", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.two_handed_hammer.create();
        this.m.ID = "weapon.pale_crusader_great_hammer";
        this.m.Name = "圣光裁决巨锤";
        this.m.Description = "沉重无比的双手圣徽战锤，每一次轰击都伴随震耳欲聋的碎甲巨响。";
        this.m.IconLarge = "pale/pc_great_hammer_140.png";
        this.m.Icon = "pale/pc_great_hammer_70.png";
        this.m.ArmamentIcon = "icon_pc_great_hammer";
        this.m.Value = 4800;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.StaminaModifier = -18;
        this.m.RegularDamage = 80;
        this.m.RegularDamageMax = 105;
        this.m.DirectDamageMult = 0.5;
        this.m.ArmorDamageMult = 2.15;
        this.m.AdditionalAccuracy = 0;
        this.m.ChanceToHitHead = 5;
        this.m.FatigueOnSkillUse = -2;
        this.m.Reach = 6;
    }

    function getTooltip()
    {
        local ret = this.two_handed_hammer.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.two_handed_hammer.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.two_handed_hammer.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.two_handed_hammer.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.two_handed_hammer.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
