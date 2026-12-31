// Noble Gryphon Helmet: (300 durability / -17 fatigue / -2 vision, 4 variants)
this.noble_gryphon_helm <- ::inherit("scripts/items/helmets/helmet", {
    m = {},

    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.noble_gryphon_helm";
        this.m.Name = "皇家狮鹫冠羽闭盔";
        this.m.Description = "仅为贵族王室狮鹫重骑打造的厚重全覆面甲重盔，盔顶高耸狮鹫雕饰与华贵羽冠，足以正面承受高空俯冲对撞的狂暴冲击。";
        this.m.ShowOnCharacter = true;
        this.m.IsDroppedAsLoot = true;
        this.m.HideCharacterHead = true;
        this.m.HideHair = true;
        this.m.HideBeard = true;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 3400;
        this.m.Condition = 300;
        this.m.ConditionMax = 300;
        this.m.StaminaModifier = -17;
        this.m.Vision = -2;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Sprite = "bust_noble_gryphon_helm_" + v;
        this.m.SpriteDamaged = "bust_noble_gryphon_helm_" + v + "_damaged";
        this.m.SpriteCorpse = "bust_noble_gryphon_helm_" + v + "_dead";
        this.m.IconLarge = "";
        this.m.Icon = "helmets/inventory_noble_gryphon_helm_" + v + ".png";
    }
});
