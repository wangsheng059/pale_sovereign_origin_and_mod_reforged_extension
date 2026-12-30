this.pale_bound_soul_effect <- ::inherit("scripts/skills/skill", {
    function create()
    {
        this.m.ID = "effects.pale_bound_soul";
        this.m.Name = "缚魂锁链";
        this.m.Description = "已被导师标记。击杀目标并获胜后，可在战后确认注魂或收编，放弃不消耗锁链。";
        this.m.Icon = "skills/pale_mark_bound.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

});
