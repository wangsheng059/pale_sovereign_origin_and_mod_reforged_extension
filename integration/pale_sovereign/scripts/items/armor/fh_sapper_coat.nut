this.fh_sapper_coat <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_sapper_coat";
        this.m.Name = "地精工兵皮衣";
        this.m.Description = "地精工兵皮衣，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 80;
        this.m.ConditionMax = 80;
        this.m.StaminaModifier = -7;
        this.m.Value = 480;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_sapper_coat";
        this.m.SpriteDamaged = "bust_fh_sapper_coat_damaged";
        this.m.SpriteCorpse = "bust_fh_sapper_coat_dead";
        this.m.IconLarge = "armor/inventory_fh_sapper_coat.png";
        this.m.Icon = "armor/icon_fh_sapper_coat.png";
    }
});
