// ============================================================
// Elemental Reforged — Frost (Ice debuff)
// ============================================================

this.effect_elem_frost <- ::inherit("scripts/skills/skill", {
    m = { Count = 1, TurnsLeft = 2 },

    function create()
    {
        this.m.ID       = "effects.elem_frost";
        this.m.Name     = ::Elemental.L("Frost", "Иней", "寒霜");
        this.m.Icon     = "skills/status_effect_109.png";
        this.m.IconMini = "status_effect_109_mini";
        this.m.Type     = this.Const.SkillType.StatusEffect;
        this.m.Order    = this.Const.SkillOrder.Perk;   // SkillOrder.StatusEffect в игре нет (как у ванильных эффектов)
        this.m.IsRemovedAfterBattle = true;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
    }

    function getName()
    {
        return ::Elemental.L("Frost", "Иней", "寒霜") + " (x" + this.m.Count + ")";
    }

    function getDescription()
    {
        local fatPenalty = this.m.Count * 10;
        local movAP  = (this.m.Count / 3).tointeger();

        local ret = ::Elemental.L(
            "The target is coated in frost. Each stack increases fatigue from all actions by "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]10%[/color]; every 3 stacks add +1 AP per tile moved.\n"
            + "Current: action fatigue [color=" + this.Const.UI.Color.NegativeValue + "]+"
            + fatPenalty + "%[/color]. Duration: [color=#B0D3D4]" + this.m.TurnsLeft + "[/color] turns, refreshed by ice hits. Max 9 stacks.",
            "",
            "目标被寒霜覆盖。每层使所有行动的疲劳消耗增加 "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]10%[/color]；每3层使每移动一格多消耗1点行动点。\n"
            + "当前：行动疲劳 [color=" + this.Const.UI.Color.NegativeValue + "]+"
            + fatPenalty + "%[/color]。持续时间：[color=#B0D3D4]" + this.m.TurnsLeft + "[/color] 回合，被寒冰命中时刷新。最多9层。");

        if (movAP > 0)
            ret += ::Elemental.L(
                "\n+[color=" + this.Const.UI.Color.NegativeValue + "]" + movAP + "[/color] AP per tile moved.",
                "\n+[color=" + this.Const.UI.Color.NegativeValue + "]" + movAP + "[/color]每移动一格额外消耗行动点。");

        ret += ::Elemental.Charge.effectSourceText("Ice");
        return ret;
    }

    function onUpdate( _properties )
    {
        _properties.FatigueEffectMult *= (1.0 + this.m.Count * 0.10);
        _properties.MovementAPCostAdditional += (this.m.Count / 3).tointeger();
    }

    function onTurnStart()
    {
        if (--this.m.TurnsLeft <= 0) this.removeSelf();
    }

    function refresh()
    {
        this.m.TurnsLeft = 2;
    }

    function addStack()
    {
        this.m.Count = this.Math.min(9, this.m.Count + 1);
        this.refresh();
        this.getContainer().update();
    }

    function onDeath( ... ) { this.removeSelf(); }
});
