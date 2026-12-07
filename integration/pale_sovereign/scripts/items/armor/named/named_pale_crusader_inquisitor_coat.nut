// Named Consecrated Crusader armor: named_pale_crusader_inquisitor_coat
this.named_pale_crusader_inquisitor_coat <- ::inherit("scripts/items/armor/named/named_armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 8
    },

    function create()
    {
        this.named_armor.create();
        this.m.ID = "armor.named_pale_crusader_inquisitor_coat";
        this.m.NameList = ["猎魔统领风衣", "断罪银扣精甲", "圣银猎手大衣", "暗夜处刑风衣"];
        this.m.Description = "由圣廷首席甲匠倾力锻造并经高阶圣职祝圣的传世宝甲。";
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorChainmailImpact;
        this.m.InventorySound = ::Const.Sound.ArmorChainmailImpact;
        this.m.Value = 6200;
        this.m.Condition = 210;
        this.m.ConditionMax = 210;
        this.m.StaminaModifier = -16;
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_inquisitor_coat";
        this.m.SpriteDamaged = "bust_pc_inquisitor_coat_damaged";
        this.m.SpriteCorpse = "bust_pc_inquisitor_coat_dead";
        this.m.IconLarge = "pale/pc_inquisitor_coat_140.png";
        this.m.Icon = "pale/pc_inquisitor_coat_70.png";
    }

    function getTooltip()
    {
        local ret = this.named_armor.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.named_armor.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.named_armor.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.named_armor.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.named_armor.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
