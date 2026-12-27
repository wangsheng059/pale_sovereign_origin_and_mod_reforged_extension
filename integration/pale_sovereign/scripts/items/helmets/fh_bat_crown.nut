this.fh_bat_crown <- ::inherit("scripts/items/helmets/helmet", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.fh_bat_crown";
        this.m.Name = "蝠羽巫冠";
        this.m.Description = "蝠羽巫冠，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Vision = 0;
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 95;
        this.m.ConditionMax = 95;
        this.m.StaminaModifier = -4;
        this.m.Value = 570;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_bat_crown";
        this.m.SpriteDamaged = "bust_fh_bat_crown_damaged";
        this.m.SpriteCorpse = "bust_fh_bat_crown_dead";
        this.m.IconLarge = "helmets/inventory_fh_bat_crown.png";
        this.m.Icon = "helmets/icon_fh_bat_crown.png";
    }
});
