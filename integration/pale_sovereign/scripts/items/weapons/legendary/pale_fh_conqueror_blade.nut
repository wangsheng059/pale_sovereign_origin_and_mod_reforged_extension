this.pale_fh_conqueror_blade <- ::inherit("scripts/items/weapons/greatsword",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.greatsword.create();
        this.m.ID="weapon.pale_fh_conqueror_blade";
        this.m.Name="黑石征服者帝剑";
        this.m.Description="古帝的冠冕曾经失落，帝剑上的敕令却没有褪色。命中附加 12–18 点死灵伤害。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.Icon="pale/pale_fh_conqueror_blade_70.png"; this.m.IconLarge="pale/pale_fh_conqueror_blade_140.png";
        this.m.ArmamentIcon="icon_pale_fh_conqueror_blade";
        this.m.IsDroppedAsLoot=false;
        this.m.Value=16000;this.m.Condition=this.m.ConditionMax=120.0;
        this.m.RegularDamage=98;this.m.RegularDamageMax=124;
        this.m.ArmorDamageMult=1.4;this.m.DirectDamageMult=0.4;
        this.m.ShieldDamage=30;this.m.StaminaModifier=-18;
    }
});
