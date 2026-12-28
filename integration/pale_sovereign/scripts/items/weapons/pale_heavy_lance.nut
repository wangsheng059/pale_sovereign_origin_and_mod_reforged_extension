// T3 Heavy Knight's Lance: 重骑士枪 (aligned with T3 1H spear base stats; couched charge burst & 50-70 shield block smash).
this.pale_heavy_lance <- ::inherit("scripts/items/weapons/weapon", {
    m = {
        IsPaleLance = true,
        PaleLanceTier = 3,
        PaleLanceShieldDmgMin = 50,
        PaleLanceShieldDmgMax = 70
    },

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.pale_heavy_lance";
        this.m.Name = "重骑士枪";
        this.m.Description = "贵族重装骑士专用的四棱破甲重骑枪，配有厚重黑钢漏斗护手盘与加固旋纹长杆，全速冲锋足以洞穿重甲或震碎战盾。";
        this.m.IconLarge = "pale/pale_heavy_lance_140.png";
        this.m.Icon = "pale/pale_heavy_lance_70.png";
        this.m.SlotType = ::Const.ItemSlot.Mainhand;
        this.m.WeaponType = ::Const.Items.WeaponType.Spear;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.MeleeWeapon | ::Const.Items.ItemType.OneHanded;
        this.m.IsDoubleGrippable = false;
        this.m.AddGenericSkill = true;
        this.m.ShowQuiver = false;
        this.m.ShowArmamentIcon = true;
        this.m.ArmamentIcon = "icon_pale_heavy_lance";
        this.m.RangeMin = 1;
        this.m.RangeMax = 2;
        this.m.RangeIdeal = 2;
        this.m.Reach = 6;
        this.m.Value = 3000;
        this.m.ShieldDamage = 0;
        this.m.Condition = 54.0;
        this.m.ConditionMax = 54.0;
        this.m.StaminaModifier = -12;
        this.m.RegularDamage = 35;
        this.m.RegularDamageMax = 44;
        this.m.ArmorDamageMult = 1.0;
        this.m.DirectDamageMult = 0.25;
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
        ret.push({
            id = 57,
            type = "text",
            icon = "ui/icons/warning.png",
            text = "单手可配盾，不能触发步兵拒马、迎刺或斩马；步战或非冲锋贴身 1 格平刺受笨重惩罚"
        });
        return ret;
    }
});
