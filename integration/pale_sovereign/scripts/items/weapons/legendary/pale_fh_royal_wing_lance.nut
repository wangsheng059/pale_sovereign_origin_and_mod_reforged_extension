this.pale_fh_royal_wing_lance <- ::inherit("scripts/items/weapons/pale_heavy_lance", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.pale_heavy_lance.create();
        this.m.ID = "weapon.pale_fh_royal_wing_lance";
        this.m.Name = "皇家翼骑枪";
        this.m.Description = "空对空冲锋及俯冲的武器伤害 +15%。每次冲锋武器命中恢复 5 点坐骑疲劳值。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_royal_wing_lance_140.png";
        this.m.Icon = "pale/pale_fh_royal_wing_lance_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_royal_wing_lance";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 42;
        this.m.RegularDamageMax = 54;
        this.m.ArmorDamageMult = 1.15;
        this.m.DirectDamageMult = 0.30;
        this.m.StaminaModifier = -12;
    }
    function onEquip()
    {
        this.pale_heavy_lance.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "royal_wing_lance";
        this.addSkill(e);
    }
});
