this.perk_elem_fire_synergy <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID          = "perk.elem_fire_synergy";
        this.m.Name        = ::Elemental.L("Fire Synergy", "Синергия огня", "火焰协同");
        this.m.Description = ::Elemental.L(
            "Increases the fire elemental damage you deal by +65% over the 15% base — 80% total. "
            + "Grants access to [color=#D14116]Elemental Mastery[/color] — "
            + "status effects only trigger with that perk.\n\n"
            + "[color=#FF8C00]You can only take one elemental synergy. The others become locked.[/color]",
            "Увеличивает наносимый вами урон стихии огня на +65% сверх базовых 15% — итого 80%. "
            + "Открывает доступ к перку [color=#D14116]Владение стихий[/color] — "
            + "статусные эффекты активируются только с ним.\n\n"
            + "[color=#FF8C00]Можно взять только одну синергию стихий. После выбора другие блокируются.[/color]",
            "你造成的火焰元素伤害在基础15%的基础上提高65%，总计达到80%。"
            + "解锁[color=#D14116]元素精通[/color]特技——"
            + "状态效果只有拥有该特技时才会触发。\n\n"
            + "[color=#FF8C00]只能选择一种元素协同，选定后其余协同将被锁定。[/color]");
        this.m.Icon        = "ui/perks/perk_500.png";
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
        return ::Elemental.L("Fire Synergy", "Синергия огня", "火焰协同");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "Increases the fire elemental damage you deal by +65% over the 15% base — 80% total. "
            + "Grants access to [color=#D14116]Elemental Mastery[/color] — "
            + "status effects only trigger with that perk.\n\n"
            + "[color=#FF8C00]You can only take one elemental synergy. The others become locked.[/color]",
            "Увеличивает наносимый вами урон стихии огня на +65% сверх базовых 15% — итого 80%. "
            + "Открывает доступ к перку [color=#D14116]Владение стихий[/color] — "
            + "статусные эффекты активируются только с ним.\n\n"
            + "[color=#FF8C00]Можно взять только одну синергию стихий. После выбора другие блокируются.[/color]",
            "你造成的火焰元素伤害在基础15%的基础上提高65%，总计达到80%。"
            + "解锁[color=#D14116]元素精通[/color]特技——"
            + "状态效果只有拥有该特技时才会触发。\n\n"
            + "[color=#FF8C00]只能选择一种元素协同，选定后其余协同将被锁定。[/color]");
    }

    function getTooltip()
    {
        return [
            { id = 1,  type = "title",       text = "[color=#D14116]" + this.getName() + "[/color]" },
            { id = 2,  type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Increases the [color=#D14116]Fire[/color] elemental damage you deal by [color=" + this.Const.UI.Color.PositiveValue + "]+65%[/color] over the 15% base (80% total, or 100% with a matching Affinity)",
                "你造成的[color=#D14116]火焰[/color]元素伤害在基础15%的基础上额外提高[color=" + this.Const.UI.Color.PositiveValue + "]65%[/color]（总计80%；拥有对应亲和特技时为100%）") },
            { id = 11, type = "text", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "Fire status effects require the [color=#D14116]Elemental Mastery[/color] perk.",
                  "Статусные эффекты огня требуют перка [color=#D14116]Владение стихий[/color].",
                  "火焰状态效果需要[color=#D14116]元素精通[/color]特技。") },
            { id = 12, type = "text", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "You can only take one elemental synergy. The others become locked.",
                  "Можно взять только одну синергию стихий. После выбора другие блокируются.",
                  "只能选择一种元素协同，选定后其余协同将被锁定。") }
        ];
    }
});
