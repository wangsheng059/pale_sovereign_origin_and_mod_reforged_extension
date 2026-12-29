this.pale_ancient_well_shield <- ::inherit("scripts/items/shields/shield",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.shield.create();
        this.m.ID="shield.pale_ancient_well_shield";this.m.Name="尖碑刻符古帝塔盾";
        this.m.Description="刻符在成功格挡时反震攻击者，造成 8–12 点冰霜伤害。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot=false;this.m.ShowOnCharacter=true;
        this.m.StaminaModifier=-18;this.m.Condition=this.m.ConditionMax=100.0;this.m.Value=8600;
        this.m.MeleeDefense=22;this.m.RangedDefense=30;
        this.m.AddGenericSkill=true;
        this.m.ShieldDecal="shield_pale_ancient_well_shield_destroyed";
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite="shield_pale_ancient_well_shield";
        this.m.SpriteDamaged="shield_pale_ancient_well_shield_damaged";
        this.m.Icon="shields/icon_pale_ancient_well_shield.png";
        this.m.IconLarge="shields/inventory_pale_ancient_well_shield.png";
    }
    function onEquip()
    {
        this.shield.onEquip();
        this.addSkill(::new("scripts/skills/actives/shieldwall"));
        this.addSkill(::new("scripts/skills/actives/knock_back"));
    }
});
