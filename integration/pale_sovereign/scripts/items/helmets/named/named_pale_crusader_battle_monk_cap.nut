// Named Consecrated Crusader helmet: named_pale_crusader_battle_monk_cap
this.named_pale_crusader_battle_monk_cap <- ::inherit("scripts/items/helmets/named/named_helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.named_helmet.create();
        this.m.ID = "helmet.named_pale_crusader_battle_monk_cap";
        this.m.NameList = ["苦修铁冠", "净血圣戒战帽", "荆棘金箍帽", "圣拳护额冠"];
        this.m.Description = "冠冕上镌刻神圣祈祷文的传世头盔，历经无数圣战洗礼依然熠熠生辉。";
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorChainmailImpact;
        this.m.InventorySound = ::Const.Sound.ArmorChainmailImpact;
        this.m.Value = 3200;
        this.m.Condition = 150;
        this.m.ConditionMax = 150;
        this.m.StaminaModifier = -6;
        this.m.Vision = 0;
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_battle_monk_cap";
        this.m.SpriteDamaged = "bust_pc_battle_monk_cap_damaged";
        this.m.SpriteCorpse = "bust_pc_battle_monk_cap_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_battle_monk_cap_70.png";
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
