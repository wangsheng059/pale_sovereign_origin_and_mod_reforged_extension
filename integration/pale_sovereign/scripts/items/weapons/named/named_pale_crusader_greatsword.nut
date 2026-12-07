// Named Consecrated Crusader weapon: named_pale_crusader_greatsword
this.named_pale_crusader_greatsword <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "weapon.named_pale_crusader_greatsword";
        this.m.NameList = ["圣焰裁决剑", "晨曦斩魔剑", "白银誓约大剑", "净世光辉剑", "圣堂断罪刃"];
        this.m.Description = "经圣廷大匠与枢机主教联手祝圣的传世名器，工艺与杀伤力皆臻化境。";
        this.m.Value = 7800;
        this.m.BaseItemScript = "scripts/items/weapons/pale_crusader_greatsword";
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.IconLarge = "pale/pc_greatsword_140.png";
        this.m.Icon = "pale/pc_greatsword_70.png";
        this.m.ArmamentIcon = "icon_pc_greatsword";
    }

    function getTooltip()
    {
        local ret = this.named_weapon.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.named_weapon.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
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
