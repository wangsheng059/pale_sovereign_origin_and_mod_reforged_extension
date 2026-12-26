// Taxidermist Armor Upgrade #2: (+25 durability, -1 max fatigue, +12 Initiative, +8 Resolve, immune to charge/dive knockback)
this.gryphon_mantle_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade", {
    m = {
        InitiativeModifier = 12,
        ResolveModifier = 8,
        SavedKnockbackImmunity = null
    },

    function create()
    {
        this.armor_upgrade.create();
        this.m.ID = "armor_upgrade.gryphon_mantle";
        this.m.Name = "狮鹫羽披肩";
        this.m.Description = "以成束金褐狮鹫羽翼与巨鹰羽毛裁成的威武披肩，不仅令穿戴者身轻如燕、胆气倍增，更能稳住下盘以抵御骑兵冲锋与高空俯冲的猛烈撞击。";
        this.m.ArmorDescription = "这件盔甲披挂了威武的狮鹫羽披肩，提升了主动值与决心，并可抵御冲锋与高空俯冲撞退。";
        this.m.Value = 2800;
        this.m.ConditionModifier = 25;
        this.m.StaminaModifier = 1;
        this.setVariant(::Math.rand(1, 4));
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Icon = "armor_upgrades/gryphon_mantle_upgrade_" + v + ".png";
        this.m.IconLarge = this.m.Icon;
        this.m.OverlayIcon = "armor_upgrades/icon_gryphon_mantle_upgrade_" + v + ".png";
        this.m.OverlayIconLarge = "armor_upgrades/inventory_gryphon_mantle_upgrade_" + v + ".png";

        this.m.SpriteFront = "upgrade_gryphon_mantle_" + v + "_front";
        this.m.SpriteBack = "upgrade_gryphon_mantle_" + v + "_back";
        this.m.SpriteDamagedFront = "upgrade_gryphon_mantle_" + v + "_front_damaged";
        this.m.SpriteDamagedBack = "upgrade_gryphon_mantle_" + v + "_back_damaged";
        this.m.SpriteCorpseFront = "upgrade_gryphon_mantle_" + v + "_front_dead";
        this.m.SpriteCorpseBack = "upgrade_gryphon_mantle_" + v + "_back_dead";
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
            icon = "ui/icons/initiative.png",
            text = ::MSU.Text.colorizeValue(this.m.InitiativeModifier, { AddSign = true }) + " 主动值"
        });
        result.push({
            id = 17,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = ::MSU.Text.colorizeValue(this.m.ResolveModifier, { AddSign = true }) + " 决心"
        });
        result.push({
            id = 18,
            type = "text",
            icon = "ui/icons/special.png",
            text = "免疫冲锋与高空俯冲撞退"
        });
        return result;
    }

    function onArmorTooltip( _result )
    {
        _result.push({
            id = 14,
            type = "text",
            icon = "ui/icons/initiative.png",
            text = ::MSU.Text.colorizeValue(this.m.InitiativeModifier, { AddSign = true }) + " 主动值"
        });
        _result.push({
            id = 15,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = ::MSU.Text.colorizeValue(this.m.ResolveModifier, { AddSign = true }) + " 决心"
        });
        _result.push({
            id = 16,
            type = "text",
            icon = "ui/icons/special.png",
            text = "免疫冲锋与高空俯冲撞退"
        });
    }

    function isChargeOrDiveActive( _skill = null )
    {
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign)
        {
            if (::PaleSovereign.Mounts.Battle.Charge != null)
                return true;
        }
        if (_skill != null)
        {
            local id = _skill.getID();
            if (id == "actives.pale_beast_charge" || id == "actives.pale_wing_buffet_takeoff" || id == "actives.pale_mounted_charge")
                return true;
        }
        return false;
    }

    function onUpdateProperties( _properties )
    {
        this.armor_upgrade.onUpdateProperties(_properties);
        _properties.Initiative += this.m.InitiativeModifier;
        _properties.Bravery += this.m.ResolveModifier;
        if (this.isChargeOrDiveActive(null))
        {
            _properties.IsImmuneToKnockBackAndGrab = true;
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.armor_upgrade.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if (this.isChargeOrDiveActive(_skill))
        {
            _properties.IsImmuneToKnockBackAndGrab = true;
            local armor = this.m.Armor;
            if (armor != null && !::MSU.isNull(armor))
            {
                if (typeof armor == "instance")
                    armor = armor.get();
                if (armor != null && armor.getContainer() != null)
                {
                    local actor = armor.getContainer().getActor();
                    if (actor != null && !::MSU.isNull(actor))
                    {
                        actor.m.CurrentProperties.IsImmuneToKnockBackAndGrab = true;
                    }
                }
            }
        }
    }
});
