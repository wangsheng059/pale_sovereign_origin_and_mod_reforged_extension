// Consecrated Crusader body armor: 苦修链衬僧袍
this.pale_crusader_monk_robe <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 3
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_monk_robe";
        this.m.Name = "苦修链衬僧袍";
        this.m.Description = "粗糙灰白苦修麻袍下内衬细密铁环，胸前缝着暗红十字圣布。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = ::Const.Sound.ArmorLeatherImpact;
        this.m.Value = 550;
        this.m.Condition = 125;
        this.m.ConditionMax = 125;
        this.m.StaminaModifier = -10;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_monk_robe";
        this.m.SpriteDamaged = "bust_pc_monk_robe_damaged";
        this.m.SpriteCorpse = "bust_pc_monk_robe_dead";
        this.m.IconLarge = "pale/pc_monk_robe_140.png";
        this.m.Icon = "pale/pc_monk_robe_70.png";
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
