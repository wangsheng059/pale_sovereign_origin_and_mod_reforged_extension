// Consecrated Crusader body armor: 圣职祝圣祭袍
this.pale_crusader_priest_vestment <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 8
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_priest_vestment";
        this.m.Name = "圣职祝圣祭袍";
        this.m.Description = "织有金线圣咏经文的洁白随军祭袍，内衬轻便护胸皮革。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ClothEquip;
        this.m.InventorySound = ::Const.Sound.ClothEquip;
        this.m.Value = 1200;
        this.m.Condition = 120;
        this.m.ConditionMax = 120;
        this.m.StaminaModifier = -9;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_priest_vestment";
        this.m.SpriteDamaged = "bust_pc_priest_vestment_damaged";
        this.m.SpriteCorpse = "bust_pc_priest_vestment_dead";
        this.m.IconLarge = "pale/pc_priest_vestment_140.png";
        this.m.Icon = "pale/pc_priest_vestment_70.png";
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
