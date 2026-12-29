this.pale_conqueror_crown <- ::inherit("scripts/items/helmets/helmet",{
    m={FH_Protected=false,NoSoulInheritClone=true},
    function create()
    {
        this.helmet.create();
        this.m.ID="helmet.pale_conqueror_crown";this.m.Name="古帝永夜冠冕";
        this.m.Description="不朽大帝最后的头冠，苍白的石珠仍映着远古魂火。";
        this.m.ItemType=this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot=false;this.m.ShowOnCharacter=true;
        this.m.StaminaModifier=-0;this.m.Condition=this.m.ConditionMax=360.0;this.m.Value=16000;
        this.m.SpriteCorpse="bust_pale_conqueror_crown_dead";
        this.m.ImpactSound=::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound=this.m.ImpactSound;
        this.m.HideHair=true;this.m.HideBeard=false;this.m.Vision=0;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite="bust_pale_conqueror_crown";
        this.m.SpriteDamaged="bust_pale_conqueror_crown_damaged";
        this.m.Icon="helmets/icon_pale_conqueror_crown.png";
        this.m.IconLarge="helmets/inventory_pale_conqueror_crown.png";
    }
});
