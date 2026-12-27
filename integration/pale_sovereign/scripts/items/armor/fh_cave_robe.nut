this.fh_cave_robe <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_cave_robe";
        this.m.Name = "暗洞祭袍";
        this.m.Description = "暗洞祭袍，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 100;
        this.m.ConditionMax = 100;
        this.m.StaminaModifier = -6;
        this.m.Value = 600;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_cave_robe";
        this.m.SpriteDamaged = "bust_fh_cave_robe_damaged";
        this.m.SpriteCorpse = "bust_fh_cave_robe_dead";
        this.m.IconLarge = "armor/inventory_fh_cave_robe.png";
        this.m.Icon = "armor/icon_fh_cave_robe.png";
    }
});
