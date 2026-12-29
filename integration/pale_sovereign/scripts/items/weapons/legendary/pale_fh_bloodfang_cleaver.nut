this.pale_fh_bloodfang_cleaver <- ::inherit("scripts/items/weapons/greenskins/orc_cleaver",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.orc_cleaver.create();
        this.m.ID="weapon.pale_fh_bloodfang_cleaver";
        this.m.Name="铁颚裂甲巨砍刀";
        this.m.Description="铁颚督军的战刃，锯齿间淬有腐蚀铁甲的强酸。命中附加 10–15 点强酸伤害。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.Icon="pale/pale_fh_bloodfang_cleaver_70.png"; this.m.IconLarge="pale/pale_fh_bloodfang_cleaver_140.png";
        this.m.ArmamentIcon="icon_pale_fh_bloodfang_cleaver";
        this.m.IsDroppedAsLoot=false;
        this.m.Value=16000;this.m.Condition=this.m.ConditionMax=120.0;
        this.m.RegularDamage=76;this.m.RegularDamageMax=101;
        this.m.ArmorDamageMult=1.65;this.m.DirectDamageMult=0.38;
        this.m.ShieldDamage=26;this.m.StaminaModifier=-22;
        this.m.FatigueOnSkillUse=5;
    }
});
