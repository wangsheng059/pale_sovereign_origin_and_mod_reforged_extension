// 2-turn Cleansed Zeal from T3 Battle Monk's Cleanse Ally: +17 Bravery, -10% damage received, and fear immunity.
this.pale_crusader_cleansed_zeal_effect <- ::inherit("scripts/skills/skill", {
    m = { TurnsLeft = 2 },
    function create()
    {
        this.m.ID = "effects.pale_crusader_cleansed_zeal";
        this.m.Name = "净血虔敬";
        this.m.Description = "污血与毒瘴尽数散去，2 回合内决心 +17、受到总伤害 −10%，并免疫恐惧效果（免疫惊骇、精神恐惧检定与令人胆寒额外士气惩戒）。";
        this.m.Icon = "skills/pale_crusader_cleanse.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "决心 [color=" + ::Const.UI.Color.PositiveValue + "]+17[/color]" },
            { id = 11, type = "text", icon = "ui/icons/special.png", text = "受到的总伤害 [color=" + ::Const.UI.Color.PositiveValue + "]−10%[/color]" },
            { id = 12, type = "text", icon = "ui/icons/bravery.png", text = "免疫恐惧效果：免疫惊骇、精神恐惧检定、悲痛萎靡与令人胆寒额外威慑（剩余 " + this.m.TurnsLeft + " 回合）" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.Bravery += 17;
        _properties.DamageReceivedTotalMult *= 0.90;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
