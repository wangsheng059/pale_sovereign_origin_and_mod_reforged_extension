// T3 Consecrated Crusader Lance: 祝圣骑枪 (holy order heavy lance; 55-75 shield block smash; full consecrated & desecration support).
this.pale_crusader_lance <- ::inherit("scripts/items/weapons/weapon", {
    m = {
        IsPaleLance = true,
        PaleLanceTier = 3,
        PaleLanceShieldDmgMin = 55,
        PaleLanceShieldDmgMax = 75,
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.pale_crusader_lance";
        this.m.Name = "祝圣骑枪";
        this.m.Description = "净世圣教军圣骑士的银金祝圣重骑枪，白银枪脊镌刻净世祷文，策马冲向死灵时枪尖绽溢烈芒。";
        this.m.IconLarge = "pale/pale_crusader_lance_140.png";
        this.m.Icon = "pale/pale_crusader_lance_70.png";
        this.m.SlotType = ::Const.ItemSlot.Mainhand;
        this.m.WeaponType = ::Const.Items.WeaponType.Spear;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.MeleeWeapon | ::Const.Items.ItemType.OneHanded;
        this.m.IsDoubleGrippable = false;
        this.m.AddGenericSkill = true;
        this.m.ShowQuiver = false;
        this.m.ShowArmamentIcon = true;
        this.m.ArmamentIcon = "icon_pale_crusader_lance";
        this.m.RangeMin = 1;
        this.m.RangeMax = 2;
        this.m.RangeIdeal = 2;
        this.m.Reach = 6;
        this.m.Value = 3800;
        this.m.ShieldDamage = 0;
        this.m.Condition = 56.0;
        this.m.ConditionMax = 56.0;
        this.m.StaminaModifier = -12;
        this.m.RegularDamage = 40;
        this.m.RegularDamageMax = 48;
        this.m.ArmorDamageMult = 1.05;
        this.m.DirectDamageMult = 0.30;
        this.m.ChanceToHitHead = 5;
    }

    function onEquip()
    {
        this.weapon.onEquip();
        local thrust = ::new("scripts/skills/actives/pale_lance_thrust");
        thrust.m.DirectDamageMult = this.m.DirectDamageMult;
        this.addSkill(thrust);

        local poke = ::new("scripts/skills/actives/pale_lance_poke");
        poke.m.DirectDamageMult = this.m.DirectDamageMult;
        this.addSkill(poke);
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts;
        local ret = this.weapon.getTooltip();
        ret.push({
            id = 55,
            type = "text",
            icon = "ui/icons/special.png",
            text = "骑枪冲锋：每跑 1 格使武器段伤害 +" + M.LanceChargeDmgPerTile + "%、穿甲伤害比例 +" + M.LanceChargeDirectPerTile + "%、护甲伤害 +" + M.LanceChargeArmorPerTile + "%"
        });
        ret.push({
            id = 56,
            type = "text",
            icon = "ui/icons/shield_damage.png",
            text = "冲锋被盾牌格挡时造成 " + this.m.PaleLanceShieldDmgMin + "–" + this.m.PaleLanceShieldDmgMax + " 点盾牌破坏；每次冲锋命中或撞盾额外消耗 " + M.LanceChargeWear + " 点耐久（矛精通减半）"
        });
        local extra = !this.m.IsPaleDesecrated
            ? [{ icon = "ui/icons/regular_damage.png", text = "祝圣锋芒：骑枪冲锋对亡灵目标伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+15%[/color]" }]
            : null;
        if ("appendConsecratedTooltip" in ::PaleSovereign)
            return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
        return ret;
    }

    function onUpdateProperties( _properties )
    {
        this.weapon.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.weapon.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if ("applyDesecratedHolyPenalty" in ::PaleSovereign)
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
