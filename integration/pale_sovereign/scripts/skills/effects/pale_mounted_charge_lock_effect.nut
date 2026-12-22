// 冲锋移动锁。不能用 IsRooted：重铸会把被定身单位的触及减半。
// 移动靠加价封住，位移技能由 M.SkillRules 的 Locked 拦下。
this.pale_mounted_charge_lock_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.LockID;
        this.m.Name = "冲势已尽";
        this.m.Description = "刚刚完成冲锋，坐骑需要喘息。本回合不能再移动，也不能被友军换位。";
        this.m.Icon = "skills/active_52.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/action_points.png", text = ::MSU.Text.colorNegative("本回合不能再移动") + "，剩余行动点仍可用于攻击" });
        return ret;
    }

    function onUpdate( _properties )
    {
        _properties.MovementAPCostAdditional += 99;
    }

    function release()
    {
        local state = ::PaleSovereign.Mounts.getState(this.getContainer().getActor());
        if (state != null)
            state.Locked = false;
        this.removeSelf();
    }

    function onTurnEnd()
    {
        this.release();
    }

    function onTurnStart()
    {
        this.release();
    }
});
