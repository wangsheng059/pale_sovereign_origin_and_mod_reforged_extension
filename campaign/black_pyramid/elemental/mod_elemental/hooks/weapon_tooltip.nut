// ============================================================
// Elemental Reforged — Hook: weapon.getTooltip
// PATCH v2: tooltip format fix + effective damage display
// ============================================================

::Elemental.HooksMod.hook("scripts/items/weapons/weapon", function(q) {

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local eData = ::Elemental.getWeaponElementalData(this);

        // Color the weapon title
        local itemFlags = null;
        try {
            if ("m" in this && "Flags" in this.m && this.m.Flags != null) itemFlags = this.m.Flags;
            else if ("getFlags" in this) itemFlags = this.getFlags();
        } catch(e) {}

        if (eData.Color != null && ret.len() > 0 && ret[0].type == "title")
        {
            local color = eData.Color;
            ret[0].text = "[color=" + color + "]" + ret[0].text + "[/color]";
        }

        // Try to get the actor currently holding this weapon.
        // Returns null in shop / stash — handled below.
        local owner = null;
        try {
            // Same as Legacy's Trusted Weapon: item.getContainer() is a
            // WeakTableRef to the item_container, so call getActor() on it
            // directly ("getActor" in <weakref> is always false — that was
            // the bug that hid the charge block).
            local container = this.getContainer();
            if (container != null && !container.isNull())
            {
                local actor = container.getActor();
                if (actor != null && !actor.isNull()) owner = actor;
            }
        } catch(e) { owner = null; }

        if (typeof(eData.Damages) == "table")
        {
            foreach (eType, eVal in eData.Damages)
            {
                if (eVal > 0 && (eType in ::Const.ElementInfo))
                {
                    local info = ::Const.ElementInfo[eType];

                    local eMin = (eType in eData.Min) ? eData.Min[eType] : eVal;
                    local eMax = (eType in eData.Max) ? eData.Max[eType] : eVal;

                    // Compute effective damage mult for current holder:
                    // 15% base + 65% synergy perk + 20% affinity perk = 100% max.
                    //
                    // When `owner` cannot be resolved (item in stash,
                    // shop, character screen with weird container chain,
                    // etc.) we DON'T silently hide the parens — we treat
                    // it as "no perks" (15% baseline) and still show the
                    // reduced damage in parens. This gives the player a
                    // truthful lower bound everywhere the weapon appears
                    // and matches the behaviour the user expects: an
                    // unupgraded brother always sees both the rolled
                    // value and the reduced value he'd actually deal.
                    local effMult = 0.15;
                    local isFullPower = false;
                    if (owner != null)
                    {
                        try { if (owner.getSkills().hasSkill("perk.elem_" + eType.tolower() + "_synergy"))
                            effMult += 0.65; } catch(e) {}
                        try { if (owner.getSkills().hasSkill("perk.elem_" + eType.tolower() + "_affinity"))
                            effMult += 0.20; } catch(e) {}
                        isFullPower = (effMult >= 1.0);
                    }
                    // else: owner unknown → keep effMult at 0.15
                    //       (no perks assumed), isFullPower stays false.

                    // Build display:
                    //   owner at 100% (mastery+affinity) -> "29"
                    //   anything else                    -> "29 (X)" parens
                    //
                    // Both numbers (full damage and effective
                    // damage in parens) are wrapped in the
                    // element's color tag. The parens themselves
                    // and the space are plain — only the digits
                    // inside are colored.
                    local rolled = (eMin == eMax) ? ("" + eMin) : ("" + eMin + " - " + eMax);
                    local dmgDisplay = "[color=" + info.Color + "]" + rolled + "[/color]";
                    if (!isFullPower)
                    {
                        local effMin = this.Math.round(eMin * effMult);
                        local effMax = this.Math.round(eMax * effMult);
                        if (effMin < 1) effMin = 1;
                        if (effMax < effMin) effMax = effMin;
                        local eff = (effMin == effMax) ? ("" + effMin) : ("" + effMin + " - " + effMax);
                        dmgDisplay += " ([color=" + info.Color + "]" + eff + "[/color])";
                    }

                    ret.push({
                        id = 15, type = "text",
                        icon = "ui/icons/special.png",
                        text = dmgDisplay + " " + info.Name + " Damage"
                    });
                }
            }
        }

        if (eData.Bonus > 0)
        {
            ret.push({
                id = 16, type = "text",
                icon = "ui/icons/damage_dealt.png",
                text = "全部元素伤害[color=" + this.Const.UI.Color.PositiveValue + "]+" + eData.Bonus + "%[/color]"
            });
        }

        // ── Заряд оружия ─────────────────────────────────────
        local showCharge = false;
        try { showCharge = this.elem_addChargeTooltip(ret, eData, owner) == true; } catch(e) {}

        if (showCharge && eData.ThresholdMult != null && eData.ThresholdMult != 100)
        {
            local diff = eData.ThresholdMult - 100;  // e.g. -20 or +40
            local sign = diff < 0 ? "" : "+";
            local col  = diff < 0
                ? this.Const.UI.Color.PositiveValue   // easier = green
                : this.Const.UI.Color.NegativeValue;  // harder = red
            ret.push({
                id = 17, type = "text",
                icon = "ui/icons/special.png",
                text = ::Elemental.L("Charge threshold ", "Порог заряда ", "充能阈值 ") + "[color=" + col + "]" + sign + diff + "%[/color]"
            });
        }

        if (eData.HighPoolBonus > 0)
        {
            ret.push({
                id = 18, type = "text",
                icon = "ui/icons/action_points.png",
                text = "高阶效果池[color=" + this.Const.UI.Color.PositiveValue + "]+" + eData.HighPoolBonus + "%[/color]"
            });
        }

        return ret;
    };

    q.elem_addChargeTooltip <- function( _ret, _eData, _owner )
    {
        if (typeof(_eData.Damages) != "table") return false;
        local C = ::Elemental.Config.Charge;
        local names = {
            Fire    = { Eff = ::Elemental.L("Burning", "Горение", "燃烧"), Ult = ::Elemental.L("Deflagration", "Самовозгорание", "烈焰爆燃") },
            Ice     = { Eff = ::Elemental.L("Frost", "Иней", "寒霜"),      Ult = ::Elemental.L("Freeze", "Оцепенение", "冻结") },
            Thunder = { Eff = ::Elemental.L("Shock", "Разряд", "电击"),    Ult = ::Elemental.L("Lightning Strike", "Удар молнии", "雷击") }
        };

        // Показываем заряд только для стихии, которую боец реально заряжает
        // (перк «Владение стихией» + синергия этой стихии, и она есть на оружии).
        local chargeEl = ::Elemental.Charge.getChargeElement(_owner);
        if (chargeEl == null || !(chargeEl in names)) return false;
        if (!(chargeEl in _eData.Damages) || _eData.Damages[chargeEl] <= 0) return false;
        local list = [chargeEl];

        local thr  = ::Elemental.Charge.getThreshold(this);
        local tier = ::Elemental.Charge.getWeaponTier(this);

        foreach (eType in list)
        {
            local info = ::Const.ElementInfo[eType];
            local c    = info.Color;
            local dReq = ::Elemental.Charge.getDischargeReq(this, eType);
            local n    = names[eType];
            local txt = ::Elemental.L(
                "[color=" + c + "]" + ::Elemental.Charge.elemName(eType) + " charge:[/color] every [color=" + c + "]" + thr + "[/color] " + ::Elemental.Charge.elemName(eType)
                    + " damage → +1 charge (max " + C.MaxCharges + "), each charge puts a [color=" + c + "]" + n.Eff + "[/color] stack on the target and raises " + ::Elemental.Charge.elemName(eType) + " damage: " + ::Elemental.Charge.stepsText(c) + "."
                    + " (" + ::Elemental.Charge.tierName(tier) + ")"
                    + " At " + C.MaxCharges + " charges: [color=" + c + "]Overload[/color] until the end of the battle, " + ::Elemental.Charge.elemName(eType) + " damage [color=" + c + "]×" + C.OverchargeMult
                    + "[/color], every hit keeps " + C.MaxCharges + " stacks on the target; every [color=" + c + "]" + dReq + "[/color] more → [color=" + c + "]Discharge: " + n.Ult + "[/color]."
                    + " A miss adds nothing, gained charge is never lost. Area attacks count only the biggest hit.",
                "[color=" + c + "]Заряд " + ::Elemental.Charge.elemName(eType) + ":[/color] каждые [color=" + c + "]" + thr + "[/color] урона стихией"
                    + " → +1 заряд (макс. " + C.MaxCharges + "), каждый заряд вешает на цель стак [color=" + c + "]" + n.Eff + "[/color] и повышает урон стихией: " + ::Elemental.Charge.stepsText(c) + "."
                    + " (" + ::Elemental.Charge.tierName(tier) + ")"
                    + " На " + C.MaxCharges + " зарядах — [color=" + c + "]Перегрузка[/color] до конца боя: урон стихией [color=" + c + "]×" + C.OverchargeMult
                    + "[/color], каждое попадание держит на цели " + C.MaxCharges + " стака; каждые [color=" + c + "]" + dReq + "[/color] урона → [color=" + c + "]Разрядка: " + n.Ult + "[/color]."
                    + " Промах ничего не добавляет, набранный заряд не теряется. Атака по площади засчитывает только самое сильное попадание.",
                "[color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "充能：[/color]每造成 [color=" + c + "]" + thr + "[/color] 点" + ::Elemental.Charge.elemName(eType)
                    + "伤害 → 获得 +1 充能（上限 " + C.MaxCharges + "），每点充能都会给目标叠加一层[color=" + c + "]" + n.Eff + "[/color]，并提高" + ::Elemental.Charge.elemName(eType) + "伤害：" + ::Elemental.Charge.stepsText(c) + "。"
                    + "（" + ::Elemental.Charge.tierName(tier) + "）"
                    + "达到 " + C.MaxCharges + " 点充能时：[color=" + c + "]过载[/color]，持续到战斗结束，" + ::Elemental.Charge.elemName(eType) + "伤害[color=" + c + "]×" + C.OverchargeMult
                    + "[/color]，每次命中都让目标保持 " + C.MaxCharges + " 层；每再造成 [color=" + c + "]" + dReq + "[/color] 点伤害 → [color=" + c + "]释放：" + n.Ult + "[/color]。"
                    + "未命中不增加充能，已获得的充能不会丢失。范围攻击只计算最强的一次命中。");

            _ret.push({ id = 19, type = "text", icon = "ui/icons/special.png", text = txt });

            local st = ::Elemental.Charge.getState(this, false);
            if (st != null && st.Element == eType && (st.Charges > 0 || st.Pool > 0))
                _ret.push({ id = 20, type = "text", icon = "ui/icons/special.png",
                    text = ::Elemental.L("Now: ", "Сейчас: ", "当前：") + ::Elemental.Charge.stateText(this, st) });
        }
        return true;
    }
});
