this.pale_arch_swarm_effect <- ::inherit("scripts/skills/skill", {
    m = { Turns = 1 },
    function create()
    {
        this.m.ID = "effects.pale_arch_swarm";
        this.m.Name = "虫群缠扰";
        this.m.Description = "近战技能、远程技能各 −10，主动值 −15。";
        this.m.Icon = "skills/pale_arch_swarm.png";
        this.m.IconDisabled = "skills/pale_arch_swarm_sw.png";
        this.m.IconMini = "mini_pale_arch_swarm";
        this.m.Overlay = "pale_arch_swarm";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }
    function getTooltip()
    {
        local r = this.skill.getTooltip();
        r.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "还剩 " + this.m.Turns + " 回合" });
        return r;
    }
    function onRefresh() { this.m.Turns = 1; }
    function onUpdate( p )
    {
        p.MeleeSkill -= 10;
        p.RangedSkill -= 10;
        p.Initiative -= 15;
    }
    function onTurnEnd() { if (--this.m.Turns <= 0) this.removeSelf(); }
});
