// ============================================================
// Elemental Reforged — Elemental Mastery
// ============================================================

this.perk_elem_mastery <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID          = "perk.elem_mastery";
        this.m.Name        = ::Elemental.L("Elemental Mastery", "Владение стихий", "元素精通");
        this.m.Description = ::Elemental.L(
            "Unlocks the status effects of your Synergy element: Burning (fire), Frost/Freeze (ice) or Shock/Lightning Strike (lightning). They are applied through the weapon's charge.",
            "解锁协同元素的状态效果：火焰对应燃烧，寒冰对应寒霜/冻结，闪电对应电击/雷击。这些效果通过武器的充能施加。");
        this.m.Icon        = "ui/perks/perk_553.png";
        this.m.IconMini    = "";
        this.m.IconDisabled = "ui/perks/perk_553_sw.png";
        this.m.Type        = this.Const.SkillType.Perk;
        this.m.Order       = this.Const.SkillOrder.Perk;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
        this.m.IsHidden    = false;
    }

    function getOwnedElement()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null) return null;
        local skills = actor.getSkills();
        if (skills.hasSkill("perk.elem_fire_synergy"))    return "Fire";
        if (skills.hasSkill("perk.elem_ice_synergy"))     return "Ice";
        if (skills.hasSkill("perk.elem_thunder_synergy")) return "Thunder";
        return null;
    }

    function isHidden() { return false; }

    function getName()
    {
        return ::Elemental.L("Elemental Mastery", "Владение стихий", "元素精通");
    }

    function getDescription()
    {
        return this.m.Description + "\n\n" + ::Elemental.Charge.rulesText()
            + ::Elemental.L("\n\n[color=#FF8C00]Requires a Fire, Ice, or Lightning Synergy.[/color]",
                "\n\n[color=#FF8C00]需要先拥有火焰、寒冰或闪电协同特技。[/color]");
    }

    function getTooltip()
    {
        local element = this.getOwnedElement();
        local elemStr   = ::Elemental.L("[color=#FF8C00]no synergy[/color]", "[color=#FF8C00]нет синергии[/color]", "[color=#FF8C00]无元素协同[/color]");
        local effectStr = ::Elemental.L("no active effects", "нет активных эффектов", "没有激活的效果");

        if (element == "Fire")
        {
            elemStr   = ::Elemental.L("[color=#D14116]Fire[/color]", "[color=#D14116]Огонь[/color]", "[color=#D14116]火焰[/color]");
            effectStr = ::Elemental.L(
                "Burning (DoT) → Deflagration (AoE blast)",
                "Горение (DoT) → Самовозгорание (AoE взрыв)",
                "燃烧（持续伤害）→ 烈焰爆燃（范围爆炸）");
        }
        else if (element == "Ice")
        {
            elemStr   = ::Elemental.L("[color=#B0D3D4]Ice[/color]", "[color=#B0D3D4]Лёд[/color]", "[color=#B0D3D4]冰霜[/color]");
            effectStr = ::Elemental.L(
                "Frost (slow) → Freeze (heavy debuff)",
                "Иней (замедление) → Оцепенение (тяжёлый дебаф)",
                "寒霜（减速）→ 冻结（重度减益）");
        }
        else if (element == "Thunder")
        {
            elemStr   = ::Elemental.L("[color=#C9C901]Lightning[/color]", "[color=#C9C901]Молния[/color]", "[color=#C9C901]雷电[/color]");
            effectStr = ::Elemental.L(
                "Shock (damage amp) → Lightning Strike + Chain Lightning",
                "Разряд (усиление урона) → Удар молнии + Цепная молния",
                "电击（增伤）→ 雷击 + 连锁闪电");
        }

        return [
            { id = 1,  type = "title",       text = this.m.Name },
            { id = 2,  type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L("Mastered element: ", "Освоенная стихия: ", "已掌握元素：") + elemStr },
            { id = 11, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L("Active effects: ", "Активные эффекты: ", "激活效果：") + effectStr },
            { id = 13, type = "hint", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "Requires a Fire, Ice, or Lightning Synergy",
                  "Требует Синергии огня, льда или молнии",
                  "需要火焰、寒冰或闪电协同特技") }
        ];
    }
});
