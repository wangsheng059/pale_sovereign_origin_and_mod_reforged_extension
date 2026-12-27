// ============================================================
// Elemental Reforged — Core: applyElementalEffect
//
// Phase 2: shield absorption, armor split, HP damage, log.
// Phase 3: status effect stacking + ultimate triggers.
// ============================================================

// Proc name constants (used for recursion prevention + log labels)
if (!("ElemProc" in ::Elemental))
{
    ::Elemental.ElemProc <- {
        Deflagration     = ::Elemental.L("Deflagration",     "Самовозгорание", "烈焰爆燃"),
        DeflagSplash     = ::Elemental.L("Blast",            "Взрыв", "爆炸"),
        Thunderbolt      = ::Elemental.L("Lightning Strike", "Удар молнии", "雷击"),
        ThunderSynergy   = ::Elemental.L("Synergy Discharge","Разряд синергии", "协同释放"),
        ChainLightning   = ::Elemental.L("Chain Lightning",  "Цепная молния", "连锁闪电"),
        Convergence      = ::Elemental.L("Convergence",      "Схождение молний", "汇聚")
    };
}

::Elemental.applyElementalEffect <- function( _target, _attacker, _skill, _eType, _eRaw, _hitPart, _canAccumulate, _procName = null, _chainDepth = 0 )
{
    if (!_target.isAlive() || _target.isDying()) return;
    if (!(_eType in ::Const.ElementInfo)) return;
    if (_eRaw <= 0) return;

    local info    = ::Const.ElementInfo[_eType];
    local cfg     = ::Elemental.Config.Element;
    local targetName = ::Const.UI.getColorizedEntityName(_target);

    // ── Phase 1: Разряд (Shock) усиливает входящий элементальный урон ──
    local shockEff = _target.getSkills().getSkillByID("effects.elem_shock");
    if (shockEff != null) _eRaw += shockEff.m.Count;

    // NOTE: Affinity (Elem_*Resist) is NOT applied here. It's applied below
    // to the HP-portion only, after armor-split. This is intentional —
    // armor shields and body affinity cover different damage "layers".

    // ── Phase 2: Elemental Shield Absorption ─────────────────
    // A shield has an element TYPE and only absorbs matching damage.
    local absorbedByShield = 0;
    local shieldSourceName = "元素护盾";
    local itemContainer    = _target.getItems();

    if (itemContainer != null)
    {
        local gearSlots = (_hitPart == 1)
            ? [::Const.ItemSlot.Head, ::Const.ItemSlot.Body]
            : [::Const.ItemSlot.Body, ::Const.ItemSlot.Head];

        foreach (slot in gearSlots)
        {
            local item = itemContainer.getItemAtSlot(slot);
            if (item == null) continue;

            // v4: old (Flags) and new (name-based) shields through one accessor
            local sd = ::Elemental.getArmorElementalData(item);
            if (sd.ShieldMax <= 0) continue;

            // Shield only absorbs matching element
            if (sd.Type != _eType) continue;

            local curS = sd.CurrentShield;
            if (curS <= 0) continue;

            local potentialAbsorb = ::Math.round(_eRaw * sd.Absorb / 100.0);
            if (potentialAbsorb <= 0) continue;

            local absorbed = ::Math.minf(curS, potentialAbsorb);
            ::Elemental.setArmorShieldCurrent(item, curS - absorbed);
            absorbedByShield   += absorbed;
            shieldSourceName    = item.getName() + "的护盾";
        }
        _eRaw -= absorbedByShield;
    }

    // ── Phase 3: Armor / HP Damage Split (per-element) ───────
    local finalHPDmg    = 0;
    local finalArmorDmg = 0;
    local armorLossDisplay  = 0;
    local isHeadHit     = (_hitPart == 1);
    local armorSlot     = isHeadHit ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body;
    local armorItem     = (itemContainer != null) ? itemContainer.getItemAtSlot(armorSlot) : null;
    local currentArmor  = (armorItem != null) ? armorItem.getArmor() : 0;

    // Per-element split ratio. Default 0.5 for unknown elements.
    local armorSplit = (_eType in cfg.ArmorSplit) ? cfg.ArmorSplit[_eType] : 0.5;

    if (currentArmor > 0 && _eRaw > 0)
    {
        local armorPressure = ::Math.round(_eRaw * armorSplit);
        finalArmorDmg       = ::Math.round(armorPressure * cfg.ArmorLossRate);
        finalHPDmg          = ::Math.round(_eRaw * (1.0 - armorSplit));
        if (finalArmorDmg > currentArmor) finalArmorDmg = currentArmor;
        armorLossDisplay    = finalArmorDmg;
    }
    else if (_eRaw > 0)
    {
        // No armor — all damage goes to HP directly.
        finalHPDmg = _eRaw;
    }

    // ── Phase 3b: Affinity reduces HP-portion only ───────────
    // Random roll 30-45% per hit for variety.
    try {
        local props = _target.getCurrentProperties();
        local resistKey = "Elem_" + _eType + "Resist";
        if (resistKey in props && props[resistKey] > 0 && finalHPDmg > 0)
        {
            local rollMin = cfg.AffinityMin;
            local rollMax = cfg.AffinityMax;
            local rolled  = ::Math.rand(rollMin, rollMax);
            local reduction = ::Math.round(finalHPDmg * rolled / 100.0);
            finalHPDmg = ::Math.max(0, finalHPDmg - reduction);
        }
    } catch(e) {}

    // ── Phase 4: Apply Damage ────────────────────────────────
    if (finalArmorDmg > 0 && armorItem != null)
        armorItem.setArmor(::Math.max(0, armorItem.getArmor() - finalArmorDmg));

    // Смертельный урон уважает Лорхранителя / Девять жизней (kill — ниже, Phase 7)
    if (finalHPDmg > 0)
    {
        if ("BP_applyDirectHPDamage" in ::getroottable())
            ::BP_applyDirectHPDamage(_target, finalHPDmg, _attacker, _skill, null, true);
        else
            _target.setHitpoints(::Math.max(0, _target.getHitpoints() - finalHPDmg));
    }

    // ── Phase 5: Combat Log ──────────────────────────────────
    local armorSlotName = isHeadHit
        ? ::Elemental.L("head", "голова", "头部")
        : ::Elemental.L("body", "тело", "身体");
    if (armorItem != null) armorSlotName = armorItem.getName();

    local sourceTag = (_procName != null)
        ? "[color=" + info.Color + "]" + _procName + "[/color] "
        : "";
    local logMsg = "";

    if (absorbedByShield > 0)
        logMsg += targetName + "的[color=#4a1c62]" + shieldSourceName + "[/color]"
            + ::Elemental.L(
                " absorbed [color=#4a1c62]" + absorbedByShield + "[/color] elemental damage",
                " поглотил [color=#4a1c62]" + absorbedByShield + "[/color] элем. урона",
                " 吸收了 [color=#4a1c62]" + absorbedByShield + "[/color] 点元素伤害");

    if (finalArmorDmg > 0)
    {
        if (logMsg != "") logMsg += "\n";
        logMsg += targetName + ": " + armorSlotName
            + ::Elemental.L(
                " absorbed [color=" + info.Color + "]" + finalArmorDmg + "[/color] "
                + info.Name + " damage, losing [color=" + info.Color + "]"
                + armorLossDisplay + "[/color] armor",
                " поглотил [color=" + info.Color + "]" + finalArmorDmg + "[/color] "
                + info.Name + " урона, потеряв [color=" + info.Color + "]"
                + armorLossDisplay + "[/color] брони",
                " 吸收了 [color=" + info.Color + "]" + finalArmorDmg + "[/color] 点"
                + info.Name + "伤害，损失 [color=" + info.Color + "]"
                + armorLossDisplay + "[/color] 点护甲");
    }

    if (finalHPDmg > 0)
    {
        if (logMsg != "") logMsg += "\n";
        logMsg += sourceTag + ::Elemental.L(
            "dealt [color=" + info.Color + "]" + finalHPDmg + "[/color] "
            + info.Name + " damage → " + targetName,
            "нанесено [color=" + info.Color + "]" + finalHPDmg
            + "[/color] " + info.Name + " урона → " + targetName,
            "造成 [color=" + info.Color + "]" + finalHPDmg + "[/color] 点"
            + info.Name + "伤害 → " + targetName);
    }

    if (logMsg != "") ::Tactical.EventLog.logEx(logMsg);

    // ── Phase 6: Weapon Charge ───────────────────────────────
    // Стаки копятся на ОРУЖИИ (см. core/weapon_charge.nut). Считаем до
    // проверки смерти, чтобы добивающий удар тоже заряжал оружие.
    // Цепные/ultimate-эффекты (_procName) оружие не заряжают.
    if (_canAccumulate && _procName == null && _attacker != null && _eRaw > 0)
    {
        try { ::Elemental.Charge.onElementalDamage(_target, _attacker, _eType, _eRaw); }
        catch(e) { ::logError("Elemental Charge: " + e); }
    }

    // Разрядка могла уже убить цель
    if (!_target.isAlive() || _target.isDying()) return;

    // ── Phase 7: Kill Check ──────────────────────────────────
    if (_target.getHitpoints() <= 0)
    {
        _target.kill(_attacker, _skill, ::Const.FatalityType.None);
        return;
    }
    _target.setDirty(true);
};
