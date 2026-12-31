// Taxidermist Armor Upgrade #5: (+15 durability, 0 fatigue, -35% fire & flaming-arrow damage, excluding acid)
this.ash_vulture_cloak_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade", {
    m = {},

    function create()
    {
        this.armor_upgrade.create();
        this.m.ID = "armor_upgrade.ash_vulture_cloak";
        this.m.Name = "焦羽防火斗篷";
        this.m.Description = "以覆满耐火矿灰的野生腐鹫黑羽层叠编织的斗篷，能挡下烈火灼烧与燃烧箭簇的炽热火浪。";
        this.m.ArmorDescription = "这件盔甲披挂了耐火的焦羽防火斗篷，受到的火焰与燃烧箭伤害降低 35%。";
        this.m.Value = 1350;
        this.m.ConditionModifier = 15;
        this.m.StaminaModifier = 0;
        this.setVariant(::Math.rand(1, 4));
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Icon = "armor_upgrades/upgrade_ash_vulture_cloak_" + v + ".png";
        this.m.IconLarge = this.m.Icon;
        this.m.OverlayIcon = "armor_upgrades/upgrade_ash_vulture_cloak_" + v + ".png";
        this.m.OverlayIconLarge = "armor_upgrades/inventory_upgrade_ash_vulture_cloak_" + v + ".png";

        this.m.SpriteFront = "upgrade_ash_vulture_cloak_" + v + "_front";
        this.m.SpriteBack = "upgrade_ash_vulture_cloak_" + v + "_back";
        this.m.SpriteDamagedFront = "upgrade_ash_vulture_cloak_" + v + "_front_damaged";
        this.m.SpriteDamagedBack = "upgrade_ash_vulture_cloak_" + v + "_back_damaged";
        this.m.SpriteCorpseFront = "upgrade_ash_vulture_cloak_" + v + "_front_dead";
        this.m.SpriteCorpseBack = "upgrade_ash_vulture_cloak_" + v + "_back_dead";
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
            icon = "ui/icons/special.png",
            text = "受到的火焰与燃烧箭伤害降低 " + ::MSU.Text.colorPositive("35%")
        });
        return result;
    }

    function onArmorTooltip( _result )
    {
        _result.push({
            id = 14,
            type = "text",
            icon = "ui/icons/special.png",
            text = "受到的火焰与燃烧箭伤害降低 " + ::MSU.Text.colorPositive("35%")
        });
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.armor_upgrade.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if (::Elemental.enabled()) return;
        if (_skill != null)
        {
            local sid = _skill.getID();
            if (sid.find("acid") != null || sid.find("holy_water") != null)
                return;
        }

        local isFire = false;
        if (_hitInfo != null)
        {
            if (_hitInfo.DamageType == ::Const.Damage.DamageType.Burning)
                isFire = true;
            else if (_hitInfo.Injuries == ::Const.Injury.BurningBody
                || _hitInfo.Injuries == ::Const.Injury.BurningHead
                || _hitInfo.Injuries == ::Const.Injury.BurningAndPiercingBody
                || _hitInfo.Injuries == ::Const.Injury.BurningAndPiercingHead)
                isFire = true;
        }
        if (!isFire && _skill != null)
        {
            local sid = _skill.getID();
            if (sid == "actives.rf_flaming_arrows"
                || sid == "actives.flaming_arrows"
                || sid == "actives.fire_handgonne"
                || sid == "actives.pale_vulture_ember"
                || sid == "actives.pale_mount_vulture_ember"
                || sid == "actives.pale_flamewing_breath")
                isFire = true;
        }

        if (isFire)
        {
            _properties.DamageReceivedTotalMult *= 0.65;
        }
    }
});
