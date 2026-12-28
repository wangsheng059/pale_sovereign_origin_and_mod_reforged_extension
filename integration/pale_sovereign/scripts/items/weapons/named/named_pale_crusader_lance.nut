// Named Consecrated Crusader Lance: 名品祝圣骑枪 (55-75 shield block smash; full consecrated & desecration support).
this.named_pale_crusader_lance <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        IsPaleLance = true,
        PaleLanceTier = 3,
        PaleLanceShieldDmgMin = 55,
        PaleLanceShieldDmgMax = 75,
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "weapon.named_pale_crusader_lance";
        this.m.NameList = ["圣翼穿暗枪", "净世光耀骑枪", "炽金圣殿长枪", "晨曦破邪骑枪"];
        this.m.Description = "经圣廷大匠与枢机主教联手祝圣的传世圣骑枪，羽翼银锋所指之处邪祟尽裂。";
        this.m.Value = 6600;
        this.m.BaseItemScript = "scripts/items/weapons/pale_crusader_lance";
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.IconLarge = "pale/named_pale_crusader_lance_140.png";
        this.m.Icon = "pale/named_pale_crusader_lance_70.png";
        this.m.ArmamentIcon = "icon_named_pale_crusader_lance";
    }

    function onEquip()
    {
        this.named_weapon.onEquip();
        if (this.m.SkillPtrs.len() == 0)
        {
            local thrust = ::new("scripts/skills/actives/pale_lance_thrust");
            thrust.m.DirectDamageMult = this.m.DirectDamageMult;
            this.addSkill(thrust);

            local poke = ::new("scripts/skills/actives/pale_lance_poke");
            poke.m.DirectDamageMult = this.m.DirectDamageMult;
            this.addSkill(poke);
        }
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts;
        local ret = this.named_weapon.getTooltip();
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
        this.named_weapon.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.named_weapon.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if ("applyDesecratedHolyPenalty" in ::PaleSovereign)
            ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.named_weapon.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.named_weapon.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
