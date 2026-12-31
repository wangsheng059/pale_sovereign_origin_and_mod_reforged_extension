// T3 Undead Nether-Iron Lance: 冥铁骑枪 (Castle Soul Furnace forged & Ancient Legatus drop; 55-75 shield block smash; applies Grave Chill on charge hit; Bone Repair if held by undead).
this.pale_nether_lance <- ::inherit("scripts/items/weapons/weapon", {
    m = {
        IsPaleLance = true,
        PaleLanceTier = 3,
        PaleLanceShieldDmgMin = 55,
        PaleLanceShieldDmgMax = 75,
        IsPaleNetherLance = true,
        IsPaleBoneRepairWeapon = true
    },

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.pale_nether_lance";
        this.m.Name = "冥铁骑枪";
        this.m.Description = "以魂炉冥铁与古冢兽骨合铸的重骑枪，锯棱血槽间透出森寒冥界霜纹，随亡灵铁骑冲锋时能令敌手筋骨冻僵。";
        this.m.IconLarge = "pale/pale_nether_lance_140.png";
        this.m.Icon = "pale/pale_nether_lance_70.png";
        this.m.SlotType = ::Const.ItemSlot.Mainhand;
        this.m.WeaponType = ::Const.Items.WeaponType.Spear;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.MeleeWeapon | ::Const.Items.ItemType.OneHanded;
        this.m.IsDoubleGrippable = false;
        this.m.AddGenericSkill = true;
        this.m.ShowQuiver = false;
        this.m.ShowArmamentIcon = true;
        this.m.ArmamentIcon = "icon_pale_nether_lance";
        this.m.RangeMin = 1;
        this.m.RangeMax = 2;
        this.m.RangeIdeal = 2;
        this.m.Reach = 6;
        this.m.Value = 3400;
        this.m.ShieldDamage = 0;
        this.m.Condition = 56.0;
        this.m.ConditionMax = 56.0;
        this.m.StaminaModifier = -12;
        this.m.RegularDamage = 38;
        this.m.RegularDamageMax = 46;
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
            text = "骑枪冲锋：每跑 1 格使武器段伤害 +" + M.LanceChargeDmgPerTile + "%、穿甲伤害比例 +" + M.LanceChargeDirectPerTile + "%、护甲伤害 +" + M.LanceChargeArmorPerTile + "%，武器命中附加「墓森骨寒」"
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
            icon = "ui/icons/special.png",
            text = "骨修（亡灵）：由亡灵或锁魂者持有时由每日防腐顺带修复，不耗工具"
        });
        return ret;
    }
});
