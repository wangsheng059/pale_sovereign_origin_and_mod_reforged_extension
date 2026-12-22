// 坠马标记：本场战斗不能再上马。
this.pale_mounted_dismounted_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.DismountedID;
        this.m.Name = "坠马";
        this.m.Description = "从坐骑上跌落，只能步行作战。本场战斗不能再上马。";
        this.m.Icon = "skills/active_19.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip(), state = ::PaleSovereign.Mounts.getState(this.getContainer().getActor());
        if (state != null)
            ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = state.Destroyed ? state.Mount.Name + "已被打垮" : state.Mount.Name + "还剩 " + state.Record.Dur + " / " + state.Record.DurMax + " 点耐久，战后可以再骑" });
        return ret;
    }
});
