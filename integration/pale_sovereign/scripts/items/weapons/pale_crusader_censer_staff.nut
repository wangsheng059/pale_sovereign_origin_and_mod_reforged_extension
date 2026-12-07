// Consecrated 2-tile Censer Staff: 祝圣香炉权杖
this.pale_crusader_censer_staff <- ::inherit("scripts/items/weapons/polehammer", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 8,
        PaleRDefBonus = 0
    },

    function create()
    {
        this.polehammer.create();
        this.m.ID = "weapon.pale_crusader_censer_staff";
        this.m.Name = "祝圣香炉权杖";
        this.m.Description = "顶端悬着黄铜圣火香炉的制式两格长柄权杖，既能引导神圣祷言，亦可在二线重击破甲。";
        this.m.IconLarge = "pale/pc_censer_staff_140.png";
        this.m.Icon = "pale/pc_censer_staff_70.png";
        this.m.ArmamentIcon = "icon_pc_censer_staff";
        this.m.RangeMin = 1;
        this.m.RangeMax = 2;
        this.m.RangeIdeal = 2;
        this.m.Reach = 6;
        this.m.Value = 2400;
        this.m.Condition = 76.0;
        this.m.ConditionMax = 76.0;
        this.m.StaminaModifier = -10;
        this.m.RegularDamage = 48;
        this.m.RegularDamageMax = 68;
        this.m.DirectDamageMult = 0.45;
        this.m.ArmorDamageMult = 1.00;
    }

    function getTooltip()
    {
        local ret = this.polehammer.getTooltip();
        local extra = this.m.PaleRDefBonus > 0
            ? [{ icon = "ui/icons/ranged_defense.png", text = "远程防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + this.m.PaleRDefBonus + "[/color]" }]
            : null;
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.polehammer.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.RangedDefense += this.m.PaleRDefBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.polehammer.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.polehammer.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.polehammer.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
