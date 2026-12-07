// Consecrated Crusader helmet: 圣职礼冠兜帽
this.pale_crusader_priest_mitre <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_priest_mitre";
        this.m.Name = "圣职礼冠兜帽";
        this.m.Description = "绣有金红圣火徽记的随军牧师高冠兜帽。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ClothEquip;
        this.m.InventorySound = ::Const.Sound.ClothEquip;
        this.m.Value = 780;
        this.m.Condition = 105;
        this.m.ConditionMax = 105;
        this.m.StaminaModifier = -5;
        this.m.Vision = 0;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_priest_mitre";
        this.m.SpriteDamaged = "bust_pc_priest_mitre_damaged";
        this.m.SpriteCorpse = "bust_pc_priest_mitre_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_priest_mitre_70.png";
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
