// Consecrated Crusader body armor: 猎巫人银扣大衣
this.pale_crusader_witch_coat <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 4
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_witch_coat";
        this.m.Name = "猎巫人银扣大衣";
        this.m.Description = "以厚实黑褐鞣皮缝制、排布祝圣纯银搭扣的猎巫大衣，便于林地追猎与翻滚射击。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = ::Const.Sound.ArmorLeatherImpact;
        this.m.Value = 1350;
        this.m.Condition = 155;
        this.m.ConditionMax = 155;
        this.m.StaminaModifier = -12;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_witch_coat";
        this.m.SpriteDamaged = "bust_pc_witch_coat_damaged";
        this.m.SpriteCorpse = "bust_pc_witch_coat_dead";
        this.m.IconLarge = "pale/pc_witch_coat_140.png";
        this.m.Icon = "pale/pc_witch_coat_70.png";
    }

    function getTooltip()
    {
        local ret = this.armor.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.armor.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.armor.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.armor.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.armor.onDeserialize(_in);
        local desec = _in.readU8() != 0;
        if (desec)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
