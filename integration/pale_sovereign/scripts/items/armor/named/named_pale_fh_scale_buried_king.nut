// Named Fallen Hero heavy scale armor: 葬王腐鳞铠
this.named_pale_fh_scale_buried_king <- ::inherit("scripts/items/armor/named/named_armor", {
    m = {},

    function create()
    {
        this.named_armor.create();
        this.m.ID = "armor.named_pale_fh_scale_buried_king";
        this.m.NameList = ["葬王腐鳞铠"];
        this.m.Description = "旧王墓室出土的古铁腐鳞重甲，暗铜滚边与褪色葬袍仍覆在鳞叶间，寒蚀渗骨却能抵御阴邪死气。";
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.Value = 8400;
        this.m.ConditionMax = 335;
        this.m.Condition = 335;
        this.m.StaminaModifier = -30;
        this.randomizeValues();
    }

    function randomizeValues()
    {
        // Enforce approved random stat ranges (do not delegate to vanilla named_armor).
        this.m.ConditionMax = ::Math.rand(315, 365);
        this.m.Condition = this.m.ConditionMax;
        this.m.StaminaModifier = -::Math.rand(28, 34);
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_fh_scale_buried_king";
        this.m.SpriteDamaged = "bust_fh_scale_buried_king_damaged";
        this.m.SpriteCorpse = "bust_fh_scale_buried_king_dead";
        this.m.IconLarge = "pale/fh_scale_buried_king_140.png";
        this.m.Icon = "pale/fh_scale_buried_king_70.png";
    }

    function getTooltip()
    {
        local ret = this.named_armor.getTooltip();
        if ("Elemental" in ::getroottable() && ::Elemental != null && ::Elemental.enabled())
            ret.push({
                id = 15,
                type = "text",
                icon = "ui/icons/special.png",
                text = "死灵抗性 " + ::MSU.Text.colorPositive("+15%") + "，冰霜抗性 " + ::MSU.Text.colorPositive("+10%") + "，雷电抗性 " + ::MSU.Text.colorNegative("-15%")
            });
        return ret;
    }
});
