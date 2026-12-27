this.fh_thorn_crown <- ::inherit("scripts/items/helmets/helmet", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.fh_thorn_crown";
        this.m.Name = "王庭金棘重盔";
        this.m.Description = "王庭金棘重盔，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Vision = 0;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 140;
        this.m.ConditionMax = 140;
        this.m.StaminaModifier = -6;
        this.m.Value = 840;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_thorn_crown";
        this.m.SpriteDamaged = "bust_fh_thorn_crown_damaged";
        this.m.SpriteCorpse = "bust_fh_thorn_crown_dead";
        this.m.IconLarge = "helmets/inventory_fh_thorn_crown.png";
        this.m.Icon = "helmets/icon_fh_thorn_crown.png";
    }
});
