this.pale_ancient_obelisk_plate <- ::inherit("scripts/items/armor/armor",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.armor.create();
        this.m.ID="armor.pale_ancient_obelisk_plate";this.m.Name="永夜黑石仪仗重铠";
        this.m.Description="黑石冥金覆住每一片甲叶。物理抗性 +10%，死灵与冰霜抗性各 +25%。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot=false;this.m.ShowOnCharacter=true;
        this.m.StaminaModifier=-34;this.m.Condition=this.m.ConditionMax=310.0;this.m.Value=12000;
        this.m.SpriteCorpse="bust_pale_ancient_obelisk_plate_dead";
        this.m.ImpactSound=::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound=this.m.ImpactSound;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite="bust_pale_ancient_obelisk_plate";
        this.m.SpriteDamaged="bust_pale_ancient_obelisk_plate_damaged";
        this.m.Icon="armor/icon_pale_ancient_obelisk_plate.png";
        this.m.IconLarge="armor/inventory_pale_ancient_obelisk_plate.png";
    }
});
