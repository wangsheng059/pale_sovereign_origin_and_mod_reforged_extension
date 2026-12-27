this.pale_fh_heraldic_greatsword <- ::inherit("scripts/items/weapons/greatsword", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.greatsword.create();
        this.m.ID = "weapon.pale_fh_heraldic_greatsword";
        this.m.Name = "传奇纹章大剑";
        this.m.Description = "对骑乘单位武器伤害 +15%，步战时斩马命中 +10。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_heraldic_greatsword_140.png";
        this.m.Icon = "pale/pale_fh_heraldic_greatsword_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_heraldic_greatsword";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 100;
        this.m.RegularDamageMax = 120;
        this.m.ArmorDamageMult = 1.15;
        this.m.DirectDamageMult = 0.32;
        this.m.StaminaModifier = -14;
    }
    function onEquip()
    {
        this.greatsword.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "heraldic_greatsword";
        this.addSkill(e);
    }
});
