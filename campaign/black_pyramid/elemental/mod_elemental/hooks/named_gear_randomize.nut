// ============================================================
// Elemental Reforged — named armor / helmets, v4
//
// Щит стихии теперь записан маркером в ИМЕНИ предмета
// (см. core/elem_named.nut). Старый ролл (флаги Elem_ShieldMax,
// Elem_GearRolled и т. д.) ОТКЛЮЧЁН — новых таких предметов не будет.
// Уже существующая старая броня читается из своих флагов, как есть.
// ============================================================

local function hookNamedGearRandomize(q)
{
    q.randomizeValues = @(__original) function()
    {
        __original();

        // Защита от повторного вызова в create(): член экземпляра,
        // НЕ флаг и НЕ сохраняется (при загрузке имя перезапишет onDeserialize).
        if ("Elem_NameRolled" in this.m) return;
        this.m.Elem_NameRolled <- true;

        ::Elemental.rollNamedArmorElement(this);
    };

    // Ваниль задаёт имя лениво (onEquip / onAddedToStash → setName), только
    // если оно пустое. Отложенный маркер дописывается именно здесь.
    q.setName = @(__original) function( _name )
    {
        __original(_name);
        if (!("Elem_PendingMarker" in this.m)) return;
        local p = this.m.Elem_PendingMarker;
        delete this.m.Elem_PendingMarker;
        ::Elemental.decorateArmorName(this, p.Type, p.Tier);
    };

    // При загрузке create() снова роллит и может оставить «призрачный»
    // отложенный маркер. Имя приходит из сохранения (без setName), поэтому
    // такой маркер убираем — иначе он прилип бы к имени при следующем setName().
    q.onDeserialize = @(__original) function( _in )
    {
        __original(_in);
        if ("Elem_PendingMarker" in this.m) delete this.m.Elem_PendingMarker;
        if ("migrateLegacyEnglishElementName" in ::Elemental)
            ::Elemental.migrateLegacyEnglishElementName(this);
    };
}

foreach (path in ["scripts/items/armor/named/named_armor", "scripts/items/helmets/named/named_helmet"])
{
    ::Elemental.HooksMod.hookTree(path, hookNamedGearRandomize);
}

// ── Щит заполняется до максимума в начале каждого боя ────────
// (и для новой, и для старой брони: восстановление щита раньше
// обещалось в тултипе, но нигде не было реализовано).
local function hookShieldRefill(q)
{
    q.onCombatStarted = @(__original) function()
    {
        __original();
        try { ::Elemental.refillArmorShield(this); } catch(e) {}
    };
}

::Elemental.HooksMod.hook("scripts/items/armor/armor", hookShieldRefill);
::Elemental.HooksMod.hook("scripts/items/helmets/helmet", hookShieldRefill);
