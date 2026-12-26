// Orc Shaman 2H Staff: (30-42 dmg, 35% direct, 85% armor, -8 fat, knockback self-defense, equippable by humans)
this.orc_shaman_staff <- ::inherit("scripts/items/weapons/weapon", {
    m = {},

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.orc_shaman_staff";
        this.m.Name = "兽人图腾骨杖";
        this.m.Description = "以粗壮兽骨、焦木与铜铃扎成的兽人萨满图腾长杖，顶端嵌着狰狞颅骨。虽比寻常兽人铁器轻巧，人类亦可双手挥使，沉重的杖头仍能震退逼近的敌人。";
        this.m.SlotType = ::Const.ItemSlot.Mainhand;
        this.m.BlockedSlotType = ::Const.ItemSlot.Offhand;
        local wt = ::Const.Items.WeaponType.Mace;
        if ("Staff" in ::Const.Items.WeaponType)
        {
            wt = wt | ::Const.Items.WeaponType.Staff;
        }
        this.m.WeaponType = wt;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.MeleeWeapon | ::Const.Items.ItemType.TwoHanded;
        this.m.IsDroppedAsLoot = true;
        this.m.RangeMin = 1;
        this.m.RangeMax = 1;
        this.m.RangeIdeal = 1;
        this.m.Reach = 5;
        this.m.Value = 750;
        this.m.Condition = 64.0;
        this.m.ConditionMax = 64.0;
        this.m.StaminaModifier = -8;
        this.m.RegularDamage = 30;
        this.m.RegularDamageMax = 42;
        this.m.DirectDamageMult = 0.35;
        this.m.ArmorDamageMult = 0.85;
        this.m.ChanceToHitHead = 5;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.IconLarge = "weapons/orc_shaman_staff_" + v + ".png";
        this.m.Icon = "weapons/orc_shaman_staff_" + v + "_70x70.png";
        this.m.ArmamentIcon = "icon_orc_shaman_staff_" + v;
    }

    function onEquip()
    {
        this.weapon.onEquip();

        local bash = ::new("scripts/skills/actives/bash");
        bash.m.DirectDamageMult = this.m.DirectDamageMult;
        this.addSkill(bash);

        local repel = ::new("scripts/skills/actives/repel");
        repel.m.MinRange = 1;
        repel.m.MaxRange = 1;
        this.addSkill(repel);
    }
});
