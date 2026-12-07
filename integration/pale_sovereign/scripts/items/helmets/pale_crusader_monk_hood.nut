// Consecrated Crusader helmet: 苦修麻布兜帽
this.pale_crusader_monk_hood <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 2
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_monk_hood";
        this.m.Name = "苦修麻布兜帽";
        this.m.Description = "浸过圣盐水的粗麻兜帽，额前束有一道铁箍。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = ::Const.Sound.ArmorLeatherImpact;
        this.m.Value = 320;
        this.m.Condition = 95;
        this.m.ConditionMax = 95;
        this.m.StaminaModifier = -4;
        this.m.Vision = 0;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_monk_hood";
        this.m.SpriteDamaged = "bust_pc_monk_hood_damaged";
        this.m.SpriteCorpse = "bust_pc_monk_hood_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_monk_hood_70.png";
    }

    function getTooltip()
    {
        local ret = this.helmet.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.helmet.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.helmet.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.helmet.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.helmet.onDeserialize(_in);
        local desec = _in.readU8() != 0;
        if (desec)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
