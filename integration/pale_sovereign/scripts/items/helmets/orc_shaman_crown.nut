// Orc Shaman Helmet: (60 durability / -4 fatigue / 0 vision, 4 variants)
this.orc_shaman_crown <- ::inherit("scripts/items/helmets/helmet", {
    m = {},

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.orc_shaman_crown";
        this.m.Name = "颅骨巫冠";
        this.m.Description = "以巨兽颅骨与弯角雕出图腾纹路制成的萨满头冠，毫不遮挡视线，在兽人部族中象征沟通血脉战狂的威权。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideHair = false;
        this.m.HideBeard = false;
        this.m.ImpactSound = ::Const.Sound.ArmorBoneImpact;
        this.m.InventorySound = ::Const.Sound.ArmorBoneImpact;
        this.m.Value = 300;
        this.m.Condition = 60;
        this.m.ConditionMax = 60;
        this.m.StaminaModifier = -4;
        this.m.Vision = 0;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Sprite = "bust_orc_shaman_crown_" + v;
        this.m.SpriteDamaged = "bust_orc_shaman_crown_" + v + "_damaged";
        this.m.SpriteCorpse = "bust_orc_shaman_crown_" + v + "_dead";
        this.m.IconLarge = "";
        this.m.Icon = "helmets/inventory_orc_shaman_crown_" + v + ".png";
    }
});
