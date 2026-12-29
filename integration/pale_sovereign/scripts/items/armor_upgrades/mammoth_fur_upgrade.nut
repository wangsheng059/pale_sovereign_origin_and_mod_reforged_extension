this.mammoth_fur_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade",{
    m={},
    function create()
    {
        this.armor_upgrade.create();
        this.m.ID="armor_upgrade.mammoth_fur";
        this.m.Name="猛犸厚绒披挂";
        this.m.Description=this.m.ArmorDescription="长绒隔绝严寒，额外冰霜抗性 +30%。";
        this.m.ConditionModifier=45;this.m.StaminaModifier=-2;this.m.Value=1140;
        this.setVariant(1);
    }
    function updateVariant()
    {
        this.m.Icon=this.m.IconLarge="armor_upgrades/mammoth_fur.png";
        this.m.OverlayIcon="armor_upgrades/icon_mammoth_fur.png";
        this.m.OverlayIconLarge="armor_upgrades/inventory_mammoth_fur.png";
        this.m.SpriteFront="upgrade_mammoth_fur_front"; this.m.SpriteDamagedFront="upgrade_mammoth_fur_front_damaged";
        this.m.SpriteCorpseFront="upgrade_mammoth_fur_front_dead";
    }
});
