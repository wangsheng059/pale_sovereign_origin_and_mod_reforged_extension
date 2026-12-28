// T4 Paladin Exemplar & Boss Grandmaster passive: 50% failed morale reroll, poison immunity, shield proficiency, -50% hit fatigue.
this.pale_crusader_ward_full_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_crusader_ward_full";
        this.m.Name = "完全守护符文";
        this.m.Description = "圣廷至高祝圣符文流转全身，不仅万毒不侵、士气难撼，更能卸去半数受击与格挡震荡。";
        this.m.Icon = "ui/traits/pale_crusader_ward.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "失败的士气检定有 [color=" + ::Const.UI.Color.PositiveValue + "]50%[/color] 概率重掷一次" },
            { id = 11, type = "text", icon = "ui/icons/fatigue.png", text = "受击与格挡产生的疲劳累积 [color=" + ::Const.UI.Color.PositiveValue + "]−50%[/color]" },
            { id = 12, type = "text", icon = "ui/icons/special.png", text = "免疫毒素，且精通盾牌技能" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.RerollMoraleChance = ::Math.max(_properties.RerollMoraleChance, 50);
        _properties.IsImmuneToPoison = true;
        _properties.IsProficientWithShieldSkills = true;
        _properties.FatigueReceivedPerHitMult *= 0.5;
    }
});
