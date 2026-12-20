// 2-turn Holy Prayer from T4 Paladin Inspiration: +15 MeleeSkill, +3 ActionPoints.
this.pale_crusader_holy_prayer_effect <- ::inherit("scripts/skills/skill", {
    m = { TurnsLeft = 2 },
    function create()
    {
        this.m.ID = "effects.pale_crusader_holy_prayer";
        this.m.Name = "圣祈";
        this.m.Description = "受高阶圣骑士圣言激励，近战技能 +15、行动点 +3。";
        this.m.Icon = "skills/pale_crusader_inspiration.png";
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
            { id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 [color=" + ::Const.UI.Color.PositiveValue + "]+15[/color]" },
            { id = 11, type = "text", icon = "ui/icons/action_points.png", text = "行动点 [color=" + ::Const.UI.Color.PositiveValue + "]+3[/color]（剩余 " + this.m.TurnsLeft + " 回合）" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill += 15;
        _properties.ActionPoints += 3;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
