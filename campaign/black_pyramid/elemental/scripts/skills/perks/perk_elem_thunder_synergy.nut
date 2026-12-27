this.perk_elem_thunder_synergy <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID          = "perk.elem_thunder_synergy";
        this.m.Name        = ::Elemental.L("Lightning Synergy", "Синергия молнии", "雷电协同");
        this.m.Description = ::Elemental.L(
            "Increases the lightning elemental damage you deal by +65% over the 15% base — 80% total. "
            + "Grants access to [color=#C9C901]Elemental Mastery[/color] — "
            + "status effects only trigger with that perk.\n\n"
            + "[color=#FF8C00]You can only take one elemental synergy. The others become locked.[/color]",
            "Увеличивает наносимый вами урон стихии молнии на +65% сверх базовых 15% — итого 80%. "
            + "Открывает доступ к перку [color=#C9C901]Владение стихий[/color] — "
            + "статусные эффекты активируются только с ним.\n\n"
            + "[color=#FF8C00]Можно взять только одну синергию стихий. После выбора другие блокируются.[/color]",
            "你造成的闪电元素伤害在基础15%的基础上提高65%，总计达到80%。"
            + "解锁[color=#C9C901]元素精通[/color]特技——"
            + "状态效果只有拥有该特技时才会触发。\n\n"
            + "[color=#FF8C00]只能选择一种元素协同，选定后其余协同将被锁定。[/color]");
        this.m.Icon        = "ui/perks/perk_502.png";
        this.m.IconMini    = "";
        this.m.Type        = this.Const.SkillType.Perk;
        this.m.Order       = this.Const.SkillOrder.Perk;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
        this.m.IsHidden    = false;
    }

    function isHidden() { return false; }

    function getName()
    {
        return ::Elemental.L("Lightning Synergy", "Синергия молнии", "雷电协同");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "Increases the lightning elemental damage you deal by +65% over the 15% base — 80% total. "
            + "Grants access to [color=#C9C901]Elemental Mastery[/color] — "
            + "status effects only trigger with that perk.\n\n"
            + "[color=#FF8C00]You can only take one elemental synergy. The others become locked.[/color]",
            "Увеличивает наносимый вами урон стихии молнии на +65% сверх базовых 15% — итого 80%. "
            + "Открывает доступ к перку [color=#C9C901]Владение стихий[/color] — "
            + "статусные эффекты активируются только с ним.\n\n"
            + "[color=#FF8C00]Можно взять только одну синергию стихий. После выбора другие блокируются.[/color]",
            "你造成的闪电元素伤害在基础15%的基础上提高65%，总计达到80%。"
            + "解锁[color=#C9C901]元素精通[/color]特技——"
            + "状态效果只有拥有该特技时才会触发。\n\n"
            + "[color=#FF8C00]只能选择一种元素协同，选定后其余协同将被锁定。[/color]");
    }

    function getTooltip()
    {
        return [
            { id = 1,  type = "title",       text = "[color=#C9C901]" + this.getName() + "[/color]" },
            { id = 2,  type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Increases the [color=#C9C901]Lightning[/color] elemental damage you deal by [color=" + this.Const.UI.Color.PositiveValue + "]+65%[/color] over the 15% base (80% total, or 100% with a matching Affinity)",
                "你造成的[color=#C9C901]雷电[/color]元素伤害在基础15%的基础上额外提高[color=" + this.Const.UI.Color.PositiveValue + "]65%[/color]（总计80%；拥有对应亲和特技时为100%）") },
            { id = 11, type = "text", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "Lightning status effects require the [color=#C9C901]Elemental Mastery[/color] perk.",
                  "Статусные эффекты молнии требуют перка [color=#C9C901]Владение стихий[/color].",
                  "闪电状态效果需要[color=#C9C901]元素精通[/color]特技。") },
            { id = 12, type = "text", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "You can only take one elemental synergy. The others become locked.",
                  "Можно взять только одну синергию стихий. После выбора другие блокируются.",
                  "只能选择一种元素协同，选定后其余协同将被锁定。") }
        ];
    }
});
