// Display-only status effect showing cumulative permanent stat gains from Scourge refinement.
this.pale_scourge_refine_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_scourge_refine";
        this.m.Name = "死灵精炼";
        this.m.Description = "经由天灾路线防腐与古代魂玉逐阶精炼，基础属性已永久强化。";
        this.m.Icon = "skills/pale_embalm_rite_status.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Background + 2;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsStacking = false;
    }

    function getStage()
    {
        if (this.getContainer() == null)
            return 0;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !("scourgeRefineStage" in ::PaleSovereign))
            return 0;
        return ::PaleSovereign.scourgeRefineStage(actor);
    }

    function isHidden()
    {
        return this.getStage() <= 0;
    }

    function getName()
    {
        local stage = this.getStage();
        local romans = ["", "I", "II", "III"];
        if (stage > 0 && stage < romans.len())
            return "死灵精炼 " + romans[stage];
        return this.m.Name;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        local stage = this.getStage();
        if (actor == null || ::MSU.isNull(actor) || stage <= 0 || !("scourgeRefineKind" in ::PaleSovereign))
            return ret;
        local kind = ::PaleSovereign.scourgeRefineKind(actor);
        local gains = ::PaleSovereign.ScourgeRefineGains[kind];
        local id = 10;
        if (gains.Hitpoints > 0)
            ret.push({ id = id++, type = "text", icon = "ui/icons/health.png", text = "生命上限 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (gains.Hitpoints * stage) + "[/color]" });
        if ("MeleeSkill" in gains && gains.MeleeSkill > 0)
            ret.push({ id = id++, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (gains.MeleeSkill * stage) + "[/color]" });
        if ("RangedSkill" in gains && gains.RangedSkill > 0)
            ret.push({ id = id++, type = "text", icon = "ui/icons/ranged_skill.png", text = "远程技能 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (gains.RangedSkill * stage) + "[/color]" });
        if (gains.MeleeDefense > 0)
            ret.push({ id = id++, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (gains.MeleeDefense * stage) + "[/color]" });
        if (gains.Stamina > 0)
            ret.push({ id = id++, type = "text", icon = "ui/icons/fatigue.png", text = "疲劳值上限 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (gains.Stamina * stage) + "[/color]" });
        if (kind == "zombie" && stage >= 3)
            ret.push({ id = id++, type = "text", icon = "ui/icons/action_points.png", text = "行动点上限 [color=" + ::Const.UI.Color.PositiveValue + "]+1[/color]（7 → 8）" });
        ret.push({ id = id++, type = "hint", icon = "ui/icons/info.png", text = "以上加成已永久写入基础属性（当前 " + stage + " / " + ::PaleSovereign.ScourgeRefineMax + " 阶）。" });
        return ret;
    }
});
