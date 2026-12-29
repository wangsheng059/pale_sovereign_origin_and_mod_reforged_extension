this.pale_fh_mirefang_axe <- ::inherit("scripts/items/weapons/greataxe",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.greataxe.create();
        this.m.ID="weapon.pale_fh_mirefang_axe";
        this.m.Name="腐鳞飞龙巨斧";
        this.m.Description="以成年飞龙的长骨铆接斧柄，命中附加 10–16 点强酸伤害并保留飞龙剧毒。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.Icon="pale/pale_fh_mirefang_axe_70.png"; this.m.IconLarge="pale/pale_fh_mirefang_axe_140.png";
        this.m.ArmamentIcon="icon_pale_fh_mirefang_axe";
        this.m.IsDroppedAsLoot=false;
        this.m.Value=16000;this.m.Condition=this.m.ConditionMax=120.0;
        this.m.RegularDamage=84;this.m.RegularDamageMax=112;
        this.m.ArmorDamageMult=1.5;this.m.DirectDamageMult=0.4;
        this.m.ShieldDamage=38;this.m.StaminaModifier=-20;
        this.m.FatigueOnSkillUse=5;
    }
});
