// Frost Raven debuff effects
// Mode 0 (Cry debuff): 2 turns -10 Resolve alongside rf_grave_chill
// Mode 1 (Pounce debuff): 1 turn -15 MeleeSkill & -15 RangedSkill
this.pale_frost_raven_chill_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2,
        ResolveMalus = 10,
        AccuracyMalus = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_frost_raven_chill";
        this.m.Name = "寒鸦阴风";
        this.m.Description = "霜翼渡鸦掀起的腐尸冰风钻入衣领与眼眶，令人心底发寒、视线模糊。";
        this.m.Icon = "skills/pale_frost_raven_cry.png";
        this.m.IconDisabled = "skills/pale_frost_raven_cry.png";
        this.m.IconMini = "rf_grave_chill_effect_mini";
        this.m.Overlay = "rf_grave_chill_effect";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function configurePounceDebuff()
    {
        this.m.TurnsLeft = 1;
        this.m.ResolveMalus = 0;
        this.m.AccuracyMalus = 15;
    }

    function getTooltip()
    {
        local ret = [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() }
        ];
        if (this.m.ResolveMalus > 0)
            ret.push({ id = 10, type = "text", icon = "ui/icons/bravery.png", text = ::MSU.Text.colorNegative("−" + this.m.ResolveMalus) + " 决心" });
        if (this.m.AccuracyMalus > 0)
        {
            ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = ::MSU.Text.colorNegative("−" + this.m.AccuracyMalus) + " 近战技能" });
            ret.push({ id = 12, type = "text", icon = "ui/icons/ranged_skill.png", text = ::MSU.Text.colorNegative("−" + this.m.AccuracyMalus) + " 远程技能" });
        }
        ret.push({ id = 13, type = "text", icon = "ui/icons/special.png", text = "剩余 " + this.m.TurnsLeft + " 回合" });
        return ret;
    }

    function onUpdate( _properties )
    {
        _properties.Bravery -= this.m.ResolveMalus;
        _properties.MeleeSkill -= this.m.AccuracyMalus;
        _properties.RangedSkill -= this.m.AccuracyMalus;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
