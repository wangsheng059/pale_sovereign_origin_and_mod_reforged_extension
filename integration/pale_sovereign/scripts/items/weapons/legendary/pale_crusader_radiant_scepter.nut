// Boss 2 Cardinal Sebastian's Legendary Scepter (shatters on HQ fall per lore; IsDroppedAsLoot = false)
this.pale_crusader_radiant_scepter <- ::inherit("scripts/items/weapons/pale_crusader_high_censer_staff", {
    m = {},

    function create()
    {
        this.pale_crusader_high_censer_staff.create();
        this.m.ID = "weapon.pale_crusader_radiant_scepter";
        this.m.Name = "圣廷辉耀大权杖";
        this.m.Description = "红衣主教塞巴斯蒂安所持的圣廷至高权杖，杖首永燃不熄的圣焰映照整座净世圣廷。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = false;
        this.m.Value = 12000;
        this.m.Condition = 120.0;
        this.m.ConditionMax = 120.0;
        this.m.RegularDamage = 68;
        this.m.RegularDamageMax = 92;
        this.m.DirectDamageMult = 0.50;
        this.m.ArmorDamageMult = 1.20;
        this.m.PaleBraveryBonus = 18;
        this.m.PaleRDefBonus = 8;
    }
});
