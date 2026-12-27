// ============================================================
// Elemental Reforged — Weapon Charge
//
// Стаки стихии копятся не на цели, а на ОРУЖИИ (заряд).
//  • Весь урон основной стихией (стихия синергии, нужен перк
//    «Владение стихией») идёт в заряд — без шанса, по любой цели.
//    Промах просто ничего не добавляет; набранное не сгорает.
//  • Каждые Threshold урона → +1 заряд (макс. MaxCharges) и
//    +1 стак эффекта стихии на текущую цель.
//  • На MaxCharges зарядах — ПЕРЕГРУЗКА до конца боя: урон этой стихией
//    ×2 (1 заряд ×1.33, 2 — ×1.66), каждое попадание держит на цели MaxCharges стаков эффекта,
//    урон идёт в копилку разрядки (на бойце висит эффект «Перегрузка»).
//  • Копилка полна → Разрядка (ultimate по цели), копилка → 0,
//    перегрузка остаётся и копилка набирается снова.
//  • Атака по площади засчитывает только самое большое попадание.
//  • Заряд живёт только в пределах боя.
// ============================================================

::Elemental.Charge <- {
    States        = {},     // weapon InstanceID -> state
    AttackCounter = 0
};

::Elemental.Charge.reset <- function()
{
    ::Elemental.Charge.States = {};
};

::Elemental.Charge.EffectByElement <- {
    Fire    = { Script = "scripts/skills/effects/effect_elem_burning", ID = "effects.elem_burning" },
    Ice     = { Script = "scripts/skills/effects/effect_elem_frost",   ID = "effects.elem_frost"   },
    Thunder = { Script = "scripts/skills/effects/effect_elem_shock",   ID = "effects.elem_shock"   }
};

// ── Helpers ──────────────────────────────────────────────────

// Короткое имя стихии для лога/тултипа (RU — родительный падеж: «заряд Молнии»)
::Elemental.Charge.elemName <- function( _eType )
{
    if (_eType == "Fire")    return ::Elemental.L("Fire", "Огня", "火焰");
    if (_eType == "Ice")     return ::Elemental.L("Ice", "Льда", "寒冰");
    if (_eType == "Thunder") return ::Elemental.L("Lightning", "Молнии", "闪电");
    return _eType;
};

::Elemental.Charge.getState <- function( _weapon, _create = true )
{
    if (_weapon == null) return null;
    local id = null;
    try { id = _weapon.getInstanceID(); } catch(e) { return null; }
    local states = ::Elemental.Charge.States;
    if (id in states) return states[id];
    if (!_create) return null;
    local st = {
        Element       = null,
        Charges       = 0,
        Pool          = 0,
        Discharge     = 0,
        Token         = null,   // id текущей атаки (для AoE)
        AttackCounted = 0,      // сколько уже засчитано за эту атаку
        HitThisTurn   = false,
        HadTurn       = false,
        AttackIsWeapon = false, // текущая атака — оружейная
        AttackHits    = 0,
        AttackMisses  = 0
    };
    states[id] <- st;
    return st;
};

// Стихия, которую заряжает этот персонаж: стихия синергии при перке «Владение стихией».
::Elemental.Charge.getChargeElement <- function( _actor )
{
    if (_actor == null) return null;
    try {
        local s = _actor.getSkills();
        if (!s.hasSkill("perk.elem_mastery")) return null;
        if (s.hasSkill("perk.elem_fire_synergy"))    return "Fire";
        if (s.hasSkill("perk.elem_ice_synergy"))     return "Ice";
        if (s.hasSkill("perk.elem_thunder_synergy")) return "Thunder";
    } catch(e) {}
    return null;
};

// Класс оружия по стоимости основной атаки:
//   Fast (<= FastWeaponMaxAP ОД), Normal, Heavy (>= HeavyWeaponMinAP ОД).
// Если навыки оружия ещё не созданы (магазин/склад) — по типу:
// кинжал → Fast, двуручное → Heavy, иначе Normal.
::Elemental.Charge.getWeaponTier <- function( _weapon )
{
    if (_weapon == null) return "Normal";
    local cfg = ::Elemental.Config.Charge;
    try {
        if ("SkillPtrs" in _weapon.m && _weapon.m.SkillPtrs.len() > 0)
        {
            foreach (sk in _weapon.m.SkillPtrs)
            {
                if (sk == null || sk.isGarbage()) continue;
                if (!sk.isAttack() || sk.isIgnoredAsAOO()) continue;
                local ap = sk.m.ActionPointCost;   // базовая стоимость атаки оружия
                if (ap <= cfg.FastWeaponMaxAP)  return "Fast";
                if (ap >= cfg.HeavyWeaponMinAP) return "Heavy";
                return "Normal";
            }
        }
    } catch(e) {}
    try { if (_weapon.isWeaponType(::Const.Items.WeaponType.Dagger)) return "Fast"; } catch(e) {}
    try { if (_weapon.isItemType(::Const.Items.ItemType.TwoHanded)) return "Heavy"; } catch(e) {}
    return "Normal";
};

::Elemental.Charge.isFastWeapon <- function( _weapon )
{
    return ::Elemental.Charge.getWeaponTier(_weapon) == "Fast";
};

::Elemental.Charge.tierName <- function( _tier )
{
    if (_tier == "Fast")  return ::Elemental.L("fast weapon", "быстрое оружие", "快速武器");
    if (_tier == "Heavy") return ::Elemental.L("heavy weapon", "тяжёлое оружие", "重型武器");
    return ::Elemental.L("regular weapon", "обычное оружие", "普通武器");
};

::Elemental.Charge.getThreshold <- function( _weapon )
{
    local cfg  = ::Elemental.Config.Charge;
    local baseThr = cfg.Threshold[::Elemental.Charge.getWeaponTier(_weapon)];
    local mult = 100;
    try {
        local wData = ::Elemental.getWeaponElementalData(_weapon);
        if (wData.ThresholdMult != null) mult = wData.ThresholdMult;
    } catch(e) {}
    return ::Math.max(1, ::Math.round(baseThr * mult / 100.0));
};

::Elemental.Charge.getDischargeReq <- function( _weapon, _eType )
{
    local tbl = ::Elemental.Config.Charge.Discharge[::Elemental.Charge.getWeaponTier(_weapon)];
    return (_eType in tbl) ? tbl[_eType] : 42;
};

// «20 (быстрое 30, тяжёлое 14)» — пороги для текстов
::Elemental.Charge.thresholdsText <- function( _c )
{
    local T = ::Elemental.Config.Charge.Threshold;
    return "[color=" + _c + "]" + T.Normal + "[/color] " + ::Elemental.L("(fast ", "(быстрое ", "（快速") + "[color=" + _c + "]" + T.Fast
        + "[/color], " + ::Elemental.L("heavy ", "тяжёлое ", "重型") + "[color=" + _c + "]" + T.Heavy + "[/color])";
};

::Elemental.Charge.dischargeText <- function( _c, _eType )
{
    local D = ::Elemental.Config.Charge.Discharge;
    return "[color=" + _c + "]" + D.Normal[_eType] + "[/color] " + ::Elemental.L("(fast ", "(быстрое ", "（快速") + "[color=" + _c + "]" + D.Fast[_eType]
        + "[/color], " + ::Elemental.L("heavy ", "тяжёлое ", "重型") + "[color=" + _c + "]" + D.Heavy[_eType] + "[/color])";
};

::Elemental.Charge.isOvercharged <- function( _attacker, _eType )
{
    if (_attacker == null) return false;
    local weapon = null;
    try { weapon = _attacker.getMainhandItem(); } catch(e) {}
    local st = ::Elemental.Charge.getState(weapon, false);
    if (st == null) return false;
    return st.Element == _eType && st.Charges >= ::Elemental.Config.Charge.MaxCharges;
};

// Множитель урона основной стихией от зарядов: ×1 / ×1.33 / ×1.66 / ×2.
// Только для стихии заряда (перки «Владение стихией» + синергия).
::Elemental.Charge.getStepMultByCharges <- function( _charges )
{
    local M = ::Elemental.Config.Charge.StepMult;
    local i = ::Math.max(0, ::Math.min(_charges, M.len() - 1));
    return M[i];
};

::Elemental.Charge.getDamageMult <- function( _attacker, _eType )
{
    if (_attacker == null) return 1.0;
    if (::Elemental.Charge.getChargeElement(_attacker) != _eType) return 1.0;
    local weapon = null;
    try { weapon = _attacker.getMainhandItem(); } catch(e) {}
    local st = ::Elemental.Charge.getState(weapon, false);
    if (st == null || st.Element != _eType) return 1.0;
    return ::Elemental.Charge.getStepMultByCharges(st.Charges);
};

// «×1.33 / ×1.66 / ×2» для текстов
::Elemental.Charge.stepsText <- function( _c )
{
    local M = ::Elemental.Config.Charge.StepMult;
    local out = "";
    for (local i = 1; i < M.len(); i++)
        out += (i > 1 ? " / " : "") + "[color=" + _c + "]×" + M[i] + "[/color]";
    return out;
};

::Elemental.Charge.canLog <- function( _attacker, _target )
{
    try {
        if (_attacker != null && _attacker.isPlayerControlled()) return true;
        if (_target != null && _target.isPlacedOnMap() && _target.getTile().IsVisibleForPlayer) return true;
    } catch(e) {}
    return false;
};

::Elemental.Charge.stateText <- function( _weapon, _st )
{
    local eType = _st.Element;
    local info  = ::Const.ElementInfo[eType];
    local c     = info.Color;
    local maxC  = ::Elemental.Config.Charge.MaxCharges;
    if (_st.Charges >= maxC)
        return ::Elemental.L(
            "[color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "[/color] charge [color=" + c + "]" + _st.Charges + "/" + maxC
                + "[/color], Overload ×" + ::Elemental.Config.Charge.OverchargeMult + ", discharge [color=" + c + "]" + _st.Discharge + "/" + ::Elemental.Charge.getDischargeReq(_weapon, eType) + "[/color]",
            "заряд [color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "[/color] [color=" + c + "]" + _st.Charges + "/" + maxC
                + "[/color], перегрузка ×" + ::Elemental.Config.Charge.OverchargeMult + ", разрядка [color=" + c + "]" + _st.Discharge + "/" + ::Elemental.Charge.getDischargeReq(_weapon, eType) + "[/color]",
            "[color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "[/color]充能 [color=" + c + "]" + _st.Charges + "/" + maxC
                + "[/color]，过载×" + ::Elemental.Config.Charge.OverchargeMult + "，释放 [color=" + c + "]" + _st.Discharge + "/" + ::Elemental.Charge.getDischargeReq(_weapon, eType) + "[/color]");
    return ::Elemental.L(
        "[color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "[/color] charge [color=" + c + "]" + _st.Charges + "/" + maxC
            + "[/color] ([color=" + c + "]" + _st.Pool + "/" + ::Elemental.Charge.getThreshold(_weapon) + "[/color])"
            + (_st.Charges > 0 ? ", damage ×" + ::Elemental.Charge.getStepMultByCharges(_st.Charges) : ""),
        "заряд [color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "[/color] [color=" + c + "]" + _st.Charges + "/" + maxC
            + "[/color] ([color=" + c + "]" + _st.Pool + "/" + ::Elemental.Charge.getThreshold(_weapon) + "[/color])"
            + (_st.Charges > 0 ? ", урон ×" + ::Elemental.Charge.getStepMultByCharges(_st.Charges) : ""),
        "[color=" + c + "]" + ::Elemental.Charge.elemName(eType) + "[/color]充能 [color=" + c + "]" + _st.Charges + "/" + maxC
            + "[/color]（[color=" + c + "]" + _st.Pool + "/" + ::Elemental.Charge.getThreshold(_weapon) + "[/color]）"
            + (_st.Charges > 0 ? "，伤害×" + ::Elemental.Charge.getStepMultByCharges(_st.Charges) : ""));
};

// ── Начало атаки (из skill.use): новый токен для AoE-учёта ───

::Elemental.Charge.beginAttack <- function( _actor, _isWeaponSkill = false )
{
    if (_actor == null) return;
    local weapon = null;
    try { weapon = _actor.getMainhandItem(); } catch(e) {}
    if (weapon == null) return;
    local st = ::Elemental.Charge.getState(weapon, false);
    if (st == null)
    {
        // создаём состояние только для оружия со стихией у заряжающего персонажа
        if (::Elemental.Charge.getChargeElement(_actor) == null) return;
        st = ::Elemental.Charge.getState(weapon, true);
    }
    ::Elemental.Charge.AttackCounter++;
    st.Token          = ::Elemental.Charge.AttackCounter;
    st.AttackCounted  = 0;
    st.AttackIsWeapon = _isWeaponSkill;
    st.AttackHits     = 0;
    st.AttackMisses   = 0;
};

// ── Эффект «Перегрузка» на бойце (видимый) ───────────────────

::Elemental.Charge.applyOverloadEffect <- function( _actor, _eType )
{
    if (_actor == null || !_actor.isAlive()) return;
    local skills = _actor.getSkills();
    local eff = skills.getSkillByID("effects.elem_overload");
    if (eff == null)
    {
        eff = ::new("scripts/skills/effects/effect_elem_overload");
        eff.setElement(_eType);
        skills.add(eff);
    }
    else eff.setElement(_eType);
};

// ── Довести эффект на цели минимум до _count стаков (Перегрузка) ──
::Elemental.Charge.ensureTargetStacks <- function( _target, _eType, _count )
{
    if (!(_eType in ::Elemental.Charge.EffectByElement)) return;
    if (!_target.isAlive() || _target.isDying()) return;
    local ec  = ::Elemental.Charge.EffectByElement[_eType];
    local eff = _target.getSkills().getSkillByID(ec.ID);
    if (eff == null)
    {
        _target.getSkills().add(::new(ec.Script));
        eff = _target.getSkills().getSkillByID(ec.ID);
        if (eff == null) return;
    }
    while (eff.m.Count < _count) eff.addStack();
    eff.refresh();
};

// ── Стак эффекта на цель ─────────────────────────────────────

::Elemental.Charge.addTargetStack <- function( _target, _eType )
{
    if (!(_eType in ::Elemental.Charge.EffectByElement)) return;
    if (!_target.isAlive() || _target.isDying()) return;
    local ec  = ::Elemental.Charge.EffectByElement[_eType];
    local eff = _target.getSkills().getSkillByID(ec.ID);
    if (eff == null) _target.getSkills().add(::new(ec.Script));
    else eff.addStack();
};

// ── Разрядка ─────────────────────────────────────────────────

::Elemental.Charge.discharge <- function( _target, _attacker, _weapon, _st )
{
    local eType = _st.Element;
    _st.Discharge = 0;      // перегрузка остаётся до конца боя, копилка набирается заново

    // Бонус ultimate: стаки эффекта на цели сверх 2 (как раньше)
    local consumed = 1;
    if (eType in ::Elemental.Charge.EffectByElement)
    {
        local eff = _target.getSkills().getSkillByID(::Elemental.Charge.EffectByElement[eType].ID);
        if (eff != null && eff.m.Count >= 3)
        {
            consumed = eff.m.Count - 2;
            eff.m.Count = 2;
        }
    }

    local info = ::Const.ElementInfo[eType];
    if (::Elemental.Charge.canLog(_attacker, _target))
        ::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(_attacker) + ": " + _weapon.getName()
            + ::Elemental.L(" [color=" + info.Color + "]discharges![/color] The Overload continues.",
                            " [color=" + info.Color + "]разряжается![/color] Перегрузка продолжается.",
                            " [color=" + info.Color + "]释放！[/color]过载状态持续。"));

    if (!_target.isAlive() || _target.isDying() || !_target.isPlacedOnMap()) return;

    if (eType == "Fire")
    {
        _target.elem_onDeflagration(_attacker, consumed);
    }
    else if (eType == "Thunder")
    {
        _target.elem_onThunderbolt(_attacker, consumed);
    }
    else if (eType == "Ice")
    {
        local skills    = _target.getSkills();
        local debuffVal = (consumed - 1) * 15;
        local chilled   = skills.getSkillByID("effects.elem_chilled");
        if (chilled == null)
        {
            chilled = ::new("scripts/skills/effects/effect_elem_chilled");
            if (debuffVal > 0) chilled.setDebuff(debuffVal);
            skills.add(chilled);
        }
        else
        {
            if (debuffVal > 0) chilled.setDebuff(debuffVal);
            chilled.addStack();
        }
        ::Tactical.EventLog.logEx(::Elemental.L(
            "[color=#B0D3D4]Freeze![/color] " + ::Const.UI.getColorizedEntityName(_target) + " is locked in icy horror!",
            "[color=#B0D3D4]Оцепенение![/color] " + ::Const.UI.getColorizedEntityName(_target) + " скован ледяным ужасом!",
            "[color=#B0D3D4]冻结！[/color]" + ::Const.UI.getColorizedEntityName(_target) + "被冰冷的恐惧定在原地！"));
    }
};

// ── Основная точка: урон стихией нанесён ─────────────────────
// _dmg — урон стихией, дошедший до цели (после щита).
// Вызывается из applyElementalEffect ДО проверки смерти цели,
// чтобы добивающий удар тоже заряжал оружие.

::Elemental.Charge.onElementalDamage <- function( _target, _attacker, _eType, _dmg )
{
    if (_attacker == null || _dmg <= 0) return;
    if (::Elemental.Charge.getChargeElement(_attacker) != _eType) return;

    local weapon = null;
    try { weapon = _attacker.getMainhandItem(); } catch(e) {}
    if (weapon == null) return;

    local cfg = ::Elemental.Config.Charge;
    local st  = ::Elemental.Charge.getState(weapon, true);
    if (st.Element != _eType)
    {
        st.Element = _eType; st.Charges = 0; st.Pool = 0; st.Discharge = 0;
    }
    st.HitThisTurn = true;

    local targetAlive = _target.isAlive() && !_target.isDying() && _target.getHitpoints() > 0;

    // Обновить таймер эффекта на цели при любом попадании
    if (targetAlive && (_eType in ::Elemental.Charge.EffectByElement))
    {
        local eff = _target.getSkills().getSkillByID(::Elemental.Charge.EffectByElement[_eType].ID);
        if (eff != null) eff.refresh();
    }

    // Набор заряда считается без ступенчатого бонуса (иначе 2-й и 3-й
    // заряды приходили бы быстрее и Перегрузка — раньше ~12 атак).
    // В Перегрузке урон ×2 идёт в копилку разрядки как раньше.
    local dmg = _dmg;
    if (st.Charges > 0 && st.Charges < cfg.MaxCharges)
        dmg = ::Math.round(dmg / ::Elemental.Charge.getStepMultByCharges(st.Charges));

    // Фобия цели: +33% к набору заряда (порог фактически −25%)
    try {
        if (_target.getSkills().hasSkill("trait.elem_fear_" + _eType.tolower()))
            dmg = ::Math.round(dmg / cfg.FearThresholdMult);
    } catch(e) {}

    // AoE: в пределах одной атаки засчитывается только самое большое попадание
    local gain = dmg;
    if (st.Token != null)
    {
        if (dmg <= st.AttackCounted) gain = 0;
        else { gain = dmg - st.AttackCounted; st.AttackCounted = dmg; }
    }

    local doLog  = ::Elemental.Charge.canLog(_attacker, _target);
    local prefix = ::Const.UI.getColorizedEntityName(_attacker) + ": " + weapon.getName() + " — ";

    // Разрядка уже готова (копилка заполнена прошлым, добивающим ударом)
    local dReq = ::Elemental.Charge.getDischargeReq(weapon, _eType);
    if (st.Charges >= cfg.MaxCharges && st.Discharge >= dReq)
    {
        if (targetAlive) ::Elemental.Charge.discharge(_target, _attacker, weapon, st);
        return;
    }

    if (gain <= 0) return;

    if (st.Charges < cfg.MaxCharges)
    {
        local thr = ::Elemental.Charge.getThreshold(weapon);
        st.Pool += gain;
        local gained = 0;
        while (st.Pool >= thr && st.Charges < cfg.MaxCharges)
        {
            st.Pool -= thr;
            st.Charges++;
            gained++;
        }
        if (st.Charges >= cfg.MaxCharges && st.Pool > 0)
        {
            st.Discharge += st.Pool;    // излишек — сразу в копилку разрядки
            st.Pool = 0;
        }

        local eInfo = ::Const.ElementInfo[_eType];
        if (gained > 0 && st.Charges >= cfg.MaxCharges)
            ::Elemental.Charge.applyOverloadEffect(_attacker, _eType);
        if (gained > 0 && targetAlive)
        {
            for (local i = 0; i < gained; i++) ::Elemental.Charge.addTargetStack(_target, _eType);
        }

        if (doLog)
        {
            local msg = prefix + "+" + gain + " " + ::Elemental.Charge.stateText(weapon, st);
            if (gained > 0)
            {
                local eff = ::Elemental.Charge.EffectByElement[_eType];
                msg += ::Elemental.L(
                    "\n[color=" + eInfo.Color + "]+" + gained + " charge![/color]" + (targetAlive ? " " + ::Const.UI.getColorizedEntityName(_target) + " gets a stack." : ""),
                    "\n[color=" + eInfo.Color + "]+" + gained + " заряд![/color]" + (targetAlive ? " " + ::Const.UI.getColorizedEntityName(_target) + " получает стак эффекта." : ""),
                    "\n[color=" + eInfo.Color + "]+" + gained + " 点充能！[/color]" + (targetAlive ? " " + ::Const.UI.getColorizedEntityName(_target) + "获得一层效果。" : ""));
                if (st.Charges < cfg.MaxCharges)
                    msg += ::Elemental.L(
                        " " + ::Elemental.Charge.elemName(_eType) + " damage now ×" + ::Elemental.Charge.getStepMultByCharges(st.Charges) + ".",
                        " Урон стихией теперь ×" + ::Elemental.Charge.getStepMultByCharges(st.Charges) + ".",
                        " " + ::Elemental.Charge.elemName(_eType) + "伤害现为×" + ::Elemental.Charge.getStepMultByCharges(st.Charges) + "。");
            }
            if (st.Charges >= cfg.MaxCharges && gained > 0)
                msg += ::Elemental.L(
                    "\n[color=" + eInfo.Color + "]Overload![/color] " + ::Elemental.Charge.elemName(_eType) + " damage ×" + cfg.OverchargeMult + " until the end of the battle.",
                    "\n[color=" + eInfo.Color + "]Перегрузка![/color] Урон стихией ×" + cfg.OverchargeMult + " до конца боя.",
                    "\n[color=" + eInfo.Color + "]过载！[/color]" + ::Elemental.Charge.elemName(_eType) + "伤害×" + cfg.OverchargeMult + "，持续到战斗结束。");
            ::Tactical.EventLog.logEx(msg);
        }
    }
    else
    {
        // Перегрузка: оружие заряжено, каждое попадание держит на цели
        // полные MaxCharges стаков эффекта (стаки «не сгорают»).
        if (targetAlive) ::Elemental.Charge.ensureTargetStacks(_target, _eType, cfg.MaxCharges);
        st.Discharge += gain;
        if (doLog)
            ::Tactical.EventLog.logEx(prefix + "+" + gain + " " + ::Elemental.Charge.stateText(weapon, st));
    }

    if (st.Charges >= cfg.MaxCharges && st.Discharge >= dReq)
    {
        if (targetAlive) ::Elemental.Charge.discharge(_target, _attacker, weapon, st);
        else if (doLog)
            ::Tactical.EventLog.logEx(prefix + ::Elemental.L("ready to discharge on the next hit.",
                                                             "готово к разрядке следующим ударом.",
                                                             "下一次命中时即可释放。"));
    }
};

// ── Текст для тултипов эффектов: откуда берутся стаки и что делает разрядка ──
::Elemental.Charge.effectSourceText <- function( _eType )
{
    local C    = ::Elemental.Config.Charge;
    local c    = ::Const.ElementInfo[_eType].Color;
    local nm   = ::Elemental.Charge.elemName(_eType);
    local ult  = "";
    local ultD = "";
    local team = "";
    if (_eType == "Fire")
    {
        local d = ::Elemental.Config.Deflagration;
        ult  = ::Elemental.L("Deflagration", "Самовозгорание", "烈焰爆燃");
        ultD = ::Elemental.L(
            "blast of [color=" + c + "]" + d.CenterDmg + "[/color] damage at center, [color=" + c + "]" + d.AdjacentDmg
                + "[/color] to neighbours, " + d.BurnChance + "% chance to ignite them",
            "взрыв [color=" + c + "]" + d.CenterDmg + "[/color] урона в центре, [color=" + c + "]" + d.AdjacentDmg
                + "[/color] соседям, " + d.BurnChance + "% шанс поджечь их",
            "爆炸中心造成 [color=" + c + "]" + d.CenterDmg + "[/color] 点伤害，相邻目标 [color=" + c + "]" + d.AdjacentDmg
                + "[/color] 点，并有 " + d.BurnChance + "% 的几率将其点燃");
        team = ::Elemental.L(
            "Each Burning stack above 3 at that moment: +" + d.BonusPerStack + " center / +" + d.AdjBonusPerStack + " neighbour damage, +" + d.BurnChanceBonusPerSt + "% ignite chance.",
            "Каждый стак Горения сверх 3 в этот момент: +" + d.BonusPerStack + " урона в центр / +" + d.AdjBonusPerStack + " соседям, +" + d.BurnChanceBonusPerSt + "% к шансу поджога.",
            "此刻每多出3层以上的燃烧：中心伤害+" + d.BonusPerStack + " / 相邻伤害+" + d.AdjBonusPerStack + "，点燃几率+" + d.BurnChanceBonusPerSt + "%。");
    }
    else if (_eType == "Ice")
    {
        ult  = ::Elemental.L("Freeze", "Оцепенение", "冻结");
        ultD = ::Elemental.L("every action costs the target +15 fatigue and +1 AP more",
                             "каждое действие цели стоит на 15 усталости и на 1 ОД больше",
                             "目标的每个行动额外消耗 15 疲劳和 1 行动点");
        team = ::Elemental.L(
            "Each Frost stack above 3 at that moment adds Ice Terror: −15% melee/ranged skill and defense.",
            "Каждый стак Инея сверх 3 в этот момент добавляет Ледяной Ужас: −15% к ближнему бою, стрельбе и защитам.",
            "此刻每多出3层以上的寒霜，会附加寒冰恐惧：近战/远程技能与防御−15%。");
    }
    else
    {
        local t = ::Elemental.Config.Thunderbolt;
        ult  = ::Elemental.L("Lightning Strike", "Удар молнии", "雷击");
        ultD = ::Elemental.L(
            "2 strikes of [color=" + c + "]" + t.StrikeDmg + "[/color] damage, the second can stun (" + t.StunChance + "%)",
            "2 удара по [color=" + c + "]" + t.StrikeDmg + "[/color] урона, второй может оглушить (" + t.StunChance + "%)",
            "2 次 [color=" + c + "]" + t.StrikeDmg + "[/color] 点伤害的打击，第二次可能造成击晕（" + t.StunChance + "%）");
        team = ::Elemental.L(
            "Chain Lightning: with 4+ Shock stacks at that moment, lightning jumps to the target's allies ([color=" + c + "]" + t.ChainDmg + "[/color] damage, one jump per stack above 3).",
            "Цепная молния: если в этот момент на цели 4+ стака Разряда, молния перескакивает на её союзников ([color=" + c + "]" + t.ChainDmg + "[/color] урона, по отскоку за каждый стак сверх 3).",
            "连锁闪电：此刻若目标身上有4层以上电击，闪电会跳向目标的友军（[color=" + c + "]" + t.ChainDmg + "[/color] 点伤害，超过3层的每层跳跃一次）。");
    }

    return ::Elemental.L(
        "\n\n[color=" + c + "]Stacks come from a charged weapon.[/color] A " + nm + " weapon (Elemental Mastery + " + nm
            + " Synergy) gains a charge for every " + ::Elemental.Charge.thresholdsText(c) + " " + nm + " damage; each charge puts a stack on the target hit and raises " + nm + " damage: " + ::Elemental.Charge.stepsText(c) + ".\n"
            + "At " + C.MaxCharges + " charges: [color=" + c + "]Overload[/color] until the end of the battle (" + nm + " damage ×" + C.OverchargeMult
            + ", every hit keeps " + C.MaxCharges + " stacks on the target). Every " + ::Elemental.Charge.dischargeText(c, _eType)
            + " more → [color=" + c + "]" + ult + "[/color]: " + ultD + ".\n"
            + "[color=" + c + "]Team play:[/color] one weapon gives a target at most 3 stacks, more come only from other brothers with this element. " + team,
        "\n\n[color=" + c + "]Стаки вешает заряженное оружие.[/color] Оружие " + nm + " (перки «Владение стихией» и синергия "
            + nm + ") получает заряд за каждые " + ::Elemental.Charge.thresholdsText(c) + " урона стихией; каждый заряд вешает стак на цель удара и повышает урон стихией: " + ::Elemental.Charge.stepsText(c) + ".\n"
            + "На " + C.MaxCharges + " зарядах — [color=" + c + "]Перегрузка[/color] до конца боя (урон стихией ×" + C.OverchargeMult
            + ", каждое попадание держит на цели " + C.MaxCharges + " стака). Каждые " + ::Elemental.Charge.dischargeText(c, _eType)
            + " урона → [color=" + c + "]" + ult + "[/color]: " + ultD + ".\n"
            + "[color=" + c + "]Командная игра:[/color] одно оружие вешает на цель максимум 3 стака, больше — только вместе с другими бойцами этой стихии. " + team,
        "\n\n[color=" + c + "]层数来自已充能的武器。[/color]" + nm + "武器（元素精通 + " + nm
            + "协同）每造成 " + ::Elemental.Charge.thresholdsText(c) + " 点" + nm + "伤害获得1点充能；每点充能都会给被击中的目标叠加一层效果，并提高" + nm + "伤害：" + ::Elemental.Charge.stepsText(c) + "。\n"
            + "达到 " + C.MaxCharges + " 点充能时：[color=" + c + "]过载[/color]，持续到战斗结束（" + nm + "伤害×" + C.OverchargeMult
            + "，每次命中都会让目标保持 " + C.MaxCharges + " 层）。每再造成 " + ::Elemental.Charge.dischargeText(c, _eType)
            + " 点伤害 → [color=" + c + "]" + ult + "[/color]：" + ultD + "。\n"
            + "[color=" + c + "]团队配合：[/color]单把武器最多给目标叠3层，更多层数只能由其他拥有同种元素的兄弟叠加。" + team);
};

// ── Правила заряда одним текстом (тултип перка «Владение стихией») ──
::Elemental.Charge.rulesText <- function()
{
    local C = ::Elemental.Config.Charge;
    local d = ::Elemental.Config.Deflagration;
    local t = ::Elemental.Config.Thunderbolt;
    return ::Elemental.L(
        "Every hit with your Synergy element adds the elemental damage it dealt to the weapon's charge (no chance roll, any target). A miss simply adds nothing; gained charge is never lost during the battle. "
            + "Every " + ::Elemental.Charge.thresholdsText("#C9C901") + " damage gives +1 charge (max " + C.MaxCharges + ") and puts a stack of the element's effect on the target. "
            + "Charges raise the damage of your Synergy element: " + ::Elemental.Charge.stepsText("#C9C901") + " at 1 / 2 / 3 charges (Synergy alone only removes the cut to base elemental damage). "
            + "Fast weapon: main attack ≤ " + C.FastWeaponMaxAP + " AP; heavy: ≥ " + C.HeavyWeaponMinAP + " AP.\n"
            + "At " + C.MaxCharges + " charges the weapon enters [color=#C9C901]Overload[/color] until the end of the battle: it charges no further, elemental damage ×" + C.OverchargeMult
            + ", every hit keeps " + C.MaxCharges + " stacks of the effect on the target, and the damage fills the discharge pool. Each time it is full the weapon discharges (Deflagration / Freeze / Lightning Strike) and the pool starts over.\n"
            + "A killing blow charges the weapon only if the element itself finished the target. If the target died from the physical damage before the elemental damage was dealt, the weapon gains no charge from that hit.\n"
            + "Area attacks count only the strongest hit. Charge resets every battle.\n\n"
            + "[color=#C9C901]Team play.[/color] One weapon gives a target at most 3 stacks. With 4+ stacks on the target (other brothers with the same element) a discharge gets stronger: "
            + "Chain Lightning jumps to the target's allies (" + t.ChainDmg + " damage, one jump per stack above 3), Deflagration deals +" + d.BonusPerStack + "/+" + d.AdjBonusPerStack
            + " damage per extra stack, Freeze adds Ice Terror (−15% skills and defenses per extra stack).",
        "Каждое попадание стихией синергии добавляет нанесённый урон стихией в заряд оружия (без шанса, по любой цели). Промах просто ничего не добавляет; набранный заряд в бою не теряется. "
            + "Каждые " + ::Elemental.Charge.thresholdsText("#C9C901") + " урона дают +1 заряд (макс. " + C.MaxCharges + ") и вешают на цель стак эффекта стихии. "
            + "Заряды повышают урон стихией синергии: " + ::Elemental.Charge.stepsText("#C9C901") + " при 1 / 2 / 3 зарядах (сама синергия только уменьшает порезку базового урона стихией). "
            + "Быстрое оружие — основная атака ≤ " + C.FastWeaponMaxAP + " ОД, тяжёлое — ≥ " + C.HeavyWeaponMinAP + " ОД.\n"
            + "На " + C.MaxCharges + " зарядах оружие входит в [color=#C9C901]Перегрузку[/color] до конца боя: дальше не заряжается, урон стихией ×" + C.OverchargeMult
            + ", каждое попадание держит на цели " + C.MaxCharges + " стака эффекта, урон идёт в копилку разрядки. Каждый раз, когда она полна, — Разрядка (Самовозгорание / Оцепенение / Удар молнии), и копилка набирается заново.\n"
            + "Добивающий удар заряжает оружие, только если цель добила сама стихия. Если цель погибла от физического урона до нанесения стихийного, оружие в этот удар не заряжается.\n"
            + "Атака по площади засчитывает только самое сильное попадание. Заряд сбрасывается в каждом бою.\n\n"
            + "[color=#C9C901]Командная игра.[/color] Одно оружие вешает на цель максимум 3 стака. Если на цели 4+ стака (вместе с другими бойцами той же стихии), разрядка сильнее: "
            + "Цепная молния перескакивает на союзников цели (" + t.ChainDmg + " урона, по отскоку за каждый стак сверх 3), Самовозгорание наносит +" + d.BonusPerStack + "/+" + d.AdjBonusPerStack
            + " урона за каждый лишний стак, Оцепенение добавляет Ледяной Ужас (−15% к навыкам и защитам за каждый лишний стак).",
        "每次用协同元素命中，都会把造成的元素伤害计入武器的充能（无需判定几率，对任何目标都有效）。未命中只是不增加；已获得的充能在战斗中不会丢失。"
            + "每造成 " + ::Elemental.Charge.thresholdsText("#C9C901") + " 点伤害获得 +1 充能（上限 " + C.MaxCharges + "），并给目标叠加一层该元素的效果。"
            + "充能会提高协同元素的伤害：1 / 2 / 3 点充能时分别为 " + ::Elemental.Charge.stepsText("#C9C901") + "（仅有协同时只会消除对基础元素伤害的削减）。"
            + "快速武器：主要攻击 ≤ " + C.FastWeaponMaxAP + " 行动点；重型武器：≥ " + C.HeavyWeaponMinAP + " 行动点。\n"
            + "达到 " + C.MaxCharges + " 点充能时，武器进入[color=#C9C901]过载[/color]，持续到战斗结束：不再继续充能，元素伤害×" + C.OverchargeMult
            + "，每次命中都会让目标保持 " + C.MaxCharges + " 层效果，且伤害会填充释放槽。每次填满，武器就会释放（烈焰爆燃 / 冻结 / 雷击），然后重新累积。\n"
            + "只有当元素伤害本身击杀了目标时，致命一击才会为武器充能。若目标在元素伤害结算之前就死于物理伤害，则该次命中不会充能。\n"
            + "范围攻击只计算最强的一次命中。充能在每场战斗开始时重置。\n\n"
            + "[color=#C9C901]团队配合。[/color]单把武器最多给目标叠3层。当目标身上有4层以上（来自拥有相同元素的其他兄弟）时，释放会变强："
            + "连锁闪电会跳向目标的友军（" + t.ChainDmg + " 点伤害，超过3层的每层跳跃一次），烈焰爆燃每多一层额外造成 +" + d.BonusPerStack + "/+" + d.AdjBonusPerStack
            + " 点伤害，冻结每多一层附加寒冰恐惧（技能与防御−15%）。");
};

// ── Удар пришёлся в коня всадника (мод Warhorse RF) ──────────
// Конь — не отдельная цель, урон по нему считает mod_warhorse_rf, и
// стихийный урон сам по себе не проходит. Но оружие всё равно должно
// заряжаться: считаем урон основной стихией так же, как при обычном
// попадании, и отдаём его в заряд (стак эффекта — на всадника).
::Elemental.onMountHit <- function( _rider, _attacker, _skill )
{
    if (_rider == null || _attacker == null || _skill == null || !_skill.isAttack()) return;
    if (!_rider.isAlive() || _rider.isDying()) return;
    local eType = ::Elemental.Charge.getChargeElement(_attacker);
    if (eType == null) return;

    local weapon = null;
    try { weapon = _attacker.getMainhandItem(); } catch(e) {}
    if (weapon == null) return;
    local eData = ::Elemental.getWeaponElementalData(weapon);
    if (!(eType in eData.Damages) || eData.Damages[eType] <= 0) return;

    local eRaw = eData.Damages[eType];
    if ((eType in eData.Min) && (eType in eData.Max) && eData.Max[eType] >= eData.Min[eType])
        eRaw = ::Math.rand(eData.Min[eType], eData.Max[eType]);

    local bonusMult = 1.0 + (eData.Bonus > 0 ? eData.Bonus * 0.01 : 0);
    local s = _attacker.getSkills();
    local synergyMult = 0.15;
    if (s.hasSkill("perk.elem_" + eType.tolower() + "_synergy"))  synergyMult += 0.65;
    if (s.hasSkill("perk.elem_" + eType.tolower() + "_affinity")) synergyMult += 0.20;
    local overMult = ::Elemental.Charge.getDamageMult(_attacker, eType);
    local total = ::Math.round(eRaw * bonusMult * synergyMult * overMult);
    if (total <= 0) return;

    ::logInfo("Elemental MOUNT HIT: " + eType + " total=" + total + " (charge only) on " + _rider.getName() + "'s horse");
    ::Elemental.Charge.onElementalDamage(_rider, _attacker, eType, total);
};
