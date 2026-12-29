this.pale_crusader_bane_undead_racial <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "racial.pale_crusader_bane_undead";
        this.m.Name = "净世圣裁";
        this.m.Description = "受过净世圣廷洗礼的战士与圣职人员。祝圣武器和圣光法术各有其克制亡灵的效果。";
        this.m.Icon = "skills/pale_crusader_bane_undead.png";
        this.m.Type = ::Const.SkillType.Racial | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.First + 5;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "阵亡后的祝圣遗骸无法被复活或尸变，但可用于尸爆、血肉重铸与战后封存"
        });
        return ret;
    }
});
