// Consecrated Crusader helmet: 猎巫人祝圣宽檐帽
this.pale_crusader_witch_hat <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 4
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_witch_hat";
        this.m.Name = "猎巫人祝圣宽檐帽";
        this.m.Description = "高耸尖顶的深色宽檐猎巫帽，帽带别着一枚白银圣印。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = ::Const.Sound.ArmorLeatherImpact;
        this.m.Value = 850;
        this.m.Condition = 115;
        this.m.ConditionMax = 115;
        this.m.StaminaModifier = -4;
        this.m.Vision = 0;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_witch_hat";
        this.m.SpriteDamaged = "bust_pc_witch_hat_damaged";
        this.m.SpriteCorpse = "bust_pc_witch_hat_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_witch_hat_70.png";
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
