// ============================================================
// Elemental Reforged — Config
// ============================================================

::Elemental.Config <- {

    // ── Element Core Mechanics ───────────────────────────────
    Element = {
        // Per-element armor/HP split: qualitative differences.
        // Fire    melts armor, low HP → 80/20
        // Ice     balanced           → 35/65
        // Thunder bypasses armor     → 25/75
        ArmorSplit = {
            Fire    = 0.80,
            Ice     = 0.35,
            Thunder = 0.25
        },
        // armor-damage modifier: how much of "armor portion" actually reduces armor.
        // 0.5 = half of the elemental armor pressure translates to armor loss.
        ArmorLossRate = 0.5,

        // ── Elemental Shield (on named armor) ──────────────
        // Shield has an element TYPE — only absorbs matching element.
        ShieldRechargeRate = 0.1,

        // ── Affinity (on target body) ──────────────────────
        // Random 30-45% reduction of the HP-part of elemental damage.
        AffinityMin = 30,
        AffinityMax = 45,

        // ── Status Effect Accumulation ──────────────────────
        AccumulateThreshold = 95,   // [НЕ ИСПОЛЬЗУЕТСЯ: заменено на Charge]   // порог для нового стака  [PATCHED: 24→95, для 3/4/5 ударов при 80/100/120% ThreshMult]
        SingleTriggerDamage = 48,   // [НЕ ИСПОЛЬЗУЕТСЯ: заменено на Charge]   // один удар сразу даёт стак  [PATCHED: 12→48, пропорционально]

        // Порог для ultimate-эффектов (при >= 3 стаках)
        HighTriggerPool    = 80,   // [НЕ ИСПОЛЬЗУЕТСЯ: заменено на Charge]    // Самовозгорание / Оцепенение  [PATCHED: 40->80, min 3 hits with synergy perk]
        ThunderTriggerPool = 120,   // [НЕ ИСПОЛЬЗУЕТСЯ: заменено на Charge]   // Удар молнии  [PATCHED: 60->120, same ratio]

        // ── УСТАРЕЛО: синергия отвязана от системы эффектов ──
        // Перк синергии теперь даёт ТОЛЬКО урон (+65%, см. actor_on_damage).
        // Эти три множителя больше нигде не читаются — оставлены для
        // совместимости конфига, на геймплей не влияют.
        SynergyThresholdMult = 0.75,   // [не используется]
        SynergyTriggerMult   = 0.75,   // [не используется]

        // Фобия цели также снижает пороги
        FearThresholdMult = 0.75,

        SynergyDamageMult = 1.30,      // [не используется]

        BurningHealReduce = 0.7,

        StatusEffectChance = 75   // [НЕ ИСПОЛЬЗУЕТСЯ: заменено на Charge]
    },

    // ── Weapon Charge (стаки копятся на оружии) ─────────────
    // См. core/weapon_charge.nut. Урон стихией = урон, дошедший до цели
    // (после щита), т.е. колонка total в логе Elemental APPLY.
    Charge = {
        // Порог заряда по классу оружия: подобран так, чтобы Перегрузка
        // наступала примерно к 6-му ходу боя (≈12 атак обычным оружием).
        //   Fast   — основная атака <= FastWeaponMaxAP ОД (3 атаки за ход)
        //   Normal — 4 ОД (2 атаки за ход)
        //   Heavy  — >= HeavyWeaponMinAP ОД (1 атака за ход, двуручное ×1.35 урона стихией)
        Threshold       = { Fast = 30, Normal = 20, Heavy = 14 },
        FastWeaponMaxAP = 3,
        HeavyWeaponMinAP = 5,
        MaxCharges      = 3,    // на максимуме: Перегрузка до конца боя
        // Урон основной стихией по числу зарядов: 0 / 1 / 2 / 3 (Перегрузка).
        // Нужен перк «Владение стихией» (без него заряда нет вообще).
        StepMult        = [1.0, 1.33, 1.66, 2.0],
        OverchargeMult  = 2.0,  // = StepMult[MaxCharges], для текстов
        // Копилка разрядки (набирается при Перегрузке, урон уже ×2; после разрядки — заново)
        Discharge = {
            Fast   = { Fire = 63, Ice = 63, Thunder = 90 },
            Normal = { Fire = 42, Ice = 42, Thunder = 60 },
            Heavy  = { Fire = 30, Ice = 30, Thunder = 42 }
        },
        FearThresholdMult = 0.75 // фобия цели: набор заряда /0.75 (= порог −25%)
    },

    // ── Named Weapon Element Generation (СТАРАЯ система, не используется;
    //    урон стихии v4 — core/elem_named.nut: TierPct / SecondPct) ──
    NamedWeapon = {
        ElementProb       = [50, 40, 40],
        ElementPoolChange = 50,
        DamageRange       = [15, 30],
        TwoHandedMult     = 1.35,
        BonusChance       = 45,
        BonusRange        = [15, 30]
    },

    // ── Named Armor/Helmet Element Shield ────────────────────
    NamedArmor = {
        ShieldChance      = 10,
        ArmorShieldRange  = [40, 80],
        HelmetShieldRange = [20, 40],
        ElementWordChance = 45,
        // Shield now matches a single element — absorb rates are higher
        // to justify the narrower utility.
        ShieldAbsorbMin   = 40,
        ShieldAbsorbMax   = 80
    },

    // ── Enemy Scaling ────────────────────────────────────────
    EnemyScaling = {
        EliteChanceChampion = 30    // % шанс для чемпиона с элем. оружием получить перки
    },

    // ── BP Boss Element (Phase 4C) ──────────────────────────
    BossElement = {
        Chance = 33,      // % шанс что BP-босс получит случайную стихию
        DmgMin = 8,       // мин бонусный элементный урон за атаку
        DmgMax = 18       // макс бонусный элементный урон за атаку
    },

    // ── Самовозгорание (Fire → Deflagration) ─────────────────
    Deflagration = {
        CenterDmg            = 33,   // урон в центр (на цель)
        AdjacentDmg          = 25,   // урон по соседям
        BurnChance           = 30,   // % шанс поджечь соседей
        BonusPerStack        = 7,    // +7 центрального урона за лишний стак
        AdjBonusPerStack     = 5,    // +5 соседнего урона за лишний стак
        BurnChanceBonusPerSt = 8     // +8% шанса поджечь за лишний стак
    },

    // ── Удар молнии (Thunder → Thunderbolt + Chain Lightning) ─
    Thunderbolt = {
        StrikeDmg  = 35,   // урон каждого удара молнии (2 удара)
        StunChance = 50,   // % шанс оглушить
        ChainDmg   = 33    // урон цепной молнии за отскок
    }
};
