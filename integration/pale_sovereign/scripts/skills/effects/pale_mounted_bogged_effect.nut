// 陷阵提示。数值由骑乘状态统一结算，这里只负责在状态栏里显示。
this.pale_mounted_bogged_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.BoggedID;
        this.m.Name = "陷阵";
        this.m.Description = "深陷敌阵，坐骑难以回旋。";
        this.m.Icon = "skills/pale_mounted_bogged.png";
        this.m.IconDisabled = "skills/pale_mounted_bogged.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
    }

    function getBog()
    {
        local M = ::PaleSovereign.Mounts, container = this.getContainer(), actor = container == null || ::MSU.isNull(container) ? null : container.getActor();
        if (actor == null || !M.isMounted(actor) || !actor.isPlacedOnMap())
            return null;
        local bog = M.getMountedBonus(actor);
        return bog.Level > 0 ? bog : null;
    }

    function isHidden()
    {
        return this.getBog() == null;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip(), bog = this.getBog();
        if (bog == null)
            return ret;
        ret.push({ id = 10, type = "text", icon = "ui/icons/rf_reach.png", text = bog.Level == 1 ? "骑乘触及距离减半" : "骑乘触及距离" + ::MSU.Text.colorNegative("清零") });
        ret.push({ id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = ::MSU.Text.colorNegative("" + bog.Defense) + " 近战防御" });
        if (bog.Enemies >= 4)
            ret.push({ id = 12, type = "text", icon = "ui/tooltips/warning.png", text = "不能使用回马" });
        return ret;
    }
});
