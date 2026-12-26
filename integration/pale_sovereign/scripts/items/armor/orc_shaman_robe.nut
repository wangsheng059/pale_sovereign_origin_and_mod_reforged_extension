// Orc Shaman Body Armor: (70 durability / -6 fatigue, 4 variants + 3-piece corpse marks)
this.orc_shaman_robe <- ::inherit("scripts/items/armor/armor", {
    m = {},

    function create()
    {
        this.armor.create();
        this.m.ID = "armor.orc_shaman_robe";
        this.m.Name = "兽骨祭袍";
        this.m.Description = "用鞣制兽皮、染血麻布与成串兽牙骨片缀合而成的萨满祭袍，行动轻便，胸腹处悬挂的厚骨牌能挡下冷箭与飞石。";
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = ::Const.Sound.ArmorLeatherImpact;
        this.m.Value = 350;
        this.m.Condition = 70;
        this.m.ConditionMax = 70;
        this.m.StaminaModifier = -6;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Sprite = "bust_orc_shaman_robe_" + v;
        this.m.SpriteDamaged = "bust_orc_shaman_robe_" + v + "_damaged";
        this.m.SpriteCorpse = "bust_orc_shaman_robe_" + v + "_dead";
        this.m.IconLarge = "armor/inventory_orc_shaman_robe_" + v + ".png";
        this.m.Icon = "armor/icon_orc_shaman_robe_" + v + ".png";
    }
});
