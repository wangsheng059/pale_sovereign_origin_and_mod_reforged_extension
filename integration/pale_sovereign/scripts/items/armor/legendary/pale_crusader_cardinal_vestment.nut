// Legendary Crusader Nimble Armor: 枢机圣焰金袍 (Guaranteed HQ drop — Cardinal Sebastian 3-piece set)
this.pale_crusader_cardinal_vestment <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 16
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_cardinal_vestment";
        this.m.Name = "枢机圣焰金袍";
        this.m.Description = "红衣主教塞巴斯蒂安的传奇枢机礼袍。猩红天鹅绒内衬轻盈金丝鳞甲，垂挂圣廷圣十字徽章，轻若无物却能偏转飞矢、拂去毒火。";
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
        this.m.Condition = 255;
        this.m.ConditionMax = 255;
        this.m.StaminaModifier = -11;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_cardinal_vestment";
        this.m.SpriteDamaged = "bust_pc_cardinal_vestment_damaged";
        this.m.SpriteCorpse = "bust_pc_cardinal_vestment_dead";
        this.m.IconLarge = "pale/pc_cardinal_vestment_140.png";
        this.m.Icon = "pale/pc_cardinal_vestment_70.png";
    }

    function getTooltip()
    {
        local ret = this.armor.getTooltip();
        local extra = [
            { icon = "ui/icons/ranged_defense.png", text = "遭受远程攻击时受到的伤害 [color=" + ::Const.UI.Color.PositiveValue + "]−20%[/color]" },
            { icon = "ui/icons/fatigue.png", text = "每回合开始自动恢复 [color=" + ::Const.UI.Color.PositiveValue + "]4[/color] 点疲劳值，并净化自身 1 个流血、中毒或灼烧状态" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onTurnStart()
    {
        this.armor.onTurnStart();
        local container = this.getContainer();
        local actor = container != null && !::MSU.isNull(container) ? container.getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive())
            return;
        actor.setFatigue(::Math.max(0, actor.getFatigue() - 4));
        local sk = actor.getSkills();
        if (sk != null)
        {
            foreach (dotId in [
                "effects.bleeding",
                "effects.spider_poison",
                "effects.goblin_poison",
                "effects.pale_crusader_baptism_burn"
            ])
            {
                if (sk.hasSkill(dotId))
                {
                    sk.removeByID(dotId);
                    break;
                }
            }
        }
    }

    function onUpdateProperties( _properties )
    {
        this.armor.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.DamageReceivedRangedMult *= 0.80;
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
