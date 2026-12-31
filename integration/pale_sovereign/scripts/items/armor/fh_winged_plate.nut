this.fh_winged_plate <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = false },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_winged_plate";
        this.m.Name = "皇家羽纹胸甲";
        this.m.Description = "皇家羽纹胸甲，为精锐骑手打造，肩部留出牵动缰绳的余量。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.HideBody = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 210;
        this.m.ConditionMax = 210;
        this.m.StaminaModifier = -24;
        this.m.Value = 1260;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_winged_plate";
        this.m.SpriteDamaged = "bust_fh_winged_plate_damaged";
        this.m.SpriteCorpse = "bust_fh_winged_plate_dead";
        this.m.IconLarge = "armor/inventory_fh_winged_plate.png";
        this.m.Icon = "armor/icon_fh_winged_plate.png";
    }
});
