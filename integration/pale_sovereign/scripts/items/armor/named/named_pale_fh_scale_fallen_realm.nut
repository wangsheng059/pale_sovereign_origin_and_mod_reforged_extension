// Named Fallen Hero heavy scale armor: 亡国鳞铠
this.named_pale_fh_scale_fallen_realm <- ::inherit("scripts/items/armor/named/named_armor", {
    m = {},

    function create()
    {
        this.named_armor.create();
        this.m.ID = "armor.named_pale_fh_scale_fallen_realm";
        this.m.NameList = ["亡国鳞铠"];
        this.m.Description = "旧北境亡国重将的蓝钢黄铜滴鳞铠，斜披的褪色徽绶被裂盾铜扣锁住，领缘灰狼毛饰仍余凛冬余寒。";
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
        this.m.ConditionMax = ::Math.rand(315, 365);
        this.m.Condition = this.m.ConditionMax;
        this.m.StaminaModifier = -::Math.rand(28, 34);
    }

    function updateVariant()
    {
        this.m.Sprite = "bust_fh_scale_fallen_realm";
        this.m.SpriteDamaged = "bust_fh_scale_fallen_realm_damaged";
        this.m.SpriteCorpse = "bust_fh_scale_fallen_realm_dead";
        this.m.IconLarge = "pale/fh_scale_fallen_realm_140.png";
        this.m.Icon = "pale/fh_scale_fallen_realm_70.png";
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
