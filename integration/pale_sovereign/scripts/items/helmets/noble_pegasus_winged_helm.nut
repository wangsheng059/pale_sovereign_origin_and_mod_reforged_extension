// Noble Pegasus Helmet: (215 durability / -11 fatigue / -1 vision, 4 variants)
this.noble_pegasus_winged_helm <- ::inherit("scripts/items/helmets/helmet", {
    m = {},

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.noble_pegasus_winged_helm";
        this.m.Name = "皇家飞马羽翼盔";
        this.m.Description = "贵族皇家飞马骑兵制式的高冠精钢骑盔，两侧镶有锻打银白羽翼徽饰，兼顾高空疾风下的开阔视野与坚实防护。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideCharacterHead = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 1650;
        this.m.Condition = 215;
        this.m.ConditionMax = 215;
        this.m.StaminaModifier = -11;
        this.m.Vision = -1;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Sprite = "bust_noble_pegasus_winged_helm_" + v;
        this.m.SpriteDamaged = "bust_noble_pegasus_winged_helm_" + v + "_damaged";
        this.m.SpriteCorpse = "bust_noble_pegasus_winged_helm_" + v + "_dead";
        this.m.IconLarge = "";
        this.m.Icon = "helmets/inventory_noble_pegasus_winged_helm_" + v + ".png";
    }
});
