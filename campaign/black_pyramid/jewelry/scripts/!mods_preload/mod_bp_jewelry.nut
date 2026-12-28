// ============================================================
//  mod_bp_jewelry.nut  →  scripts/!mods_preload/mod_bp_jewelry.nut
//
//  Black Pyramid Jewelry v1.2.3 — кольца с характеристиками.
//
//  Содержание:
//    1. Магазин алхимика — болванки + свитки оценки.
//    2. Лут обычных мобов — болванка (редкость зашивается по
//       таблице мобов; раскрывается свитком).
//    3. Лут БОССОВ/ЧЕМПИОНОВ (m.IsMiniboss) — уже оцененное
//       кольцо, выпадает прямо на поле боя под телом.
//
//  Совместимость: Reforged + Hardened + Black Pyramid.
//    • boss-детект по m.IsMiniboss — этот флаг ставит
//      makeMiniboss() и в ванили, и в Reforged, и в BP;
//    • дроп через getLootForTile — кольцо попадает в кучу
//      лута на тайле убитого (как слитки/карточки в BP).
// ============================================================

::mods_registerMod("BP_jewelry", 1.24, "黑色金字塔珠宝");

// Зависимостей нет: мод опирается только на ванильные классы и
// modhooks. Хуки (mods_hookExactClass) корректно сцепляются с
// хуками Reforged/Hardened/BP при любом порядке загрузки.
::mods_queue("BP_jewelry", null, function()
{
    // ══════════════════════════════════════════════════════════
    //  НАСТРОЙКИ  (всё, что можно крутить — здесь)
    // ══════════════════════════════════════════════════════════

    // ── Дроп болванки с обычного моба (из 10000) ─────────────
    //  60 / 10000 = 0.60%. Шанс одинаков для ЛЮБОГО моба.
    //  Цель балансировки (отряд 12 бойцов, средние значения):
    //    ~ 240 убитых мобов на 1 синее (Magic) кольцо;
    //    ~ 720 убитых мобов на 1 жёлтое (Rare);
    //    ~ 2400 убитых мобов на 1 фиолетовое (Legendary).
    local MOB_BLANK_P10K = 60;

    // ── Таблица редкости для болванок С МОБОВ ────────────────
    //  Magic 70 / Rare 23 / Legendary 7.  Сумма = 100.
    //  В паре с MOB_BLANK_P10K = 60 даёт средние интервалы
    //  ≈ 238 / 725 / 2381 мобов на кольцо соответствующей
    //  редкости (см. комментарий выше).
    //  (магазинные болванки используют свою таблицу 88/10/2
    //   внутри bp_ring — она отвечает за экономику покупки.)
    local MOB_RARITY_WEIGHTS = [70, 23, 7];

    // ── Шанс кольца с БОССА за одно убийство (из 10000) ──────
    //  5000 / 1667 / 833 = 50.00% / 16.67% / 8.33%.
    //  Сумма 75% — оставшиеся 25% боссов не роняют кольца.
    //  В среднем: 1 синее с 2 боссов, 1 жёлтое с 6, 1 фиолет с 12.
    //  Босс роняет уже оцененное кольцо.
    local BOSS_MAGIC_P10K     = 5000;
    local BOSS_RARE_P10K      = 1667;
    local BOSS_LEGENDARY_P10K = 833;

    // ── ТЕСТ ─────────────────────────────────────────────────
    //  Сколько ГАРАНТИРОВАННО легендарных (уже оцененных) колец
    //  добавлять в магазин алхимика. Для отладки свойств.
    //  Поставить 0, чтобы выключить.
    local TEST_LEGENDARY_RINGS = 0;

    // ── Bait price in shop ───────────────────────────────────
    //  Every ring in the alchemist shop gets a random buy-price
    //  offset in this range (step 10, final price rounded to 10).
    //  The offset does NOT depend on rarity: a pricier blank is no
    //  better than a cheap one. Sell price is unchanged. Disable: 0 and 0.
    //  The offset is not saved: after a load, shop rings show the
    //  regular price until the next restock.
    local SHOP_PRICE_OFFSET_MIN = -1000;
    local SHOP_PRICE_OFFSET_MAX = 1500;

    // ══════════════════════════════════════════════════════════
    //  ХЕЛПЕРЫ
    // ══════════════════════════════════════════════════════════

    // Босс/чемпион? Флаг m.IsMiniboss ставит makeMiniboss()
    // в ванили, Reforged и Black Pyramid — единый надёжный сигнал.
    //  ВАЖНО: НЕ через «"IsMiniboss" in _actor.m». Поле объявлено в базовом
    //  классе actor, у наследников (human, orc ...) оно видно только через
    //  делегирование, а оператор in делегатов не смотрит — проверка всегда
    //  давала false, и чемпион шёл по ветке обычного моба (болванка 0.6%).
    //  Читаем напрямую, как Smith и Undead Curse.
    local isBossActor = function( _actor )
    {
        if (_actor == null) return false;
        try { return _actor.m.IsMiniboss == true; } catch (err) { return false; }
    };

    // Зверь-босс из мода Black Pyramid? (волк/паук/нахцерер/мумия/змея/линдвурм)
    // Эти боссы роняют кольцо САМИ (через мод BP) — гарантированный дроп со
    // своей таблицей редкости на каждого зверя. Чтобы поверх него не падало
    // ещё и случайное «боссовое» кольцо отсюда, общий ролл для них пропускаем.
    local isBlackPyramidBeast = function( _actor )
    {
        if (_actor == null) return false;
        //  Тоже без «in»: getFlags унаследован и через in не виден.
        local f = null;
        try { f = _actor.getFlags(); } catch (err) { return false; }
        if (f == null) return false;
        return f.has("isChampionDirewolf")
            || f.has("isChampionSpider")
            || f.has("isChampionGhoul")
            || f.has("isChampionMummy")
            || f.has("isChampionSerpent")
            || f.has("isChampionLindwurm");
    };

    // Лут падает игроку? Мёртвый — враг, убийца — наш (или null).
    local isPlayerKill = function( _deadActor, _killer )
    {
        local pf  = ::Const.Faction.Player;
        local paf = ::Const.Faction.PlayerAnimals;

        local df = _deadActor.getFaction();
        if (df == pf || df == paf) return false;     // погиб наш — не лут

        if (_killer != null)
        {
            local kf = _killer.getFaction();
            if (kf != pf && kf != paf) return false; // добил не наш
        }
        return true;
    };

    // Name of the slain enemy for the "belonged to ..." note on the ring.
    // getName() exists on any actor (the BP mod reads it the same way for
    // beast cards). If the name can't be obtained (exception, null or empty
    // string) we substitute "unknown enemy", same as rings from old saves,
    // so the note is always present.
    local safeActorName = function( _actor )
    {
        local fallback = "未知敌人";
        if (_actor == null) return fallback;
        local n = null;
        try { n = _actor.getName(); } catch (e) { return fallback; }
        if (n == null) return fallback;
        if (typeof n != "string") { n = "" + n; }   // just in case
        if (n.len() == 0) return fallback;
        return n;
    };

    // Ролл редкости кольца с босса: 0/1/2 или -1 (ничего).
    local rollBossRarity = function()
    {
        local r = this.Math.rand(1, 10000);
        if (r <= BOSS_MAGIC_P10K) return 0;
        if (r <= BOSS_MAGIC_P10K + BOSS_RARE_P10K) return 1;
        if (r <= BOSS_MAGIC_P10K + BOSS_RARE_P10K + BOSS_LEGENDARY_P10K) return 2;
        return -1;
    };

    // ══════════════════════════════════════════════════════════
    //  1. МАГАЗИН АЛХИМИКА
    //    Болванки : 2 всегда + 2 с шансом ~50% = 2-4 шт.
    //    Свитки   : 2 всегда + 2 с шансом ~50% = 2-4 шт.
    // ══════════════════════════════════════════════════════════

    ::mods_hookExactClass(
        "entity/world/settlements/buildings/alchemist_building",
        function(o)
        {
            local _base_fillStash = ::mods_getMember(o, "fillStash");

            o.fillStash <- function( _list, _stash, _priceMult,
                                     _allowDamagedEquipment = false )
            {
                _list.extend([
                    { R = 0,  P = 1.0, S = "accessories/bp_ring" },
                    { R = 0,  P = 1.0, S = "accessories/bp_ring" },
                    { R = 50, P = 1.0, S = "accessories/bp_ring" },
                    { R = 50, P = 1.0, S = "accessories/bp_ring" },
                    { R = 0,  P = 1.0, S = "accessories/bp_appraisal_scroll" },
                    { R = 0,  P = 1.0, S = "accessories/bp_appraisal_scroll" },
                    { R = 50, P = 1.0, S = "accessories/bp_appraisal_scroll" },
                    { R = 50, P = 1.0, S = "accessories/bp_appraisal_scroll" }
                ]);

                _base_fillStash(_list, _stash, _priceMult,
                                _allowDamagedEquipment);

                // ── ТЕСТ: гарантированные легендарные кольца ──
                //  Уже оцененные (rarity 2) — видно свойства сразу,
                //  свитки не нужны. Управляется TEST_LEGENDARY_RINGS.
                for( local i = 0; i < TEST_LEGENDARY_RINGS; i = ++i )
                {
                    local ring = this.new(
                        "scripts/items/accessories/bp_ring");
                    ring.create();
                    ring.setupAppraised(this.Math.rand(0, ring.SkinCount - 1), 2);
                    _stash.add(ring);
                }

                // ── Bait price: random spread on every ring ──
                foreach( it in _stash.getItems() )
                {
                    if (it == null) continue;
                    if (it.getID() != "accessory.bp_ring") continue;
                    it.rollShopPriceOffset(SHOP_PRICE_OFFSET_MIN,
                                           SHOP_PRICE_OFFSET_MAX);
                }
            };
        }
    );

    // ══════════════════════════════════════════════════════════
    //  2. ЛУТ АКТЁРОВ  (entity/tactical/actor.getLootForTile)
    //    Кольцо кладётся в _loot — движок роняет его на тайл
    //    убитого через dropLoot (как слитки/карточки в BP).
    // ══════════════════════════════════════════════════════════

    ::mods_hookExactClass("entity/tactical/actor", function(o)
    {
        local _base_getLootForTile = ::mods_getMember(o, "getLootForTile");

        o.getLootForTile <- function( _killer, _loot )
        {
            if (isPlayerKill(this, _killer))
            {
                if (isBossActor(this))
                {
                    // Зверь-босс Чёрной пирамиды? Кольцо ему выдаёт сам мод BP
                    // (гарантированный дроп, своя таблица редкости на каждого
                    // зверя). Общий боссовый ролл для них пропускаем, чтобы не
                    // выпадало ещё и второе, случайное кольцо.
                    if (isBlackPyramidBeast(this))
                    {
                        // ничего не делаем — ринг уже обработан модом BP
                    }
                    else
                    {
                    // ── БОСС/ЧЕМПИОН: оцененное кольцо ───────
                    local rarity = rollBossRarity();
                    if (rarity >= 0)
                    {
                        local ring = this.new(
                            "scripts/items/accessories/bp_ring");
                        ring.create();
                        ring.setSource(safeActorName(this));   // who dropped it
                        ring.setupAppraised(this.Math.rand(0, ring.SkinCount - 1), rarity);
                        ring.m.IsDroppedAsLoot = true;
                        _loot.push(ring);

                        if ("Tactical" in getroottable() && ::Tactical != null
                            && ::Tactical.EventLog != null)
                        {
                            local names = ["魔法", "稀有",
                                           "传奇"];
                            ::Tactical.EventLog.log(
                                "首领已倒下——掉落了一枚"
                                + names[rarity] + "戒指！");
                        }
                    }
                    }
                }
                else
                {
                    // ── ОБЫЧНЫЙ МОБ: болванка ────────────────
                    if (this.Math.rand(1, 10000) <= MOB_BLANK_P10K)
                    {
                        local ring = this.new(
                            "scripts/items/accessories/bp_ring");
                        ring.create();
                        ring.rollRarityWith(MOB_RARITY_WEIGHTS);
                        ring.setSource(safeActorName(this));   // stored silently, shown after appraisal
                        ring.m.IsDroppedAsLoot = true;
                        _loot.push(ring);
                    }
                }
            }

            return _base_getLootForTile(_killer, _loot);
        };
    });
});
