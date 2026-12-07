// Consecrated High Inquisitor 2-tile Scepter: 辉耀大权杖
this.pale_crusader_high_censer_staff <- ::inherit("scripts/items/weapons/pale_crusader_censer_staff", {
    m = {},

    function create()
    {
        this.pale_crusader_censer_staff.create();
        this.m.ID = "weapon.pale_crusader_high_censer_staff";
        this.m.Name = "辉耀大权杖";
        this.m.Description = "大审判官执掌的镀金圣火大权杖，圣徽散发的微光能稳固全军心神并偏转飞矢。";
        this.m.IconLarge = "pale/pc_high_censer_140.png";
        this.m.Icon = "pale/pc_high_censer_70.png";
        this.m.ArmamentIcon = "icon_pc_high_censer";
        this.m.Value = 3800;
        this.m.Condition = 88.0;
        this.m.ConditionMax = 88.0;
        this.m.StaminaModifier = -12;
        this.m.RegularDamage = 56;
        this.m.RegularDamageMax = 78;
        this.m.DirectDamageMult = 0.48;
        this.m.ArmorDamageMult = 1.10;
        this.m.PaleBraveryBonus = 12;
        this.m.PaleRDefBonus = 4;
    }
});
