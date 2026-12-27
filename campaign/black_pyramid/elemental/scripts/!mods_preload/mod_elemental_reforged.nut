// ============================================================
// mod_elemental_reforged.nut — Black Pyramid / Elemental v0.2.2
//
// CHANGES vs stock 0.2.0:
//   * Load-order hint ">mod_hardened" added to queue() so BP's
//     actor.onDamageReceived wrapper runs AFTER Hardened's.
//     Decorator chain is order-sensitive; BP must see Hardened's
//     already-resolved hit. Soft hint — ignored if Hardened absent.
//   * Adaptive balance block: when Hardened is detected, lowers
//     elemental damage and stack-trigger thresholds ~30% to match
//     Hardened's tightened combat tuning. Without Hardened the
//     original config.nut values are kept untouched.
// ============================================================

::Elemental <- {
    ID      = "mod_elemental_reforged",
    Version = "0.3.1",
    Name    = "黑色金字塔",
    Mod     = null,
    Lang    = "zh"
};

// ──────────────────────────────────────────────────────────────
// L(_en, _ru) — локализатор строк.
// Если загружен Black Pyramid — использует его язык.
// Иначе fallback на английский (или собственную MSU настройку).
// ──────────────────────────────────────────────────────────────
::Elemental.L <- function( _en, _ru, _zh = null )
{
    if (_zh != null) return _zh;
    // Two-argument calls whose second argument is already Chinese text (en, zh).
    if (::Elemental.Lang == "zh" && typeof _ru == "string")
    {
        for (local i = 0; i < _ru.len(); i++)
            if (_ru[i] >= 227 && _ru[i] <= 233) return _ru;
    }
    if (_en == "Deflagration") return "烈焰爆燃";
    if (_en == "Blast") return "爆炸";
    if (_en == "Lightning Strike") return "雷击";
    if (_en == "Synergy Discharge") return "协同释放";
    if (_en == "Chain Lightning") return "连锁闪电";
    if (_en == "Convergence") return "汇聚";
    if (_en == "head") return "头部";
    if (_en == "body") return "身体";
    if (_en == "Element") return "元素";
    if (_en == "Fire" || _en == "Fire Affinity") return "火焰";
    if (_en == "Ice" || _en == "Ice Affinity") return "寒冰";
    if (_en == "Thunder" || _en == "Lightning" || _en == "Lightning Affinity") return "闪电";
    if (_en == "Elemental") return "元素";
    if (_en == "Elemental Mastery") return "元素精通";
    if (_en == "Fire Predisposition") return "火焰倾向";
    if (_en == "Ice Predisposition") return "寒冰倾向";
    if (_en == "Lightning Predisposition") return "闪电倾向";
    if (_en == "Locked: this character already has an elemental synergy") return "已锁定：该角色已有一种元素协同";
    if (_en == "Requires a Fire, Ice, or Lightning Synergy") return "需要火焰、寒冰或闪电协同";
    if (::Elemental.Lang == "ru") return _ru;
    return _en;
};

::Elemental.HooksMod <- ::Hooks.register(::Elemental.ID, ::Elemental.Version, ::Elemental.Name);
::Elemental.HooksMod.require(
    "mod_modern_hooks >= 0.4.10",
    "mod_msu >= 1.7.2",
    "mod_reforged >= 0.8.4"
);

::Elemental.ElementTypes <- ["Fire", "Ice", "Thunder"];

if (!("ElementInfo" in ::Const))
    ::Const.ElementInfo <- {};

::Const.ElementInfo["Fire"]    <- { Color = "#D14116", Name = "火焰元素" };
::Const.ElementInfo["Ice"]     <- { Color = "#B0D3D4", Name = "寒冰元素" };
::Const.ElementInfo["Thunder"] <- { Color = "#C9C901", Name = "闪电元素" };

::include("mod_elemental/config/config");
::include("mod_elemental/utils/flags_io");

::Elemental.HooksMod.queue([">mod_reforged", ">mod_hardened"], function()
{
    // ─── Adaptive balance: tone damage down if Hardened is installed ──────
    // Hardened tightens combat balance; stacking BP's full-fat numbers on
    // top becomes lethal. When Hardened is absent, config.nut originals
    // are kept — this block is entirely skipped.
    if ("Hardened" in ::getroottable())
    {
        local C = ::Elemental.Config;

        // Пороги заряда оружия (Config.Charge) НЕ меняются под Hardened:
        // они подобраны по реальному урону в Hardened-игре (25 урона ≈ 4 удара).

        // NamedWeapon.DamageRange / BonusRange — от старой системы стихий,
        // в v4 (стихия в имени, урон = % от урона оружия) не используются.

        // BP-boss elemental bonus
        C.BossElement.DmgMin = 5;             // stock: 8
        C.BossElement.DmgMax = 12;            // stock: 18

        // Deflagration (Fire ultimate)
        C.Deflagration.CenterDmg        = 22; // stock: 33
        C.Deflagration.AdjacentDmg      = 16; // stock: 25
        C.Deflagration.BonusPerStack    = 5;  // stock: 7
        C.Deflagration.AdjBonusPerStack = 4;  // stock: 5

        // Thunderbolt (Thunder ultimate)
        C.Thunderbolt.StrikeDmg  = 22;        // stock: 35
        C.Thunderbolt.StunChance = 45;        // stock: 50
        C.Thunderbolt.ChainDmg   = 22;        // stock: 33

        ::logInfo("Elemental Reforged: Hardened detected → balance values lowered.");
    }
    else
    {
        ::logInfo("Elemental Reforged: Hardened not detected → stock config values kept.");
    }
    // ──────────────────────────────────────────────────────────────────────

    // MSU Mod object
::Elemental.Mod = ::MSU.Class.Mod(::Elemental.ID, ::Elemental.Version, ::Elemental.Name);
::Elemental.Mod.Registry.addModSource(::MSU.System.Registry.ModSourceDomain.NexusMods, "https://www.nexusmods.com/battlebrothers/mods/986");

    ::logInfo("Elemental Reforged: initialized. Language = " + ::Elemental.Lang);

    // ── Блокировка второй синергии ───────────────────────────
    local function hasSynergy( _player )
    {
        foreach (s in _player.getSkills().m.Skills)
        {
            if (!s.isGarbage() && s.getID().find("perk.elem_") != null
                && s.getID().find("_synergy") != null)
                return true;
        }
        return false;
    }

    local function firePrereqs( _player, _tooltip )
    {
        if (_player.getSkills().hasSkill("trait.elem_fear_fire"))
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
                text = ::Elemental.L(
                    "[color=#D14116]恐火症[/color]：该角色惧怕火焰，无法发展此元素协同",
                    "[color=#D14116]恐火症[/color]：该角色惧怕火焰，无法解锁此元素协同") });
            return false;
        }
        if (hasSynergy(_player))
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
                text = ::Elemental.L(
                    "Locked: this character already has an elemental synergy",
                    "已锁定：该角色已经拥有一种元素协同") });
            return false;
        }
        return true;
    }

    local function icePrereqs( _player, _tooltip )
    {
        if (_player.getSkills().hasSkill("trait.elem_fear_ice"))
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
                text = ::Elemental.L(
                    "[color=#B0D3D4]恐冰症[/color]：该角色惧怕寒冷，无法发展此元素协同",
                    "[color=#B0D3D4]恐冰症[/color]：该角色惧怕寒冷，无法解锁此元素协同") });
            return false;
        }
        if (hasSynergy(_player))
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
                text = ::Elemental.L(
                    "Locked: this character already has an elemental synergy",
                    "已锁定：该角色已经拥有一种元素协同") });
            return false;
        }
        return true;
    }

    local function thunderPrereqs( _player, _tooltip )
    {
        if (_player.getSkills().hasSkill("trait.elem_fear_thunder"))
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
                text = ::Elemental.L(
                    "[color=#C9C901]恐雷症[/color]：该角色惧怕闪电，无法发展此元素协同",
                    "[color=#C9C901]恐雷症[/color]：该角色惧怕闪电，无法解锁此元素协同") });
            return false;
        }
        if (hasSynergy(_player))
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
                text = ::Elemental.L(
                    "Locked: this character already has an elemental synergy",
                    "已锁定：该角色已经拥有一种元素协同") });
            return false;
        }
        return true;
    }

    local function masteryPrereqs( _player, _tooltip )
    {
        if (hasSynergy(_player)) return true;
        _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
            text = ::Elemental.L(
                "Requires a Fire, Ice, or Lightning Synergy",
                "需要火焰、寒冰或闪电协同特技") });
        return false;
    }

    // ── Регистрация перков и SpecialPerkGroups — в AfterHooks ─
    // addPerks и PerkGroups.add требуют PerkGroupIDs на perk-defs,
    // которые DPF инициализирует только в своём VeryLate-хуке.
    // AfterHooks гарантированно выполняется после VeryLate.
    ::Reforged.QueueBucket.AfterHooks.push(function() {

        // Direct language check at registration time — more reliable than L()
        // because MSU may not have deserialized settings when L() was first defined.
        local isRu = (::Elemental.Lang == "ru");
        ::logInfo("Elemental AfterHooks: isRu=" + isRu);

        ::DynamicPerks.Perks.addPerks([
            {
                ID = "perk.elem_fire_synergy",
                Script = "scripts/skills/perks/perk_elem_fire_synergy",
                Name = isRu ? "火焰协同" : "火焰协同",
                Tooltip = isRu
                    ? "火焰伤害提高65%（15% → 80%，拥有亲和时最高100%）。状态效果需要元素精通。"
                    : "火焰伤害提高65%（15% → 80%，拥有亲和时最高100%）。状态效果需要元素精通。",
                Icon = "ui/perks/perk_500.png",
                IconDisabled = "ui/perks/perk_500_sw.png",
                verifyPrerequisites = firePrereqs
            },
            {
                ID = "perk.elem_ice_synergy",
                Script = "scripts/skills/perks/perk_elem_ice_synergy",
                Name = isRu ? "寒冰协同" : "寒冰协同",
                Tooltip = isRu
                    ? "寒冰伤害提高65%（15% → 80%，拥有亲和时最高100%）。状态效果需要元素精通。"
                    : "寒冰伤害提高65%（15% → 80%，拥有亲和时最高100%）。状态效果需要元素精通。",
                Icon = "ui/perks/perk_501.png",
                IconDisabled = "ui/perks/perk_501_sw.png",
                verifyPrerequisites = icePrereqs
            },
            {
                ID = "perk.elem_thunder_synergy",
                Script = "scripts/skills/perks/perk_elem_thunder_synergy",
                Name = isRu ? "闪电协同" : "闪电协同",
                Tooltip = isRu
                    ? "闪电伤害提高65%（15% → 80%，拥有亲和时最高100%）。状态效果需要元素精通。"
                    : "闪电伤害提高65%（15% → 80%，拥有亲和时最高100%）。状态效果需要元素精通。",
                Icon = "ui/perks/perk_502.png",
                IconDisabled = "ui/perks/perk_502_sw.png",
                verifyPrerequisites = thunderPrereqs
            },
            {
                ID = "perk.elem_mastery",
                Script = "scripts/skills/perks/perk_elem_mastery",
                Name = isRu ? "元素精通" : "元素精通",
                Tooltip = "解锁你所精通元素的状态效果，通过武器充能触发。\n\n"
                    + ::Elemental.Charge.rulesText()
                    + "\n\n需要任意一项元素协同。",
                Icon = "ui/perks/perk_553.png",
                IconDisabled = "ui/perks/perk_553_sw.png",
                verifyPrerequisites = masteryPrereqs
            }
        ]);

        // DPF инициализирует PerkGroupIDs в VeryLate по существующим перкам.
        // Наши перки добавлены позже (AfterHooks) — нужно добавить поле вручную.
        local ourPerkIDs = [
            "perk.elem_fire_synergy", "perk.elem_ice_synergy",
            "perk.elem_thunder_synergy", "perk.elem_mastery"
        ];
        foreach (perkID in ourPerkIDs)
        {
            local perkDef = ::Const.Perks.findById(perkID);
            if (perkDef != null && !("PerkGroupIDs" in perkDef))
                perkDef.PerkGroupIDs <- [];
        }

        // SpecialPerkGroups: Синергии (10%, по стихиям) + Владение (10%, требует elem + unstoppable)
        // Мастер меча исключён из всех групп
        ::DynamicPerks.PerkGroups.add(::new("mod_elemental/perk_groups/pg_elem_fire"));
        ::DynamicPerks.PerkGroups.add(::new("mod_elemental/perk_groups/pg_elem_ice"));
        ::DynamicPerks.PerkGroups.add(::new("mod_elemental/perk_groups/pg_elem_thunder"));
        ::DynamicPerks.PerkGroups.add(::new("mod_elemental/perk_groups/pg_elem_mastery"));
        ::logInfo("Elemental Reforged: Perks and SpecialPerkGroups registered.");
    });

    ::include("mod_elemental/hooks/load");
});
