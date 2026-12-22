// 坠马标记：本场战斗不能再上马。
this.pale_mounted_dismounted_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.DismountedID;
        this.m.Name = "坠马";
        this.m.Description = "跌落坐骑，本场余下时间只能步战。";
        this.m.Icon = "skills/pale_mounted_dismounted.png";
        this.m.IconDisabled = "skills/pale_mounted_dismounted.png";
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
            ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = state.Destroyed ? state.Mount.Name + "已被打垮" : state.Mount.Name + "剩余耐久 " + state.Record.Dur + " / " + state.Record.DurMax + "，战后可再骑" });
        return ret;
    }
});
