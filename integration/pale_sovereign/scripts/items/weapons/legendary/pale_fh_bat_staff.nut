this.pale_fh_bat_staff <- ::inherit("scripts/items/weapons/greenskins/goblin_staff", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.goblin_staff.create();
        this.m.ID = "weapon.pale_fh_bat_staff";
        this.m.Name = "暗洞蝠骨法杖";
        this.m.Description = "免受夜战视野与命中惩罚。每战可施放一次暗洞虫群。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_bat_staff_140.png";
        this.m.Icon = "pale/pale_fh_bat_staff_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_bat_staff";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 38;
        this.m.RegularDamageMax = 55;
        this.m.ArmorDamageMult = 0.85;
        this.m.DirectDamageMult = 0.45;
        this.m.StaminaModifier = -4;
    }
    function onEquip()
    {
        this.goblin_staff.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "bat_staff";
        this.addSkill(e);
        this.addSkill(::new("scripts/skills/actives/pale_dark_swarm"));
    }
});
