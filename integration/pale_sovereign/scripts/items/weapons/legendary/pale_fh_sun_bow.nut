this.pale_fh_sun_bow <- ::inherit("scripts/items/weapons/oriental/composite_bow", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.composite_bow.create();
        this.m.ID = "weapon.pale_fh_sun_bow";
        this.m.Name = "日炎复合重弓";
        this.m.Description = "对腾空目标命中 +10，攻击已经受巨鹰标记的敌人时武器伤害 +10%。每回合首次造成生命伤害附加 1 回合巨鹰标记。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_sun_bow_140.png";
        this.m.Icon = "pale/pale_fh_sun_bow_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_sun_bow";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 52;
        this.m.RegularDamageMax = 68;
        this.m.ArmorDamageMult = 0.85;
        this.m.DirectDamageMult = 0.40;
        this.m.StaminaModifier = -8;
    }
    function onEquip()
    {
        this.composite_bow.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "sun_bow";
        this.addSkill(e);
    }
});
