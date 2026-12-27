// ============================================================
// Elemental Reforged — Hook: armor/helmet getTooltip
//
// Shows elemental shield bar and trait descriptions on gear.
// ============================================================

local function hookGearTooltip(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local eData = ::Elemental.getArmorElementalData(this);

        // Color the title if it has elemental shield
        local itemFlags = null;
        try {
            if (this.m.Flags != null) itemFlags = this.m.Flags;
            else if ("getFlags" in this) itemFlags = this.getFlags();
        } catch(e) {}

        if (eData.ShieldMax > 0 && eData.Color != null && ret.len() > 0 && ret[0].type == "title")
        {
            local color = eData.Color;
            ret[0].text = "[color=" + color + "]" + ret[0].text + "[/color]";
        }

        if (eData.ShieldMax > 0)
        {
            local currentShield = this.Math.floor(eData.CurrentShield);
            local maxVal = eData.ShieldMax;

            // Read shield type and absorb percentage from flags
            local shieldType = eData.Type;
            local absorbPct  = eData.Absorb;

            local elemLabel = ::Elemental.L("Elemental", "Стихийный", "元素");
            local elemColor = this.Const.UI.Color.PositiveValue;
            if (shieldType != null && shieldType in ::Const.ElementInfo)
            {
                elemColor = ::Const.ElementInfo[shieldType].Color.slice(1);
                local names = {
                    ["Fire"]    = ::Elemental.L("Fire", "Огонь", "火焰"),
                    ["Ice"]     = ::Elemental.L("Ice", "Лёд", "寒冰"),
                    ["Thunder"] = ::Elemental.L("Thunder", "Молния", "闪电")
                };
                elemLabel = names[shieldType];
            }

            ret.push({
                id = 20, type = "text",
                icon = "ui/icons/special.png",
                text = ::Elemental.L(
                    "[color=#" + elemColor + "]" + elemLabel + " Shield[/color]: "
                        + "[color=" + this.Const.UI.Color.PositiveValue + "]"
                        + currentShield + " / " + maxVal + "[/color]",
                    "[color=#" + elemColor + "]Щит " + elemLabel + "[/color]: "
                        + "[color=" + this.Const.UI.Color.PositiveValue + "]"
                        + currentShield + " / " + maxVal + "[/color]",
                    "[color=#" + elemColor + "]" + elemLabel + "护盾[/color]："
                        + "[color=" + this.Const.UI.Color.PositiveValue + "]"
                        + currentShield + " / " + maxVal + "[/color]")
            });

            ret.push({
                id = 21, type = "text",
                icon = "ui/icons/special.png",
                text = ::Elemental.L(
                    "Absorbs [color=" + this.Const.UI.Color.PositiveValue + "]"
                        + absorbPct + "%[/color] of matching elemental damage. Fully recharges at the start of every battle.",
                    "Поглощает [color=" + this.Const.UI.Color.PositiveValue + "]"
                        + absorbPct + "%[/color] урона соответствующей стихии. Полностью восстанавливается в начале каждого боя.",
                    "吸收对应元素伤害的 [color=" + this.Const.UI.Color.PositiveValue + "]"
                        + absorbPct + "%[/color]。每场战斗开始时完全恢复。")
            });

            // Trait descriptions
            if ("Elem_Counter" in eData.Traits)
            {
                ret.push({
                    id = 25, type = "text",
                    icon = "ui/icons/special.png",
                    text = "[color=#D14116]元素反击：[/color]反射55%的直接元素伤害。护盾破碎时，消耗15%的生命值，按1:2的比例重新生成护盾。"
                });
            }
            if ("Elem_Absorb" in eData.Traits)
            {
                ret.push({
                    id = 26, type = "text",
                    icon = "ui/icons/special.png",
                    text = "[color=#B0D3D4]元素吸收：[/color]将60%的元素伤害吸入能量池。每回合把能量池的10点加33%转化为护盾。"
                });
            }
            if ("Elem_Blessing" in eData.Traits)
            {
                ret.push({
                    id = 27, type = "text",
                    icon = "ui/icons/special.png",
                    text = "[color=#C9C901]元素祝福：[/color]护盾所受的元素伤害降低30%。护盾值每有20点，提供+1点元素伤害减免。"
                });
            }
        }

        return ret;
    };
}

::Elemental.HooksMod.hook("scripts/items/armor/armor", hookGearTooltip);
::Elemental.HooksMod.hook("scripts/items/helmets/helmet", hookGearTooltip);
