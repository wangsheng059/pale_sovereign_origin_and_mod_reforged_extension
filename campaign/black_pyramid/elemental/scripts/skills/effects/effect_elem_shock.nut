// ============================================================
// Elemental Reforged — Shock (Thunder amplifier)
// ============================================================

this.effect_elem_shock <- ::inherit("scripts/skills/skill", {
    m = { Count = 1, TurnsLeft = 3 },

    function create()
    {
        this.m.ID       = "effects.elem_shock";
        this.m.Name     = ::Elemental.L("Shock", "Разряд", "电击");
        this.m.Icon     = "skills/status_effect_111.png";
        this.m.IconMini = "status_effect_111_mini";
        this.m.Type     = this.Const.SkillType.StatusEffect;
        this.m.Order    = this.Const.SkillOrder.Perk;   // SkillOrder.StatusEffect в игре нет (как у ванильных эффектов)
        this.m.IsRemovedAfterBattle = true;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
    }

    function getName()
    {
        return ::Elemental.L("Shock", "Разряд", "电击") + " (x" + this.m.Count + ")";
    }

    function getDescription()
    {
        local ret = ::Elemental.L(
            "The target crackles with electric charges. Each stack increases "
            + "all incoming elemental damage by [color=#C9C901]+1[/color]. "
            + "Current: [color=#C9C901]+" + this.m.Count + "[/color] to elemental damage. "
            + "Duration: [color=#C9C901]" + this.m.TurnsLeft + "[/color] turns, refreshed by lightning hits. Max 9 stacks.",

            "Цель окружена электрическими зарядами. Каждый стак увеличивает "
            + "весь получаемый элементальный урон на [color=#C9C901]+1[/color]. "
            + "Сейчас: [color=#C9C901]+" + this.m.Count + "[/color] к элементальному урону. "
            + "Длительность: [color=#C9C901]" + this.m.TurnsLeft + "[/color] хода, обновляется попаданиями молнией. Максимум 9 стаков.",
            "目标周身电光噼啪作响。每层使其受到的所有元素伤害 "
            + "[color=#C9C901]+1[/color]。"
            + "当前：元素伤害 [color=#C9C901]+" + this.m.Count + "[/color]。"
            + "持续时间：[color=#C9C901]" + this.m.TurnsLeft + "[/color] 回合，被闪电命中时刷新。最多9层。");

        ret += ::Elemental.Charge.effectSourceText("Thunder");
        return ret;
    }

    function onTurnStart()
    {
        if (--this.m.TurnsLeft <= 0) this.removeSelf();
    }

    function refresh()  { this.m.TurnsLeft = 3; }

    function addStack()
    {
        this.m.Count = this.Math.min(9, this.m.Count + 1);
        this.refresh();
    }

    function onDeath( ... ) { this.removeSelf(); }
});
