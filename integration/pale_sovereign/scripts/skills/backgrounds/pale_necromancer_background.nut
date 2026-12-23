this.pale_necromancer_background <- ::inherit("scripts/skills/backgrounds/bgp_necromancer_background", {
    m = {},
    function create()
    {
        this.bgp_necromancer_background.create();
        this.m.ID = ::PaleSovereign.Chief;
        this.m.Icon = "ui/backgrounds/pale_necromancer.png";
        this.m.BackgroundDescription = "你从那场围剿的灰烬中归来，执掌着这支战团的生死。凡挡在亡者之路前的一切，终将归于死寂。";
        this.m.GoodEnding = ::PaleSovereign.Endings.Champion;
        this.m.BadEnding = ::PaleSovereign.Endings.Bad;
        this.m.DailyCost = 0;
    }

    function updateEnding()
    {
        local s = ::PaleSovereign;
        if (!s.isActive())
            return;
        local ascended = s.get("Ascended");
        this.m.GoodEnding = ascended == 2 ? s.Endings.Ascend : s.oath() == s.Oath.Scourge ? s.Endings.Scourge : s.Endings.Champion;
        this.m.BadEnding = ascended == 2 ? s.Endings.Ascend : s.Endings.Bad;
    }

    function onBuildDescription()
    {
        return "在诸邦的酒馆与教堂里，%name%的名字曾是一段被严令禁止提起的噩梦。人们坚信他已殒命于那场惨烈的围剿，却不知他早已在荒冢深处与更古老的死寂缔结了契约。数年来，他以腐土为席、以枯骨为伴，直到指间重新燃起令生者战栗的幽蓝魂火。如今，%name%披着破旧的巫师袍重返人间，带着一具封存古墓卫士的旧棺和一柄初生的骷髅法杖重现荒野。随行的不过是两名唯利是图的盗墓贼，车厢里那具沉重的旧棺却早已蠢蠢欲动。生者以为噩梦早已终结，却不知属于亡者的时代，正待他亲手落子。";
    }

    function onChangeAttributes()
    {
        local attrs = this.bgp_necromancer_background.onChangeAttributes();
        for (local i = 0; i < 2; ++i)
        {
            attrs.Bravery[i] += 10;
            attrs.Stamina[i] += 10;
        }
        return attrs;
    }

    function createPerkTreeBlueprint()
    {
        local tree = this.bgp_necromancer_background.createPerkTreeBlueprint();
        tree.m.DynamicMap["pgc.rf_weapon"] = ["pg.rf_polearm"];
        return tree;
    }

    function getPerkGroupMultiplier( _groupID, _tree )
    {
        if (_groupID == "pg.special.rf_leadership")
            return -1;
        return this.bgp_necromancer_background.getPerkGroupMultiplier(_groupID, _tree);
    }

    function onAdded()
    {
        this.bgp_necromancer_background.onAdded();
        local skills = this.getContainer();
        if (!skills.hasSkill("actives.pale_soul_chain"))
            skills.add(::new("scripts/skills/actives/pale_soul_chain"));
        foreach (summon in ["zombie", "skeleton"])
            if (!skills.hasSkill("actives.pale_summon_" + summon))
                skills.add(::new("scripts/skills/actives/pale_summon_" + summon));
    }

    function addResources()
    {
        this.bgp_necromancer_background.addResources();
        if (!::PaleSovereign.isActive())
            return;
        // Pin transient Pale Sovereign FX & undead atlases in Temporary Tactical Resources for the whole battle
        // so spell pulses and summons load each OpenGL texture once instead of thrashing VRAM dozens of times per fight.
        foreach (res in [
            "gfx/pale_status_hd.png",
            "gfx/pale_status_art.png",
            "gfx/pale_field_art.png",
            "gfx/pale_unbreakable_mini.png",
            "gfx/pale_summon_fx.png",
            "gfx/pale_undead_heads.png",
            "gfx/pale_undead_details.png",
            "gfx/pale_undead_bodies.png",
            "gfx/pale_undead_injured.png",
            "gfx/pale_ghost_bodies.png",
            "gfx/pale_ghost_heads.png",
            "gfx/pale_crusader_fx.png"
        ])
        {
            ::Tactical.addResource(res);
        }
    }

    function getTooltip()
    {
        local ret = this.bgp_necromancer_background.getTooltip();
        if (::PaleSovereign.isActive() && "countDeployedSoulbound" in ::PaleSovereign)
        {
            local sbCount = ::PaleSovereign.countDeployedSoulbound();
            if (sbCount > 0)
            {
                local per = ("soulboundFatigueCostPerUnit" in ::PaleSovereign)
                    ? ::PaleSovereign.soulboundFatigueCostPerUnit()
                    : ::PaleSovereign.SoulboundFatigueCost;
                local cost = per * sbCount;
                ret.push({
                    id = 14,
                    type = "text",
                    icon = "ui/icons/fatigue.png",
                    text = cost <= 0
                        ? ("统御上阵锁魂者（" + sbCount + " 名）：天灾飞升免除疲劳占用（" + ::MSU.Text.colorPositive("0") + "）")
                        : ("统御上阵锁魂者（" + sbCount + " 名）：疲劳值上限 " + ::MSU.Text.colorNegative("−" + cost))
                });
            }
        }
        return ret;
    }

    function onUpdate( _properties )
    {
        this.bgp_necromancer_background.onUpdate(_properties);
        local battle = ::PaleSovereign.Battle;
        if (battle != null && battle.Night)
            _properties.Bravery += 20;
        if (::PaleSovereign.isActive())
        {
            if ("countDeployedSoulbound" in ::PaleSovereign)
            {
                local sbCount = ::PaleSovereign.countDeployedSoulbound();
                local per = ("soulboundFatigueCostPerUnit" in ::PaleSovereign)
                    ? ::PaleSovereign.soulboundFatigueCostPerUnit()
                    : ::PaleSovereign.SoulboundFatigueCost;
                if (sbCount > 0 && per > 0)
                    _properties.Stamina -= per * sbCount;
            }
            local now = ::World.getTime().Days + ::World.getTime().Hours / 24.0;
            if (::World.Flags.getAsFloat("Pale.RitualUntil") > now)
            {
                foreach (stat in ["HitpointsMult", "StaminaMult", "BraveryMult", "InitiativeMult", "MeleeSkillMult", "RangedSkillMult", "MeleeDefenseMult", "RangedDefenseMult"])
                    _properties[stat] *= 0.85;
            }
            // 1.7.0 炼化后的虚弱：决心与疲劳上限 −15%，持续 2 天
            if (::World.Flags.getAsFloat("Pale.RefineWeakUntil") > now)
            {
                _properties.BraveryMult *= 0.85;
                _properties.StaminaMult *= 0.85;
            }
            if (::World.Flags.getAsFloat("Pale.WhispersUntil") > now)
            {
                foreach (stat in ["HitpointsMult", "StaminaMult", "BraveryMult", "InitiativeMult", "MeleeSkillMult", "RangedSkillMult", "MeleeDefenseMult", "RangedDefenseMult"])
                    _properties[stat] *= 0.9;
            }
            if (::PaleSovereign.isAscended())
                _properties.FatigueRecoveryRate += 3;
            this.updateEnding();
        }
    }
});
