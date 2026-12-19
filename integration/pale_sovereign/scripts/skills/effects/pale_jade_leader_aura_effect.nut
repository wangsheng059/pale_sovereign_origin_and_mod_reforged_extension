// Shared non-stacking 2-tile base aura granted by any active Jade Leader.
this.pale_jade_leader_aura_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_jade_leader_aura";
        this.m.Name = "统领号令";
        this.m.Description = "处于魂玉统领 2 格内，受其灵核统御（多名统领不叠加）。";
        this.m.Icon = "skills/pale_jade_guard_status.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsStacking = false;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill += 4;
        _properties.RangedSkill += 4;
        _properties.MeleeDefense += 3;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 [color=" + ::Const.UI.Color.PositiveValue + "]+4[/color]" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/ranged_skill.png", text = "远程技能 [color=" + ::Const.UI.Color.PositiveValue + "]+4[/color]" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 [color=" + ::Const.UI.Color.PositiveValue + "]+3[/color]" });
        return ret;
    }
});
