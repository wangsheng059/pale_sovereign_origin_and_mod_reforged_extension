// Legendary Crusader Heavy Helmet: 永昼炽翼圣盔 (Guaranteed HQ drop — Grandmaster Valerian 3-piece set)
this.pale_crusader_eternal_helm <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 12
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_eternal_helm";
        this.m.Name = "永昼炽翼圣盔";
        this.m.Description = "圣廷大团长瓦勒里安佩戴的传奇双翼全覆圣盔。象牙釉面与古金炽翼铸为一体，任凭重锤震击亦难撼动执剑者的心神。";
        this.m.SlotType = ::Const.ItemSlot.Head;
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.IsIndestructible = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 14000;
        this.m.Condition = 400;
        this.m.ConditionMax = 400;
        this.m.StaminaModifier = -20;
        this.m.Vision = -1;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_eternal_helm";
        this.m.SpriteDamaged = "bust_pc_eternal_helm_damaged";
        this.m.SpriteCorpse = "bust_pc_eternal_helm_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_eternal_helm_70.png";
    }

    function getTooltip()
    {
        local ret = this.helmet.getTooltip();
        local extra = [
            { icon = "ui/icons/special.png", text = "免疫 [color=" + ::Const.UI.Color.PositiveValue + "]眩晕[/color]" },
            { icon = "ui/icons/special.png", text = "头部遭受攻击时受到的总伤害 [color=" + ::Const.UI.Color.PositiveValue + "]−15%[/color]" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.helmet.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.IsImmuneToStun = true;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.helmet.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if (_hitInfo != null && _hitInfo.BodyPart == ::Const.BodyPart.Head)
        {
            if ("FHHit" in _hitInfo && _hitInfo.FHHit.Mode=="direct") _hitInfo.FHHit.Mitigation*=0.85;
            _properties.DamageReceivedTotalMult *= 0.85;
        }
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = 0;
    }

    function onSerialize( _out )
    {
        this.helmet.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.helmet.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
