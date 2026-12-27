// ============================================================
// Elemental Reforged — Hook: named_weapon.randomizeValues
//
// Rules:
// 1. Max 2 elements, never 3
// 2. Fire+Ice forbidden (opposites)
// 3. Damage = % of weapon's own damage (min and max).
//    Ролл по той же схеме, что и Trusted Weapon в mod_legacy:
//      — два независимых процента в [WK_BONUS_PCT_MIN..WK_BONUS_PCT_MAX]
//        (по умолчанию 10..30; константы перетягиваются из Legacy,
//        если он установлен, иначе фоллбэк [10..30]);
//      — меньший процент идёт на min-урон, больший — на max-урон;
//      — оба применяются к живым m.RegularDamage / m.RegularDamageMax
//        оружия (Reforged/Legacy/моды могут менять эти поля — мы
//        масштабируемся под актуальное значение).
// 4. Diablo 2 naming: Prefix (higher) + base name + Suffix (lower)
//
// Valid combos: Fire+Thunder, Ice+Thunder, single any
//
// Шанс задаётся через getElemChance() — переопределяется
// для конкретных типов оружия (напр. гоблинское: 5%).
// ============================================================

// ── Базовый getElemChance объявляется ОДИН раз на родителе. ───
// Потомки наследуют его штатным механизмом Squirrel-классов.
// Раньше это объявление стояло внутри hookTree — из-за чего
// Modern Hooks пытался добавить getElemChance к каждому потомку
// через оператор `<-`, а потом индивидуальные хуки на гоблинские
// оружия делали то же самое → warnings "function already exists".
::Elemental.HooksMod.hook("scripts/items/weapons/named/named_weapon", function(q) {
    q.getElemChance <- function() { return 10; }
});

// ── v4: стихия только в ИМЕНИ (см. core/elem_named.nut) ─────
// Старый ролл (флаги Elem_*, Elem_WeaponRolled) ОТКЛЮЧЁН: новое оружие
// со старыми флагами больше не создаётся. Уже существующее старое
// стихийное оружие читается по-прежнему из своих флагов — как есть.
//
// Защита от двойного вызова randomizeValues() в create() (некоторые
// именные предметы вызывают его повторно после правки базовых статов):
// обычный член экземпляра, НЕ флаг и НЕ сохраняется — при загрузке
// имя всё равно перезапишет onDeserialize.
::Elemental.HooksMod.hookTree("scripts/items/weapons/named/named_weapon", function(q) {

    q.randomizeValues = @(__original) function()
    {
        __original();

        if ("Elem_NameRolled" in this.m) return;
        this.m.Elem_NameRolled <- true;

        ::Elemental.rollNamedElement(this);
    };

    q.onDeserialize = @(__original) function( _in )
    {
        __original(_in);
        ::Elemental.migrateLegacyEnglishElementName(this);
    };
});

::Elemental.migrateLegacyEnglishElementName <- function( _item )
{
    try
    {
        if (_item == null || ::Elemental.Lang != "zh") return;
        if ("BPSmith" in ::getroottable() && "m" in _item && "Flags" in _item.m && _item.m.Flags != null && _item.m.Flags.has(::BPSmith.Keys.Name))
            return;
        local name = _item.m.Name;
        if (name == null || name.len() == 0) return;

        local N = ::Elemental.Named;
        foreach (e, t in N.Tier)
        {
            for (local i = 0; i < 3; ++i)
            {
                local pfx = t.EN[i] + " ";
                if (name.find(pfx) == 0)
                {
                    name = t.ZH[i] + name.slice(pfx.len());
                    break;
                }
            }
        }
        foreach (e, s in N.Second)
        {
            local sfx = " " + s.EN;
            local idx = name.find(sfx);
            if (idx != null)
                name = name.slice(0, idx) + s.ZH + name.slice(idx + sfx.len());
        }
        if ("NamedArmor" in ::Elemental)
        {
            foreach (e, t in ::Elemental.NamedArmor.Tier)
            {
                for (local i = 0; i < 3; ++i)
                {
                    local apfx = t.EN[i] + " ";
                    if (name.find(apfx) == 0)
                    {
                        name = t.ZH[i] + name.slice(apfx.len());
                        break;
                    }
                }
            }
        }
        _item.m.Name = name;
    }
    catch (err) {}
};

// ── Гоблинское оружие: шанс 5% ───────────────────────────────
// Переопределяем getElemChance() на уровне самого класса.
// На момент выполнения этого хука слот getElemChance в гоблинских
// классах ещё не создан (он есть только в ancestor named_weapon),
// поэтому здесь корректный оператор — `<-` (добавить собственный
// слот, перекрывающий унаследованный).
local goblinWeaponPaths = [
    "scripts/items/weapons/named/named_goblin_falchion",
    "scripts/items/weapons/named/named_goblin_heavy_bow",
    "scripts/items/weapons/named/named_goblin_pike",
    "scripts/items/weapons/named/named_goblin_spear"
];

foreach (path in goblinWeaponPaths)
{
    ::Elemental.HooksMod.hook(path, function(q) {
        q.getElemChance <- function() { return 1; }
    });
}
