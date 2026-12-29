// Legendary Crusader Heavy Armor: 圣廷永昼板甲 (Guaranteed drop from Grandmaster Valerian)
this.pale_crusader_eternal_plate <- ::inherit("scripts/items/armor/armor", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 15,
        LastMitigatedRound = -1
    },

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.pale_crusader_eternal_plate";
        this.m.Name = "圣廷永昼板甲";
        this.m.Description = "净世圣廷历代大团长传承的传奇金白全身板甲。甲面镌刻不灭圣印，刀剑难摧，万毒不侵。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.IsIndestructible = true;
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 16000;
        this.m.Condition = 425;
        this.m.ConditionMax = 425;
        this.m.StaminaModifier = -35;
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_pc_eternal_plate";
        this.m.SpriteDamaged = "bust_pc_eternal_plate_damaged";
        this.m.SpriteCorpse = "bust_pc_eternal_plate_dead";
        this.m.IconLarge = "pale/pc_eternal_plate_140.png";
        this.m.Icon = "pale/pc_eternal_plate_70.png";
    }

    function getTooltip()
    {
        local ret = this.armor.getTooltip();
        local extra = [
            { icon = "ui/icons/special.png", text = "免疫毒素" },
            { icon = "ui/icons/special.png", text = "每回合首次遭受攻击时受到的总伤害 [color=" + ::Const.UI.Color.PositiveValue + "]−15%[/color]" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onCombatStarted()
    {
        this.armor.onCombatStarted();
        this.m.LastMitigatedRound = -1;
    }

    function onCombatFinished()
    {
        this.armor.onCombatFinished();
        this.m.LastMitigatedRound = -1;
    }

    function onUpdateProperties( _properties )
    {
        this.armor.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
        _properties.IsImmuneToPoison = true;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.armor.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if (("State" in ::Tactical) && ::Tactical.State != null && ::Time.getRound() != this.m.LastMitigatedRound)
        {
            if (_hitInfo!=null && "FHHit" in _hitInfo && !_hitInfo.FHHit.Block && !("FHNoGuard" in _hitInfo))
            {
                _hitInfo.FHHit.Mitigation*=0.85;
                this.m.LastMitigatedRound=::Time.getRound();
            }
            _properties.DamageReceivedTotalMult *= 0.85;
        }
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onDamageReceived( _damage, _fatalityType, _attacker )
    {
        if (!::Elemental.enabled() && ("State" in ::Tactical) && ::Tactical.State != null)
            this.m.LastMitigatedRound = ::Time.getRound();
        return this.armor.onDamageReceived(_damage, _fatalityType, _attacker);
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
