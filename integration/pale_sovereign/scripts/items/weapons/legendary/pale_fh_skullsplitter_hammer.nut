this.pale_fh_skullsplitter_hammer <- ::inherit("scripts/items/weapons/two_handed_hammer",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.two_handed_hammer.create();
        this.m.ID="weapon.pale_fh_skullsplitter_hammer";
        this.m.Name="狂血碎颅巨锤";
        this.m.Description="铁链上悬着历代军阀的颅骨。命中实体时强制震裂，物理抗性降低 12 个百分点。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.Icon="pale/pale_fh_skullsplitter_hammer_70.png"; this.m.IconLarge="pale/pale_fh_skullsplitter_hammer_140.png";
        this.m.ArmamentIcon="icon_pale_fh_skullsplitter_hammer";
        this.m.IsDroppedAsLoot=false;
        this.m.Value=16000;this.m.Condition=this.m.ConditionMax=120.0;
        this.m.RegularDamage=75;this.m.RegularDamageMax=105;
        this.m.ArmorDamageMult=2.1;this.m.DirectDamageMult=0.48;
        this.m.ShieldDamage=40;this.m.StaminaModifier=-22;
        this.m.FatigueOnSkillUse=5;
    }
});
