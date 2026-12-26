// Wing Injury status effect (<= 35% mount durability or <= 30% solo flyer HP).
this.pale_wing_injury_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.pale_wing_injury";
        this.m.Name = "翼伤";
        this.m.Description = "双翼重创，空中盘旋与俯冲显著吃力，一旦落地便无法再次起飞，直至恢复到阈值以上。";
        this.m.Icon = "skills/pale_wing_injury.png";
        this.m.IconDisabled = "skills/pale_wing_injury.png";
        this.m.IconMini = "pale_wing_injury_mini";
        this.m.Overlay = "pale_wing_injury";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getActorSafe()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function isHidden()
    {
        local actor = this.getActorSafe();
        return actor == null || !("Flight" in ::PaleSovereign) || !::PaleSovereign.Flight.hasWingInjury(actor);
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/fatigue.png", text = "滞空费 " + ::MSU.Text.colorNegative("+5") + " 点/回合" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "空中冲锋与俯冲最远距离 " + ::MSU.Text.colorNegative("−1") + " 格（保底 2 格）" });
        ret.push({ id = 12, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("落地后无法再次起飞") + "（修复或治疗至阈值以上解除）" });
        return ret;
    }
});
