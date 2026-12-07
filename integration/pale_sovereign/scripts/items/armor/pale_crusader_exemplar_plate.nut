// Consecrated Crusader body armor: 圣光裁决全身板甲
this.pale_crusader_exemplar_plate <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 10
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_exemplar_plate";
        this.m.Name = "圣光裁决全身板甲";
        this.m.Description = "圣光裁决骑士披挂的顶级全身板甲，甲片衔接精密，能卸去重击带来的震荡疲劳。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 7800;
        this.m.Condition = 345;
        this.m.ConditionMax = 345;
        this.m.StaminaModifier = -38;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_exemplar_plate";
        this.m.SpriteDamaged = "bust_pc_exemplar_plate_damaged";
        this.m.SpriteCorpse = "bust_pc_exemplar_plate_dead";
        this.m.IconLarge = "pale/pc_exemplar_plate_140.png";
        this.m.Icon = "pale/pc_exemplar_plate_70.png";
    }

    function getTooltip()
    {
        local ret = this.armor.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, [{ icon = "ui/icons/fatigue.png", text = "受击产生的疲劳累积 [color=" + ::Const.UI.Color.PositiveValue + "]-15%[/color]" }]);
    }

    function onUpdateProperties( _properties )
    {
        this.armor.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.FatigueReceivedPerHitMult *= 0.85;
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
