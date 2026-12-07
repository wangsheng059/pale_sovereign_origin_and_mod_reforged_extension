// Consecrated Crusader body armor: 圣殿祝圣板锁甲
this.pale_crusader_paladin_plate <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_paladin_plate";
        this.m.Name = "圣殿祝圣板锁甲";
        this.m.Description = "北方圣殿工坊千锤百炼的祝圣板锁复合重甲，外披金红圣焰罩袍。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 4600;
        this.m.Condition = 285;
        this.m.ConditionMax = 285;
        this.m.StaminaModifier = -31;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_paladin_plate";
        this.m.SpriteDamaged = "bust_pc_paladin_plate_damaged";
        this.m.SpriteCorpse = "bust_pc_paladin_plate_dead";
        this.m.IconLarge = "pale/pc_paladin_plate_140.png";
        this.m.Icon = "pale/pc_paladin_plate_70.png";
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
