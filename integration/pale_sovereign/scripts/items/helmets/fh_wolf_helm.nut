this.fh_wolf_helm <- ::inherit("scripts/items/helmets/helmet", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.fh_wolf_helm";
        this.m.Name = "督军狼首重盔";
        this.m.Description = "督军狼首重盔，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Vision = 0;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 130;
        this.m.ConditionMax = 130;
        this.m.StaminaModifier = -6;
        this.m.Value = 780;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_wolf_helm";
        this.m.SpriteDamaged = "bust_fh_wolf_helm_damaged";
        this.m.SpriteCorpse = "bust_fh_wolf_helm_dead";
        this.m.IconLarge = "helmets/inventory_fh_wolf_helm.png";
        this.m.Icon = "helmets/icon_fh_wolf_helm.png";
    }
});
