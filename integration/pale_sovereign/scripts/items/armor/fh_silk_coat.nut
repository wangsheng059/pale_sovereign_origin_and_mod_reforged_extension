this.fh_silk_coat <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_silk_coat";
        this.m.Name = "蛛丝嵌甲";
        this.m.Description = "蛛丝嵌甲，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 150;
        this.m.ConditionMax = 150;
        this.m.StaminaModifier = -10;
        this.m.Value = 900;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_silk_coat";
        this.m.SpriteDamaged = "bust_fh_silk_coat_damaged";
        this.m.SpriteCorpse = "bust_fh_silk_coat_dead";
        this.m.IconLarge = "armor/inventory_fh_silk_coat.png";
        this.m.Icon = "armor/icon_fh_silk_coat.png";
    }
});
