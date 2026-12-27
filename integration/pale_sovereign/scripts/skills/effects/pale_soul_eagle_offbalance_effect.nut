// Debuff effect for Soul #30 (巨鹰之魂): -10 MeleeSkill, -10 RangedDefense, -15 Initiative until end of target's next turn.
this.pale_soul_eagle_offbalance_effect <- ::inherit("scripts/skills/skill", {
    m = { Turns = 1 },
    function create()
    {
        this.m.ID = "effects.pale_soul_eagle_offbalance";
        this.m.Name = "鹰爪失衡";
        this.m.Description = "巨鹰扑袭般的凌厉重击撕扯得身形踉跄失衡，视线与架势一时皆难以收拢。";
        this.m.Icon = "skills/pale_soul_eagle_offbalance.png";
        this.m.IconDisabled = "skills/pale_soul_eagle_offbalance_sw.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = ::MSU.Text.colorNegative("−10") + " 近战技能" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorNegative("−10") + " 远程防御" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/initiative.png", text = ::MSU.Text.colorNegative("−15") + " 主动值" });
        ret.push({ id = 13, type = "text", icon = "ui/icons/special.png", text = "还剩 " + this.m.Turns + " 回合" });
        return ret;
    }

    function onRefresh()
    {
        this.m.Turns = 1;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill -= 10;
        _properties.RangedDefense -= 10;
        _properties.Initiative -= 15;
    }

    function onTurnEnd()
    {
        if (--this.m.Turns <= 0)
            this.removeSelf();
    }
});
