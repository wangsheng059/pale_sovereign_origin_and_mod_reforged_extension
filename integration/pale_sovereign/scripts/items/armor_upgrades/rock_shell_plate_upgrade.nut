this.rock_shell_plate_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade",{
    m={},
    function create()
    {
        this.armor_upgrade.create();
        this.m.ID="armor_upgrade.rock_shell_plate";
        this.m.Name="岩壳护甲衬板";
        this.m.Description=this.m.ArmorDescription="在甲片下铆入岩壳，额外物理抗性 +8%。";
        this.m.ConditionModifier=60;this.m.StaminaModifier=4;this.m.Value=1650;
        this.setVariant(1);
    }
    function getTooltip()
    {
        local result=this.armor_upgrade.getTooltip();
        result.push({
            id=14,
            type="text",
            icon="ui/icons/armor_body.png",
            text=::MSU.Text.colorizeValue(this.m.ConditionModifier,{AddSign=true})+" 耐久度"
        });
        result.push({
            id=15,
            type="text",
            icon="ui/icons/fatigue.png",
            text=::MSU.Text.colorizeValue(-1*this.m.StaminaModifier,{AddSign=true})+" 疲劳值上限"
        });
        return result;
    }
    function onArmorTooltip(_result)
    {
        if ("Elemental" in ::getroottable() && ::Elemental.enabled())
        {
            _result.push({
                id=14,
                type="text",
                icon="ui/fh/resist/physical.png",
                text="物理抗性 "+::MSU.Text.colorPositive("+8%")
            });
        }
    }
    function updateVariant()
    {
        this.m.Icon=this.m.IconLarge="armor_upgrades/rock_shell_plate.png";
        this.m.OverlayIcon="armor_upgrades/icon_rock_shell_plate.png";
        this.m.OverlayIconLarge="armor_upgrades/inventory_rock_shell_plate.png";
        this.m.SpriteFront="upgrade_rock_shell_plate_front"; this.m.SpriteDamagedFront="upgrade_rock_shell_plate_front_damaged";
        this.m.SpriteCorpseFront="upgrade_rock_shell_plate_front_dead";
    }
});
