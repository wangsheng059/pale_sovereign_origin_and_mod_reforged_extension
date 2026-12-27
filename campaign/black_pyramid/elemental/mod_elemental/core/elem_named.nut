// ============================================================
// Elemental Reforged — Named elemental weapons, v4 (name-based)
//
// ЗАЧЕМ. Старая система хранила стихию во флагах предмета (item.m.Flags),
// которые ваниль не сохраняет. Отсюда store, UID, переролл в create(),
// очистка при загрузке — и «мерцание» стихии после загрузки.
//
// НОВАЯ СИСТЕМА. Стихия записана В САМОМ ИМЕНИ оружия особой фразой-маркером.
// Имя именного оружия ваниль сохраняет сама, поэтому:
//   • никаких флагов, store, UID и проверок «уже роллили»;
//   • всё, что нужно для боя и тултипа, ВЫЧИСЛЯЕТСЯ из имени и текущего
//     урона оружия — одинаково до и после любой загрузки;
//   • ролл в create() при загрузке безвреден: onDeserialize затирает имя
//     сохранённым, и стихия снова читается из него.
//
// Маркер = стихия + ранг (1..3). Ранг задаёт % от урона оружия и скорость
// накопления стаков. Вторая стихия — отдельная фраза (всегда «мелкая»).
// Фразы НЕ пересекаются со словами старой системы (config/naming.nut),
// поэтому старое оружие никогда не будет прочитано как новое.
//
// EN: "<Маркер> <Основа>[ <Вторая>]"   (Smouldering Reaver of the Long Winter)
// RU: "<Основа> <маркер>[ <вторая>]"   (Рассекатель тлеющего жара и долгой зимы)
// В русском маркер — хвост в родительном падеже: род согласовывать не нужно.
// Имя пишется на языке, активном при создании; читаются оба языка всегда.
// ============================================================

::Elemental.Named <- {
    // [ранг 1, ранг 2, ранг 3]
    Tier = {
        Fire    = { EN = ["Smouldering",  "Fire-kissed",   "Hellforged"],
                    RU = ["тлеющего жара", "живого пламени", "адского горна"],
                    ZH = ["余烬·", "焰吻·", "狱火铸·"] },
        Ice     = { EN = ["Rime-touched", "Winter-forged", "Deathcold"],
                    RU = ["первого инея",  "зимней стали",   "вечной мерзлоты"],
                    ZH = ["霜触·", "冬铸·", "死寒·"] },
        Thunder = { EN = ["Crackling",    "Storm-forged",  "Heaven-struck"],
                    RU = ["далёкой грозы", "кованой бури",   "небесного гнева"],
                    ZH = ["雷鸣·", "风暴铸·", "天殛·"] }
    },
    // Вторая стихия
    Second = {
        Fire    = { EN = "of the Pyre",        RU = "и погребального костра", ZH = "·葬火" },
        Ice     = { EN = "of the Long Winter", RU = "и долгой зимы",          ZH = "·长冬" },
        Thunder = { EN = "of the Thunderhead", RU = "и грозовой тучи",        ZH = "·雷云" }
    },

    TierPct       = [10, 20, 30],    // % от min/max урона оружия
    TierThreshold = [120, 100, 80],  // скорость стаков (меньше = быстрее)
    TierWeights   = [60, 30, 10],    // шанс ранга при ролле
    SecondChance  = 15,              // шанс второй стихии
    SecondPct     = 10               // вторая стихия всегда «мелкая»
};

// ── Ролл при создании оружия (меняет только имя) ─────────────
::Elemental.rollNamedElement <- function( _weapon )
{
    if (::Math.rand(1, 100) > _weapon.getElemChance()) return;

    local N = ::Elemental.Named;
    local elements = ["Fire", "Ice", "Thunder"];
    local primary = elements[::Math.rand(0, 2)];

    local r = ::Math.rand(1, 100), tier = 0, acc = 0;
    foreach (i, w in N.TierWeights) { acc += w; if (r <= acc) { tier = i; break; } }

    local second = null;
    if (::Math.rand(1, 100) <= N.SecondChance)
    {
        local opts = [];
        foreach (e in elements)
        {
            if (e == primary) continue;
            if ((primary == "Fire" && e == "Ice") || (primary == "Ice" && e == "Fire")) continue;
            opts.push(e);
        }
        if (opts.len() > 0) second = opts[::Math.rand(0, opts.len() - 1)];
    }

    // Основа имени — из тех же поэтических таблиц, что и раньше.
    local names = ::Elemental.getNames();
    local typeKey = ::Elemental.getWeaponTypeKey(_weapon);
    local bases = (typeKey in names.Base) ? names.Base[typeKey] : names.Base["Unknown"];
    local isTwoHand = false;
    try { isTwoHand = _weapon.isItemType(::Const.Items.ItemType.TwoHanded); } catch(e) {}
    local pool = isTwoHand ? bases.TwoHand : bases.OneHand;
    local baseName = pool[::Math.rand(0, pool.len() - 1)];

    if (::Elemental.Lang == "ru")
        _weapon.m.Name = baseName + " " + N.Tier[primary].RU[tier] + (second != null ? " " + N.Second[second].RU : "");
    else if (::Elemental.Lang == "zh")
        _weapon.m.Name = N.Tier[primary].ZH[tier] + baseName + (second != null ? N.Second[second].ZH : "");
    else
        _weapon.m.Name = N.Tier[primary].EN[tier] + " " + baseName + (second != null ? " " + N.Second[second].EN : "");
};

// ── Разбор имени → { Primary, Tier, Second } или null ────────
::Elemental.parseNamedElement <- function( _name )
{
    if (_name == null || _name.len() == 0) return null;
    local N = ::Elemental.Named;
    local res = null;

    foreach (e, t in N.Tier)
    {
        for (local i = 0; i < 3; i++)
        {
            if (_name.find(t.EN[i]) != null || _name.find(t.RU[i]) != null || _name.find(t.ZH[i]) != null)
            {
                res = { Primary = e, Tier = i, Second = null };
                break;
            }
        }
        if (res != null) break;
    }
    if (res == null) return null;

    foreach (e, s in N.Second)
    {
        if (e == res.Primary) continue;
        if (_name.find(s.EN) != null || _name.find(s.RU) != null || _name.find(s.ZH) != null) { res.Second = e; break; }
    }
    return res;
};

// ── Данные стихии нового оружия (вычисляются, не хранятся) ───
// Формат как у getWeaponElementalData, плюс Min / Max / Color.
::Elemental.getNamedElementData <- function( _item )
{
    try { if (!_item.isItemType(::Const.Items.ItemType.Named)) return null; } catch(e) { return null; }

    // Кузнец BP: имя, введённое игроком, стихией не считается
    // (иначе маркер можно было бы вписать вручную).
    try {
        if ("BPSmith" in ::getroottable() && "m" in _item && "Flags" in _item.m && _item.m.Flags != null
            && _item.m.Flags.has(::BPSmith.Keys.Name)) return null;
    } catch(e) {}

    local p = ::Elemental.parseNamedElement(_item.m.Name);
    if (p == null) return null;

    local N = ::Elemental.Named;
    local ret = { Damages = {}, Min = {}, Max = {}, Bonus = 0, HighPoolBonus = 0,
                  ThresholdMult = N.TierThreshold[p.Tier],
                  Color = ::Const.ElementInfo[p.Primary].Color };

    local parts = [[p.Primary, N.TierPct[p.Tier]]];
    if (p.Second != null) parts.push([p.Second, N.SecondPct]);

    foreach (part in parts)
    {
        local e = part[0], pct = part[1];
        local mn = ::Math.max(1, ::Math.round(_item.m.RegularDamage    * pct / 100.0));
        local mx = ::Math.max(mn, ::Math.round(_item.m.RegularDamageMax * pct / 100.0));
        ret.Min[e] <- mn;
        ret.Max[e] <- mx;
        ret.Damages[e] <- ::Math.round((mn + mx) / 2.0);
    }
    return ret;
};

// ============================================================
// Named elemental ARMOR / HELMETS (v4, same idea as weapons)
//
// Щит стихии записан маркером в ИМЕНИ брони/шлема. Маркер дописывается
// к ванильному имени предмета (EN — префикс, RU — хвост в род. падеже)
// в тот момент, когда ваниль это имя задаёт (setName).
// Из маркера вычисляются: стихия щита, размер щита, % поглощения.
//
// ТЕКУЩИЙ запас щита — боевое состояние. Он хранится в обычном члене
// экземпляра (НЕ флаг, НЕ сохраняется) и заполняется до максимума в
// начале каждого боя (см. onCombatStarted ниже). После загрузки щит полный.
// ============================================================

::Elemental.NamedArmor <- {
    Tier = {
        Fire    = { EN = ["Cinderwoven",  "Flamewarded",   "Salamander-blessed"],
                    RU = ["пепельного оберега", "огненной защиты", "благословения саламандры"],
                    ZH = ["烬织·", "焰护·", "火蜥佑·"] },
        Ice     = { EN = ["Frostwoven",   "Rimewarded",    "Glacier-blessed"],
                    RU = ["инеевого оберега",   "ледяной защиты",  "благословения ледника"],
                    ZH = ["霜织·", "霜护·", "冰川佑·"] },
        Thunder = { EN = ["Stormwoven",   "Thunderwarded", "Skyfire-blessed"],
                    RU = ["грозового оберега",  "громовой защиты", "благословения бури"],
                    ZH = ["雷织·", "雷护·", "天火佑·"] }
    },
    ArmorShield  = [40, 60, 80],   // макс. щит у брони по рангам
    HelmetShield = [20, 30, 40],   // макс. щит у шлема по рангам
    Absorb       = [40, 60, 80],   // % поглощения урона своей стихии
    TierWeights  = [60, 30, 10],
    Chance       = 10              // шанс щита на именной броне/шлеме
};

::Elemental.rollNamedArmorElement <- function( _item )
{
    local A = ::Elemental.NamedArmor;
    if (::Math.rand(1, 100) > A.Chance) return;

    local elements = ["Fire", "Ice", "Thunder"];
    local e = elements[::Math.rand(0, 2)];
    local r = ::Math.rand(1, 100), tier = 0, acc = 0;
    foreach (i, w in A.TierWeights) { acc += w; if (r <= acc) { tier = i; break; } }

    // Ванильная именная броня получает имя ЛЕНИВО: в randomizeValues() оно ещё
    // пустое, а задаётся позже через setName() (при экипировке или попадании в
    // обоз). Поэтому, если имени ещё нет, маркер откладывается и дописывается
    // в setName() (см. hooks/named_gear_randomize.nut).
    if (_item.m.Name == null || _item.m.Name.len() == 0)
    {
        _item.m.Elem_PendingMarker <- { Type = e, Tier = tier };
    }
    else
    {
        ::Elemental.decorateArmorName(_item, e, tier);
    }
};

// Дописывает маркер щита к имени (EN — префикс, RU — хвост).
::Elemental.decorateArmorName <- function( _item, _e, _tier )
{
    local A = ::Elemental.NamedArmor;
    local name = _item.m.Name;
    if (name == null) name = "";
    if (::Elemental.Lang == "ru")
        _item.m.Name = (name.len() > 0 ? name + " " : "") + A.Tier[_e].RU[_tier];
    else if (::Elemental.Lang == "zh")
        _item.m.Name = A.Tier[_e].ZH[_tier] + name;
    else
        _item.m.Name = A.Tier[_e].EN[_tier] + (name.len() > 0 ? " " + name : "");
};

::Elemental.parseNamedArmorElement <- function( _name )
{
    if (_name == null || _name.len() == 0) return null;
    foreach (e, t in ::Elemental.NamedArmor.Tier)
        for (local i = 0; i < 3; i++)
            if (_name.find(t.EN[i]) != null || _name.find(t.RU[i]) != null || _name.find(t.ZH[i]) != null)
                return { Type = e, Tier = i };
    return null;
};

// { ShieldMax, CurrentShield, Absorb, Type, Color, Traits, IsNamed } или null
::Elemental.getNamedArmorData <- function( _item )
{
    try { if (!_item.isItemType(::Const.Items.ItemType.Named)) return null; } catch(e) { return null; }
    local p = ::Elemental.parseNamedArmorElement(_item.m.Name);
    if (p == null) return null;

    local A = ::Elemental.NamedArmor;
    local isArmor = false;
    try { isArmor = _item.isItemType(::Const.Items.ItemType.Armor); } catch(e) {}
    local maxS = isArmor ? A.ArmorShield[p.Tier] : A.HelmetShield[p.Tier];

    if (!("Elem_ShieldCur" in _item.m)) _item.m.Elem_ShieldCur <- maxS.tofloat();
    local cur = ::Math.minf(_item.m.Elem_ShieldCur, maxS.tofloat());

    return { ShieldMax = maxS, CurrentShield = cur, Absorb = A.Absorb[p.Tier],
             Type = p.Type, Color = ::Const.ElementInfo[p.Type].Color, Traits = {}, IsNamed = true };
};

::logInfo("Elemental Reforged: named elemental weapons + armor v4 (name-based, no flags) loaded.");
