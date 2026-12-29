this.pale_fh_khan_cleaver <- ::inherit("scripts/items/weapons/greataxe",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.greataxe.create();
        this.m.ID="weapon.pale_fh_khan_cleaver";
        this.m.Name="霜鬃裂盾巨斧";
        this.m.Description="斧刃里嵌着一条蓝得发黑的冰线。命中时附加 14–22 点冰霜伤害。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.Icon="pale/pale_fh_khan_cleaver_70.png"; this.m.IconLarge="pale/pale_fh_khan_cleaver_140.png";
        this.m.ArmamentIcon="icon_pale_fh_khan_cleaver";
        this.m.IsDroppedAsLoot=false;
        this.m.Value=16000;this.m.Condition=this.m.ConditionMax=120.0;
        this.m.RegularDamage=95;this.m.RegularDamageMax=125;
        this.m.ArmorDamageMult=1.6;this.m.DirectDamageMult=0.45;
        this.m.ShieldDamage=42;this.m.StaminaModifier=-22;
    }
});
