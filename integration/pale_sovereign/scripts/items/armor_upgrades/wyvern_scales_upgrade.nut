// Taxidermist Armor Upgrade #1: (+45 durability, -2 max fatigue, poison immunity)
this.wyvern_scales_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade", {
    m = {},

    function create()
    {
        this.armor_upgrade.create();
        this.m.ID = "armor_upgrade.wyvern_scales";
        this.m.Name = "飞龙鳞片披肩";
        this.m.Description = "将柔韧的飞龙胸腹角质鳞片层叠缝入衬垫制成的护甲挂件。鳞片表面的天然抗毒蜡层能隔绝毒液渗入伤口。";
        this.m.ArmorDescription = "这件盔甲内衬了层叠的飞龙角质鳞片，质地坚韧且能令穿戴者免受毒素侵蚀。";
        this.m.Value = 2200;
        this.m.ConditionModifier = 45;
        this.m.StaminaModifier = 2;
        this.setVariant(::Math.rand(1, 4));
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Icon = "armor_upgrades/upgrade_wyvern_scales_" + v + ".png";
        this.m.IconLarge = this.m.Icon;
        this.m.OverlayIcon = "armor_upgrades/upgrade_wyvern_scales_" + v + ".png";
        this.m.OverlayIconLarge = "armor_upgrades/inventory_upgrade_wyvern_scales_" + v + ".png";

        this.m.SpriteFront = "upgrade_wyvern_scales_" + v + "_front";
        this.m.SpriteBack = "upgrade_wyvern_scales_" + v + "_back";
        this.m.SpriteDamagedFront = "upgrade_wyvern_scales_" + v + "_front_damaged";
        this.m.SpriteDamagedBack = "upgrade_wyvern_scales_" + v + "_back_damaged";
        this.m.SpriteCorpseFront = "upgrade_wyvern_scales_" + v + "_front_dead";
        this.m.SpriteCorpseBack = "upgrade_wyvern_scales_" + v + "_back_dead";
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
            text = "免疫中毒"
        });
        return result;
    }

    function onArmorTooltip( _result )
    {
        _result.push({
            id = 14,
            type = "text",
            icon = "ui/icons/special.png",
            text = "免疫中毒"
        });
    }

    function onUpdateProperties( _properties )
    {
        this.armor_upgrade.onUpdateProperties(_properties);
        _properties.IsImmuneToPoison = true;
    }

    function stripPoisonEffects()
    {
        local armor = this.m.Armor;
        if (armor == null || ::MSU.isNull(armor))
            return;
        if (typeof armor == "instance")
            armor = armor.get();
        if (armor == null || armor.getContainer() == null)
            return;
        local actor = armor.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        local skills = actor.getSkills();
        skills.removeByID("effects.spider_poison");
        skills.removeByID("effects.goblin_poison");
        skills.removeByID("effects.pale_wyvern_poison");
        skills.removeByID("effects.pale_wyvern_bone_poison");
        skills.removeByID("effects.pale_wyvern_thorns_poison");
    }

    function onCombatStarted()
    {
        this.armor_upgrade.onCombatStarted();
        this.stripPoisonEffects();
    }

    function onTurnStart()
    {
        this.armor_upgrade.onTurnStart();
        this.stripPoisonEffects();
    }
});
