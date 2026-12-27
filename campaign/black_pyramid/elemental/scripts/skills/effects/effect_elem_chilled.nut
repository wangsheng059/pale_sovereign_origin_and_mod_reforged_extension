// ============================================================
// Elemental Reforged — Freeze (Ice heavy debuff)
//
// Heavy effect triggered from Frost pool (>= 3 stacks).
// Significantly reduces AP, adds fatigue, debuffs combat stats.
// ============================================================

this.effect_elem_chilled <- ::inherit("scripts/skills/skill", {
    m = { Count = 1, TurnsLeft = 2, DebuffMult = 0 },

    function create()
    {
        this.m.ID       = "effects.elem_chilled";
        this.m.Name     = ::Elemental.L("Freeze", "Оцепенение", "冻结");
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
        return ::Elemental.L("Freeze", "Оцепенение", "冻结") + " (x" + this.m.Count + ")";
    }

    function getDescription()
    {
        local ret = ::Elemental.L(
            "The target is locked in ice. Each stack makes every action cost "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]15[/color] more fatigue and "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]1[/color] more AP.",
            "Цель скована льдом. Каждый стак делает каждое действие дороже на "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]15[/color] усталости и на "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]1[/color] ОД.",
            "目标被冰封。每层使每个行动多消耗 "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]15[/color] 点疲劳和 "
            + "[color=" + this.Const.UI.Color.NegativeValue + "]1[/color] 点行动点。");

        if (this.m.DebuffMult > 0)
            ret += ::Elemental.L(
                "\n[color=" + this.Const.UI.Color.NegativeValue + "]Ice Terror:[/color] "
                + "Melee skill, ranged skill, melee defense and ranged defense reduced by "
                + "[color=" + this.Const.UI.Color.NegativeValue + "]" + this.m.DebuffMult + "%[/color].",

                "\n[color=" + this.Const.UI.Color.NegativeValue + "]Ледяной Ужас:[/color] "
                + "Ближний бой, стрельба, защита ближнего боя и стрельбы снижены на "
                + "[color=" + this.Const.UI.Color.NegativeValue + "]" + this.m.DebuffMult + "%[/color].",
                "\n[color=" + this.Const.UI.Color.NegativeValue + "]寒冰恐惧：[/color]"
                + "近战技能、远程技能、近战防御和远程防御降低 "
                + "[color=" + this.Const.UI.Color.NegativeValue + "]" + this.m.DebuffMult + "%[/color]。");

        ret += ::Elemental.L(
            "\nCurrent: every action costs [color=" + this.Const.UI.Color.NegativeValue + "]+" + (15 * this.m.Count) + "[/color] fatigue and [color="
                + this.Const.UI.Color.NegativeValue + "]+" + this.m.Count + "[/color] AP. Max 3 stacks."
                + "\nDuration: [color=#B0D3D4]" + this.m.TurnsLeft + "[/color] turns."
                + "\n\nCaused by the [color=#B0D3D4]Discharge[/color] of an overloaded ice weapon. Each Frost stack above 3 on the target at that moment adds Ice Terror (−15% to melee/ranged skill and defense per extra stack).",
            "\nСейчас: каждое действие дороже на [color=" + this.Const.UI.Color.NegativeValue + "]" + (15 * this.m.Count) + "[/color] усталости и на [color="
                + this.Const.UI.Color.NegativeValue + "]" + this.m.Count + "[/color] ОД. Максимум 3 стака."
                + "\nДлительность: [color=#B0D3D4]" + this.m.TurnsLeft + "[/color] хода."
                + "\n\nВозникает при [color=#B0D3D4]Разрядке[/color] ледяного оружия в Перегрузке. Каждый стак Инея на цели сверх 3 в этот момент добавляет Ледяной Ужас (−15% к ближнему бою, стрельбе и защитам за каждый лишний стак).",
            "\n当前：每个行动额外消耗 [color=" + this.Const.UI.Color.NegativeValue + "]+" + (15 * this.m.Count) + "[/color] 点疲劳和 [color="
                + this.Const.UI.Color.NegativeValue + "]+" + this.m.Count + "[/color] 点行动点。最多3层。"
                + "\n持续时间：[color=#B0D3D4]" + this.m.TurnsLeft + "[/color] 回合。"
                + "\n\n由过载的寒冰武器[color=#B0D3D4]释放[/color]造成。此刻目标身上每多出3层以上的寒霜，都会附加寒冰恐惧（每多一层，近战/远程技能与防御−15%）。");
        return ret;
    }

    function setDebuff( _val )
    {
        this.m.DebuffMult = this.Math.max(this.m.DebuffMult, _val);
    }

    function onUpdate( _properties )
    {
        _properties.FatigueOnSkillUse += 15 * this.m.Count;
        _properties.AdditionalActionPointCost += this.m.Count;

        if (this.m.DebuffMult > 0)
        {
            local mult = 1.0 - (this.m.DebuffMult * 0.01);
            _properties.MeleeSkillMult   *= mult;
            _properties.RangedSkillMult  *= mult;
            _properties.MeleeDefenseMult  *= mult;
            _properties.RangedDefenseMult *= mult;
        }
    }

    function refresh()  { this.m.TurnsLeft = 2; }

    function addStack()
    {
        this.m.Count = this.Math.min(3, this.m.Count + 1);
        this.refresh();
        this.getContainer().update();
    }

    function onTurnStart()
    {
        if (--this.m.TurnsLeft <= 0) this.removeSelf();
    }

    function onDeath( ... ) { this.removeSelf(); }
});
