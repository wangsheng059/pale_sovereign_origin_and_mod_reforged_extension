// Legendary Crusader Nimble Helmet: 破妄鹰眼审判帽 (Guaranteed HQ drop — Chief Witch Hunter Malcolm 3-piece set)
this.pale_crusader_judgement_hat <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 10
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_judgement_hat";
        this.m.Name = "破妄鹰眼审判帽";
        this.m.Description = "首席猎巫人马尔科姆的宽檐黑皮高帽与拉丝秘银鹰喙面具。双枚琥珀炼金镜片能洞穿黑夜迷雾与掩体阴影，精准锁定异端咽喉。";
        this.m.SlotType = ::Const.ItemSlot.Head;
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.IsIndestructible = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorChainmailImpact;
        this.m.InventorySound = ::Const.Sound.ArmorChainmailImpact;
        this.m.Value = 13000;
        this.m.Condition = 220;
        this.m.ConditionMax = 220;
        this.m.StaminaModifier = -4;
        this.m.Vision = 2;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_judgement_hat";
        this.m.SpriteDamaged = "bust_pc_judgement_hat_damaged";
        this.m.SpriteCorpse = "bust_pc_judgement_hat_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_judgement_hat_70.png";
    }

    function getTooltip()
    {
        local ret = this.helmet.getTooltip();
        local extra = [
            { icon = "ui/icons/vision.png", text = "完全免疫 [color=" + ::Const.UI.Color.PositiveValue + "]夜战[/color] 视野、远程命中与远程防御惩罚" },
            { icon = "ui/icons/ranged_skill.png", text = "远程攻击被掩体阻挡的几率 [color=" + ::Const.UI.Color.PositiveValue + "]−25%[/color]，爆头几率 [color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color]" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.helmet.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.IsAffectedByNight = false;
        _properties.RangedAttackBlockedChanceMult *= 0.75;
        _properties.HitChance[::Const.BodyPart.Head] += 10;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.helmet.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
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
