// Legendary Crusader Nimble Armor: 断罪银扣猎魔风衣 (Guaranteed HQ drop — Chief Witch Hunter Malcolm 3-piece set)
this.pale_crusader_judgement_coat <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 10
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_judgement_coat";
        this.m.Name = "断罪银扣猎魔风衣";
        this.m.Description = "首席猎巫人马尔科姆贴身穿着的暗黑秘银风衣。雕纹银甲护肩、斜挎圣银箭袋与红蜡断罪敕令，专为在近身突袭中全身而退并处决受咒猎物而造。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.IsIndestructible = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorChainmailImpact;
        this.m.InventorySound = ::Const.Sound.ArmorChainmailImpact;
        this.m.Value = 14000;
        this.m.Condition = 265;
        this.m.ConditionMax = 265;
        this.m.StaminaModifier = -11;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_judgement_coat";
        this.m.SpriteDamaged = "bust_pc_judgement_coat_damaged";
        this.m.SpriteCorpse = "bust_pc_judgement_coat_dead";
        this.m.IconLarge = "pale/pc_judgement_coat_140.png";
        this.m.Icon = "pale/pc_judgement_coat_70.png";
    }

    function getTooltip()
    {
        local ret = this.armor.getTooltip();
        local extra = [
            { icon = "ui/icons/direct_damage.png", text = "远程攻击带有【诉罪】、流血、中毒、眩晕、茫然、定身或踉跄的目标时，总伤害与穿甲伤害比例各 [color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color]" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.armor.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        this.armor.onAnySkillUsed(_skill, _targetEntity, _properties);
        if (_skill == null || !_skill.isRanged() || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive())
            return;
        local sk = _targetEntity.getSkills();
        if (sk == null)
            return;
        foreach (debuffId in [
            "effects.pale_crusader_indicted",
            "effects.bleeding",
            "effects.spider_poison",
            "effects.goblin_poison",
            "effects.stunned",
            "effects.dazed",
            "effects.net",
            "effects.rooted",
            "effects.staggered",
            "effects.pale_crusader_baptism_burn"
        ])
        {
            if (sk.hasSkill(debuffId))
            {
                _properties.DamageTotalMult *= 1.10;
                _properties.DamageDirectAdd += 0.10;
                break;
            }
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.armor.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = 0;
    }

    function onSerialize( _out )
    {
        this.armor.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.armor.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
