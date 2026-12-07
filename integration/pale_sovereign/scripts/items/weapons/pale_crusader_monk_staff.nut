// Consecrated 2-tile Monk Staff: 圣木铁箍长杖
this.pale_crusader_monk_staff <- ::inherit("scripts/items/weapons/weapon", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 4
    },

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.pale_crusader_monk_staff";
        this.m.Name = "圣木铁箍长杖";
        this.m.Description = "以坚韧铁橡木制成、两端包覆祝圣铁箍的苦修长杖，可在两格距离外迅猛敲击并逼退来敌。";
        this.m.IconLarge = "pale/pc_monk_staff_140.png";
        this.m.Icon = "pale/pc_monk_staff_70.png";
        this.m.SlotType = ::Const.ItemSlot.Mainhand;
        this.m.BlockedSlotType = ::Const.ItemSlot.Offhand;
        this.m.WeaponType = ::Const.Items.WeaponType.Mace | ::Const.Items.WeaponType.Polearm;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.MeleeWeapon | ::Const.Items.ItemType.TwoHanded;
        this.m.ArmamentIcon = "icon_pc_monk_staff";
        this.m.RangeMin = 1;
        this.m.RangeMax = 2;
        this.m.RangeIdeal = 2;
        this.m.Reach = 6;
        this.m.Value = 900;
        this.m.Condition = 68.0;
        this.m.ConditionMax = 68.0;
        this.m.StaminaModifier = -10;
        this.m.RegularDamage = 45;
        this.m.RegularDamageMax = 65;
        this.m.DirectDamageMult = 0.40;
        this.m.ArmorDamageMult = 0.95;
        this.m.ChanceToHitHead = 5;
    }

    function onEquip()
    {
        this.weapon.onEquip();
        local cudgel = ::new("scripts/skills/actives/cudgel_skill");
        cudgel.m.MaxRange = 2;
        cudgel.m.FatigueCost = ::Math.max(8, cudgel.m.FatigueCost - 2);
        cudgel.m.DirectDamageMult = this.m.DirectDamageMult;
        this.addSkill(cudgel);

        local strikeDown = ::new("scripts/skills/actives/strike_down_skill");
        strikeDown.m.MaxRange = 2;
        strikeDown.m.DirectDamageMult = this.m.DirectDamageMult;
        this.addSkill(strikeDown);

        local repel = ::new("scripts/skills/actives/repel");
        this.addSkill(repel);
    }

    function getTooltip()
    {
        local ret = this.weapon.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.weapon.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.weapon.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.weapon.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.weapon.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
