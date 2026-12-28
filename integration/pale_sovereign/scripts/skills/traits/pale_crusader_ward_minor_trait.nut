// T3 Paladin passive: 35% failed morale reroll, poison immunity, shield skill proficiency.
this.pale_crusader_ward_minor_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_crusader_ward_minor";
        this.m.Name = "初级守护符文";
        this.m.Description = "甲胄内侧镌刻净世守护圣印，令持印者在恐惧与剧毒面前坚若磐石。";
        this.m.Icon = "ui/traits/pale_crusader_ward.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "失败的士气检定有 [color=" + ::Const.UI.Color.PositiveValue + "]35%[/color] 几率重掷一次" },
            { id = 11, type = "text", icon = "ui/icons/special.png", text = "免疫毒素，且精通盾牌技能" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.RerollMoraleChance = ::Math.max(_properties.RerollMoraleChance, 35);
        _properties.IsImmuneToPoison = true;
        _properties.IsProficientWithShieldSkills = true;
    }
});
