// Consecrated Crusader shield: 圣焰鸢盾
this.pale_crusader_kite_shield <- ::inherit("scripts/items/shields/kite_shield", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.kite_shield.create();
        this.m.ID = "shield.pale_crusader_kite";
        this.m.Name = "圣焰鸢盾";
        this.m.Description = "包覆精钢边框、绘有金红圣焰十字纹章的加固鸢盾。";
        this.m.Variant = 1;
        this.updateVariant();
        this.m.Value = 1400;
        this.m.MeleeDefense = 18;
        this.m.RangedDefense = 22;
        this.m.StaminaModifier = -14;
        this.m.Condition = 60;
        this.m.ConditionMax = 60;
    }

    function updateVariant()
    {
        this.m.Sprite = "pc_kite_shield";
        this.m.SpriteDamaged = "pc_kite_shield_damaged";
        this.m.ShieldDecal = "shield_kite_01_destroyed";
        this.m.IconLarge = "pale/pc_kite_shield_140.png";
        this.m.Icon = "pale/pc_kite_shield_70.png";
    }

    function getTooltip()
    {
        local ret = this.kite_shield.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.kite_shield.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.kite_shield.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.kite_shield.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.kite_shield.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
