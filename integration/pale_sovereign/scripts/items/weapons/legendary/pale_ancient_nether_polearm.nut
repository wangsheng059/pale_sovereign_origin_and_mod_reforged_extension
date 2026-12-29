this.pale_ancient_nether_polearm <- ::inherit("scripts/items/weapons/billhook",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.billhook.create();
        this.m.ID="weapon.pale_ancient_nether_polearm";
        this.m.Name="冥渊古帝战戟";
        this.m.Description="古帝仪仗卫队的黑石战戟，命中附加 14–22 点死灵伤害。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.Icon="pale/pale_ancient_nether_polearm_70.png"; this.m.IconLarge="pale/pale_ancient_nether_polearm_140.png";
        this.m.ArmamentIcon="icon_pale_ancient_nether_polearm";
        this.m.IsDroppedAsLoot=false;
        this.m.Value=16000;this.m.Condition=this.m.ConditionMax=120.0;
        this.m.RegularDamage=78;this.m.RegularDamageMax=100;
        this.m.ArmorDamageMult=1.55;this.m.DirectDamageMult=0.38;
        this.m.ShieldDamage=24;this.m.StaminaModifier=-16;
    }
});
