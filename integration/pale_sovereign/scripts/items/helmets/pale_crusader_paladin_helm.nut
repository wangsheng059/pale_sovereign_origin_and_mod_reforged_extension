// Consecrated Crusader helmet: 圣殿铁冠全盔
this.pale_crusader_paladin_helm <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_paladin_helm";
        this.m.Name = "圣殿铁冠全盔";
        this.m.Description = "顶铸鎏金十字铁冠的圣殿骑士全覆式重盔。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 3400;
        this.m.Condition = 280;
        this.m.ConditionMax = 280;
        this.m.StaminaModifier = -16;
        this.m.Vision = -2;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_paladin_helm";
        this.m.SpriteDamaged = "bust_pc_paladin_helm_damaged";
        this.m.SpriteCorpse = "bust_pc_paladin_helm_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_paladin_helm_70.png";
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
