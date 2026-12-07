// Consecrated Crusader helmet: 圣光翼饰大盔
this.pale_crusader_exemplar_helm <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 8
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_exemplar_helm";
        this.m.Name = "圣光翼饰大盔";
        this.m.Description = "两侧耸立金银圣翼雕饰的裁决骑士统帅大盔，仅凭剪影便令异端胆寒。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 5800;
        this.m.Condition = 330;
        this.m.ConditionMax = 330;
        this.m.StaminaModifier = -20;
        this.m.Vision = -2;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_exemplar_helm";
        this.m.SpriteDamaged = "bust_pc_exemplar_helm_damaged";
        this.m.SpriteCorpse = "bust_pc_exemplar_helm_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_exemplar_helm_70.png";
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
