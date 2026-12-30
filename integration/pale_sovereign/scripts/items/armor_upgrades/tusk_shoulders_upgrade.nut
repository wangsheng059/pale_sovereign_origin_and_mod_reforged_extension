this.tusk_shoulders_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade",{
    m={},
    function create()
    {
        this.armor_upgrade.create();
        this.m.ID="armor_upgrade.tusk_shoulders";
        this.m.Name="巨牙撞角护肩";
        this.m.Description=this.m.ArmorDescription="实体质量 +25，骑乘时冲撞伤害提高 10%。";
        this.m.ConditionModifier=55;this.m.StaminaModifier=3;this.m.Value=1560;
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
        result.push({
            id=16,
            type="text",
            icon="ui/icons/special.png",
            text="实体质量 "+::MSU.Text.colorPositive("+25")+"，骑乘时冲撞伤害提高 "+::MSU.Text.colorPositive("10%")
        });
        return result;
    }
    function onArmorTooltip(_result)
    {
        _result.push({
            id=14,
            type="text",
            icon="ui/icons/special.png",
            text="实体质量 "+::MSU.Text.colorPositive("+25")+"，骑乘时冲撞伤害提高 "+::MSU.Text.colorPositive("10%")
        });
    }
    function updateVariant()
    {
        this.m.Icon=this.m.IconLarge="armor_upgrades/tusk_shoulders.png";
        this.m.OverlayIcon="armor_upgrades/icon_tusk_shoulders.png";
        this.m.OverlayIconLarge="armor_upgrades/inventory_tusk_shoulders.png";
        this.m.SpriteFront="upgrade_tusk_shoulders_front"; this.m.SpriteDamagedFront="upgrade_tusk_shoulders_front_damaged";
        this.m.SpriteCorpseFront="upgrade_tusk_shoulders_front_dead";
    }
});
