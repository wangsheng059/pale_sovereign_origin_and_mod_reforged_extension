// ============================================================
// Elemental Reforged — Hook: actor.onDamageReceived
//
// Phase 2-3: элементный урон с оружия + статус-эффекты.
// Phase 4A:  интеграция ванильных стихий (fire bomb, lightning
//            storm, frostbound, slash_lightning, Ijirok gore).
//            Фобии/сродство влияют на ВСЕ стихии игры.
// Phase 4C:  BP-боссы с элементом (Elem_BossElement flag).
// ============================================================

::Elemental.HooksMod.hook("scripts/entity/tactical/actor", function(q) {

    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
    {
        // ══════════════════════════════════════════════════════
        // Phase 4A: BEFORE __original — ванильные стихии
        // Модифицируем _hitInfo ДО расчёта физического урона,
        // чтобы фобии/сродство влияли на ванильный урон.
        // ══════════════════════════════════════════════════════
        local vanillaElement = ::Elemental.detectVanillaElement(_attacker, _skill, _hitInfo);

        if (vanillaElement != null)
        {
            local dmgBefore = _hitInfo.DamageRegular;
            local mult = 1.0;

            // Фобия цели: +20% урон
            local fearID = "trait.elem_fear_" + vanillaElement.tolower();
            try {
                if (this.getSkills().hasSkill(fearID))
                    mult *= 1.2;
            } catch(e) {}

            // Сродство цели: рандомный -30..45% урон (только если есть перк)
            local resistKey = "Elem_" + vanillaElement + "Resist";
            try {
                local props = this.getCurrentProperties();
                if (resistKey in props && props[resistKey] > 0)
                {
                    local cfgE = ::Elemental.Config.Element;
                    local rolled = ::Math.rand(cfgE.AffinityMin, cfgE.AffinityMax);
                    mult *= (1.0 - rolled * 0.01);
                }
            } catch(e) {}

            if (mult != 1.0)
            {
                _hitInfo.DamageRegular = ::Math.round(_hitInfo.DamageRegular * mult);
                if ("DamageArmor" in _hitInfo && _hitInfo.DamageArmor > 0)
                    _hitInfo.DamageArmor = ::Math.round(_hitInfo.DamageArmor * mult);

                ::logInfo("Elemental VANILLA: " + vanillaElement
                    + " dmg " + dmgBefore + " → " + _hitInfo.DamageRegular
                    + " (mult=" + (mult * 100).tointeger() + "%) on " + this.getName());
            }
        }

        // ══════════════════════════════════════════════════════
        // Step 1: Физический урон (+ модифицированный ванильный)
        // ══════════════════════════════════════════════════════
        local ret = __original(_attacker, _skill, _hitInfo);

        // ══════════════════════════════════════════════════════
        // Step 2: Guard checks
        // ══════════════════════════════════════════════════════
        if (!this.isAlive() || this.isDying())
            return ret;

        if (_attacker == null || ::MSU.isNull(_attacker))
            return ret;

        if (_attacker.getID() == this.getID())
            return ret;

        // ══════════════════════════════════════════════════════
        // Step 3: Collect elemental damage from weapon
        // Пропускаем если это ванильный элементный скилл
        // (урон уже обработан выше, избегаем двойного счёта)
        // ══════════════════════════════════════════════════════
        local finalDamageList = {};
        local bonusMult = 1.0;

        if (_skill != null && vanillaElement == null)
        {
            local weapon = _attacker.getMainhandItem();
            local eData = ::Elemental.getWeaponElementalData(weapon);

            local wFlags = null;
            try {
                if (weapon != null && "m" in weapon && "Flags" in weapon.m && weapon.m.Flags != null)
                    wFlags = weapon.m.Flags;
                else if (weapon != null)
                    wFlags = weapon.getFlags();
            } catch(e) {}

            foreach (k, v in eData.Damages)
            {
                local eDmg = v;
                if ((k in eData.Min) && (k in eData.Max) && eData.Max[k] >= eData.Min[k])
                    eDmg = this.Math.rand(eData.Min[k], eData.Max[k]);

                if (k in finalDamageList)
                    finalDamageList[k] += eDmg;
                else
                    finalDamageList[k] <- eDmg;
            }

            if (eData.Bonus > 0)
                bonusMult += (eData.Bonus * 0.01);
        }

        // ══════════════════════════════════════════════════════
        // Phase 4C: BP-босс с элементом (Elem_BossElement)
        // ══════════════════════════════════════════════════════
        try {
            if (_attacker.getFlags().has("Elem_BossElement"))
            {
                local bossElem = _attacker.getFlags().get("Elem_BossElement");
                local bcfg = ::Elemental.Config.BossElement;
                local bDmg = this.Math.rand(bcfg.DmgMin, bcfg.DmgMax);

                if (bossElem in finalDamageList)
                    finalDamageList[bossElem] += bDmg;
                else
                    finalDamageList[bossElem] <- bDmg;
            }
        } catch(e) {}

        // ══════════════════════════════════════════════════════
        // Step 5: Apply each element type
        // ══════════════════════════════════════════════════════
        local hitPart = _hitInfo.BodyPart;
        local attackerSkills = _attacker.getSkills();

        foreach (eType, eRaw in finalDamageList)
        {
            if (eRaw <= 0) continue;

            // ── Damage multiplier: 15% base + 65% synergy perk + 20% affinity perk = 100% max ──
            // The element's Synergy perk is what unlocks full elemental damage output.
            // Mastery only governs whether status effects work — it gives NO damage.
            local synergyMult = 0.15;
            try { if (attackerSkills.hasSkill("perk.elem_" + eType.tolower() + "_synergy"))
                synergyMult += 0.65; } catch(e) {}
            try { if (attackerSkills.hasSkill("perk.elem_" + eType.tolower() + "_affinity"))
                synergyMult += 0.20; } catch(e) {}

            // ── Фобия цели: +20% урон ──
            local fearMult = 1.0;
            local fearTraitID = "trait.elem_fear_" + eType.tolower();
            try {
                if (this.getSkills().hasSkill(fearTraitID))
                    fearMult = 1.2;
            } catch(e) {}

            // NOTE: Affinity (resist) is NOT applied here — it's applied
            // inside applyElementalEffect, only to the HP-portion of damage.
            // Keeps armor-shield and body-affinity as separate mechanics.

            // ── Заряды оружия: урон основной стихией ×1.33 / ×1.66 / ×2 ──
            local overMult = 1.0;
            try { overMult = ::Elemental.Charge.getDamageMult(_attacker, eType); } catch(e) {}

            local totalRaw = ::Math.round(eRaw * bonusMult * synergyMult * fearMult * overMult);

            ::logInfo("Elemental APPLY: " + eType
                + " raw=" + eRaw
                + " synergy=" + ::Math.round(synergyMult * 100) + "%"
                + " fear=" + ::Math.round(fearMult * 100) + "%"
                + (overMult != 1.0 ? " charge=x" + overMult : "")
                + " total=" + totalRaw
                + " to " + this.getName()
                + " (HP=" + this.getHitpoints() + "/" + this.getHitpointsMax() + ")");

            ::Elemental.applyElementalEffect(
                this, _attacker, _skill,
                eType, totalRaw, hitPart,
                true, null
            );

            if (!this.isAlive() || this.isDying())
                break;
        }

        return ret;
    };
});
