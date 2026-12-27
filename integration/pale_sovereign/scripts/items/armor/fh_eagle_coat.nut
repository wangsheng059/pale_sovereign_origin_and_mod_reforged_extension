this.fh_eagle_coat <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = false },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_eagle_coat";
        this.m.Name = "御苑射手鳞甲";
        this.m.Description = "御苑射手鳞甲，为精锐骑手打造，肩部留出牵动缰绳的余量。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 125;
        this.m.ConditionMax = 125;
        this.m.StaminaModifier = -12;
        this.m.Value = 750;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_eagle_coat";
        this.m.SpriteDamaged = "bust_fh_eagle_coat_damaged";
        this.m.SpriteCorpse = "bust_fh_eagle_coat_dead";
        this.m.IconLarge = "armor/inventory_fh_eagle_coat.png";
        this.m.Icon = "armor/icon_fh_eagle_coat.png";
    }
});
