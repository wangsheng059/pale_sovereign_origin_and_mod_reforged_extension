this.fh_wolf_mail <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = true },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_wolf_mail";
        this.m.Name = "督军铁片甲";
        this.m.Description = "督军铁片甲，为王庭的地精量身缝制，扣带和衬里都按矮小身形裁剪。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 145;
        this.m.ConditionMax = 145;
        this.m.StaminaModifier = -10;
        this.m.Value = 870;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_wolf_mail";
        this.m.SpriteDamaged = "bust_fh_wolf_mail_damaged";
        this.m.SpriteCorpse = "bust_fh_wolf_mail_dead";
        this.m.IconLarge = "armor/inventory_fh_wolf_mail.png";
        this.m.Icon = "armor/icon_fh_wolf_mail.png";
    }
});
