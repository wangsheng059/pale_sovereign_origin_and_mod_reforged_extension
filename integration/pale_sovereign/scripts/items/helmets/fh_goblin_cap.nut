this.fh_goblin_cap <- ::inherit("scripts/items/helmets/helmet", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.helmet.create();
        this.m.ID = "helmet.fh_goblin_cap";
        this.m.Name = "地精铆钉轻盔";
        this.m.Description = "地精铆钉轻盔，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = true;
        this.m.HideHair = true;
        this.m.HideBeard = false;
        this.m.Vision = 0;
        this.m.ImpactSound = ::Const.Sound.ArmorLeatherImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 75;
        this.m.ConditionMax = 75;
        this.m.StaminaModifier = -4;
        this.m.Value = 450;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_goblin_cap";
        this.m.SpriteDamaged = "bust_fh_goblin_cap_damaged";
        this.m.SpriteCorpse = "bust_fh_goblin_cap_dead";
        this.m.IconLarge = "helmets/inventory_fh_goblin_cap.png";
        this.m.Icon = "helmets/icon_fh_goblin_cap.png";
    }
});
