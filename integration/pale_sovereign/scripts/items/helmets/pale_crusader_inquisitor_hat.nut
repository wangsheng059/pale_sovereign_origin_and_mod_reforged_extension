// Consecrated Crusader helmet: 审判官铁冠宽檐帽
this.pale_crusader_inquisitor_hat <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_inquisitor_hat";
        this.m.Name = "审判官铁冠宽檐帽";
        this.m.Description = "帽冠外嵌一圈锻铁圣齿纹的处刑官宽檐帽，经祝圣加持令猎手在黑夜与烟尘中目光如炬。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorChainmailImpact;
        this.m.InventorySound = ::Const.Sound.ArmorChainmailImpact;
        this.m.Value = 2600;
        this.m.Condition = 165;
        this.m.ConditionMax = 165;
        this.m.StaminaModifier = -6;
        this.m.Vision = 1;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_inquisitor_hat";
        this.m.SpriteDamaged = "bust_pc_inquisitor_hat_damaged";
        this.m.SpriteCorpse = "bust_pc_inquisitor_hat_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_inquisitor_hat_70.png";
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
