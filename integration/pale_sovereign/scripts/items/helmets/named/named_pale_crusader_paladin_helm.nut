// Named Consecrated Crusader helmet: named_pale_crusader_paladin_helm
this.named_pale_crusader_paladin_helm <- ::inherit("scripts/items/helmets/named/named_helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.named_helmet.create();
        this.m.ID = "helmet.named_pale_crusader_paladin_helm";
        this.m.NameList = ["白银十字皇冠盔", "圣殿统领全盔", "晨光铁冠重盔", "净世骑士盔"];
        this.m.Description = "冠冕上镌刻神圣祈祷文的传世头盔，历经无数圣战洗礼依然熠熠生辉。";
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 6400;
        this.m.Condition = 290;
        this.m.ConditionMax = 290;
        this.m.StaminaModifier = -16;
        this.m.Vision = -2;
        this.randomizeValues();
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
        local ret = this.named_helmet.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.named_helmet.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.named_helmet.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.named_helmet.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.named_helmet.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
