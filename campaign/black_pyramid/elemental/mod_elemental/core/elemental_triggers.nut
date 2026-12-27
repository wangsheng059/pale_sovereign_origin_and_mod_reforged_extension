// ============================================================
// Elemental Reforged — Elemental Triggers
//
// Хук scripts/entity/tactical/actor добавляет три метода:
//   elem_onDeflagration   — Самовозгорание (Fire ultimate)
//   elem_onThunderbolt    — Удар молнии (Thunder ultimate)
//   elem_onChainLightning — Цепная молния (Thunder chain)
//
// Вызываются из applyElementalEffect при заполнении триггер-пула.
// ============================================================

::Elemental.HooksMod.hook("scripts/entity/tactical/actor", function(q)
{
    // ── Вспомогательная функция: суммарное кол-во элементальных дебафов
    q.elem_getDebuffCount <- function()
    {
        local total = 0;
        local ids = [
            "effects.elem_burning",
            "effects.elem_frost",
            "effects.elem_shock",
            "effects.elem_chilled"
        ];
        foreach (id in ids)
        {
            local s = this.getSkills().getSkillByID(id);
            if (s != null && "Count" in s.m) total += s.m.Count;
        }
        return total;
    };

    // ================================================================
    // САМОВОЗГОРАНИЕ (Deflagration)
    // ================================================================
    q.elem_onDeflagration <- function( _attacker, _consumedStacks = 1 )
    {
        local cfg       = ::Elemental.Config.Deflagration;
        local bonusLvl  = _consumedStacks - 1;
        local bonusMult = 1.0;

        // Синергия больше НЕ усиливает урон ultimate-эффектов.

        local baseCenterDmg = this.Math.round(
            (cfg.CenterDmg + bonusLvl * cfg.BonusPerStack) * bonusMult
        );
        local baseAdjDmg = this.Math.round(
            (cfg.AdjacentDmg + bonusLvl * cfg.AdjBonusPerStack) * bonusMult
        );
        local burnChc = cfg.BurnChance + bonusLvl * cfg.BurnChanceBonusPerSt;

        // Дебафы цели увеличивают урон (+3% за стак)
        local debuffMult = 1.0 + this.elem_getDebuffCount() * 0.03;
        local centerDmg  = this.Math.round(baseCenterDmg * debuffMult);
        local myTile     = this.getTile();

        local tagStr = bonusLvl > 0 ? ::Elemental.L(
            " [color=#D14116](Overcharge!)[/color]",
            " [color=#D14116](Сверхзаряд!)[/color]",
            " [color=#D14116]（超量充能！）[/color]") : "";
        this.Tactical.EventLog.logEx(::Elemental.L(
            "[color=#D14116]Deflagration![/color] "
            + this.Const.UI.getColorizedEntityName(this)
            + " explodes in flames!" + tagStr,
            "[color=#D14116]Самовозгорание![/color] "
            + this.Const.UI.getColorizedEntityName(this)
            + " взрывается в пламени!" + tagStr
        ,
            "[color=#D14116]烈焰爆燃！[/color]"
            + this.Const.UI.getColorizedEntityName(this)
            + "在火焰中爆炸！" + tagStr));

        // Звук (если есть DLC Desert)
        if (this.Const.DLC.Desert)
            this.Sound.play("sounds/combat/dlc6/fire_hit_01.wav", 1.0, myTile.Pos);
        else
            this.Sound.play("sounds/combat/fire_01.wav", 1.0, myTile.Pos);

        // Урон центру
        ::Elemental.applyElementalEffect(this, _attacker, null, "Fire", centerDmg, 0, false, ::Elemental.ElemProc.Deflagration);

        // Урон и поджог соседей
        for (local i = 0; i < 6; i++)
        {
            if (!myTile.hasNextTile(i)) continue;
            local nextTile = myTile.getNextTile(i);
            if (!nextTile.IsOccupiedByActor) continue;

            local target = nextTile.getEntity();
            if (!target.isAlive() || target.isDying()) continue;

            local splashMult = 1.0 + target.elem_getDebuffCount() * 0.03;
            local finalAdjDmg = this.Math.round(baseAdjDmg * splashMult);

            ::Elemental.applyElementalEffect(
                target, _attacker, null, "Fire", finalAdjDmg, 0, false, ::Elemental.ElemProc.DeflagSplash
            );

            // Поджог соседа
            if (target.isAlive() && !target.isDying()
                && this.Math.rand(1, 100) <= burnChc)
            {
                local existing = target.getSkills().getSkillByID("effects.elem_burning");
                if (existing == null)
                    target.getSkills().add(::new("scripts/skills/effects/effect_elem_burning"));
                else
                    existing.addStack();
            }
        }
    };

    // ================================================================
    // УДАР МОЛНИИ (Thunderbolt)
    // ================================================================
    q.elem_onThunderbolt <- function( _attacker, _consumedStacks = 1 )
    {
        local cfg      = ::Elemental.Config.Thunderbolt;
        local bonusMult = 1.0;

        local debuffMult = 1.0 + this.elem_getDebuffCount() * 0.03;
        local strikeDmg  = this.Math.round(cfg.StrikeDmg * bonusMult * debuffMult);
        local myTile     = this.getTile();
        local actorSelf  = this;

        this.Tactical.EventLog.logEx(::Elemental.L(
            "[color=#C9C901]Lightning Strike![/color] Lightning strikes "
            + this.Const.UI.getColorizedEntityName(this) + "!",
            "[color=#C9C901]Удар молнии![/color] Молния поражает "
            + this.Const.UI.getColorizedEntityName(this) + "!"
        ,
            "[color=#C9C901]雷击！[/color]闪电劈中了"
            + this.Const.UI.getColorizedEntityName(this) + "！"));

        // Звук
        if (this.Const.DLC.Unhold)
            this.Sound.play("sounds/combat/dlc2/legendary_lightning_01.wav", 1.0, myTile.Pos);
        else
            this.Sound.play("sounds/combat/cudgel_hit_01.wav", 1.0, myTile.Pos);

        // Удар 1
        ::Elemental.applyElementalEffect(this, _attacker, null, "Thunder", strikeDmg, 0, false, ::Elemental.ElemProc.Thunderbolt);

        // Удар 2 с задержкой
        if (this.isAlive() && !this.isDying())
        {
            local tag2 = {
                TargetID   = this.getID(),
                AttackerID = _attacker != null ? _attacker.getID() : null,
                Damage     = strikeDmg,
                StunChance = cfg.StunChance
            };
            this.Time.scheduleEvent(this.TimeUnit.Virtual, 300,
                function(_tag)
                {
                    local target   = ::Tactical.getEntityByID(_tag.TargetID);
                    local attacker = _tag.AttackerID != null ? ::Tactical.getEntityByID(_tag.AttackerID) : null;
                    if (target == null || !target.isAlive() || target.isDying()) return false;

                    ::Elemental.applyElementalEffect(target, attacker, null, "Thunder", _tag.Damage, 0, false, ::Elemental.ElemProc.Thunderbolt);

                    if (target.isAlive() && !target.isDying()
                        && ::Math.rand(1, 100) <= _tag.StunChance)
                    {
                        target.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
                    }
                    return false;
                }.bindenv(this),
                tag2
            );
        }

        // Запускаем цепную молнию
        this.elem_onChainLightning(_attacker, _consumedStacks, 0);
    };

    // ================================================================
    // ЦЕПНАЯ МОЛНИЯ (Chain Lightning)
    // ================================================================
    q.elem_onChainLightning <- function( _attacker, _shockStacks, _chainDepth = 0 )
    {
        if (_attacker == null) return;
        if (_chainDepth >= 5) return;

        // Число отскоков = стаки - 1
        local bonusLvl = _shockStacks - 1;

        if (bonusLvl <= 0) return;

        local baseMult   = 1.0;
        local baseChainDmg = this.Math.round(::Elemental.Config.Thunderbolt.ChainDmg * baseMult);

        // Ищем живых союзников цели
        local myFaction = this.getFaction();
        local allies    = ::Tactical.Entities.getInstancesOfFaction(myFaction);
        local valid     = [];
        foreach (a in allies)
        {
            if (a.getID() != this.getID() && a.isAlive() && !a.isDying())
                valid.push(a);
        }

        // Нет союзников → Lightning Convergence (весь заряд в цель)
        if (valid.len() == 0)
        {
            local tag = {
                TargetID   = this.getID(),
                AttackerID = _attacker != null ? _attacker.getID() : null,
                BaseDmg    = baseChainDmg,
                BonusLvl   = bonusLvl,
                Depth      = _chainDepth
            };
            this.Time.scheduleEvent(this.TimeUnit.Virtual, 400,
                function(_tag)
                {
                    local target   = ::Tactical.getEntityByID(_tag.TargetID);
                    local attacker = _tag.AttackerID != null ? ::Tactical.getEntityByID(_tag.AttackerID) : null;
                    if (target == null || !target.isAlive() || target.isDying()) return false;

                    local debuffMult = 1.0 + target.elem_getDebuffCount() * 0.03;
                    local finalDmg   = this.Math.round(
                        (_tag.BaseDmg + _tag.BonusLvl * 2) * (1.0 + _tag.BonusLvl * 0.3) * debuffMult
                    );
                    this.Tactical.EventLog.logEx(::Elemental.L(
                        "[color=#C9C901]Convergence![/color] The full charge crashes down on "
                        + this.Const.UI.getColorizedEntityName(target) + "!",
                        "[color=#C9C901]Схождение молний![/color] Весь заряд обрушивается на "
                        + this.Const.UI.getColorizedEntityName(target) + "!"
                    ,
                        "[color=#C9C901]汇聚！[/color]全部电荷轰然砸向"
                        + this.Const.UI.getColorizedEntityName(target) + "！"));
                    ::Elemental.applyElementalEffect(
                        target, attacker, null, "Thunder", finalDmg, 0, true,
                        ::Elemental.ElemProc.Convergence, _tag.Depth + 1
                    );
                    return false;
                }.bindenv(this),
                tag
            );
            return;
        }

        // Есть союзники → отскоки
        for (local i = 0; i < bonusLvl; i++)
        {
            local randTarget = valid[::Math.rand(0, valid.len() - 1)];
            local delayTime  = 300 + i * 300;
            local tag = {
                TargetID   = randTarget.getID(),
                AttackerID = _attacker != null ? _attacker.getID() : null,
                BaseDmg    = baseChainDmg,
                Depth      = _chainDepth
            };
            this.Time.scheduleEvent(this.TimeUnit.Virtual, delayTime,
                function(_tag)
                {
                    local target   = ::Tactical.getEntityByID(_tag.TargetID);
                    local attacker = _tag.AttackerID != null ? ::Tactical.getEntityByID(_tag.AttackerID) : null;
                    if (target == null || !target.isAlive() || target.isDying()) return false;

                    local debuffMult = 1.0 + target.elem_getDebuffCount() * 0.03;
                    local chainDmg   = this.Math.round(_tag.BaseDmg * debuffMult);
                    local tTile      = target.getTile();

                    if (this.Const.DLC.Unhold)
                        ::Sound.play("sounds/combat/dlc2/legendary_lightning_01.wav", 1.0, tTile.Pos);
                    else
                        ::Sound.play("sounds/combat/cudgel_hit_01.wav", 1.0, tTile.Pos);

                    this.Tactical.EventLog.logEx(::Elemental.L(
                        "[color=#C9C901]Chain Lightning![/color] The discharge leaps to "
                        + this.Const.UI.getColorizedEntityName(target) + "!",
                        "[color=#C9C901]Цепная молния![/color] Разряд перескакивает на "
                        + this.Const.UI.getColorizedEntityName(target) + "!"
                    ,
                        "[color=#C9C901]连锁闪电！[/color]电流跃向了"
                        + this.Const.UI.getColorizedEntityName(target) + "！"));
                    ::Elemental.applyElementalEffect(
                        target, attacker, null, "Thunder", chainDmg, 0, true,
                        ::Elemental.ElemProc.ChainLightning, _tag.Depth + 1
                    );
                    return false;
                }.bindenv(this),
                tag
            );
        }
    };
});

::logInfo("Elemental Reforged: Elemental triggers hooked (Deflagration / Thunderbolt / Chain Lightning).");
