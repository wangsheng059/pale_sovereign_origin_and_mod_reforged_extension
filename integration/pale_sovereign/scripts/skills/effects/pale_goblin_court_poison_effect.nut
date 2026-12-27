this.pale_goblin_court_poison_effect <- ::inherit("scripts/skills/skill", {
    m = { Turns = 2 },
    function create()
    {
        this.m.ID = "effects.pale_goblin_court_poison";
        this.m.Name = "王庭麻痹毒";
        this.m.Description = "行动点数 −1，主动值 −10。";
        this.m.Icon = "skills/pale_goblin_court_poison.png";
        this.m.IconDisabled = "skills/pale_goblin_court_poison_sw.png";
        this.m.IconMini = "mini_pale_goblin_court_poison";
        this.m.Overlay = "pale_goblin_court_poison";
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
    function onRefresh() { this.m.Turns = 2; }
    function onUpdate( p )
    {
        p.ActionPoints -= 1;
        p.Initiative -= 10;
    }
    function onTurnEnd() { if (--this.m.Turns <= 0) this.removeSelf(); }
});
