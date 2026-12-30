this.pale_shackle_effect <- ::inherit("scripts/skills/skill", {
    m = {   },
    function create()
    {
        this.m.ID = "effects.pale_shackle";
        this.m.Name = "缚魂镣铐";
        this.m.Description = "刻满符文的镣铐把魂火牢牢锁在这具躯壳里。";
        this.m.Icon = "skills/pale_shackle.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsSerialized = false;
        this.m.IsStacking = false;
    }

    function isHidden()
    {
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return true;
        local actor = null;
        try { actor = c.getActor(); } catch (e) { return true; }
        return actor == null || ::MSU.isNull(actor) || !::PaleSovereign.isUndead(actor);
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/fh/resist/magic.png", text = "魔法抗性 " + ::MSU.Text.colorPositive("+20%") });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "免疫强行击退、拖拽与换位。仍承受攻击伤害。" });
        return ret;
    }

    function onUpdate( _properties )
    {
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return;
        local actor = null;
        try { actor = c.getActor(); } catch (e) { return; }
        if (actor == null || ::MSU.isNull(actor) || !::PaleSovereign.isUndead(actor))
            return;
        _properties.IsImmuneToKnockBackAndGrab = true;
    }
});
