// Consecrated Crusader helmet: 圣光红衣主教冠
this.pale_crusader_cardinal_crown <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 10
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_cardinal_crown";
        this.m.Name = "圣光红衣主教冠";
        this.m.Description = "镶有鎏金圣徽与精钢内衬的枢机审判官礼冠，庄严而不可侵犯。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 2800;
        this.m.Condition = 155;
        this.m.ConditionMax = 155;
        this.m.StaminaModifier = -7;
        this.m.Vision = 0;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_cardinal_crown";
        this.m.SpriteDamaged = "bust_pc_cardinal_crown_damaged";
        this.m.SpriteCorpse = "bust_pc_cardinal_crown_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_cardinal_crown_70.png";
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
