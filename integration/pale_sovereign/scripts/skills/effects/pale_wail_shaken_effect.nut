// Current-round MeleeDefense debuff inflicted by Horrific Wail ("凄厉哀嚎").
this.pale_wail_shaken_effect <- ::inherit("scripts/skills/skill", {
    m = { Stacks = 1 },

    function create()
    {
        this.m.ID = "effects.pale_wail_shaken";
        this.m.Name = "魂嚎震慑";
        this.m.Description = "凄厉的灵体哀嚎搅乱了心神，当回合难以招架近身攻势。";
        this.m.Icon = "skills/pale_ud_horrific_wail.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Any;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "当回合近战防御 " + ::MSU.Text.colorNegative("-" + (this.m.Stacks * 5)) + "。" });
        return ret;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeDefense -= this.m.Stacks * 5;
    }

    function onRoundStart()
    {
        this.removeSelf();
    }
});
