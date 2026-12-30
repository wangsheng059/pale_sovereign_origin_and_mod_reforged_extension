this.pale_fh_tide_crossbow <- ::inherit("scripts/items/weapons/greenskins/goblin_crossbow", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.goblin_crossbow.create();
        this.m.ID = "weapon.pale_fh_tide_crossbow";
        this.m.Name = "地精潮重弩";
        this.m.Description = "弩矢保留击退。对腾空敌人命中 +10，对飞行坐骑的耐久损耗 +15%。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_tide_crossbow_140.png";
        this.m.Icon = "pale/pale_fh_tide_crossbow_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_tide_crossbow";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 65;
        this.m.RegularDamageMax = 88;
        this.m.ArmorDamageMult = 0.90;
        this.m.DirectDamageMult = 0.55;
        this.m.StaminaModifier = -11;
    }
    // Callers probe with "isLoaded" in weapon, which cannot see an inherited method.
    function isLoaded() { return this.goblin_crossbow.isLoaded(); }
    function onEquip()
    {
        this.goblin_crossbow.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "tide_crossbow";
        this.addSkill(e);
    }
});
