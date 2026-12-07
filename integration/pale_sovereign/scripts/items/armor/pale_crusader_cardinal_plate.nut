// Consecrated Crusader body armor: 枢机金丝法袍甲
this.pale_crusader_cardinal_plate <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 12
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_cardinal_plate";
        this.m.Name = "枢机金丝法袍甲";
        this.m.Description = "唯有大审判官与枢机主教方可披挂的绯红金丝法袍胸甲。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 3800;
        this.m.Condition = 175;
        this.m.ConditionMax = 175;
        this.m.StaminaModifier = -14;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_cardinal_plate";
        this.m.SpriteDamaged = "bust_pc_cardinal_plate_damaged";
        this.m.SpriteCorpse = "bust_pc_cardinal_plate_dead";
        this.m.IconLarge = "pale/pc_cardinal_plate_140.png";
        this.m.Icon = "pale/pc_cardinal_plate_70.png";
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
