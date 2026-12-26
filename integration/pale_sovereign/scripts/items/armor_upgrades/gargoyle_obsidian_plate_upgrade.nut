// Taxidermist Armor Upgrade #4: (+50 durability, -4 max fatigue, -20% blunt & crash-fall direct damage)
this.gargoyle_obsidian_plate_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade", {
    m = {},

    function create()
    {
        this.armor_upgrade.create();
        this.m.ID = "armor_upgrade.gargoyle_obsidian_plate";
        this.m.Name = "黑曜石护心板";
        this.m.Description = "以石像鬼的多孔黑曜岩甲片精密嵌合而成的胸背护心板，能有效吸收重锤钝击与高空坠落时的剧烈冲击。";
        this.m.ArmorDescription = "这件盔甲镶嵌了黑曜石护心板，令受到的钝击伤害与坠落直伤降低 20%。";
        this.m.Value = 2100;
        this.m.ConditionModifier = 50;
        this.m.StaminaModifier = 4;
        this.setVariant(::Math.rand(1, 4));
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Icon = "armor_upgrades/gargoyle_obsidian_plate_" + v + ".png";
        this.m.IconLarge = this.m.Icon;
        this.m.OverlayIcon = "armor_upgrades/icon_gargoyle_obsidian_plate_" + v + ".png";
        this.m.OverlayIconLarge = "armor_upgrades/inventory_gargoyle_obsidian_plate_" + v + ".png";

        this.m.SpriteFront = "upgrade_gargoyle_obsidian_plate_" + v + "_front";
        this.m.SpriteBack = "upgrade_gargoyle_obsidian_plate_" + v + "_back";
        this.m.SpriteDamagedFront = "upgrade_gargoyle_obsidian_plate_" + v + "_front_damaged";
        this.m.SpriteDamagedBack = "upgrade_gargoyle_obsidian_plate_" + v + "_back_damaged";
        this.m.SpriteCorpseFront = "upgrade_gargoyle_obsidian_plate_" + v + "_front_dead";
        this.m.SpriteCorpseBack = "upgrade_gargoyle_obsidian_plate_" + v + "_back_dead";
    }

    function getTooltip()
    {
        local result = this.armor_upgrade.getTooltip();
        result.push({
            id = 14,
            type = "text",
            icon = "ui/icons/armor_body.png",
            text = ::MSU.Text.colorizeValue(this.m.ConditionModifier, { AddSign = true }) + " 耐久度"
        });
        result.push({
            id = 15,
            type = "text",
            icon = "ui/icons/fatigue.png",
            text = ::MSU.Text.colorizeValue(-1 * this.m.StaminaModifier, { AddSign = true }) + " 疲劳值上限"
        });
        result.push({
            id = 16,
            type = "text",
            icon = "ui/icons/special.png",
            text = "受到的钝击与坠落直伤降低 " + ::MSU.Text.colorPositive("20%")
        });
        return result;
    }

    function onArmorTooltip( _result )
    {
        _result.push({
            id = 14,
            type = "text",
            icon = "ui/icons/special.png",
            text = "受到的钝击与坠落直伤降低 " + ::MSU.Text.colorPositive("20%")
        });
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.armor_upgrade.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        local isBlunt = false;
        if (_hitInfo != null && _hitInfo.DamageType == ::Const.Damage.DamageType.Blunt)
        {
            isBlunt = true;
        }
        else if (_hitInfo != null && (_hitInfo.Injuries == ::Const.Injury.BluntBody || _hitInfo.Injuries == ::Const.Injury.BluntHead))
        {
            isBlunt = true;
        }
        if (isBlunt)
        {
            _properties.DamageReceivedTotalMult *= 0.80;
        }
    }
});
