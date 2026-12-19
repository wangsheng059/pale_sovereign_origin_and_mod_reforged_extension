// Legendary Crusader Nimble Helmet: 净世至高冠冕 (Guaranteed HQ drop — Cardinal Sebastian 3-piece set)
this.pale_crusader_cardinal_tiara <- ::inherit("scripts/items/helmets/helmet", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 14
    },

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.pale_crusader_cardinal_tiara";
        this.m.Name = "净世至高冠冕";
        this.m.Description = "净世圣廷最高神权的象征——三层古金红宝石冠冕镶嵌于猩红丝绸高冠之上。戴此冠者即便身陷尸山血海，心志亦如磐石难移。";
        this.m.SlotType = ::Const.ItemSlot.Head;
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.IsIndestructible = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 13000;
        this.m.Condition = 225;
        this.m.ConditionMax = 225;
        this.m.StaminaModifier = -5;
        this.m.Vision = 0;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_cardinal_tiara";
        this.m.SpriteDamaged = "bust_pc_cardinal_tiara_damaged";
        this.m.SpriteCorpse = "bust_pc_cardinal_tiara_dead";
        this.m.IconLarge = "";
        this.m.Icon = "pale/pc_cardinal_tiara_70.png";
    }

    function getTooltip()
    {
        local ret = this.helmet.getTooltip();
        local extra = [
            { icon = "ui/icons/bravery.png", text = "所有士气检定额外获得 [color=" + ::Const.UI.Color.PositiveValue + "]+10[/color] 决心修正" },
            { icon = "ui/icons/special.png", text = "每回合开始若士气低于「沉着」，自动恢复 1 级士气状态" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onTurnStart()
    {
        this.helmet.onTurnStart();
        local container = this.getContainer();
        local actor = container != null && !::MSU.isNull(container) ? container.getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive())
            return;
        local ms = actor.getMoraleState();
        if (ms != ::Const.MoraleState.Ignore && ms < ::Const.MoraleState.Steady)
            actor.setMoraleState(ms + 1);
    }

    function onUpdateProperties( _properties )
    {
        this.helmet.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        for (local i = 0; i < _properties.MoraleCheckBravery.len(); ++i)
            _properties.MoraleCheckBravery[i] += 10;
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
