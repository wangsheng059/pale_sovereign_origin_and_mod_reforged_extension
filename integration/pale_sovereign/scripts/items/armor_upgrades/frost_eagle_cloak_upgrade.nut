// Taxidermist Armor Upgrade #3: (+20 durability, 0 fatigue, +8 Initiative, immune to rf_grave_chill, halves cold debuff duration)
this.frost_eagle_cloak_upgrade <- ::inherit("scripts/items/armor_upgrades/armor_upgrade", {
    m = {
        InitiativeModifier = 8
    },

    function create()
    {
        this.armor_upgrade.create();
        this.m.ID = "armor_upgrade.frost_eagle_cloak";
        this.m.Name = "寒岭冰羽披肩";
        this.m.Description = "用寒岭巨鹰羽毛与寒鸦骨羽交织缝制的轻暖冰羽披肩，能彻底隔绝渗入骨髓的阴森墓寒，并大幅缩短冻伤与霜寒侵袭的时间。";
        this.m.ArmorDescription = "这件盔甲覆有轻暖的寒岭冰羽披肩，提升主动值，免疫【墓森骨寒】，并使寒冷类减益持续回合减半。";
        this.m.Value = 1800;
        this.m.ConditionModifier = 20;
        this.m.StaminaModifier = 0;
        this.setVariant(::Math.rand(1, 4));
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Icon = "armor_upgrades/frost_eagle_cloak_" + v + ".png";
        this.m.IconLarge = this.m.Icon;
        this.m.OverlayIcon = "armor_upgrades/icon_frost_eagle_cloak_" + v + ".png";
        this.m.OverlayIconLarge = "armor_upgrades/inventory_frost_eagle_cloak_" + v + ".png";

        this.m.SpriteFront = "upgrade_frost_eagle_cloak_" + v + "_front";
        this.m.SpriteBack = "upgrade_frost_eagle_cloak_" + v + "_back";
        this.m.SpriteDamagedFront = "upgrade_frost_eagle_cloak_" + v + "_front_damaged";
        this.m.SpriteDamagedBack = "upgrade_frost_eagle_cloak_" + v + "_back_damaged";
        this.m.SpriteCorpseFront = "upgrade_frost_eagle_cloak_" + v + "_front_dead";
        this.m.SpriteCorpseBack = "upgrade_frost_eagle_cloak_" + v + "_back_dead";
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
            icon = "ui/icons/initiative.png",
            text = ::MSU.Text.colorizeValue(this.m.InitiativeModifier, { AddSign = true }) + " 主动值"
        });
        result.push({
            id = 16,
            type = "text",
            icon = "ui/icons/special.png",
            text = "免疫【墓森骨寒】，寒冷类减益持续回合减半"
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
            icon = "ui/icons/special.png",
            text = "免疫【墓森骨寒】，寒冷类减益持续回合减半"
        });
    }

    function getWearer()
    {
        local armor = this.m.Armor;
        if (armor == null || ::MSU.isNull(armor))
            return null;
        if (typeof armor == "instance")
            armor = armor.get();
        if (armor == null || armor.getContainer() == null)
            return null;
        local actor = armor.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor;
    }

    function cleanseAndHalveCold()
    {
        local actor = this.getWearer();
        if (actor == null)
            return;
        local sc = actor.getSkills();
        if (sc.hasSkill("effects.rf_grave_chill"))
        {
            sc.removeByID("effects.rf_grave_chill");
        }
        foreach (cid in ["effects.chilled", "effects.pale_frost_unbalance"])
        {
            local eff = sc.getSkillByID(cid);
            if (eff != null && !eff.isGarbage())
            {
                local alreadyHalved = false;
                try { alreadyHalved = eff.m.PaleFrostCloakHalved == true; } catch (_e0) { alreadyHalved = false; }
                if (!alreadyHalved)
                {
                    eff.m.PaleFrostCloakHalved <- true;
                    try
                    {
                        if (eff.m.TurnsLeft > 1)
                            eff.m.TurnsLeft = ::Math.max(1, ::Math.floor(eff.m.TurnsLeft * 0.5));
                    }
                    catch (_e1) {}
                }
            }
        }
    }

    function onUpdateProperties( _properties )
    {
        this.armor_upgrade.onUpdateProperties(_properties);
        _properties.Initiative += this.m.InitiativeModifier;

        local actor = this.getWearer();
        if (actor != null)
        {
            local gc = actor.getSkills().getSkillByID("effects.rf_grave_chill");
            if (gc != null && !gc.isGarbage())
            {
                // Neutralize rf_grave_chill in-place if added mid-update, then purge on next safe hook.
                try
                {
                    local mult = gc.getMalusMult();
                    if (mult > 0.0 && mult != 1.0)
                    {
                        _properties.MeleeSkillMult /= mult;
                        _properties.MeleeDefenseMult /= mult;
                        _properties.RangedSkillMult /= mult;
                        _properties.RangedDefenseMult /= mult;
                    }
                    _properties.MovementAPCostAdditional -= gc.getMovementAPCostAdditional();
                    gc.m.TurnsLeft = 0;
                    gc.removeSelf();
                }
                catch (_e) {}
            }
            foreach (cid in ["effects.chilled", "effects.pale_frost_unbalance"])
            {
                local eff = actor.getSkills().getSkillByID(cid);
                if (eff != null && !eff.isGarbage())
                {
                    local alreadyHalved = false;
                    try { alreadyHalved = eff.m.PaleFrostCloakHalved == true; } catch (_e0) { alreadyHalved = false; }
                    if (!alreadyHalved)
                    {
                        eff.m.PaleFrostCloakHalved <- true;
                        try
                        {
                            if (eff.m.TurnsLeft > 1)
                                eff.m.TurnsLeft = ::Math.max(1, ::Math.floor(eff.m.TurnsLeft * 0.5));
                        }
                        catch (_e1) {}
                    }
                }
            }
        }
    }

    function onDamageReceived( _damage, _fatalityType, _attacker )
    {
        this.armor_upgrade.onDamageReceived(_damage, _fatalityType, _attacker);
        this.cleanseAndHalveCold();
    }

    function onTurnStart()
    {
        this.armor_upgrade.onTurnStart();
        this.cleanseAndHalveCold();
    }

    function onCombatStarted()
    {
        this.armor_upgrade.onCombatStarted();
        this.cleanseAndHalveCold();
    }
});
