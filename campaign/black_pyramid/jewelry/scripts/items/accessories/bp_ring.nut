// ============================================================
//  bp_ring.nut  —  кольцо Black Pyramid Jewelry
//
//  ОДИН класс, два состояния (m.Appraised):
//    false — болванка: свойства скрыты, плоская цена 2500;
//    true  — оцененное: подсветка по редкости, статы, цена по роллу.
//
//  Свиток Оценки переводит кольцо из false в true ПРЯМО НА МЕСТЕ
//  (метод appraise()), без пересоздания предмета и без снятия/
//  надевания — так делает enchant_potion в Black Pyramid.
//
//  РЕДКОСТЬ (m.Rarity) выкатывается при create() и хранится
//  скрытно даже у болванки. Источник задаёт свою таблицу:
//    • магазин — RarityWeights по умолчанию (88/10/2);
//    • моб     — rollRarityWith() с таблицей мобов;
//    • босс    — setupAppraised(): сразу оцененное кольцо.
//
//  Свойства берутся из 3 пулов (band). Нумерация band совпадает
//  с «тирами»: band3 — слабый, band2 — средний, band1 — сильный;
//  диапазоны намеренно перекрываются по краям.
//
//  Reach (+1) — паттерн BP_Augmenteds: _properties.Reach += 1.
//  Reach — обычное свойство Band1Pool (на общих условиях).
//
//  LEGENDARY band1: 1 свойство всегда + два НЕЗАВИСИМЫХ броска
//  (35% и 5%, Band1ExtraChances), каждый успех даёт ещё одно.
//  Максимум 3 band1-свойства, без повторов (usedIDs).
//
//  StatID 18 «Crushing Blow» — 5% шанс за атаку оружием нанести
//  доп. урон оружием = 10% текущего здоровья цели (только band1).
//  Работает скрытым эффектом bp_ring_crushing_effect; не суммируется
//  с другими источниками Сокрушительного удара.
//
//  StatID 17 «Travelling costs» — -1..-2 усталости за клетку пути.
//  Применяется скрытым эффектом bp_ring_travel_effect с клэмпом:
//  самая дешёвая клетка не уходит ниже 0 (в ванили клэмпа нет).
//
//  BAIT PRICE (m.ShopPriceOffset): after filling its stash, the
//  alchemist shop gives every ring a random buy-price offset
//  (see mod_bp_jewelry.nut, SHOP_PRICE_OFFSET_MIN/MAX). The offset
//  is NOT tied to rarity and affects ONLY getBuyPrice(): Value and
//  the sell price stay honest.
//  The offset lives IN MEMORY ONLY and is never saved: the ring's
//  save format is byte-identical to 1.1. Rings loaded from a save
//  (including those already sitting in shops) are left untouched —
//  they keep the regular price until the next restock.
// ============================================================

this.bp_ring <- this.inherit("scripts/items/accessory/accessory", {
    m = {
        Skin        = 0,      // design index: 0..SkinCount-1
        Rarity      = 0,      // 0 Magic / 1 Rare / 2 Legendary
        Appraised   = false,  // раскрыто ли кольцо
        NameVariant = 0,      // Rare: 0 abstract / 1 animal; Legend: 0 "Seal" / 1 "... Ring of ..."
        PrefixIdx   = 0,      // prefix synonym pick (0..99, % length)
        SuffixIdx   = 0,      // suffix synonym pick (0..99, % length)
        DemonIdx    = 0,      // demon pick for a legendary (0..99, % length)
        Source      = "",     // name of the enemy that dropped the ring (shown when appraised)
        ShopPriceOffset = 0,  // shop buy-price offset (bait), multiple of 10; NOT serialized
        Properties  = []      // [{ StatID, Value, Band }, ...]
    },

    // ════════════════════════════════════════════════════════
    //  НАСТРОЙКИ РОЛЛА
    // ════════════════════════════════════════════════════════

    // Total number of ring designs (ring_1..ring_<SkinCount>). The ONLY
    // place that sets their count: to add a design, drop in 4 PNGs
    // (base/magic/rare/legendary) and bump SkinCount by 1.
    SkinCount = 27,
    // Write a log.html line for every loaded ring (save diagnostics).
    DebugLog = false,

    // Default rarity table (shop): Magic 88 / Rare 10 / Leg 2.
    RarityWeights = [88, 10, 2],

    // Legendary: шансы на дополнительные band1-свойства. Броски
    // независимые, каждый успех добавляет одно свойство. Первое
    // band1-свойство есть всегда → итого 1..3.
    Band1ExtraChances = [35, 5],
    // Шанс, что у Rare появится 3-е свойство (из band2).
    RareBand2Chance = 70,

    // ─── Пулы свойств по band: {S=StatID, Min, Max} ──────────
    //  StatID: 0 Решимость 1 Выносливость 2 ОЗ 3 Инициатива
    //          4 МБ-атака 5 МБ-защита 6 ДБ-атака 7 ДБ-защита
    //          8 Голова% 9 МинУрон 10 МаксУрон 11 Усталость%
    //          12 Реген выносл. 13 Reach
    //          14 Физброня% 15 Очки действия 16 Обзор
    //          17 Усталость за клетку пути (Travelling costs)
    //          18 Сокрушительный удар (Crushing Blow), фикс. 5%
    Band3Pool = [        // band 3 — слабый (синие)
        { S = 0, Min = 1, Max = 4 },
        { S = 1, Min = 1, Max = 3 },
        { S = 2, Min = 2, Max = 4 },
        { S = 3, Min = 2, Max = 4 }
    ],
    Band2Pool = [        // band 2 — средний (жёлтые)
        { S = 0,  Min = 3,  Max = 8 },
        { S = 1,  Min = 2,  Max = 6 },
        { S = 2,  Min = 4,  Max = 8 },
        { S = 3,  Min = 4,  Max = 10 },
        { S = 4,  Min = 1,  Max = 3 },
        { S = 5,  Min = 1,  Max = 3 },
        { S = 6,  Min = 1,  Max = 3 },
        { S = 7,  Min = 1,  Max = 3 },
        { S = 14, Min = 2,  Max = 8 },    // Физброня % (жёлтые)
        { S = 16, Min = 1,  Max = 1 }     // Обзор +1 (жёлтые)
    ],
    Band1Pool = [        // band 1 — сильный (фиолетовые)
        { S = 0,  Min = 6,  Max = 10 },
        { S = 1,  Min = 4,  Max = 10 },
        { S = 2,  Min = 6,  Max = 10 },
        { S = 3,  Min = 6,  Max = 12 },
        { S = 4,  Min = 2,  Max = 6 },
        { S = 5,  Min = 2,  Max = 6 },
        { S = 6,  Min = 2,  Max = 6 },
        { S = 7,  Min = 2,  Max = 6 },
        { S = 8,  Min = 1,  Max = 10 },
        { S = 9,  Min = 1,  Max = 10 },
        { S = 10, Min = 1,  Max = 10 },
        { S = 11, Min = 5,  Max = 20 },   // Снижение усталости навыков, % (меньше 5% бойцу не заметно)
        { S = 12, Min = 1,  Max = 3 },
        { S = 14, Min = 6,  Max = 12 },   // Физброня % (фиолетовые)
        { S = 15, Min = 1,  Max = 1 },    // Очки действия +1 (только фиолет.)
        { S = 16, Min = 1,  Max = 1 },    // Обзор +1 (фиолетовые)
        { S = 13, Min = 1,  Max = 1 },    // Reach +1 (на общих условиях)
        { S = 17, Min = 1,  Max = 2 },    // Travelling costs -1..-2 за клетку
        { S = 18, Min = 5,  Max = 5 }     // Crushing Blow: фикс. 5% шанс (только фиолет.)
    ],

    // ════════════════════════════════════════════════════════
    //  СПРАВОЧНИКИ
    // ════════════════════════════════════════════════════════

    RarityColor      = [ "#1456dc", "#a95707", "#9e2cf4" ],
    RarityName       = [ "魔法", "稀有", "传奇" ],
    RaritySkinSuffix = [ "_magic", "_rare", "_legendary" ],
    RarityValueMult  = [ 1.0, 1.3, 1.8 ],

    // Name suffixes ("Ring ___") — synonym list per StatID.
    StatSuffix = [
        [ "灵魂", "意志", "决心", "坚韧", "无惧", "勇敢", "胆魄", "坚定" ],
        [ "耐力", "不倦", "活力", "再起之风", "体能", "悠长气息", "钢铁筋骨" ],
        [ "生命", "生命", "强健", "坚韧血肉", "生命之血", "强健体魄", "长寿" ],
        [ "敏捷", "迅捷", "灵巧", "速度", "迅疾", "先发优势", "先发制人" ],
        [ "精准", "重击", "利刃", "稳手", "战技", "锋锐之刃", "致命挥击" ],
        [ "守护者", "防御", "坚实守卫", "壁垒", "城墙", "护盾之墙", "稳固架势" ],
        [ "射术", "百发百中", "锐利目光", "神射手", "远射", "稳定之手", "猎鹰之眼" ],
        [ "闪避", "躲闪", "暗影之舞", "脱身", "难以捉摸", "渐隐之影", "无形步伐" ],
        [ "行刑者", "刺客", "收割者", "猎首", "斩首", "血腥收割", "必死一击" ],
        [ "力量", "强力", "猛攻", "重手", "碎骨者", "真正力量", "重创" ],
        [ "毁灭", "厄运", "雷霆", "摧毁", "破灭", "沉沦", "焚尽" ],
        [ "轻盈", "舞步", "流畅", "不倦战斗", "无重", "柔韧身躯", "自由呼吸" ],
        [ "恢复", "活力", "泉源", "涌流", "新生", "重燃", "无尽之泉" ],
        [ "距离", "手掌", "长柄", "远触", "大幅挥击", "长臂", "伸展之手" ],
        [ "护甲", "甲壳", "不破防御", "堡垒", "锻钢", "铁肤", "要塞之墙" ],
        [ "旋风", "迅疾", "闪电", "片刻余裕", "疾风", "转瞬之间", "先行一步" ],
        [ "敏锐视力", "远望", "锐利目光", "猫头鹰之眼", "全视之眼", "明澈之眼", "不眠守望" ],
        [ "漫游者", "漫长旅途", "开路者", "轻步", "拓路者", "不倦行军", "坦途" ],
        [ "碎击", "裂地之击", "锤落", "毁灭之力", "破碎一击", "劈颅者", "伐倒之击" ]
    ],
    // Animal suffixes ("Ring of the ___") — Rare only.
    StatAnimal = [
        [ "狮", "獾", "野猪", "熊", "公羊" ],
        [ "公牛", "牛", "原牛", "骆驼", "骡" ],
        [ "野猪", "犀牛", "美洲野牛", "熊", "公牛" ],
        [ "狐", "野兔", "雪貂", "鼬", "蜻蜓" ],
        [ "虎", "狼", "狼獾", "黑豹", "鹰" ],
        [ "龟", "刺猬", "蟹", "獾", "犀牛" ],
        [ "鹰", "猞猁", "隼", "鹰", "鸢" ],
        [ "野兔", "鼬", "雨燕", "雪貂", "蜥蜴" ],
        [ "眼镜蛇", "鹰", "蝎", "狼", "蝰蛇" ],
        [ "熊", "大猩猩", "野猪", "公牛", "犀牛" ],
        [ "犀牛", "原牛", "象", "猛犸", "水牛" ],
        [ "骆驼", "蜻蜓", "羚羊", "猫", "水獭" ],
        [ "鹿", "狼", "麋鹿", "原牛", "鹤" ],
        [ "螳螂", "鹤", "苍鹭", "鹳", "巨蛇" ],
        [ "龟", "犰狳", "蟹", "犀牛", "刺猬" ],
        [ "猎豹", "隼", "雨燕", "燕", "蜻蜓" ],
        [ "猫头鹰", "鹰", "猞猁", "雕鸮", "隼" ],
        [ "山羊", "狼", "骆驼", "鹤", "骡" ],
        [ "犀牛", "熊", "猛犸", "原牛", "公羊" ]
    ],
    // Name prefixes ("___ Ring") — synonym list per StatID.
    StatPrefix = [
        [ "不屈", "坚定", "英勇", "无畏", "不挠", "稳固", "大胆", "坚决" ],
        [ "结实", "强韧", "不倦", "持久", "精干", "强健", "顽强", "坚定" ],
        [ "强健", "健康", "强壮", "不挠", "敦实", "健硕", "坚如燧石", "老练" ],
        [ "雨燕", "灵巧", "敏捷", "迅疾", "迅速", "疾行", "敏捷", "先发" ],
        [ "锋锐", "敏锐", "凌厉", "武技", "致命", "刃锋", "好战", "切割" ],
        [ "淬炼", "守护", "不屈", "坚定", "护卫", "坚固", "护盾", "固若金汤" ],
        [ "目光锐利", "百发百中", "精准", "鹰眼", "瞄准", "目光如炬", "远射", "穿透" ],
        [ "难以捉摸", "灵巧", "滑溜", "暗影", "闪避", "疾行", "幽灵般", "潜行" ],
        [ "致命", "无情", "掠食", "行刑者的", "斩首", "残酷", "嗜杀", "血腥" ],
        [ "凶猛", "强力", "沉重", "强大", "魁梧", "粉碎", "庞大", "碎骨" ],
        [ "毁灭", "破坏", "风暴", "狂怒", "粉碎", "灼热", "雷霆", "破灭" ],
        [ "轻盈", "流畅", "顺滑", "不倦", "无重", "柔韧", "滑行", "自在" ],
        [ "振奋", "清新", "复苏", "无穷", "恢复", "重燃", "新生", "源源不断" ],
        [ "抽击", "长臂", "横扫", "远及", "延伸", "宽广", "延展", "统御" ],
        [ "披甲", "铁甲", "板甲", "不破", "锻造", "锁甲", "坚固", "钢铁" ],
        [ "雨燕", "闪电", "旋舞", "急速", "瞬时", "涌动", "转瞬", "先发" ],
        [ "目光锐利", "远视", "警觉", "明察", "全视", "锐眼", "鹰眼", "不眠" ],
        [ "漫游", "游荡", "轻足", "远行", "阔步", "拓路", "不倦", "探路" ],
        [ "粉碎", "破碎", "猛砸", "毁灭", "碎骨", "劈颅", "锤击", "伐倒" ]
    ],
    // Demon names for LEGENDARY rings (index = StatID). Name origins —
    // see DEMONS.txt in the mod root (Goetia / Enoch / Job / de Plancy).
    StatDemon = [
        [ "阿加雷斯", "奥罗巴斯", "伊波斯", "谢米哈扎", "别西卜", "阿德拉梅莱克" ],
        [ "福拉斯", "布埃尔", "贝希摩斯" ],
        [ "马尔巴斯", "布埃尔", "贝希摩斯", "利蒙" ],
        [ "西雷", "加阿普", "巴钦" ],
        [ "马尔乔西亚斯", "埃利戈斯", "福卡斯", "阿撒兹勒", "加德里尔", "摩洛克" ],
        [ "马尔法斯", "维因", "哈尔法斯", "利维坦" ],
        [ "莱拉杰", "西米耶斯", "安德雷阿尔福斯" ],
        [ "巴力", "巴兰", "格拉西亚-拉博拉斯" ],
        [ "安德拉斯", "萨布诺克", "维帕", "阿拉斯托", "卡斯德耶", "阿巴顿" ],
        [ "弗弗尔", "格拉西亚-拉博拉斯", "贝希摩斯", "沙潘" ],
        [ "艾姆", "豪雷斯", "安德拉斯", "阿巴顿", "摩洛克", "沙潘", "埃泽基尔" ],
        [ "加阿普", "巴钦", "西雷" ],
        [ "安德罗马利乌斯", "布内", "福拉斯", "利蒙" ],
        [ "贝利亚尔", "福卡洛", "阿斯塔罗斯", "别西卜", "利维坦", "谢米哈扎" ],
        [ "萨布诺克", "贝里斯", "哈尔法斯", "阿撒兹勒", "加德里尔", "利维坦" ],
        [ "西雷", "巴钦" ],
        [ "瓦萨戈", "沙克斯", "巴巴托斯", "科卡比尔", "巴拉基尔", "尼巴斯", "佩努姆" ],
        [ "巴钦", "加阿普", "西雷", "比弗隆斯" ],
        [ "阿巴顿", "弗弗尔", "贝希摩斯", "摩洛克", "萨布诺克" ]
    ],
    StatIcon = [
        "ui/icons/bravery.png", "ui/icons/fatigue.png",
        "ui/icons/health.png", "ui/icons/initiative.png",
        "ui/icons/melee_skill.png", "ui/icons/melee_defense.png",
        "ui/icons/ranged_skill.png", "ui/icons/ranged_defense.png",
        "ui/icons/special.png", "ui/icons/regular_damage.png",
        "ui/icons/regular_damage.png", "ui/icons/fatigue.png",
        "ui/icons/fatigue.png", "ui/icons/special.png",
        "ui/icons/special.png", "ui/icons/special.png", "ui/icons/special.png",
        "ui/icons/fatigue.png",
        "ui/icons/regular_damage.png"
    ],
    StatLabel = [
        "决心", "疲劳值上限", "生命值", "主动值",
        "近战技能", "近战防御",
        "远程技能", "远程防御",
        "命中头部概率", "最小伤害", "最大伤害",
        "技能疲劳消耗", "每回合疲劳恢复",
        "触及距离", "物理护甲", "行动点", "视野",
        "移动疲劳消耗",
        "粉碎重击"
    ],
    StatIsPercent = [
        false, false, false, false, false, false, false, false,
        true,  false, false, true,  false, false, true,  false, false,
        false,
        true
    ],
    StatIsNegativeDisplay = [
        false, false, false, false, false, false, false, false,
        false, false, false, true,  false, false, false, false, false,
        true,
        false
    ],
    StatValuePerUnit = [
        200, 150, 100, 180, 400, 380, 380, 360,
        800, 350, 350, 600, 900, 1500, 250, 4000, 600,
        1000,
        800      // Crushing Blow: 5% → 4000, как +1 ОД
    ],

    // ════════════════════════════════════════════════════════
    //  LIFECYCLE
    // ════════════════════════════════════════════════════════

    function create()
    {
        this.accessory.create();

        this.m.ID                   = "accessory.bp_ring";
        this.m.SlotType             = this.Const.ItemSlot.Accessory;
        this.m.IsDroppedAsLoot      = true;
        this.m.IsChangeableInBattle = false;

        this.m.Properties = [];
        this.m.Appraised  = false;
        // Clear per-instance provenance before assigning the new source.
        // A stale value here would make a newly dropped ring claim it
        // belonged to whichever enemy produced an earlier ring.
        this.m.Source     = "";
        this.m.Skin       = this.Math.rand(0, this.SkinCount - 1);
        this.m.Rarity     = this._weightedRoll(this.RarityWeights);

        this._rebuild();
    }

    // Перекат редкости болванки по таблице источника (мобы).
    function rollRarityWith( _weights )
    {
        if (this.m.Appraised) { return; }
        this.m.Rarity = this._weightedRoll(_weights);
    }

    // Создание сразу оцененного кольца (лут боссов).
    function setupAppraised( _skin, _rarity )
    {
        this.m.Skin   = _skin;
        this.m.Rarity = _rarity;
        this.appraise();
    }

    // Remember who dropped the ring (name of the slain enemy).
    // On a BLANK the name is stored silently and is NOT shown until
    // appraised. On an already-appraised ring this rebuilds the
    // description with the "belonged to ..." note right away.
    // Call BEFORE setupAppraised() so a boss ring gets the source
    // baked into its description on the first build.
    function setSource( _name )
    {
        this.m.Source = (_name == null) ? "" : _name;
        if (this.m.Appraised) { this._buildDescription(); }
    }

    // Раскрытие болванки (вызывает Свиток Оценки). Меняет кольцо
    // НА МЕСТЕ — предмет не пересоздаётся, слот не трогается.
    function appraise()
    {
        if (this.m.Appraised) { return; }
        this.m.Appraised   = true;
        this.m.ShopPriceOffset = 0;
        this.m.NameVariant = this.Math.rand(0, 1);
        this.m.PrefixIdx   = this.Math.rand(0, 99);
        this.m.SuffixIdx   = this.Math.rand(0, 99);
        this.m.DemonIdx    = this.Math.rand(0, 99);
        this.m.Properties  = this.rollPropertiesForRarity(this.m.Rarity);
        this._rebuild();
        // Если кольцо уже надето — выдать/обновить эффект выносливости.
        // (добавление навыка тут же обновляет UI выносливости)
        this._syncFatigueEffect();
        this._syncFinesseEffect();
        this._syncTravelEffect();
        this._syncCrushingEffect();
    }

    function isAppraised() { return this.m.Appraised; }

    // ════════════════════════════════════════════════════════
    //  BAIT PRICE IN SHOP
    // ════════════════════════════════════════════════════════

    // Random offset in [_min, _max], step 10.
    // Called by the alchemist shop after fillStash.
    function rollShopPriceOffset( _min, _max )
    {
        this.m.ShopPriceOffset = this.Math.rand(_min / 10, _max / 10) * 10;
    }

    function clearShopPriceOffset() { this.m.ShopPriceOffset = 0; }

    // Buy price = regular shop price + offset, rounded to 10.
    // • a ring the player sold (IsSold) is bought back at its sell
    //   price, as in vanilla, without the offset;
    // • the buy price never drops below the sell price —
    //   otherwise "buy cheap, sell back for more" becomes possible.
    function getBuyPrice()
    {
        local basePrice = this.accessory.getBuyPrice();
        if (this.m.ShopPriceOffset == 0) { return basePrice; }
        if (("IsSold" in this.m) && this.m.IsSold) { return basePrice; }

        local p = (basePrice + this.m.ShopPriceOffset).tointeger();
        p = ((p + 5) / 10) * 10;                        // round to 10

        local floor = this.getSellPrice().tointeger();
        floor = ((floor + 9) / 10) * 10;                // round up to 10
        if (p < floor) { p = floor; }
        return p;
    }

    // Суммарная прибавка к выносливости от свойств кольца.
    function getFatigueTotal()
    {
        if (!this.m.Appraised) { return 0; }
        local f = 0;
        foreach( p in this.m.Properties )
        {
            if (p.StatID == 1) { f += p.Value; }
        }
        return f;
    }

    // Total skill fatigue cost reduction from ring properties (StatID 11).
    function getFinesseTotal()
    {
        if (!this.m.Appraised) { return 0; }
        local f = 0;
        foreach( p in this.m.Properties )
        {
            if (p.StatID == 11) { f += p.Value; }
        }
        return f;
    }

    // Total travel fatigue reduction per tile from ring properties (StatID 17).
    function getTravelTotal()
    {
        if (!this.m.Appraised) { return 0; }
        local f = 0;
        foreach( p in this.m.Properties )
        {
            if (p.StatID == 17) { f += p.Value; }
        }
        return f;
    }

    function getCrushingChance()
    {
        if (!this.m.Appraised) { return 0; }
        foreach( p in this.m.Properties )
        {
            if (p.StatID == 18) { return p.Value; }
        }
        return 0;
    }

    // ── Эффект выносливости (lifecycle) ──────────────────────
    //  Выносливость выдаётся скрытым статус-эффектом, а не через
    //  onUpdateProperties — так UI обновляется сразу. Эффект без
    //  состояния: величину читает из самого кольца.

    function _getWearer()
    {
        // Контейнер и актёр — слабые ссылки. У трупа (например, когда зомби
        // восстаёт и вещи переносятся с трупа) актёра уже нет или это не
        // живой персонаж — тогда эффекты кольца трогать некому.
        try
        {
            local c = this.getContainer();
            if (c == null || c.isNull()) { return null; }
            local actor = c.getActor();
            if (actor == null) { return null; }
            try { if (actor.isNull()) { return null; } } catch (e2) {}
            if (actor.getSkills() == null) { return null; }
            return actor;
        }
        catch (e) {}
        return null;
    }

    function _removeFatigueEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_fatigue") != null)
        {
            skills.removeByID("effects.bp_ring_fatigue");
        }
    }

    // Снять старый эффект и выдать свежий — пересоздание навыка
    // дёргает пересчёт характеристик с обновлением UI.
    function _syncFatigueEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }   // кольцо не надето (напр. лут босса)
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_fatigue") != null)
        {
            skills.removeByID("effects.bp_ring_fatigue");
        }
        if (this.m.Appraised)
        {
            skills.add(this.new(
                "scripts/skills/effects/bp_ring_fatigue_effect"));
        }
    }

    // ── Skill fatigue cost effect (lifecycle) ─────────────────
    //  FatigueCostMult lives on each ACTIVE SKILL, not on character
    //  properties _p. It must be applied in onAfterUpdate (same
    //  pattern as Finesse in Reforged). Isolated in the hidden
    //  effect bp_ring_finesse_effect.

    function _removeFinesseEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_finesse") != null)
        {
            skills.removeByID("effects.bp_ring_finesse");
        }
    }

    // Add only when the ring has StatID 11.
    function _syncFinesseEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_finesse") != null)
        {
            skills.removeByID("effects.bp_ring_finesse");
        }
        if (this.m.Appraised && this.getFinesseTotal() > 0)
        {
            skills.add(this.new(
                "scripts/skills/effects/bp_ring_finesse_effect"));
        }
    }

    // ── Travel fatigue effect (lifecycle) ────────────────────
    //  Same pattern as Finesse: a hidden effect applies the bonus in
    //  onAfterUpdate (after perks like Opportunist have added their
    //  own MovementFatigueCostAdditional) and clamps it so that the
    //  cheapest tile never costs less than 0 Fatigue.

    function _removeTravelEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_travel") != null)
        {
            skills.removeByID("effects.bp_ring_travel");
        }
    }

    // Add only when the ring has StatID 17.
    function _syncTravelEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_travel") != null)
        {
            skills.removeByID("effects.bp_ring_travel");
        }
        if (this.m.Appraised && this.getTravelTotal() > 0)
        {
            skills.add(this.new(
                "scripts/skills/effects/bp_ring_travel_effect"));
        }
    }

    // ── Crushing Blow effect (lifecycle) ─────────────────────
    //  Hidden effect bp_ring_crushing_effect rolls the chance on each
    //  weapon attack. Added only when the ring has StatID 18.

    function _removeCrushingEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_crushing") != null)
        {
            skills.removeByID("effects.bp_ring_crushing");
        }
    }

    function _syncCrushingEffect()
    {
        local actor = this._getWearer();
        if (actor == null) { return; }
        local skills = actor.getSkills();
        if (skills == null) { return; }
        if (skills.getSkillByID("effects.bp_ring_crushing") != null)
        {
            skills.removeByID("effects.bp_ring_crushing");
        }
        if (this.m.Appraised && this.getCrushingChance() > 0)
        {
            skills.add(this.new(
                "scripts/skills/effects/bp_ring_crushing_effect"));
        }
    }

    function onEquip()
    {
        this.accessory.onEquip();
        this._syncFatigueEffect();
        this._syncFinesseEffect();
        this._syncTravelEffect();
        this._syncCrushingEffect();
    }

    function onUnequip()
    {
        this._removeFatigueEffect();
        this._removeFinesseEffect();
        this._removeTravelEffect();
        this._removeCrushingEffect();
        this.accessory.onUnequip();
    }

    function _rebuild()
    {
        this._applyIcon();
        this._buildName();
        this._buildValue();
        this._buildDescription();
    }

    // ════════════════════════════════════════════════════════
    //  ДВИЖОК РОЛЛА СВОЙСТВ
    // ════════════════════════════════════════════════════════

    function rollPropertiesForRarity( _rarity )
    {
        local result  = [];
        local usedIDs = [];

        if (_rarity == 0)
        {
            // Magic: 1-2 свойства из band3
            this._addProps(result, usedIDs, 3, this.Math.rand(1, 2), "normal");
        }
        else if (_rarity == 1)
        {
            // Rare: 2 из band3 (повыше) + шанс 1 из band2 (пониже)
            this._addProps(result, usedIDs, 3, 2, "high");
            if (this.Math.rand(1, 100) <= this.RareBand2Chance)
            {
                this._addProps(result, usedIDs, 2, 1, "low");
            }
        }
        else
        {
            // Legendary: 1-2 band3 (лучшее) + 1-2 band2 (хорошее)
            //            + 1-3 band1 — итого 3-7.
            //  band1: 1 всегда + независимые броски 35% и 5%
            //  (Band1ExtraChances). Reach в общем пуле.
            this._addProps(result, usedIDs, 3, this.Math.rand(1, 2), "best");
            this._addProps(result, usedIDs, 2, this.Math.rand(1, 2), "high");

            local band1Count = 1;
            foreach( chance in this.Band1ExtraChances )
            {
                if (this.Math.rand(1, 100) <= chance) { band1Count = ++band1Count; }
            }
            this._addProps(result, usedIDs, 1, band1Count, "normal");
        }

        return result;
    }

    function _addProps( _result, _usedIDs, _band, _count, _quality )
    {
        local pool     = this._bandPool(_band);
        local added    = 0;
        local attempts = 0;
        while (added < _count && attempts < 80)
        {
            attempts = ++attempts;
            local entry = pool[this.Math.rand(0, pool.len() - 1)];
            if (_usedIDs.find(entry.S) != null) { continue; }

            _result.push({
                StatID = entry.S,
                Value  = this._rollValue(entry.Min, entry.Max, _quality),
                Band   = _band
            });
            _usedIDs.push(entry.S);
            added = ++added;
        }
    }

    function _bandPool( _band )
    {
        if (_band == 3) { return this.Band3Pool; }
        if (_band == 2) { return this.Band2Pool; }
        return this.Band1Pool;
    }

    // low — min из 2, normal — 1, high — max из 2, best — max из 3
    function _rollValue( _min, _max, _quality )
    {
        local a = this.Math.rand(_min, _max);
        if (_quality == "normal") { return a; }
        local b = this.Math.rand(_min, _max);
        if (_quality == "low")  { return a < b ? a : b; }
        if (_quality == "high") { return a > b ? a : b; }
        local c = this.Math.rand(_min, _max);
        local hi = a > b ? a : b;
        return hi > c ? hi : c;
    }

    function _weightedRoll( _weights )
    {
        local total = 0;
        foreach( w in _weights ) { total += w; }
        local r   = this.Math.rand(1, total);
        local acc = 0;
        for( local i = 0; i < _weights.len(); i = ++i )
        {
            acc += _weights[i];
            if (r <= acc) { return i; }
        }
        return 0;
    }

    // ════════════════════════════════════════════════════════
    //  ПРОИЗВОДНЫЕ ПОЛЯ
    // ════════════════════════════════════════════════════════

    function _applyIcon()
    {
        // m.Icon — путь ОТНОСИТЕЛЬНО gfx/ui/items/ (как у амулетов)
        local idx = (this.m.Skin + 1).tostring();
        local suffix = this.m.Appraised
                       ? this.RaritySkinSuffix[this.m.Rarity]
                       : "";
        this.m.Icon      = "accessory/ring_" + idx + suffix + ".png";
        this.m.IconLarge = "";
    }

    function _primaryStatID()
    {
        local best = this.m.Properties[0];
        foreach( p in this.m.Properties )
        {
            if (p.Band < best.Band) { best = p; }
        }
        return best.StatID;
    }

    function _buildName()
    {
        if (!this.m.Appraised || this.m.Properties.len() == 0)
        {
            this.m.Name = "戒指";
            return;
        }

        local prim = this._primaryStatID();
        local n    = this.m.Properties.len();

        // ── LEGENDARY: demon name (Goetia / apocrypha) ───────
        if (this.m.Rarity == 2)
        {
            local dList = this.StatDemon[prim];
            local demon = dList[this.m.DemonIdx % dList.len()];

            if (this.m.NameVariant == 0)
            {
                this.m.Name = "封印·" + demon;               // "Seal of Belial"
            }
            else
            {
                local pList  = this.StatPrefix[prim];
                local prefix = pList[this.m.PrefixIdx % pList.len()];
                this.m.Name  = prefix + "之戒·" + demon;    // "Commanding Ring of Belial"
            }
            return;
        }

        // ── MAGIC / RARE: suffix name ────────────────────────
        //  Animal suffixes appear only on Rare (variant 1); Magic is always abstract.
        local sList;
        if (this.m.Rarity == 1 && this.m.NameVariant == 1)
        {
            sList = this.StatAnimal[prim];
        }
        else
        {
            sList = this.StatSuffix[prim];
        }
        local suffix = sList[this.m.SuffixIdx % sList.len()];

        local raw;
        if (n == 1)
        {
            raw = "戒指·" + suffix;                           // "Ring of Marksmanship"
        }
        else
        {
            local pList  = this.StatPrefix[prim];
            local prefix = pList[this.m.PrefixIdx % pList.len()];
            raw = prefix + "之戒·" + suffix;                 // "Keen Ring of the Fox"
        }

        // Keep the name WITHOUT [color] tags — otherwise Nested Tooltips'
        // link parser breaks on a closing bracket (see getTooltip). The rarity
        // applied only in the getTooltip() title; the name stays clean.
        this.m.Name = raw;
    }

    function _buildValue()
    {
        if (!this.m.Appraised)
        {
            this.m.Value = 2500;   // болванка — фиксированная цена
            return;
        }
        local total = 0;
        foreach( p in this.m.Properties )
        {
            total += this.StatValuePerUnit[p.StatID] * p.Value;
        }
        total = (total * this.RarityValueMult[this.m.Rarity]).tointeger();
        this.m.Value = this.Math.max(300, total);
    }

    function _buildDescription()
    {
        if (!this.m.Appraised)
        {
            this.m.Description =
                "一枚刻有神秘铭文的戒指。未经鉴定者无法知晓它真正的属性。将戒指装备在佣兵的饰品栏，" +
                "再使用[color=#ffd87a]鉴定卷轴[/color]，即可揭示其中蕴藏的力量。";
            return;
        }
        local n = this.m.Properties.len();
        local desc =
            "一枚带有" + n.tostring() + "种魔法属性的戒指";

        // Who dropped this ring — part of the description sentence,
        // before the period. Only on an appraised ring (a blank
        // returns above).
        if (this.m.Source != null && this.m.Source.len() > 0)
        {
            desc += "，曾属于" + this.m.Source;
        }

        this.m.Description = desc + "。";
    }

    // ════════════════════════════════════════════════════════
    //  TOOLTIP
    // ════════════════════════════════════════════════════════

    function getTooltip()
    {
        if (!this.m.Appraised)
        {
            return [
                {
                    id   = 1,
                    type = "title",
                    text = "戒指（属性未知）"
                },
                { id = 2,  type = "description", text = this.getDescription() },
                { id = 66, type = "text",        text = this.getValueString() },
                { id = 3,  type = "image",       image = this.getIcon() },
                {
                    id   = 10,
                    type = "hint",
                    icon = "ui/icons/special.png",
                    text = "使用卷轴鉴定这枚戒指，揭示其属性"
                }
            ];
        }

        local pos   = "[color=" + this.Const.UI.Color.PositiveValue + "]";
        local neg   = "[color=#ff9966]";
        local close = "[/color]";

        local result = [
            {
                id   = 1,
                type = "title",
                // цвет редкости — только здесь, в заголовке; m.Name остаётся чистым
                text = "[color=" + this.RarityColor[this.m.Rarity] + "]"
                       + this.m.Name + "[/color]"
            },
            { id = 2,  type = "description", text = this.m.Description },
            { id = 66, type = "text",        text = this.getValueString() },
            { id = 3,  type = "image",       image = this.getIcon() }
        ];

        local sorted = clone this.m.Properties;
        sorted.sort(function(a, b) { return b.Band <=> a.Band; });

        local lineID = 10;
        foreach( p in sorted )
        {
            local id  = p.StatID;
            local val = p.Value;
            local valStr;

            // StatID 17 — phrase like Hardened's encumbrance line:
            // "Travelling costs -2 Fatigue per tile" (a bonus → green).
            // StatID 18 — Crushing Blow: describe the proc.
            if (id == 18)
            {
                result.push({
                    id   = lineID,
                    type = "text",
                    icon = this.StatIcon[id],
                    text = "每次武器攻击有 " + pos + val + "%" + close + " 的概率触发："
                           + "[color=#ffd87a]粉碎重击[/color]——这一击额外造成相当于目标当前生命值 "
                           + pos + "10%" + close + " 的武器伤害。未命中时失效。不与其他粉碎重击来源叠加。"
                });
                lineID = ++lineID;
                continue;
            }

            if (id == 17)
            {
                result.push({
                    id   = lineID,
                    type = "text",
                    icon = this.StatIcon[id],
                    text = this.StatLabel[id] + " " + pos + "-" + val + close
                           + " 疲劳/移动一格"
                });
                lineID = ++lineID;
                continue;
            }

            if (this.StatIsNegativeDisplay[id])
            {
                valStr = neg + "-" + val + (this.StatIsPercent[id] ? "%" : "") + close + " ";
            }
            else if (this.StatIsPercent[id])
            {
                valStr = pos + "+" + val + "%" + close + " ";
            }
            else
            {
                valStr = pos + "+" + val + close + " ";
            }

            result.push({
                id   = lineID,
                type = "text",
                icon = this.StatIcon[id],
                text = valStr + this.StatLabel[id]
            });
            lineID = ++lineID;
        }

        return result;
    }

    function playInventorySound( _eventType )
    {
        this.Sound.play("sounds/items/ring.wav",
                        this.Const.Sound.Volume.Inventory);
    }

    // ════════════════════════════════════════════════════════
    //  ПРИМЕНЕНИЕ СТАТОВ
    // ════════════════════════════════════════════════════════

    function onUpdateProperties( _p )
    {
        this.accessory.onUpdateProperties(_p);

        if (!this.m.Appraised) { return; }   // болванка статов не даёт

        foreach( prop in this.m.Properties )
        {
            local id  = prop.StatID;
            local val = prop.Value;

            switch (id)
            {
            case 0:  _p.Bravery       += val; break;
            // StatID 1 — Fatigue. Выдаётся скрытым статус-эффектом
            // bp_ring_fatigue_effect (см. _syncFatigueEffect), а не
            // здесь — иначе обновление UI происходит только при
            // переоткрытии инвентаря. Тут — пропуск.
            case 1:  break;
            case 2:  _p.Hitpoints     += val; break;
            case 3:  _p.Initiative    += val; break;
            case 4:  _p.MeleeSkill    += val; break;
            case 5:  _p.MeleeDefense  += val; break;
            case 6:  _p.RangedSkill   += val; break;
            case 7:  _p.RangedDefense += val; break;
            // Шанс попасть в голову — _p.HitChance — массив по
            // частям тела; прибавляем к индексу головы (так же
            // делает скилл хедшота в Reforged).
            case 8:  _p.HitChance[this.Const.BodyPart.Head] += val; break;
            case 9:  _p.DamageRegularMin += val; break;
            case 10: _p.DamageRegularMax += val; break;
            case 11:
                // StatID 11 — skill fatigue cost reduction.
                // Applied by the hidden effect bp_ring_finesse_effect
                // (onAfterUpdate → skill.m.FatigueCostMult *= mult).
                // FatigueCostMult lives on each active skill, not on
                // character properties _p, so nothing to do here.
                break;
            case 12: _p.FatigueRecoveryRate += val; break;
            case 13: _p.Reach += 1; break;
            // Физброня. _p.ArmorMult — массив множителей [тело, шлем].
            // Умножаем оба элемента → +val% к броне тела и шлема.
            case 14:
                _p.ArmorMult[0] *= (1.0 + val / 100.0);
                _p.ArmorMult[1] *= (1.0 + val / 100.0);
                break;
            case 15: _p.ActionPoints += val; break;   // Очки действия
            case 16: _p.Vision += val; break;         // Обзор
            // StatID 17 — Travelling costs. Applied by the hidden effect
            // bp_ring_travel_effect (onAfterUpdate, clamped at 0 per
            // cheapest tile), so nothing to do here.
            case 17: break;
            // StatID 18 — Crushing Blow. Hidden effect bp_ring_crushing_effect.
            case 18: break;
            }
        }
    }

    // ════════════════════════════════════════════════════════
    //  SERIALIZATION  (versioned for backward save compatibility)
    //    U8 0xFF (new-format marker) + U8 version
    //    U8 Skin / Rarity / Appraised / NameVariant
    //    U8 PrefixIdx / SuffixIdx
    //    String Source (name of the dropping enemy, "" if none)
    //    U8 count
    //    loop: U8 StatID, U8 Value, U8 Band
    //
    //  Old format (no marker): first byte = Skin (0..18). Such rings
    //  load without Source → Source = "unknown enemy".
    // ════════════════════════════════════════════════════════

    function onSerialize( _out )
    {
        this.accessory.onSerialize(_out);

        // New-format marker. In the old format the first field was
        // Skin (always 0..18), so 255 at this position is impossible
        // in an old save — onDeserialize tells the formats apart by it.
        _out.writeU8(255);
        _out.writeU8(2);          // ring format version (2 = with DemonIdx)

        _out.writeU8(this.m.Skin);
        _out.writeU8(this.m.Rarity);
        _out.writeU8(this.m.Appraised ? 1 : 0);
        _out.writeU8(this.m.NameVariant);
        _out.writeU8(this.m.PrefixIdx);
        _out.writeU8(this.m.SuffixIdx);
        _out.writeU8(this.m.DemonIdx);
        _out.writeString(this.m.Source != null ? this.m.Source : "");
        _out.writeU8(this.m.Properties.len());
        foreach( p in this.m.Properties )
        {
            _out.writeU8(p.StatID);
            _out.writeU8(p.Value);
            _out.writeU8(p.Band);
        }
    }

    function onDeserialize( _in )
    {
        this.accessory.onDeserialize(_in);

        // First byte: 255 → new format (with version and Source),
        // otherwise it's the old format and the byte read is Skin.
        local first = _in.readU8();
        if (first == 255)
        {
            local version = _in.readU8();   // 1 = without DemonIdx, 2 = with DemonIdx
            this.m.Skin        = _in.readU8();
            this.m.Rarity      = _in.readU8();
            this.m.Appraised   = _in.readU8() == 1;
            this.m.NameVariant = _in.readU8();
            this.m.PrefixIdx   = _in.readU8();
            this.m.SuffixIdx   = _in.readU8();
            this.m.DemonIdx    = (version >= 2) ? _in.readU8() : 0;
            this.m.Source      = _in.readString();
            // v3 was written only by 1.2 (extra I32 price offset).
            // Read and discard — the ring stays as it was.
            if (version >= 3) { _in.readI32(); }
        }
        else
        {
            // Old ring (save from before versioning). It had no Source
            // field — substitute a placeholder; it shows in an appraised
            // ring's description as "belonged to unknown enemy".
            this.m.Skin        = first;
            this.m.Rarity      = _in.readU8();
            this.m.Appraised   = _in.readU8() == 1;
            this.m.NameVariant = _in.readU8();
            this.m.PrefixIdx   = _in.readU8();
            this.m.SuffixIdx   = _in.readU8();
            this.m.DemonIdx    = 0;
            this.m.Source      = "未知敌人";
        }

        // Save compatibility: if the stored skin is outside the current
        // design set (a save with more designs opened on a build with a
        // smaller SkinCount) bring it back into range so the icon still
        // resolves. Older saves (fewer designs) are unaffected.
        if (this.m.Skin >= this.SkinCount)
        {
            this.m.Skin = this.m.Skin % this.SkinCount;
        }

        local count = _in.readU8();
        this.m.Properties = [];
        for( local i = 0; i < count; i = ++i )
        {
            this.m.Properties.push({
                StatID = _in.readU8(),
                Value  = _in.readU8(),
                Band   = _in.readU8()
            });
        }
        // Переезд старых колец: снижение усталости навыков (StatID 11) раньше роллилось от 1%,
        // теперь минимум 5% — поднимаем старые значения до нового минимума.
        foreach( p in this.m.Properties )
        {
            if (p.StatID == 11 && p.Value < 5) { p.Value = 5; }
        }
        if (this.DebugLog)
        {
            ::logInfo("BP_jewelry: ring loaded, first=" + first
                + " skin=" + this.m.Skin + " rarity=" + this.m.Rarity
                + " appraised=" + this.m.Appraised
                + " props=" + this.m.Properties.len());
        }
        this._rebuild();
    }
});
