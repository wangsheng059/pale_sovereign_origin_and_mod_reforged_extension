// Named Consecrated Crusader weapon: named_pale_crusader_sword
this.named_pale_crusader_sword <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "weapon.named_pale_crusader_sword";
        this.m.NameList = ["白银圣锋", "圣殿护法剑", "祝圣晨光剑", "净罪骑士剑"];
        this.m.Description = "经圣廷大匠与枢机主教联手祝圣的传世名器，工艺与杀伤力皆臻化境。";
        this.m.Value = 5200;
        this.m.BaseItemScript = "scripts/items/weapons/pale_crusader_sword";
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.IconLarge = "pale/pc_sword_140.png";
        this.m.Icon = "pale/pc_sword_70.png";
        this.m.ArmamentIcon = "icon_pc_sword";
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
