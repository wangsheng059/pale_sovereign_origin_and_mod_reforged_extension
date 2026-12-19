// Named Consecrated Crusader weapon: named_pale_crusader_censer_staff
this.named_pale_crusader_censer_staff <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 12,
        PaleRDefBonus = 4
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "weapon.named_pale_crusader_censer_staff";
        this.m.NameList = ["枢机圣焰权杖", "净世金炉杖", "圣典宣道大杖", "永燃香炉权杖"];
        this.m.Description = "经圣廷大匠与枢机主教联手祝圣的传世名器，工艺与杀伤力皆臻化境。";
        this.m.Value = 6800;
        this.m.BaseItemScript = "scripts/items/weapons/pale_crusader_high_censer_staff";
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.IconLarge = "pale/pc_high_censer_140.png";
        this.m.Icon = "pale/pc_high_censer_70.png";
        this.m.ArmamentIcon = "icon_pc_high_censer";
    }

    function getTooltip()
    {
        local ret = this.named_weapon.getTooltip();
        local extra = this.m.PaleRDefBonus > 0 ? [{ icon = "ui/icons/ranged_defense.png", text = "远程防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + this.m.PaleRDefBonus + "[/color]" }] : null;
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.named_weapon.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.RangedDefense += this.m.PaleRDefBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.named_weapon.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.named_weapon.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.named_weapon.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
