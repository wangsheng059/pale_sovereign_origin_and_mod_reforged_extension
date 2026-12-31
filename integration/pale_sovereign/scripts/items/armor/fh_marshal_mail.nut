this.fh_marshal_mail <- ::inherit("scripts/items/armor/armor", {
    m = { FH_GoblinFit = false },
    function create()
    {
        this.armor.create();
        this.m.ID = "armor.fh_marshal_mail";
        this.m.Name = "纹章衬链胸甲";
        this.m.Description = "纹章衬链胸甲，为精锐骑手打造，肩部留出牵动缰绳的余量。";
        this.m.IsDroppedAsLoot = false;
        this.m.ShowOnCharacter = true;
        this.m.HideBody = true;
        this.m.SlotType = ::Const.ItemSlot.Body;
        this.m.ImpactSound = ::Const.Sound.ArmorHalfplateImpact;
        this.m.InventorySound = this.m.ImpactSound;
        this.m.Condition = 290;
        this.m.ConditionMax = 290;
        this.m.StaminaModifier = -32;
        this.m.Value = 1740;
        this.m.Variant = 1;
        this.updateVariant();
    }
    function updateVariant()
    {
        this.m.Sprite = "bust_fh_marshal_mail";
        this.m.SpriteDamaged = "bust_fh_marshal_mail_damaged";
        this.m.SpriteCorpse = "bust_fh_marshal_mail_dead";
        this.m.IconLarge = "armor/inventory_fh_marshal_mail.png";
        this.m.Icon = "armor/icon_fh_marshal_mail.png";
    }
});
