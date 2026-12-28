// Pale Sovereign Cavalry System: Enemy cavalryization, time threshold, themed formations,
// world map cavalry intel, two-stage deferred tactical activation, and Crusader HQ Grandmaster (§6.1-6.6).
// Open to all campaign origins: NEVER gate this module behind ::PaleSovereign.isActive().
// Authoritative spec: Design Doc v35 (§6.1-6.6, §5.4, §7, §8.1, §13.1) & P1 Frozen Contracts.
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

local E = {
    DayThresholdZero = 50,      // < 50 days: 0.25x random enemy cavalry (themed formations still start at Day 50)
    DayThresholdFull = 100,     // 50-99 days: half rate; >= 100 days: full rate
    MaxNormalChance = 30,       // Hard per-unit probability cap for regular units (%)
    MaxChampChance = 45,        // Hard per-unit probability cap for champions (%)
    StrengthMult = 1.3,         // Applied once on final foot Strength
    XPMult = 1.25,              // Applied once on final foot XP upon successful activation

    // Persistent flags on world_entity (party / location)
    FlagDone = "PaleMount.Rolled",
    FlagSeed = "PaleMount.Seed",
    FlagTheme = "PaleMount.Theme",
    FlagDay = "PaleMount.RollDay",

    // Persistent world flag for once-per-campaign Crusader HQ Unicorn reward
    HQUnicornFlag = "PaleMount.HQUnicornAwarded",

    // Formal cavalry intel & themed formation icons
    IntelIcon = "ui/orientation/pale_cavalry_intel_orientation.png",
    ThemeIcon = "ui/icons/pale_cavalry_theme.png",

    MountedDir = "scripts/entity/tactical/mounted/",
    MountedPrefix = "pale_mounted_",
    GrandmasterScript = "scripts/entity/tactical/humans/boss/pale_crusader_boss_grandmaster",

    // Runtime state guards
    SettingsOverride = null,    // Optional { Enabled = bool, RateMult = float } for deterministic tests
    BatchDepth = 0,             // Suppresses mid-batch rolling while compound spawners are still mutating troops
    DeferringSpawn = false,     // Defers tactical activation during Tactical.Entities.spawn() until initMap finishes
    InstalledAfterHooks = false,
    WrappedCommon = false,
    WrappedHelpers = false,

    // Registries populated below
    Units = {},
    BaseToUnit = {},
    MountedToBase = {},
    MountedToMeta = {},
    MountUpgrades = {},
    Themes = {},
    ThemeOrder = []
};
M.Enemies <- E;

// ───────────────────────── Safe Flag & Object Helpers ─────────────────────────
// Squirrel treats (0 == false) as true, and Flags.get() returns false when missing.
// Always check typeof before interpreting flag values.
E.readFlagInt <- function( _flags, _key, _fallback = null )
{
    if (_flags == null)
        return _fallback;
    local val = _flags.get(_key);
    if (typeof val == "bool" || val == null)
        return _fallback;
    if (typeof val == "integer")
        return val;
    if (typeof val == "float")
        return val.tointeger();
    try { return val.tointeger(); }
    catch (e) { return _fallback; }
};

E.readFlagString <- function( _flags, _key, _fallback = "" )
{
    if (_flags == null)
        return _fallback;
    local val = _flags.get(_key);
    return typeof val == "string" ? val : _fallback;
};

E.hasFlagTruthy <- function( _flags, _key )
{
    if (_flags == null)
        return false;
    local val = _flags.get(_key);
    if (typeof val == "bool")
        return val;
    if (typeof val == "integer")
        return val != 0;
    if (typeof val == "string")
        return val != "";
    return val != null;
};

local unwrapActor = function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return null;
    return _actor instanceof ::WeakTableRef ? _actor.get() : _actor;
};

E.getWorldDays <- function()
{
    try
    {
        if ("World" in ::getroottable() && ::World != null && ::World.getTime() != null)
            return ::World.getTime().Days;
    }
    catch (e) {}
    return 0;
};

// 32-bit signed-int safe Park-Miller Lehmer PRNG (Schrage's method: zero overflow in 32-bit Squirrel).
E.makeRng <- function( _seed )
{
    local s = typeof _seed == "integer" ? _seed : 1;
    if (s < 0)
        s = -s;
    s = s % 2147483647;
    if (s <= 0)
        s = 1337;
    return {
        State = s,
        function next()
        {
            local hi = this.State / 127773;
            local lo = this.State % 127773;
            local t = 16807 * lo - 2836 * hi;
            if (t <= 0)
                t += 2147483647;
            this.State = t;
            return t;
        },
        function nextInt( _min, _max )
        {
            if (_max <= _min)
                return _min;
            local span = _max - _min + 1;
            return _min + (this.next() % span);
        }
    };
};

// ───────────────────────── MSU Settings (§6.1 #6) ─────────────────────────
E.registerSettings <- function()
{
    try
    {
        if (!("MSU" in S) || S.MSU == null || S.MSU.ModSettings == null)
            return;
        local page = null;
        try { page = S.MSU.ModSettings.getPage("Mounts"); }
        catch (e) { page = null; }
        if (page == null)
            page = S.MSU.ModSettings.addPage("Mounts", "骑兵系统");
        if (!S.MSU.ModSettings.hasSetting("PaleMounts_EnemyEnabled"))
            page.addBooleanSetting("PaleMounts_EnemyEnabled", true,
                "敌方骑兵形态",
                "开启后，符合条件的敌方单位按规则随机以骑兵形态出现（第 1–49 天 0.25 倍、第 50–99 天 0.5 倍、第 100 天起全额；主题骑兵编队第 50 天起触发；圣廷大团长固定骑乘独角兽）。");
        if (!S.MSU.ModSettings.hasSetting("PaleMounts_EnemyRateMult"))
            page.addRangeSetting("PaleMounts_EnemyRateMult", 100, 0, 100, 5,
                "敌方骑兵总倍率（%）",
                "在时间门槛与兵种概率之后再乘以此倍率（0–100%，默认 100%）。");
    }
    catch (e) {}
};
E.registerSettings();

E.setSettingsOverride <- function( _enabled = null, _rateMult = null )
{
    if (_enabled == null && _rateMult == null)
    {
        this.SettingsOverride = null;
        return;
    }
    this.SettingsOverride = {
        Enabled = _enabled == null ? true : (_enabled ? true : false),
        RateMult = _rateMult == null ? 1.0 : ::Math.maxf(0.0, ::Math.minf(1.0, _rateMult.tofloat()))
    };
};

E.isEnemyMountsEnabled <- function()
{
    if (this.SettingsOverride != null)
        return this.SettingsOverride.Enabled;
    try
    {
        if ("MSU" in S && S.MSU != null && S.MSU.ModSettings != null && S.MSU.ModSettings.hasSetting("PaleMounts_EnemyEnabled"))
            return S.MSU.ModSettings.getSetting("PaleMounts_EnemyEnabled").getValue() == true;
    }
    catch (e) {}
    return true;
};

E.getEnemyRateMult <- function()
{
    if (this.SettingsOverride != null)
        return this.SettingsOverride.RateMult;
    try
    {
        if ("MSU" in S && S.MSU != null && S.MSU.ModSettings != null && S.MSU.ModSettings.hasSetting("PaleMounts_EnemyRateMult"))
        {
            local pct = S.MSU.ModSettings.getSetting("PaleMounts_EnemyRateMult").getValue().tofloat();
            return ::Math.maxf(0.0, ::Math.minf(1.0, pct * 0.01));
        }
    }
    catch (e) {}
    return 1.0;
};

// ───────────────────────── Champion Tier-Up Ladder (§6.1 #7) ─────────────────────────
// Living horses cap at T3 (knight_warhorse / sanctum_warhorse); unicorn is Grandmaster-only.
// Undead horses step T2 -> T3 (hellfire_destrier) -> T4 (nightmare).
E.MountUpgrades <- {
    nag = "warhorse",
    warhorse = "knight_warhorse",
    bone_nag = "bone_warhorse",
    bone_warhorse = "hellfire_destrier",
    rotten_warhorse = "hellfire_destrier",
    hellfire_destrier = "nightmare",
    camel = "war_camel",
    bone_camel = "bone_war_camel",
    tamed_hyena = "frenzied_hyena",
    war_boar = "ironmane_boar",
    rotten_boar = "ironmane_rotten_boar",
    dire_mount_wolf = "tamed_direwolf",
    rotten_wolf = "undead_direwolf",
    undead_direwolf = "frenzied_hellwolf",
    frenzied_hellwolf = "hellwolf_king",
    spider = "venomfang_spider",
    necroserpent = "gilded_necroserpent"
};

E.PerkScripts <- {
    Combat = "scripts/skills/perks/perk_pale_mounted_combat",
    Archery = "scripts/skills/perks/perk_pale_mounted_archery",
    Trample = "scripts/skills/perks/perk_pale_trample",
    Wheel = "scripts/skills/perks/perk_pale_wheel_about",
    Hooves = "scripts/skills/perks/perk_pale_iron_hooves"
};

E.MountFallbackTiers <- {
    nag = 1, warhorse = 2, knight_warhorse = 3, sanctum_warhorse = 3, unicorn = 4,
    bone_nag = 1, bone_warhorse = 2, rotten_warhorse = 2, hellfire_destrier = 3, nightmare = 4,
    dire_mount_wolf = 1, tamed_direwolf = 2, frenzied_direwolf = 3,
    rotten_wolf = 1, undead_direwolf = 2, frenzied_hellwolf = 3, hellwolf_king = 4,
    tamed_hyena = 1, frenzied_hyena = 2, rotten_hyena = 1, frenzied_rotten_hyena = 2,
    war_boar = 2, ironmane_boar = 3, rotten_boar = 2, ironmane_rotten_boar = 3,
    camel = 1, war_camel = 2, bone_camel = 1, bone_war_camel = 2,
    spider = 1, venomfang_spider = 2, rotten_spider = 1, undead_spider = 2,
    hellhound = 3,
    serpent_mount = 2, necroserpent = 2, gilded_necroserpent = 3
};

E.MountFallbackFamilies <- {
    nag = "horse", warhorse = "horse", knight_warhorse = "horse", sanctum_warhorse = "horse", unicorn = "horse",
    bone_nag = "horse", bone_warhorse = "horse", rotten_warhorse = "horse", hellfire_destrier = "horse", nightmare = "horse",
    dire_mount_wolf = "wolf", tamed_direwolf = "wolf", frenzied_direwolf = "wolf",
    rotten_wolf = "wolf", undead_direwolf = "wolf", frenzied_hellwolf = "wolf", hellwolf_king = "wolf",
    tamed_hyena = "hyena", frenzied_hyena = "hyena", rotten_hyena = "hyena", frenzied_rotten_hyena = "hyena",
    war_boar = "boar", ironmane_boar = "boar", rotten_boar = "boar", ironmane_rotten_boar = "boar",
    camel = "camel", war_camel = "camel", bone_camel = "camel", bone_war_camel = "camel",
    spider = "spider", venomfang_spider = "spider", rotten_spider = "spider", undead_spider = "spider",
    hellhound = "hellhound",
    serpent_mount = "serpent", necroserpent = "serpent", gilded_necroserpent = "serpent"
};

E.MountFallbackNames <- {
    nag = "驽马", warhorse = "军马", knight_warhorse = "骑士战马", sanctum_warhorse = "圣廷战马", unicorn = "独角兽",
    bone_nag = "骸骨驽马", bone_warhorse = "骸骨战马", rotten_warhorse = "腐尸战马", hellfire_destrier = "冥火重骑马", nightmare = "梦魇兽",
    dire_mount_wolf = "座狼", tamed_direwolf = "驯化恐狼", frenzied_direwolf = "狂暴恐狼",
    rotten_wolf = "腐尸狼", undead_direwolf = "亡灵恐狼", frenzied_hellwolf = "狂暴冥狼", hellwolf_king = "冥府狼王",
    tamed_hyena = "驯化鬣狗", frenzied_hyena = "狂暴鬣狗", rotten_hyena = "腐尸鬣狗", frenzied_rotten_hyena = "狂暴腐尸鬣狗",
    war_boar = "战猪", ironmane_boar = "铁鬃战猪", rotten_boar = "腐尸战猪", ironmane_rotten_boar = "铁鬃尸猪",
    camel = "骆驼", war_camel = "战驼", bone_camel = "骸骨骆驼", bone_war_camel = "骸骨战驼",
    spider = "蛛魔", venomfang_spider = "毒牙蛛魔", rotten_spider = "腐尸蛛魔", undead_spider = "亡灵蛛魔",
    hellhound = "地狱犬",
    serpent_mount = "大蛇", necroserpent = "亡灵大蛇", gilded_necroserpent = "鎏金墓蛇"
};

E.mountTierOf <- function( _mountID )
{
    if (_mountID in M.Mounts)
        return M.Mounts[_mountID].Tier;
    return _mountID in this.MountFallbackTiers ? this.MountFallbackTiers[_mountID] : 1;
};

E.mountFamilyOf <- function( _mountID )
{
    if (_mountID in M.Mounts)
        return M.Mounts[_mountID].Family;
    return _mountID in this.MountFallbackFamilies ? this.MountFallbackFamilies[_mountID] : "horse";
};

E.mountDisplayName <- function( _mountID )
{
    if (_mountID in M.Mounts)
        return M.Mounts[_mountID].Name;
    return _mountID in this.MountFallbackNames ? this.MountFallbackNames[_mountID] : _mountID;
};

// ───────────────────────── Enemy Cavalry Unit Table (§6.2 + §6.5) ─────────────────────────
E.mountedScriptOf <- function( _unitKey, _mountID )
{
    return this.MountedDir + this.MountedPrefix + _unitKey + "_" + _mountID;
};

E.registerUnit <- function( _def )
{
    local entry = {
        Key = _def.Key,
        BaseScript = _def.BaseScript,
        Faction = _def.Faction,
        Normal = _def.Normal,
        Champ = "Champ" in _def ? _def.Champ : (_def.Normal > 0 ? ::Math.min(this.MaxChampChance, _def.Normal + 10) : 0),
        BaseMounts = _def.BaseMounts,
        BaseMountWeights = "BaseMountWeights" in _def ? _def.BaseMountWeights : null,
        UpgradeChance = "UpgradeChance" in _def ? _def.UpgradeChance : 100,
        NormalUpgradeChance = "NormalUpgradeChance" in _def ? _def.NormalUpgradeChance : 0,
        MaxTier = "MaxTier" in _def ? _def.MaxTier : 3,
        PerkCountNormal = "PerkCountNormal" in _def ? _def.PerkCountNormal : null,
        PerkCountChamp = "PerkCountChamp" in _def ? _def.PerkCountChamp : null,
        Armor = "Armor" in _def ? _def.Armor : "",
        RequiresMountedKnight = "RequiresMountedKnight" in _def ? _def.RequiresMountedKnight : false,
        Fixed = "Fixed" in _def ? _def.Fixed : false
    };
    if (!entry.Fixed)
    {
        entry.Normal = ::Math.min(this.MaxNormalChance, ::Math.max(0, entry.Normal));
        entry.Champ = ::Math.min(this.MaxChampChance, ::Math.max(0, entry.Champ));
    }
    this.Units[entry.Key] <- entry;
    this.BaseToUnit[entry.BaseScript] <- entry.Key;

    if (!entry.Fixed)
    {
        local allMounts = [];
        foreach (mid in entry.BaseMounts)
        {
            if (allMounts.find(mid) == null)
                allMounts.push(mid);
            if ((entry.UpgradeChance > 0 || entry.NormalUpgradeChance > 0) && (mid in this.MountUpgrades))
            {
                local up = this.MountUpgrades[mid];
                if (this.mountTierOf(up) <= entry.MaxTier && allMounts.find(up) == null)
                    allMounts.push(up);
            }
        }
        foreach (mid in allMounts)
        {
            local ms = this.mountedScriptOf(entry.Key, mid);
            this.MountedToBase[ms] <- entry.BaseScript;
            this.MountedToMeta[ms] <- { Unit = entry.Key, Mount = mid, BaseScript = entry.BaseScript };
        }
    }
    return entry;
};

// 1. Noble (Reforged & Vanilla)
E.registerUnit({ Key = "knight", BaseScript = "scripts/entity/tactical/humans/knight", Faction = "noble",
    Normal = 25, Champ = 35, BaseMounts = ["knight_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "knight_barding" });
E.registerUnit({ Key = "rf_knight_anointed", BaseScript = "scripts/entity/tactical/humans/rf_knight_anointed", Faction = "noble",
    Normal = 25, Champ = 35, BaseMounts = ["knight_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "knight_barding" });
E.registerUnit({ Key = "rf_squire", BaseScript = "scripts/entity/tactical/humans/rf_squire", Faction = "noble",
    Normal = 25, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "linen_caparison", RequiresMountedKnight = true });
E.registerUnit({ Key = "rf_marshal", BaseScript = "scripts/entity/tactical/humans/rf_marshal", Faction = "noble",
    Normal = 30, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "mail_barding" });
E.registerUnit({ Key = "hedge_knight", BaseScript = "scripts/entity/tactical/humans/hedge_knight", Faction = "noble",
    Normal = 25, Champ = 35, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "mail_barding" });
E.registerUnit({ Key = "rf_man_at_arms", BaseScript = "scripts/entity/tactical/humans/rf_man_at_arms", Faction = "noble",
    Normal = 10, Champ = 20, BaseMounts = ["nag"], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "rf_fencer", BaseScript = "scripts/entity/tactical/humans/rf_fencer", Faction = "noble",
    Normal = 10, Champ = 20, BaseMounts = ["nag"], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });

// 2. Bandits (Vanilla, Reforged, and Reforged Rogues; Barbarians stay strictly on foot)
E.registerUnit({ Key = "rf_bandit_baron", BaseScript = "scripts/entity/tactical/enemies/rf_bandit_baron", Faction = "bandit",
    Normal = 25, Champ = 35, BaseMounts = ["nag"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "linen_caparison" });
E.registerUnit({ Key = "bandit_leader", BaseScript = "scripts/entity/tactical/enemies/bandit_leader", Faction = "bandit",
    Normal = 15, Champ = 25, BaseMounts = ["nag"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "" });
E.registerUnit({ Key = "rf_bandit_highwayman", BaseScript = "scripts/entity/tactical/enemies/rf_bandit_highwayman", Faction = "bandit",
    Normal = 10, BaseMounts = ["nag"], NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "rr_bandit_captain", BaseScript = "scripts/entity/tactical/enemies/rr_bandit_captain", Faction = "bandit",
    Normal = 25, Champ = 35, BaseMounts = ["nag"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "linen_caparison" });
E.registerUnit({ Key = "rf_bandit_sharpshooter", BaseScript = "scripts/entity/tactical/enemies/rf_bandit_sharpshooter", Faction = "bandit",
    Normal = 15, BaseMounts = ["nag"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "rr_bandit_blademaster", BaseScript = "scripts/entity/tactical/enemies/rr_bandit_blademaster", Faction = "bandit",
    Normal = 15, Champ = 25, BaseMounts = ["warhorse"], UpgradeChance = 0, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "linen_caparison" });
foreach (bKey in ["bandit_raider", "rf_bandit_raider_tough", "rf_bandit_outlaw", "rf_bandit_marauder", "rf_bandit_marauder_tough",
    "rf_bandit_pillager", "bandit_marksman", "rr_bandit_veteran", "rr_bandit_deserter", "rr_bandit_skirmisher"])
{
    E.registerUnit({ Key = bKey, BaseScript = "scripts/entity/tactical/enemies/" + bKey, Faction = "bandit",
        Normal = 10, Champ = 20, BaseMounts = ["nag"], NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 2,
        PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
}

// 3. Southern City-States, Arena Gladiators & Nomads (camel + horse mix)
E.registerUnit({ Key = "officer", BaseScript = "scripts/entity/tactical/humans/officer", Faction = "southern",
    Normal = 25, Champ = 35, BaseMounts = ["war_camel", "warhorse"], BaseMountWeights = [75, 25], UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 2, PerkCountChamp = 3, Armor = "southern_officer" });
E.registerUnit({ Key = "executioner", BaseScript = "scripts/entity/tactical/humans/executioner", Faction = "southern",
    Normal = 20, Champ = 30, BaseMounts = ["war_camel", "serpent_mount"], UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "southern_elite" });
E.registerUnit({ Key = "assassin", BaseScript = "scripts/entity/tactical/humans/assassin", Faction = "southern",
    Normal = 15, Champ = 25, BaseMounts = ["serpent_mount"], UpgradeChance = 0, MaxTier = 2,
    PerkCountNormal = 2, PerkCountChamp = 3, Armor = "" });
E.registerUnit({ Key = "gladiator", BaseScript = "scripts/entity/tactical/humans/gladiator", Faction = "southern",
    Normal = 15, Champ = 25, BaseMounts = ["tamed_hyena", "serpent_mount", "camel", "nag"], BaseMountWeights = [30, 25, 25, 20],
    NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 2, PerkCountChamp = 3, Armor = "gladiator_arena" });
E.registerUnit({ Key = "conscript", BaseScript = "scripts/entity/tactical/humans/conscript", Faction = "southern",
    Normal = 10, BaseMounts = ["camel", "nag"], BaseMountWeights = [75, 25], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "conscript_polearm", BaseScript = "scripts/entity/tactical/humans/conscript_polearm", Faction = "southern",
    Normal = 10, BaseMounts = ["camel", "nag"], BaseMountWeights = [75, 25], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "nomad_leader", BaseScript = "scripts/entity/tactical/humans/nomad_leader", Faction = "nomad",
    Normal = 20, Champ = 35, BaseMounts = ["camel", "nag", "serpent_mount"], BaseMountWeights = [40, 35, 25], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 2, PerkCountChamp = 3, Armor = "camel:carpet_saddle" });
E.registerUnit({ Key = "desert_devil", BaseScript = "scripts/entity/tactical/humans/desert_devil", Faction = "nomad",
    Normal = 20, Champ = 30, BaseMounts = ["camel", "tamed_hyena", "serpent_mount", "nag"], BaseMountWeights = [30, 25, 25, 20], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "" });
E.registerUnit({ Key = "rr_nomad_sand_stalker", BaseScript = "scripts/entity/tactical/enemies/rr_nomad_sand_stalker", Faction = "nomad",
    Normal = 20, Champ = 30, BaseMounts = ["serpent_mount"], UpgradeChance = 0, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "" });
E.registerUnit({ Key = "desert_stalker", BaseScript = "scripts/entity/tactical/humans/desert_stalker", Faction = "nomad",
    Normal = 20, Champ = 30, BaseMounts = ["nag", "camel"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "" });
E.registerUnit({ Key = "rr_nomad_desert_hawk", BaseScript = "scripts/entity/tactical/enemies/rr_nomad_desert_hawk", Faction = "nomad",
    Normal = 20, Champ = 30, BaseMounts = ["nag", "camel"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "" });
E.registerUnit({ Key = "rr_nomad_dervish", BaseScript = "scripts/entity/tactical/enemies/rr_nomad_dervish", Faction = "nomad",
    Normal = 20, Champ = 30, BaseMounts = ["tamed_hyena", "nag"], BaseMountWeights = [70, 30], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "" });
E.registerUnit({ Key = "nomad_outlaw", BaseScript = "scripts/entity/tactical/humans/nomad_outlaw", Faction = "nomad",
    Normal = 10, Champ = 20, BaseMounts = ["camel", "nag", "tamed_hyena"], BaseMountWeights = [55, 35, 10], NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "nomad_archer", BaseScript = "scripts/entity/tactical/humans/nomad_archer", Faction = "nomad",
    Normal = 10, Champ = 20, BaseMounts = ["camel", "nag"], BaseMountWeights = [50, 50], NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });

// 4. Orcs (strictly Warrior & Warlord; Young, Berserker, Zombie Orcs remain on foot per §6.3)
E.registerUnit({ Key = "orc_warrior", BaseScript = "scripts/entity/tactical/enemies/orc_warrior", Faction = "orc",
    Normal = 20, Champ = 30, BaseMounts = ["war_boar"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "crude_boar_armor" });
E.registerUnit({ Key = "orc_warlord", BaseScript = "scripts/entity/tactical/enemies/orc_warlord", Faction = "orc",
    Normal = 25, Champ = 35, BaseMounts = ["ironmane_boar"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "ironmane_boar_armor" });

// 5. Goblins (Shaman + Champion Fighter/Ambusher; Overseer & vanilla Wolfrider excluded per §6.3)
E.registerUnit({ Key = "goblin_shaman", BaseScript = "scripts/entity/tactical/enemies/goblin_shaman", Faction = "goblin",
    Normal = 20, Champ = 30, BaseMounts = ["spider", "dire_mount_wolf"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 0, PerkCountChamp = 1, Armor = "goblin_t2" });
E.registerUnit({ Key = "goblin_fighter", BaseScript = "scripts/entity/tactical/enemies/goblin_fighter", Faction = "goblin",
    Normal = 0, Champ = 25, BaseMounts = ["spider", "dire_mount_wolf"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "goblin_t2" });
E.registerUnit({ Key = "goblin_ambusher", BaseScript = "scripts/entity/tactical/enemies/goblin_ambusher", Faction = "goblin",
    Normal = 0, Champ = 25, BaseMounts = ["spider", "dire_mount_wolf"], UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "goblin_t2" });

// 6. Undead (Fallen Hero, Reforged Fallen Hero, Legatus, Centurion, Ancient Honor Guard, Zombie Orc Warlord/Champ Warrior, RR Skeleton Elites)
E.registerUnit({ Key = "zombie_knight", BaseScript = "scripts/entity/tactical/enemies/zombie_knight", Faction = "undead",
    Normal = 15, Champ = 25, BaseMounts = ["rotten_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 2, PerkCountChamp = 3, Armor = "" });
E.registerUnit({ Key = "rf_zombie_hero", BaseScript = "scripts/entity/tactical/enemies/rf_zombie_hero", Faction = "undead",
    Normal = 25, Champ = 35, BaseMounts = ["rotten_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "bone_barding" });
E.registerUnit({ Key = "rf_skeleton_legatus", BaseScript = "scripts/entity/tactical/enemies/rf_skeleton_legatus", Faction = "undead",
    Normal = 25, Champ = 35, BaseMounts = ["hellfire_destrier", "gilded_necroserpent"], UpgradeChance = 100, MaxTier = 4,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "ancient_legatus" });
E.registerUnit({ Key = "rf_skeleton_centurion", BaseScript = "scripts/entity/tactical/enemies/rf_skeleton_centurion", Faction = "undead",
    Normal = 20, Champ = 30, BaseMounts = ["bone_warhorse", "necroserpent"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "ancient_serpent_elite" });
E.registerUnit({ Key = "rf_skeleton_heavy_elite", BaseScript = "scripts/entity/tactical/enemies/rf_skeleton_heavy_elite", Faction = "undead",
    Normal = 15, Champ = 25, BaseMounts = ["necroserpent"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "ancient_serpent_elite" });
E.registerUnit({ Key = "rf_zombie_orc_warlord", BaseScript = "scripts/entity/tactical/enemies/rf_zombie_orc_warlord", Faction = "undead",
    Normal = 25, Champ = 35, BaseMounts = ["ironmane_rotten_boar"], UpgradeChance = 0, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "ironmane_boar_armor" });
E.registerUnit({ Key = "rf_zombie_orc_warrior", BaseScript = "scripts/entity/tactical/enemies/rf_zombie_orc_warrior", Faction = "undead",
    Normal = 0, Champ = 20, BaseMounts = ["rotten_boar"], UpgradeChance = 0, MaxTier = 2,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "crude_boar_armor" });
E.registerUnit({ Key = "rr_skeleton_chief", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_chief", Faction = "undead",
    Normal = 20, Champ = 30, BaseMounts = ["undead_direwolf", "bone_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "undead_assault" });
E.registerUnit({ Key = "rr_skeleton_executioner", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_executioner", Faction = "undead",
    Normal = 20, Champ = 30, BaseMounts = ["undead_direwolf", "bone_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "undead_assault" });
E.registerUnit({ Key = "rr_skeleton_skullwarrior", BaseScript = "scripts/entity/tactical/enemies/rr_skeleton_skullwarrior", Faction = "undead",
    Normal = 20, Champ = 30, BaseMounts = ["necroserpent"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "skullwarrior_serpent" });
E.registerUnit({ Key = "zombie_yeoman", BaseScript = "scripts/entity/tactical/enemies/zombie_yeoman", Faction = "undead",
    Normal = 10, Champ = 20, BaseMounts = ["bone_nag"], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "zombie_nomad", BaseScript = "scripts/entity/tactical/enemies/zombie_nomad", Faction = "undead",
    Normal = 10, Champ = 20, BaseMounts = ["bone_camel"], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
foreach (sKey in ["rf_skeleton_decanus", "rf_skeleton_medium_elite", "rr_skeleton_warrior"])
{
    E.registerUnit({ Key = sKey, BaseScript = "scripts/entity/tactical/enemies/" + sKey, Faction = "undead",
        Normal = 10, Champ = 20, BaseMounts = ["bone_nag"], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
        PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
}

// 7. Pale Crusaders (Grandmaster is fixed 100% Unicorn keeping original script & type per §6.5)
E.registerUnit({ Key = "pale_crusader_paladin", BaseScript = "scripts/entity/tactical/humans/pale_crusader_paladin", Faction = "crusader",
    Normal = 25, Champ = 35, BaseMounts = ["sanctum_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "blessed_barding" });
E.registerUnit({ Key = "pale_crusader_paladin_exemplar", BaseScript = "scripts/entity/tactical/humans/pale_crusader_paladin_exemplar", Faction = "crusader",
    Normal = 30, Champ = 45, BaseMounts = ["sanctum_warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "blessed_barding" });
E.registerUnit({ Key = "pale_crusader_oathbringer", BaseScript = "scripts/entity/tactical/humans/pale_crusader_oathbringer", Faction = "crusader",
    Normal = 20, Champ = 30, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "mail_barding" });
E.registerUnit({ Key = "pale_crusader_boss_grandmaster", BaseScript = E.GrandmasterScript, Faction = "crusader",
    Normal = 100, Champ = 100, BaseMounts = ["unicorn"], UpgradeChance = 0, MaxTier = 4,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "blessed_barding", Fixed = true });

// 8. Reforged Barrow Draugr (light/medium armor undead: Hellhound, Frenzied Hellwolf -> Hellwolf King)
E.registerUnit({ Key = "rf_draugr_hero", BaseScript = "scripts/entity/tactical/enemies/rf_draugr_hero", Faction = "draugr",
    Normal = 20, Champ = 30, BaseMounts = ["hellhound", "frenzied_hellwolf"], UpgradeChance = 100, MaxTier = 4,
    PerkCountNormal = 4, PerkCountChamp = 4, Armor = "bone_plate_beast_armor" });
E.registerUnit({ Key = "rf_draugr_huskarl", BaseScript = "scripts/entity/tactical/enemies/rf_draugr_huskarl", Faction = "draugr",
    Normal = 0, Champ = 25, BaseMounts = ["undead_direwolf", "hellhound"], UpgradeChance = 0, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "spiked_beast_armor" });
E.registerUnit({ Key = "rf_draugr_warrior", BaseScript = "scripts/entity/tactical/enemies/rf_draugr_warrior", Faction = "draugr",
    Normal = 10, Champ = 20, BaseMounts = ["rotten_wolf"], NormalUpgradeChance = 15, UpgradeChance = 100, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });

// 9. Human Mercenaries & Bounty Hunters
E.registerUnit({ Key = "master_archer", BaseScript = "scripts/entity/tactical/humans/master_archer", Faction = "mercenary",
    Normal = 20, Champ = 30, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "linen_caparison" });
E.registerUnit({ Key = "bounty_hunter", BaseScript = "scripts/entity/tactical/humans/bounty_hunter", Faction = "mercenary",
    Normal = 20, Champ = 30, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "linen_caparison" });
E.registerUnit({ Key = "bounty_hunter_ranged", BaseScript = "scripts/entity/tactical/humans/bounty_hunter_ranged", Faction = "mercenary",
    Normal = 20, Champ = 30, BaseMounts = ["warhorse"], UpgradeChance = 100, MaxTier = 3,
    PerkCountNormal = 3, PerkCountChamp = 4, Armor = "linen_caparison" });
E.registerUnit({ Key = "mercenary", BaseScript = "scripts/entity/tactical/humans/mercenary", Faction = "mercenary",
    Normal = 10, Champ = 20, BaseMounts = ["nag"], NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });
E.registerUnit({ Key = "mercenary_ranged", BaseScript = "scripts/entity/tactical/humans/mercenary_ranged", Faction = "mercenary",
    Normal = 10, Champ = 20, BaseMounts = ["nag"], NormalUpgradeChance = 15, UpgradeChance = 50, MaxTier = 2,
    PerkCountNormal = 1, PerkCountChamp = 2, Armor = "" });

// ───────────────────────── Script & Prototype Normalization ─────────────────────────
E.isMountedScript <- function( _script )
{
    return typeof _script == "string" && (_script in this.MountedToBase);
};

E.getMountedMeta <- function( _scriptOrActor )
{
    if (_scriptOrActor == null)
        return null;
    local script = null;
    if (typeof _scriptOrActor == "string")
        script = _scriptOrActor;
    else
    {
        local actor = unwrapActor(_scriptOrActor);
        if (actor == null)
            return null;
        try { script = ::IO.scriptFilenameByHash(actor.ClassNameHash); }
        catch (e) { script = null; }
        if (script == null || !(script in this.MountedToMeta))
        {
            try
            {
                local cand = actor.m.PaleMountCandidate;
                if (cand != null && cand.Unit in this.Units)
                    return { Unit = cand.Unit, Mount = cand.Mount, BaseScript = this.Units[cand.Unit].BaseScript };
            }
            catch (e2) {}
        }
    }
    return script != null && (script in this.MountedToMeta) ? this.MountedToMeta[script] : null;
};

// Map any mounted enemy subclass script/actor back to its canonical foot prototype script.
// Preserves vanilla goblin_wolfrider untouched per §6.1.
E.baseScriptOf <- function( _scriptOrActor )
{
    if (_scriptOrActor == null)
        return "";
    local script = null;
    if (typeof _scriptOrActor == "string")
        script = _scriptOrActor;
    else
    {
        local actor = unwrapActor(_scriptOrActor);
        if (actor == null)
            return "";
        try
        {
            local proto = actor.m.PaleMountProto;
            if (typeof proto == "string" && proto != "")
                return proto;
        }
        catch (e) {}
        try
        {
            local fl = actor.getFlags().get("PaleMountProto");
            if (typeof fl == "string" && fl != "")
                return fl;
        }
        catch (e2) {}
        try { script = ::IO.scriptFilenameByHash(actor.ClassNameHash); }
        catch (e3) { script = null; }
    }
    if (typeof script != "string" || script == "")
        return "";
    if (script in this.MountedToBase)
        return this.MountedToBase[script];
    return script;
};

// ───────────────────────── Pure Probability, Armor & Perk Calculators ─────────────────────────
E.getDayMultiplier <- function( _days = null )
{
    local d = _days != null ? _days : this.getWorldDays();
    if (d < this.DayThresholdZero)
        return 0.25;
    return d < this.DayThresholdFull ? 0.5 : 1.0;
};

// Returns effective chance in percent (0.0..40.0, or 100.0 for fixed Grandmaster).
E.getEffectiveChance <- function( _unitKey, _isChamp = false, _days = null, _rateMult = null )
{
    if (!(_unitKey in this.Units))
        return 0.0;
    local def = this.Units[_unitKey];
    if (def.Fixed)
        return 100.0;
    local rateMult = _rateMult;
    if (rateMult == null)
    {
        if (!this.isEnemyMountsEnabled())
            return 0.0;
        rateMult = this.getEnemyRateMult();
    }
    if (rateMult <= 0.0)
        return 0.0;
    local dayMult = this.getDayMultiplier(_days);
    if (dayMult <= 0.0)
        return 0.0;
    local raw = _isChamp ? ::Math.min(this.MaxChampChance, def.Champ) : ::Math.min(this.MaxNormalChance, def.Normal);
    if (raw <= 0)
        return 0.0;
    return raw * dayMult * rateMult;
};

E.getArmorFor <- function( _unitKey, _mountID )
{
    if (!(_unitKey in this.Units))
        return "";
    local spec = this.Units[_unitKey].Armor;
    if (spec == "")
        return "";
    if (spec == "camel:carpet_saddle")
        return this.mountFamilyOf(_mountID) == "camel" ? "carpet_saddle" : "";
    if (spec == "southern_officer")
        return this.mountFamilyOf(_mountID) == "horse" ? "mail_barding" : "scale_camel_barding";
    if (spec == "gladiator_arena")
    {
        if (_mountID == "camel" || _mountID == "war_camel")
            return "carpet_saddle";
        if (_mountID == "frenzied_hyena")
            return "leather_beast_armor";
        return "";
    }
    if (spec == "southern_elite")
        return this.mountFamilyOf(_mountID) == "serpent" ? "bone_scale_serpent_armor" : "scale_camel_barding";
    if (spec == "ancient_legatus")
        return this.mountFamilyOf(_mountID) == "serpent" ? "nether_gold_serpent_armor" : "nether_iron_barding";
    if (spec == "ancient_serpent_elite")
    {
        if (_mountID == "necroserpent")
            return "bone_scale_serpent_armor";
        if (_mountID == "gilded_necroserpent")
            return "nether_gold_serpent_armor";
        return "bone_barding";
    }
    if (spec == "skullwarrior_serpent")
        return _mountID == "gilded_necroserpent" ? "bone_scale_serpent_armor" : "";
    if (spec == "goblin_t2")
    {
        if (_mountID == "tamed_direwolf")
            return "leather_beast_armor";
        if (_mountID == "venomfang_spider")
            return "spider_carapace";
        return "";
    }
    if (spec == "undead_assault")
    {
        if (_mountID == "undead_direwolf")
            return "spiked_beast_armor";
        if (_mountID == "frenzied_hellwolf")
            return "bone_plate_beast_armor";
        if (_mountID == "hellfire_destrier")
            return "bone_barding";
        return "";
    }
    return spec;
};

// §6.2 perk count: explicit table entries take priority; fallback uses pre-mount foot XP tiering.
E.calcPerkCount <- function( _unitKey, _footXP, _mountTier, _isChamp )
{
    if (_unitKey in this.Units)
    {
        local def = this.Units[_unitKey];
        local explicit = _isChamp ? def.PerkCountChamp : def.PerkCountNormal;
        if (explicit != null)
            return ::Math.max(0, ::Math.min(4, explicit));
    }
    local count = 1;
    if (_footXP < 300)
        count = 1;
    else if (_footXP < 400)
        count = 2;
    else if (_footXP < 450)
        count = 3;
    else
        count = _mountTier >= 3 ? 4 : 3;
    if (_isChamp)
        count += 1;
    return ::Math.max(0, ::Math.min(4, count));
};

// §6.2 ordered perk list based on rider armor weight (<= 30 light, > 30 heavy), weapon type, and mount family.
E.selectPerks <- function( _unitKey, _mountID, _weight, _isRanged, _isChamp, _footXP = 300 )
{
    local mountTier = this.mountTierOf(_mountID);
    local count = this.calcPerkCount(_unitKey, _footXP, mountTier, _isChamp);
    if (count <= 0)
        return [];
    local isLightArmor = _weight <= M.WeightLimit;
    local family = this.mountFamilyOf(_mountID);
    local order;
    if (_isRanged)
        order = isLightArmor ? ["Archery", "Wheel", "Combat", "Trample"] : ["Archery", "Hooves", "Wheel", "Combat"];
    else
        order = isLightArmor ? ["Combat", "Wheel", "Trample", "Hooves"] : ["Combat", "Hooves", "Trample", "Wheel"];

    // §6.2: Spider mounts have no charge, so skip Trample (light ranged replaces trailing Trample with Hooves).
    if (family == "spider")
    {
        local filtered = [];
        foreach (k in order)
        {
            if (k == "Trample")
            {
                if (_isRanged && isLightArmor && filtered.find("Hooves") == null)
                    filtered.push("Hooves");
                continue;
            }
            filtered.push(k);
        }
        order = filtered;
    }
    local out = [];
    for (local i = 0; i < count && i < order.len(); ++i)
        out.push(order[i]);
    return out;
};

E.selectPerksForActor <- function( _actor, _unitKey, _mountID, _isChamp, _footXP = null )
{
    local actor = unwrapActor(_actor);
    if (actor == null)
        return [];
    local weight = M.getWeight(actor);
    local mh = actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    local isRanged = mh != null && mh != -1 && mh.isItemType(::Const.Items.ItemType.RangedWeapon);
    local xp = _footXP != null ? _footXP : actor.m.XP;
    return this.selectPerks(_unitKey, _mountID, weight, isRanged, _isChamp, xp);
};

// ───────────────────────── 6 Themed Cavalry Formations (§6.6) ─────────────────────────
// Themes increase density of mount-eligible faction troops within original faction & budget.
// They NEVER exceed §6.2 probability caps (25% / 40%), NEVER break the Day 50 threshold,
// and NEVER re-roll to force a cavalry count. If 0 cavalry result, Theme is cleared.
E.registerTheme <- function( _def )
{
    this.Themes[_def.ID] <- _def;
    this.ThemeOrder.push(_def.ID);
    return _def;
};

E.registerTheme({
    ID = "raider_patrol",
    Name = "游骑巡逻队",
    Tactic = "机动骚扰",
    Composition = "同阵营轻骑、骑射手或狼骑",
    MinDay = 50,
    TriggerChance = 18,
    SpawnLists = ["BanditRoamers", "BanditScouts", "BanditRaiders", "BanditDefenders", "BanditBoss",
        "NomadRoamers", "NomadRaiders", "NomadDefenders", "GoblinRoamers", "GoblinScouts", "GoblinRaiders"],
    Factions = ["bandit", "nomad", "goblin"],
    // Filler scripts that may be swapped (budget-neutral) into same-faction eligible archetypes
    SwapsByFaction = {
        bandit = {
            Fillers = ["BanditThug", "BanditRaider", "BanditMarksman", "RF_BanditVandal", "RF_BanditOutlaw", "RF_BanditPillager"],
            Targets = ["RF_BanditHighwayman", "RF_BanditSharpshooter", "BanditLeader"]
        },
        nomad = {
            Fillers = ["NomadCutthroat", "NomadOutlaw", "NomadArcher"],
            Targets = ["DesertDevil", "DesertStalker", "NomadLeader", "RR_NomadDervish", "RR_NomadDesertHawk"]
        },
        goblin = {
            Fillers = ["GoblinSkirmisher"],
            Targets = ["GoblinWolfrider", "GoblinAmbusher", "GoblinShaman"]
        }
    },
    MaxSwapRatio = 0.35
});

E.registerTheme({
    ID = "noble_lance",
    Name = "贵族骑士扈从队",
    Tactic = "正面压迫和侧翼冲锋",
    Composition = "重骑士、扈从、步兵",
    MinDay = 50,
    TriggerChance = 22,
    SpawnLists = ["Noble"],
    Factions = ["noble"],
    SwapsByFaction = {
        noble = {
            Fillers = ["Footman", "Billman", "Arbalester", "RF_FootmanHeavy", "RF_BillmanHeavy"],
            Targets = ["Knight", "RF_KnightAnointed", "RF_Squire", "RF_Marshal"]
        }
    },
    MaxSwapRatio = 0.35
});

E.registerTheme({
    ID = "sanctum_order",
    Name = "圣廷骑士团",
    Tactic = "精英突破",
    Composition = "圣骑士、少量牧师和盾卫",
    MinDay = 50,
    TriggerChance = 25,
    SpawnLists = ["PaleCrusaderPatrol", "PaleCrusaderCrusade", "PaleCrusaderBastion", "PaleCrusaderOutpostSmall", "PaleCrusaderInquisition"],
    Factions = ["crusader"],
    SwapsByFaction = {
        crusader = {
            Fillers = ["PaleCrusaderMonk", "PaleCrusaderBattleMonk", "Footman", "Billman", "Arbalester", "Conscript"],
            Targets = ["PaleCrusaderPaladin", "PaleCrusaderOathbringer", "PaleCrusaderPaladinExemplar"]
        }
    },
    MaxSwapRatio = 0.30
});

E.registerTheme({
    ID = "orc_stampede",
    Name = "兽人冲阵队",
    Tactic = "撞开阵线",
    Composition = "战猪骑兵和步行兽人青年",
    MinDay = 50,
    TriggerChance = 22,
    SpawnLists = ["OrcRoamers", "OrcScouts", "OrcRaiders", "OrcDefenders", "OrcBoss", "GreenskinHorde"],
    Factions = ["orc"],
    SwapsByFaction = {
        orc = {
            Fillers = ["OrcBerserker", "OrcYoung"],
            Targets = ["OrcWarrior"]
        }
    },
    MaxSwapRatio = 0.35
});

E.registerTheme({
    ID = "ancient_guard",
    Name = "古帝国亡骑卫队",
    Tactic = "整齐推进",
    Composition = "百夫长、军团长、长柄方阵",
    MinDay = 50,
    TriggerChance = 22,
    SpawnLists = ["UndeadArmy", "UndeadScourge", "VampiresAndSkeletons"],
    Factions = ["undead"],
    SwapsByFaction = {
        undead = {
            Fillers = ["SkeletonLight", "SkeletonMedium", "SkeletonHeavy"],
            Targets = ["RF_SkeletonCenturion", "RF_SkeletonLegatus", "SkeletonHeavyPolearm", "SkeletonMediumPolearm"]
        }
    },
    MaxSwapRatio = 0.35
});

E.registerTheme({
    ID = "goblin_hunters",
    Name = "地精猎骑队",
    Tactic = "投网与包围",
    Composition = "蛛魔、座狼和伏击者",
    MinDay = 50,
    TriggerChance = 20,
    SpawnLists = ["GoblinRoamers", "GoblinScouts", "GoblinRaiders", "GoblinDefenders", "GoblinBoss"],
    Factions = ["goblin"],
    SwapsByFaction = {
        goblin = {
            Fillers = ["GoblinSkirmisher"],
            Targets = ["GoblinShaman", "GoblinAmbusher", "GoblinWolfrider"]
        }
    },
    MaxSwapRatio = 0.35
});

E.detectPartyFactionTag <- function( _entity, _spawnListID = "" )
{
    if (typeof _spawnListID == "string" && _spawnListID != "")
    {
        if (_spawnListID.find("PaleCrusader") == 0) return "crusader";
        if (_spawnListID.find("Noble") == 0) return "noble";
        if (_spawnListID.find("Bandit") == 0) return "bandit";
        if (_spawnListID.find("Nomad") == 0) return "nomad";
        if (_spawnListID.find("Southern") == 0) return "southern";
        if (_spawnListID.find("Orc") == 0 || _spawnListID == "GreenskinHorde") return "orc";
        if (_spawnListID.find("Goblin") == 0) return "goblin";
        if (_spawnListID.find("RF_Draugr") == 0) return "draugr";
        if (_spawnListID.find("Undead") == 0 || _spawnListID.find("VampiresAndSkeletons") == 0) return "undead";
    }
    local fac = null;
    try
    {
        if (_entity != null && "World" in ::getroottable() && ::World != null && ::World.FactionManager != null)
            fac = ::World.FactionManager.getFaction(_entity.getFaction());
    }
    catch (e) { fac = null; }
    if (fac != null)
    {
        local ft = fac.getType();
        if ("PaleCrusaders" in ::Const.FactionType && ft == ::Const.FactionType.PaleCrusaders) return "crusader";
        if (ft == ::Const.FactionType.NobleHouse) return "noble";
        if (ft == ::Const.FactionType.Bandits) return "bandit";
        if (ft == ::Const.FactionType.OrientalBandits) return "nomad";
        if (ft == ::Const.FactionType.OrientalCityState) return "southern";
        if (ft == ::Const.FactionType.Orcs) return "orc";
        if (ft == ::Const.FactionType.Goblins) return "goblin";
        if ("RF_Draugr" in ::Const.FactionType && ft == ::Const.FactionType.RF_Draugr) return "draugr";
        if (ft == ::Const.FactionType.Undead) return "undead";
    }
    // Fallback: inspect troops inside entity
    local troops = null;
    try { troops = _entity.getTroops(); } catch (e2) { troops = null; }
    if (troops != null)
    {
        foreach (tr in troops)
        {
            if (tr == null || !("Script" in tr)) continue;
            local bs = this.baseScriptOf(tr.Script);
            if (bs in this.BaseToUnit)
                return this.Units[this.BaseToUnit[bs]].Faction;
        }
    }
    return "";
};

E.pickThemeForParty <- function( _entity, _spawnListID = "", _rng = null, _days = null )
{
    local d = _days != null ? _days : this.getWorldDays();
    if (d < this.DayThresholdZero || !this.isEnemyMountsEnabled() || this.getEnemyRateMult() <= 0.0)
        return "";
    local factionTag = this.detectPartyFactionTag(_entity, _spawnListID);
    local candidates = [];
    foreach (tid in this.ThemeOrder)
    {
        local theme = this.Themes[tid];
        if (d < theme.MinDay)
            continue;
        local matched = false;
        if (_spawnListID != "" && theme.SpawnLists.find(_spawnListID) != null)
            matched = true;
        else if (factionTag != "" && theme.Factions.find(factionTag) != null)
            matched = true;
        if (matched)
            candidates.push(theme);
    }
    if (candidates.len() == 0)
        return "";
    local rng = _rng != null ? _rng : this.makeRng(::Math.rand(1, 2147483646));
    local pick = candidates[rng.nextInt(0, candidates.len() - 1)];
    if (rng.nextInt(1, 100) <= pick.TriggerChance)
        return pick.ID;
    return "";
};

// Per-target pacing guards for themed formation swaps so small Day-50 parties never pull
// late-game high-resource archetypes or duplicate unique leaders.
E.ThemeTargetRules <- {
    BanditLeader = { MinBudget = 160, MaxCount = 1 },
    RF_BanditHighwayman = { MinBudget = 200 },
    RF_BanditSharpshooter = { MinBudget = 200 },
    NomadLeader = { MinBudget = 180, MaxCount = 1 },
    RR_NomadDervish = { MinBudget = 380 },
    RR_NomadDesertHawk = { MinBudget = 380 },
    Knight = { MinBudget = 220, MaxCount = 2 },
    RF_KnightAnointed = { MinBudget = 380, MaxCount = 1 },
    RF_Marshal = { MinBudget = 300, MaxCount = 1 },
    PaleCrusaderPaladinExemplar = { MinBudget = 300, MaxCount = 1 },
    OrcWarrior = { MinBudget = 160 },
    RF_SkeletonLegatus = { MinBudget = 280, MaxCount = 1 },
    RF_SkeletonCenturion = { MinBudget = 180, MaxCount = 2 },
    GoblinShaman = { MinBudget = 150, MaxCount = 2 }
};

// Budget-neutral density bias: swaps a subset of regular same-faction filler troops into
// eligible archetypes of the same faction without exceeding original troop budget.
E.applyThemeBias <- function( _entity, _themeID, _rng = null, _factionTag = "" )
{
    if (_entity == null || !(_themeID in this.Themes))
        return 0;
    local troops = null;
    try { troops = _entity.getTroops(); } catch (e) { troops = null; }
    if (troops == null || troops.len() < 4)
        return 0;
    local theme = this.Themes[_themeID];
    local fTag = _factionTag != "" ? _factionTag : this.detectPartyFactionTag(_entity, "");
    if (!(fTag in theme.SwapsByFaction))
        return 0;
    if (!("World" in ::Const) || !("Spawn" in ::Const.World) || !("Troops" in ::Const.World.Spawn))
        return 0;

    local T = ::Const.World.Spawn.Troops;
    local swapDef = theme.SwapsByFaction[fTag];
    local fillerScripts = {};
    foreach (fk in swapDef.Fillers)
        if (fk in T)
            fillerScripts[T[fk].Script] <- T[fk];

    local origCost = 0;
    local fillerIndices = [];
    local countByScript = {};
    foreach (i, tr in troops)
    {
        if (tr == null || !("Script" in tr))
            continue;
        local c = ("Cost" in tr) ? tr.Cost : (("Strength" in tr) ? tr.Strength : 20);
        origCost += c;
        local bs = this.baseScriptOf(tr.Script);
        countByScript[bs] <- (bs in countByScript) ? countByScript[bs] + 1 : 1;
        // Never overwrite champions or already-mounted troops
        if (this.isTroopChampion(tr) || this.isMountedScript(tr.Script))
            continue;
        if (tr.Script in fillerScripts)
            fillerIndices.push(i);
    }
    if (fillerIndices.len() == 0)
        return 0;

    local targetEntries = [];
    foreach (tk in swapDef.Targets)
    {
        if (!(tk in T))
            continue;
        local rule = (tk in this.ThemeTargetRules) ? this.ThemeTargetRules[tk] : null;
        if (rule != null && ("MinBudget" in rule) && origCost < rule.MinBudget)
            continue;
        targetEntries.push({
            Key = tk,
            Def = T[tk],
            MaxCount = (rule != null && ("MaxCount" in rule)) ? rule.MaxCount : 99
        });
    }
    if (targetEntries.len() == 0)
        return 0;

    local rng = _rng != null ? _rng : this.makeRng(::Math.rand(1, 2147483646));
    local maxSwaps = ::Math.max(1, ::Math.floor(troops.len() * theme.MaxSwapRatio).tointeger());
    local budgetCap = ::Math.round(origCost * 1.05);
    local curCost = origCost;
    local swapped = 0;

    // Shuffle filler indices deterministically
    for (local i = fillerIndices.len() - 1; i > 0; --i)
    {
        local j = rng.nextInt(0, i);
        local tmp = fillerIndices[i];
        fillerIndices[i] = fillerIndices[j];
        fillerIndices[j] = tmp;
    }

    // Air support has already reserved one shaman slot per 15 members.
    // A subsequent cavalry theme must not merge the escort below that threshold.
    local minRoster=3;
    if ("OrcShaman" in T && T.OrcShaman.Script in countByScript)
        minRoster=::Math.max(minRoster,15*countByScript[T.OrcShaman.Script]);
    local removed = {};
    local toAdd = [];
    foreach (idx in fillerIndices)
    {
        if (swapped >= maxSwaps || (idx in removed))
            break;

        local availTargets = [];
        foreach (te in targetEntries)
        {
            local curCnt = (te.Def.Script in countByScript) ? countByScript[te.Def.Script] : 0;
            if (curCnt < te.MaxCount)
                availTargets.push(te);
        }
        if (availTargets.len() == 0)
            break;

        local oldTr = troops[idx];
        local oldCost = ("Cost" in oldTr) ? oldTr.Cost : (("Strength" in oldTr) ? oldTr.Strength : 20);
        local chosenEntry = availTargets[rng.nextInt(0, availTargets.len() - 1)];
        local candTarget = chosenEntry.Def;
        local newCost = ("Cost" in candTarget) ? candTarget.Cost : (("Strength" in candTarget) ? candTarget.Strength : 30);

        if (curCost - oldCost + newCost <= budgetCap)
        {
            removed[idx] <- true;
            curCost = curCost - oldCost + newCost;
            toAdd.push(candTarget);
            countByScript[candTarget.Script] <- (candTarget.Script in countByScript) ? countByScript[candTarget.Script] + 1 : 1;
            ++swapped;
        }
        else
        {
            // Merge two cheap fillers only when the required escort survives.
            local pairIdx = -1;
            foreach (otherIdx in fillerIndices)
            {
                if (otherIdx == idx || (otherIdx in removed))
                    continue;
                local otherCost = ("Cost" in troops[otherIdx]) ? troops[otherIdx].Cost : (("Strength" in troops[otherIdx]) ? troops[otherIdx].Strength : 20);
                if (curCost - oldCost - otherCost + newCost <= budgetCap && (troops.len() - removed.len() - 2 + toAdd.len() + 1) >= minRoster)
                {
                    pairIdx = otherIdx;
                    break;
                }
            }
            if (pairIdx >= 0)
            {
                local pairCost = ("Cost" in troops[pairIdx]) ? troops[pairIdx].Cost : (("Strength" in troops[pairIdx]) ? troops[pairIdx].Strength : 20);
                removed[idx] <- true;
                removed[pairIdx] <- true;
                curCost = curCost - oldCost - pairCost + newCost;
                toAdd.push(candTarget);
                countByScript[candTarget.Script] <- (candTarget.Script in countByScript) ? countByScript[candTarget.Script] + 1 : 1;
                ++swapped;
            }
        }
    }

    if (swapped == 0)
        return 0;

    local kept = [];
    for (local i = 0; i < troops.len(); ++i)
        if (!(i in removed))
            kept.push(troops[i]);
    troops.clear();
    foreach (k in kept)
        troops.push(k);

    local faction = 0;
    try { faction = _entity.getFaction(); } catch (e2) { faction = 0; }
    foreach (tdef in toAdd)
    {
        local nt = clone tdef;
        if (!("ID" in nt)) nt.ID <- 0;
        if (!("Row" in nt)) nt.Row <- 0;
        nt.Variant <- 0;
        nt.Faction <- faction;
        nt.Party <- ::WeakTableRef(_entity);
        nt.Name <- "";
        nt.PaleMountBaseStrength <- nt.Strength;
        troops.push(nt);
    }
    return swapped;
};

// ───────────────────────── World Entity Rolling & Persistence (§6.1) ─────────────────────────
E.isTroopChampion <- function( _troop )
{
    if (_troop == null || typeof _troop != "table")
        return false;
    if ("PaleChampion" in _troop && _troop.PaleChampion == true)
        return true;
    if ("Variant" in _troop && typeof _troop.Variant == "integer" && _troop.Variant > 0)
        return true;
    return false;
};

E.hasRolled <- function( _entity )
{
    if (_entity == null)
        return false;
    local flags = null;
    try { flags = _entity.getFlags(); } catch (e) { flags = null; }
    return this.hasFlagTruthy(flags, this.FlagDone);
};

E.getOrCreateSeed <- function( _entity )
{
    if (_entity == null)
        return ::Math.rand(1, 2147483646);
    local flags = null;
    try { flags = _entity.getFlags(); } catch (e) { flags = null; }
    local stored = this.readFlagInt(flags, this.FlagSeed, null);
    if (stored != null && stored > 0)
        return stored;

    local seed = 0;
    try { seed = _entity.getCombatSeed(); } catch (e2) { seed = 0; }
    if (seed == 0)
        seed = ::Math.rand(1, 2147483646);
    if (seed < 0)
        seed = -seed;
    seed = (seed % 2147483646) + 1;
    if (flags != null)
        flags.set(this.FlagSeed, seed);
    return seed;
};

E.setBaseStrength <- function( _troop, _baseStrength )
{
    if (_troop == null || typeof _troop != "table")
        return;
    _troop.PaleMountBaseStrength <- _baseStrength;
    if (("Script" in _troop) && this.isMountedScript(_troop.Script))
    {
        _troop.Strength = ::Math.round(_baseStrength * this.StrengthMult);
        _troop.PaleMountStrengthApplied <- true;
    }
    else
    {
        _troop.Strength = _baseStrength;
        _troop.PaleMountStrengthApplied <- false;
    }
};

// Roll a single candidate unit using a deterministic RNG (10,000-scale bps to avoid integer truncation).
E.rollUnitMount <- function( _unitKey, _isChamp, _rng, _days = null, _rateMult = null, _hasMountedKnight = false, _garrison=false )
{
    if (!(_unitKey in this.Units))
        return null;
    local def = this.Units[_unitKey];
    if (def.Fixed)
    {
        local mountID = def.BaseMounts[0];
        return { Unit = def.Key, Mount = mountID, Script = def.BaseScript, Upgraded = false, Fixed = true };
    }
    if (def.RequiresMountedKnight && !_hasMountedKnight)
        return null;

    local chancePct = this.getEffectiveChance(_unitKey, _isChamp, _days, _rateMult);
    if (chancePct <= 0.0)
        return null;
    local bps = ::Math.floor(chancePct * 100.0 + 0.5).tointeger();
    if (_rng.nextInt(1, 10000) > bps)
        return null;

    // Pick base mount (weighted when BaseMountWeights is supplied, equal share otherwise)
    local mountID = def.BaseMounts[0];
    if (def.BaseMounts.len() > 1)
    {
        if (def.BaseMountWeights != null && def.BaseMountWeights.len() == def.BaseMounts.len())
        {
            local totalW = 0;
            foreach (w in def.BaseMountWeights)
                totalW += w;
            if (totalW > 0)
            {
                local pick = _rng.nextInt(1, totalW), acc = 0;
                foreach (i, w in def.BaseMountWeights)
                {
                    acc += w;
                    if (pick <= acc)
                    {
                        mountID = def.BaseMounts[i];
                        break;
                    }
                }
            }
            else
                mountID = def.BaseMounts[_rng.nextInt(0, def.BaseMounts.len() - 1)];
        }
        else
            mountID = def.BaseMounts[_rng.nextInt(0, def.BaseMounts.len() - 1)];
    }
    local upgraded = false;

    // +1 tier upgrade (Champions use UpgradeChance; regulars use NormalUpgradeChance)
    local upChance = _isChamp ? def.UpgradeChance : def.NormalUpgradeChance;
    if (upChance > 0 && (mountID in this.MountUpgrades))
    {
        local nextID = this.MountUpgrades[mountID];
        if (this.mountTierOf(nextID) <= def.MaxTier)
        {
            if (upChance >= 100 || _rng.nextInt(1, 100) <= upChance)
            {
                mountID = nextID;
                upgraded = true;
            }
        }
    }

    return {
        Unit = def.Key,
        Mount = mountID,
        Script = this.mountedScriptOf(def.Key, mountID),
        Upgraded = upgraded,
        Fixed = false
    };
};

E.isKnightKey <- function( _unitKey )
{
    return _unitKey == "knight" || _unitKey == "rf_knight_anointed";
};

// Roll undecided troops in an array (2-pass: non-squires first, then squires only if a knight mounted).
E.rollTroopArray <- function( _troops, _options = null )
{
    local summary = { Total = 0, Eligible = 0, Mounted = 0, MountedNormal = 0, MountedChamp = 0, HasMountedKnight = false };
    if (_troops == null || _troops.len() == 0)
        return summary;

    local opts = _options != null ? _options : {};
    local days = "Days" in opts ? opts.Days : this.getWorldDays();
    local rateMult = "RateMult" in opts ? opts.RateMult : null;
    local force = "Force" in opts && opts.Force == true;
    local rng = "Rng" in opts && opts.Rng != null ? opts.Rng : this.makeRng("Seed" in opts ? opts.Seed : ::Math.rand(1, 2147483646));

    // Pre-scan for any already-mounted knights (e.g. partial reinforcement after initial roll)
    local hasMountedKnight = "ForceHasMountedKnight" in opts && opts.ForceHasMountedKnight == true;
    foreach (tr in _troops)
    {
        if (tr == null || !("Script" in tr))
            continue;
        if (this.isMountedScript(tr.Script))
        {
            local meta = this.MountedToMeta[tr.Script];
            if (this.isKnightKey(meta.Unit))
                hasMountedKnight = true;
        }
    }

    local squires = [];
    foreach (tr in _troops)
    {
        if (tr == null || typeof tr != "table" || !("Script" in tr) || typeof tr.Script != "string" || tr.Script == "")
            continue;
        ++summary.Total;

        if ("FH_Profile" in tr && "FH_UnitUID" in tr) continue;
        if (!force && (("PaleMountDecided" in tr && tr.PaleMountDecided == true) || this.isMountedScript(tr.Script)))
        {
            if (this.isMountedScript(tr.Script))
                ++summary.Mounted;
            continue;
        }

        local footScript = this.baseScriptOf(tr.Script);
        if (!(footScript in this.BaseToUnit))
        {
            tr.PaleMountDecided <- true;
            continue;
        }
        local unitKey = this.BaseToUnit[footScript];
        local def = this.Units[unitKey];
        if (def.Fixed)
        {
            // Grandmaster keeps original script & Strength; mounted activation happens in tactical stage 2.
            tr.PaleMountDecided <- true;
            ++summary.Mounted;
            continue;
        }
        if (def.RequiresMountedKnight)
        {
            squires.push(tr);
            continue;
        }

        ++summary.Eligible;
        local isChamp = this.isTroopChampion(tr);
        local rolled = this.rollUnitMount(unitKey, isChamp, rng, days, rateMult, hasMountedKnight, "Garrison" in opts && opts.Garrison);
        tr.PaleMountDecided <- true;
        if (rolled != null)
        {
            local footStr = ("PaleMountStrengthApplied" in tr && tr.PaleMountStrengthApplied && "PaleMountBaseStrength" in tr) ? tr.PaleMountBaseStrength : (("Strength" in tr) ? tr.Strength : 20);
            tr.Script = rolled.Script;
            if ("Strength" in tr)
            {
                tr.PaleMountBaseStrength <- footStr;
                if (!("PaleMountStrengthApplied" in tr) || !tr.PaleMountStrengthApplied)
                {
                    tr.Strength = ::Math.round(footStr * this.StrengthMult);
                    tr.PaleMountStrengthApplied <- true;
                }
            }
            ++summary.Mounted;
            if (isChamp) ++summary.MountedChamp; else ++summary.MountedNormal;
            if (this.isKnightKey(unitKey))
                hasMountedKnight = true;
        }
    }

    // Pass 2: roll Squires only after Knights are decided (§6.1 #3, §6.2)
    summary.HasMountedKnight = hasMountedKnight;
    foreach (sq in squires)
    {
        ++summary.Eligible;
        local isChamp = this.isTroopChampion(sq);
        local rolled = this.rollUnitMount("rf_squire", isChamp, rng, days, rateMult, hasMountedKnight);
        sq.PaleMountDecided <- true;
        if (rolled != null)
        {
            local footStr = ("PaleMountStrengthApplied" in sq && sq.PaleMountStrengthApplied && "PaleMountBaseStrength" in sq) ? sq.PaleMountBaseStrength : (("Strength" in sq) ? sq.Strength : 20);
            sq.Script = rolled.Script;
            if ("Strength" in sq)
            {
                sq.PaleMountBaseStrength <- footStr;
                if (!("PaleMountStrengthApplied" in sq) || !sq.PaleMountStrengthApplied)
                {
                    sq.Strength = ::Math.round(footStr * this.StrengthMult);
                    sq.PaleMountStrengthApplied <- true;
                }
            }
            ++summary.Mounted;
            if (isChamp) ++summary.MountedChamp; else ++summary.MountedNormal;
        }
    }

    return summary;
};

E.countCavalryInTroops <- function( _troops )
{
    local n = 0;
    if (_troops == null)
        return 0;
    foreach (tr in _troops)
    {
        if (tr == null || !("Script" in tr) || typeof tr.Script != "string")
            continue;
        if (this.isMountedScript(tr.Script) || tr.Script == this.GrandmasterScript)
            ++n;
        else if (tr.Script.find("goblin_wolfrider") != null || (("ID" in tr) && "GoblinWolfrider" in ::Const.EntityType && tr.ID == ::Const.EntityType.GoblinWolfrider))
            ++n;
    }
    return n;
};

// Apply the dispatch bonus by the actual owner. Nomads can use the same
// base human scripts but do not belong to a city-state regular army.
E.fieldMountRate <- function(party,rate=null,origin=null)
{
    if (party==null || ::MSU.isNull(party) || !this.isEnemyMountsEnabled()) return rate;
    local faction=null, t=origin;
    if (t==null)
    {
        try
        {
            if (!party.isParty()) return rate;
            faction=::World.FactionManager.getFaction(party.getFaction());
        }
        catch (e) { return rate; }
        if (faction==null || ::MSU.isNull(faction)) return rate;
        t=faction.getType();
    }
    if (t!=::Const.FactionType.NobleHouse && t!=::Const.FactionType.OrientalCityState) return rate;
    return (rate==null?this.getEnemyRateMult():rate)*1.5;
};

// Main world-entity finalizer: idempotent, persistent, S/L-safe.
E.finalizeWorldEntity <- function( _entity, _options = null )
{
    if (_entity != null && !::MSU.isNull(_entity) && _entity.getFlags().has("FH_RosterID")) return null;
    if (_entity == null || ::MSU.isNull(_entity))
        return null;
    local isPlayer = false;
    try { isPlayer = _entity.isPlayerControlled(); } catch (e) { isPlayer = false; }
    if (isPlayer)
        return null;

    local opts = _options != null ? _options : {};
    local force = "Force" in opts && opts.Force == true;
    local incremental = "Incremental" in opts && opts.Incremental == true;
    local flags = null;
    try { flags = _entity.getFlags(); } catch (e2) { flags = null; }

    if (!force && !incremental && this.hasFlagTruthy(flags, this.FlagDone))
        return null;

    local troops = null;
    try { troops = _entity.getTroops(); } catch (e3) { troops = null; }
    if (troops == null || troops.len() == 0)
        return null;

    local days = "Days" in opts ? opts.Days : this.readFlagInt(flags, this.FlagDay, this.getWorldDays());
    local seed = "Seed" in opts ? opts.Seed : this.getOrCreateSeed(_entity);
    local rng = this.makeRng(incremental ? (seed + troops.len() * 31) : seed);
    local spawnListID = "SpawnListID" in opts ? opts.SpawnListID : this.readFlagString(flags, "RF_Spawnlist", "");
    local allowTheme = !("AllowTheme" in opts) || opts.AllowTheme == true;

    local themeID = "";
    if (!incremental)
    {
        if ("Theme" in opts && typeof opts.Theme == "string")
            themeID = opts.Theme;
        else if (allowTheme && (flags==null || !flags.has("FH_LocalLine")))
            themeID = this.pickThemeForParty(_entity, spawnListID, rng, days);

        if (themeID != "" && (themeID in this.Themes))
            this.applyThemeBias(_entity, themeID, rng, this.detectPartyFactionTag(_entity, spawnListID));
    }
    else
    {
        themeID = this.readFlagString(flags, this.FlagTheme, "");
    }

    local rate="RateMult" in opts ? opts.RateMult : null;
    if (!("Garrison" in opts && opts.Garrison)) rate=this.fieldMountRate(_entity,rate,"SiegeOrigin" in opts?opts.SiegeOrigin:null);
    local summary = this.rollTroopArray(troops, {
        Days = days,
        RateMult = rate,
        Rng = rng,
        Garrison = "Garrison" in opts && opts.Garrison,
        Force = force
    });

    // Clear theme label if 0 cavalry actually spawned (§6.6: never label a 0-cavalry party as cavalry)
    local totalCav = this.countCavalryInTroops(troops);
    if (totalCav <= 0)
        themeID = "";

    if (flags != null)
    {
        flags.set(this.FlagSeed, seed);
        flags.set(this.FlagDay, days);
        flags.set(this.FlagDone, 1);
        flags.set(this.FlagTheme, themeID);
    }

    try { _entity.updateStrength(); } catch (e4) {}
    summary.Theme <- themeID;
    summary.Seed <- seed;
    summary.Day <- days;
    summary.TotalCavalry <- totalCav;
    return summary;
};

// ───────────────────────── World Map Cavalry Intelligence (§6.6) ─────────────────────────
E.formatQuantityBand <- function( _count, _exact = false )
{
    if (_exact)
        return _count + " 骑";
    if (_count <= 1)
        return "单骑";
    if (_count <= 3)
        return "少数（2–3 骑）";
    if (_count <= 6)
        return "数骑（4–6 骑）";
    if (_count <= 10)
        return "大股（7–10 骑）";
    return "成群（11 骑以上）";
};

E.isDevSpawnsInfoEnabled <- function()
{
    try
    {
        if ("Reforged" in ::getroottable() && ::Reforged != null && "Mod" in ::Reforged && ::Reforged.Mod != null)
            return ::Reforged.Mod.ModSettings.getSetting("Dev_SpawnsInfo").getValue() == true;
    }
    catch (e) {}
    return false;
};

E.getWorldIntel <- function( _entity )
{
    local intel = {
        TotalCavalry = 0,
        MountedCount = 0,
        WolfriderCount = 0,
        ByFamily = {},
        ByMount = {},
        MountOrder = [],
        QuantityBand = "",
        ThemeID = "",
        ThemeName = "",
        ThemeTactic = "",
        TooltipEntries = []
    };
    if (_entity == null || ::MSU.isNull(_entity))
        return intel;
    local troops = null;
    try { troops = _entity.getTroops(); } catch (e) { troops = null; }
    if (troops == null || troops.len() == 0)
        return intel;

    foreach (tr in troops)
    {
        if (tr == null || !("Script" in tr) || typeof tr.Script != "string" || tr.Script == "")
            continue;
        local mountID = null;
        local famID = null;
        local dispName = null;
        if ("FH_Profile" in tr && tr.FH_Profile.Mount!="")
        {
            mountID=tr.FH_Profile.Mount;
            famID=this.mountFamilyOf(mountID);
            dispName=this.mountDisplayName(mountID);
            ++intel.MountedCount;
        }
        else if (tr.Script in this.MountedToMeta)
        {
            mountID = this.MountedToMeta[tr.Script].Mount;
            famID = this.mountFamilyOf(mountID);
            dispName = this.mountDisplayName(mountID);
            ++intel.MountedCount;
        }
        else if (tr.Script == this.GrandmasterScript)
        {
            mountID = "unicorn";
            famID = "horse";
            dispName = this.mountDisplayName("unicorn");
            ++intel.MountedCount;
        }
        else if (tr.Script.find("goblin_wolfrider") != null || (("ID" in tr) && "GoblinWolfrider" in ::Const.EntityType && tr.ID == ::Const.EntityType.GoblinWolfrider))
        {
            mountID = "goblin_wolfrider";
            famID = "wolf";
            dispName = "座狼（狼骑）";
            ++intel.WolfriderCount;
        }

        if (mountID != null)
        {
            ++intel.TotalCavalry;
            intel.ByFamily[famID] <- (famID in intel.ByFamily) ? intel.ByFamily[famID] + 1 : 1;
            if (!(dispName in intel.ByMount))
            {
                intel.ByMount[dispName] <- 0;
                intel.MountOrder.push(dispName);
            }
            intel.ByMount[dispName] += 1;
        }
    }

    if (intel.TotalCavalry <= 0)
        return intel;

    local exact = this.isDevSpawnsInfoEnabled();
    intel.QuantityBand = this.formatQuantityBand(intel.TotalCavalry, exact);

    local typeParts = "";
    foreach (mName in intel.MountOrder)
    {
        local part = exact ? (mName + "×" + intel.ByMount[mName]) : mName;
        typeParts += (typeParts == "" ? "" : "、") + part;
    }

    intel.TooltipEntries.push({
        id = 25,
        type = "text",
        icon = this.IntelIcon,
        text = "骑兵情报：" + intel.QuantityBand + "（" + typeParts + "）"
    });

    local flags = null;
    try { flags = _entity.getFlags(); } catch (e2) { flags = null; }
    local tid = this.readFlagString(flags, this.FlagTheme, "");
    if (tid != "" && (tid in this.Themes))
    {
        local theme = this.Themes[tid];
        intel.ThemeID = tid;
        intel.ThemeName = theme.Name;
        intel.ThemeTactic = theme.Tactic;
        intel.TooltipEntries.push({
            id = 26,
            type = "hint",
            icon = this.ThemeIcon,
            text = "编队倾向：" + theme.Name + " — " + theme.Tactic
        });
    }

    return intel;
};

// ───────────────────────── Two-Stage Deferred Tactical Activation (§6.1) ─────────────────────────
// Stage 1: Subclass create() or Grandmaster hook ONLY records candidate info (never mounts early).
E.registerCandidate <- function( _actor, _unitKey, _mountID )
{
    local actor = unwrapActor(_actor);
    if (actor == null || !(_unitKey in this.Units))
        return null;
    local def = this.Units[_unitKey];
    local cand = {
        Unit = _unitKey,
        Mount = _mountID,
        BaseScript = def.BaseScript,
        Activated = false,
        Rejected = false,
        RejectReason = "",
        XPApplied = false
    };
    actor.m.PaleMountCandidate <- cand;
    actor.m.PaleMountProto <- def.BaseScript;
    try
    {
        local flags = actor.getFlags();
        if (flags != null)
            flags.set("PaleMountProto", def.BaseScript);
    }
    catch (e) {}
    return cand;
};

E.isActorChampion <- function( _actor )
{
    local actor = unwrapActor(_actor);
    if (actor == null)
        return false;
    try
    {
        if (actor.getSkills().hasSkill("racial.champion"))
            return true;
    }
    catch (e) {}
    try
    {
        if (actor.m.IsMiniboss == true)
            return true;
    }
    catch (e2) {}
    try
    {
        local wt = actor.getWorldTroop();
        if (this.isTroopChampion(wt))
            return true;
    }
    catch (e3) {}
    return false;
};

// A fixed encounter leader always has a champion mount. An ordinary
// champion has a one-in-four chance, independently of mount availability.
E.rollBloodline <- function(boss, champion, mount)
{
    if (mount=="" || !(mount in M.Mounts)) return false;
    return boss || (champion && ::Math.rand(1,4)==1);
};

// Native troops persist Name, Script, Variant and party identity, but discard
// custom table fields when serialized. Derive a stable quartile for that pair.
E.namedBloodline <- function(seed, party, name, script, variant)
{
    local token=seed+"|"+party+"|"+name+"|"+script+"|"+variant, v=731;
    for (local i=0; i<token.len(); ++i) v=(v*131+token[i])&0x7fffffff;
    v=(v*1664525+1013904223)&0x7fffffff;
    return (v/8192)%4==0;
};

E.bloodlineFor <- function(actor, unit, profile=null)
{
    local t=actor.getWorldTroop(), flags=actor.getFlags();
    if (profile==null && t!=null && "FH_Profile" in t) profile=t.FH_Profile;
    if (profile!=null)
    {
        if (profile.Boss) return true;
        if ("Bloodline" in profile && profile.Champion) return profile.Bloodline;
    }
    if (unit=="pale_crusader_boss_grandmaster" || flags.has("FH_Boss") || flags.has("FH_PatrolBoss")
        || flags.has("PaleCrusaderBoss") || flags.has("PaleLegendaryChampion")) return true;
    local script=S.scriptBase(::IO.scriptFilenameByHash(actor.ClassNameHash));
    if (S.ChampionNames.fixed(script)) return true;
    if (!this.isActorChampion(actor)) return false;
    if (flags.has("PaleMountLineage")) return flags.getAsInt("PaleMountLineage")==1;
    local result=false;
    if (t!=null && "PaleMountLineage" in t) result=t.PaleMountLineage;
    else
    {
        local name=t!=null && "Name" in t?t.Name:"";
        if (!S.ChampionNames.valid(name,actor.getType())) name=flags.get("PaleChampionName");
        if (t!=null && S.ChampionNames.valid(name,actor.getType()))
        {
            local party="Party" in t && t.Party!=null && !::MSU.isNull(t.Party) ? t.Party.getID() : 0;
            result=this.namedBloodline(::World.Assets.getSeedString(),party,name,script,"Variant" in t?t.Variant:0);
        }
        else result=::Math.rand(1,4)==1;
        if (t!=null) t.PaleMountLineage <- result;
    }
    flags.set("PaleMountLineage",result?1:2);
    return result;
};

// Some flying units attach in onSpawned before setupEntity assigns the
// world troop or calls makeMiniboss. Reconcile without recreating the mount.
E.syncBloodline <- function(actor, profile=null)
{
    local st=M.getState(actor);
    if (st==null || !st.Riding || !("IsEnemyMount" in st) || !st.IsEnemyMount || st.Temporary) return;
    local champ=this.bloodlineFor(actor,st.Unit,profile);
    local upgrade=!("ChampionQuality" in st.Record) && (champ || this.isActorChampion(actor) ||
        (profile!=null && (profile.Champion || profile.Boss)));
    if (upgrade)
    {
        local r=st.Record, traits=M.Traits, def=M.Mounts[r.Mount], previous=traits.index(r).Keys;
        local rolled=traits.index({Traits=traits.roll(def,r,{TraitChampion=true})}).Keys;
        local keep=[];
        foreach (key in previous)
            if (traits.Registry[key].Polarity==0 && traits.Registry[key].Pool==def.Family) { keep.push(key); break; }
        if (keep.len()==0 && rolled.len()>0) keep.push(rolled[0]);
        foreach (pool in [previous,rolled]) foreach (key in pool)
            if (keep.len()<rolled.len() && traits.Registry[key].Polarity!=2 && traits.canAdd(def,keep,key)) keep.push(key);
        traits.replaceKeys(r,keep);
        r.ChampionQuality <- true;
    }
    if (!upgrade && M.isChampRecord(st.Record)==champ) return;
    st.Record.Champ=champ;
    M.refreshDurabilityMax(actor);
    M.refreshMountFatigue(actor);
    actor.getSkills().update();
};

// ───────────────────────── Enemy Mounted Lance Distribution ─────────────────────────
// Only eligible mounted units on horse/camel roll a chance to carry a Lance (never foot, never everyone).
// Preserves Champion named/legendary rolls, equips faction shield when replacing a 2H weapon, and always
// supplies a 1H backup melee weapon in Bag so AI can switch on break, dismount, or bogged melee.
E.LanceConfigs <- {
    knight = {
        Chance = 35, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_heavy_lance"],
        ChampNamed = "scripts/items/weapons/named/named_pale_heavy_lance",
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/noble_sword", "scripts/items/weapons/warhammer", "scripts/items/weapons/fighting_axe"]
    },
    rf_knight_anointed = {
        Chance = 35, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_heavy_lance"],
        ChampNamed = "scripts/items/weapons/named/named_pale_heavy_lance",
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/noble_sword", "scripts/items/weapons/warhammer", "scripts/items/weapons/winged_mace"]
    },
    rf_marshal = {
        Chance = 25, Families = ["horse"], SpearTier = "B",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        ChampLances = ["scripts/items/weapons/pale_heavy_lance"],
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/noble_sword", "scripts/items/weapons/winged_mace"]
    },
    hedge_knight = {
        Chance = 20, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_war_lance", "scripts/items/weapons/pale_heavy_lance"],
        Shield = "scripts/items/shields/kite_shield",
        Backups = ["scripts/items/weapons/fighting_axe", "scripts/items/weapons/winged_mace", "scripts/items/weapons/noble_sword"]
    },
    rf_squire = {
        Chance = 20, Families = ["horse"], SpearTier = "C",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/arming_sword"]
    },
    pale_crusader_paladin = {
        Chance = 30, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_crusader_lance"],
        Shield = "scripts/items/shields/pale_crusader_kite_shield",
        Backups = ["scripts/items/weapons/pale_crusader_sword", "scripts/items/weapons/pale_crusader_mace"]
    },
    pale_crusader_paladin_exemplar = {
        Chance = 35, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_crusader_lance"],
        ChampNamed = "scripts/items/weapons/named/named_pale_crusader_lance",
        Shield = "scripts/items/shields/pale_crusader_kite_shield",
        Backups = ["scripts/items/weapons/pale_crusader_sword", "scripts/items/weapons/pale_crusader_warhammer"]
    },
    pale_crusader_oathbringer = {
        Chance = 20, Families = ["horse"], SpearTier = "B",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        UpgradeChance = 10, UpgradeLance = "scripts/items/weapons/pale_crusader_lance",
        Shield = "scripts/items/shields/pale_crusader_kite_shield",
        Backups = ["scripts/items/weapons/pale_crusader_sword", "scripts/items/weapons/pale_crusader_flail"]
    },
    zombie_knight = {
        Chance = 20, Families = ["horse"], SpearTier = "C",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/fighting_axe", "scripts/items/weapons/winged_mace"]
    },
    rf_zombie_hero = {
        Chance = 25, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_war_lance", "scripts/items/weapons/pale_heavy_lance"],
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/fighting_axe", "scripts/items/weapons/noble_sword"]
    },
    rf_skeleton_legatus = {
        Chance = 25, Families = ["horse"], SpearTier = "A",
        Lances = ["scripts/items/weapons/pale_nether_lance"],
        Shield = "scripts/items/shields/ancient/tower_shield",
        Backups = ["scripts/items/weapons/ancient/khopesh", "scripts/items/weapons/ancient/ancient_sword"]
    },
    rf_skeleton_centurion = {
        Chance = 20, Families = ["horse"], SpearTier = "C",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        ChampLances = ["scripts/items/weapons/pale_nether_lance"],
        Shield = "scripts/items/shields/ancient/coffin_shield",
        Backups = ["scripts/items/weapons/ancient/khopesh", "scripts/items/weapons/ancient/ancient_sword"]
    },
    rf_bandit_baron = {
        Chance = 20, Families = ["horse"], SpearTier = "B",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/kite_shield",
        Backups = ["scripts/items/weapons/fighting_axe", "scripts/items/weapons/arming_sword", "scripts/items/weapons/morning_star"]
    },
    rr_bandit_captain = {
        Chance = 15, Families = ["horse"], SpearTier = "C",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/arming_sword", "scripts/items/weapons/morning_star"]
    },
    officer = {
        Chance = 25, Families = ["camel", "horse"], SpearTier = "B",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/oriental/metal_round_shield",
        Backups = ["scripts/items/weapons/oriental/saif", "scripts/items/weapons/oriental/heavy_southern_mace"]
    },
    nomad_leader = {
        Chance = 15, Families = ["horse", "camel"], SpearTier = "C",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/oriental/southern_light_shield",
        Backups = ["scripts/items/weapons/oriental/saif", "scripts/items/weapons/oriental/light_southern_mace"]
    },
    bounty_hunter = {
        Chance = 15, Families = ["horse"], SpearTier = "C",
        Lances = ["scripts/items/weapons/pale_war_lance"],
        Shield = "scripts/items/shields/heater_shield",
        Backups = ["scripts/items/weapons/arming_sword", "scripts/items/weapons/winged_mace"]
    }
};

E.LanceSpearKingRollOverride <- null;

// Grant tiered Reforged Spear perk-group (pg.rf_spear) skills when a mounted enemy rolls a Lance.
// Original weapon perk group is preserved so switching to the backup 1H melee weapon remains effective.
// - Tier A (and all Champions): full pg.rf_spear (Through the Gaps + Spear Mastery + King of All Weapons).
// - Tier B (balanced): Through the Gaps guaranteed + 50% King of All Weapons; no Spear Mastery.
// - Tier C: Through the Gaps only; no Spear Mastery, no King of All Weapons.
E.grantLanceSpearPerks <- function( _actor, _unitKey, _isChamp, _forceKingRoll = null )
{
    if (_actor == null || !(_unitKey in this.LanceConfigs))
        return [];
    local cfg = this.LanceConfigs[_unitKey];
    local tier = _isChamp ? "A" : (("SpearTier" in cfg) ? cfg.SpearTier : "C");
    local skills = _actor.getSkills();
    if (skills == null)
        return [];

    local want = [["perk.rf_through_the_gaps", "scripts/skills/perks/perk_rf_through_the_gaps"]];
    if (tier == "A")
    {
        want.push(["perk.mastery.spear", "scripts/skills/perks/perk_mastery_spear"]);
        want.push(["perk.rf_king_of_all_weapons", "scripts/skills/perks/perk_rf_king_of_all_weapons"]);
    }
    else if (tier == "B")
    {
        local kRoll = _forceKingRoll != null
            ? _forceKingRoll
            : (this.LanceSpearKingRollOverride != null ? this.LanceSpearKingRollOverride : ::Math.rand(1, 100));
        if (kRoll <= 50)
            want.push(["perk.rf_king_of_all_weapons", "scripts/skills/perks/perk_rf_king_of_all_weapons"]);
    }

    local added = [];
    foreach (pair in want)
    {
        if (!skills.hasSkill(pair[0]))
        {
            try
            {
                skills.add(::new(pair[1]));
                added.push(pair[0]);
            }
            catch (eP) { ::logWarning("[PaleSovereign.Mounts.Enemies] lance spear perk add failed (" + pair[0] + "): " + eP); }
        }
    }
    return added;
};

E.maybeEquipEnemyLance <- function( _actor, _unitKey, _mountID, _isChamp, _forceRoll = null )
{
    if (_actor == null || !(_unitKey in this.LanceConfigs) || !(_mountID in M.Mounts))
        return false;
    local cfg = this.LanceConfigs[_unitKey];
    local famID = M.Mounts[_mountID].Family;
    if (cfg.Families.find(famID) == null)
        return false;

    local items = _actor.getItems();
    if (items == null)
        return false;
    local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (main != null && main != -1)
    {
        // Never overwrite an already-equipped Lance, Named, or Legendary weapon!
        if (M.isLance(main))
            return false;
        if (main.isItemType(::Const.Items.ItemType.Named) || main.isItemType(::Const.Items.ItemType.Legendary))
            return false;
    }

    local roll = _forceRoll != null ? _forceRoll : ::Math.rand(1, 100);
    if (roll > cfg.Chance)
        return false;

    // Pick lance script
    local lanceScript = null;
    if (_isChamp && ("ChampNamed" in cfg) && cfg.ChampNamed != null && ::Math.rand(1, 100) <= 25)
        lanceScript = cfg.ChampNamed;
    else if (_isChamp && ("ChampLances" in cfg) && cfg.ChampLances.len() > 0)
        lanceScript = cfg.ChampLances[::Math.rand(0, cfg.ChampLances.len() - 1)];
    else if (("UpgradeChance" in cfg) && ("UpgradeLance" in cfg) && ::Math.rand(1, 100) <= cfg.UpgradeChance)
        lanceScript = cfg.UpgradeLance;
    else
        lanceScript = cfg.Lances[::Math.rand(0, cfg.Lances.len() - 1)];

    local lance = null;
    try { lance = ::new(lanceScript); } catch (eL) { lance = null; }
    if (lance == null)
        return false;

    // Preserve original 1H melee weapon as backup in Bag; if original was 2H or absent, equip faction shield + 1H backup.
    local backup = null;
    if (main != null && main != -1)
    {
        local wasOneHandedMelee = main.isItemType(::Const.Items.ItemType.MeleeWeapon) && !main.isItemType(::Const.Items.ItemType.TwoHanded);
        items.unequip(main);
        if (wasOneHandedMelee)
            backup = main;
    }

    local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    if ((off == null || off == -1) && ("Shield" in cfg) && cfg.Shield != null && cfg.Shield != "")
    {
        try
        {
            local sh = ::new(cfg.Shield);
            if (sh != null)
                items.equip(sh);
        }
        catch (eSh) {}
    }

    items.equip(lance);
    lance.setCondition(lance.getConditionMax());

    if (backup == null && ("Backups" in cfg) && cfg.Backups.len() > 0)
    {
        local bScript = cfg.Backups[::Math.rand(0, cfg.Backups.len() - 1)];
        try { backup = ::new(bScript); } catch (eB) { backup = null; }
    }
    if (backup != null && items.hasEmptySlot(::Const.ItemSlot.Bag))
        items.addToBag(backup);

    this.grantLanceSpearPerks(_actor, _unitKey, _isChamp);
    return true;
};

// Stage 2: Runs ONLY after final equipment, attachments, makeMiniboss, and post-spawn gear swaps complete.
// If weight > 30 (for weight-limited families) or checkRide fails: falls back to foot cleanly with
// NO attach, NO horsemanship perks, NO XP boost, and NO post-battle mount/armor drop.
E.activateActor <- function( _actor )
{
    local actor = unwrapActor(_actor);
    if (actor == null || !actor.isAlive() || actor.isDying())
        return { OK = false, Reason = "invalid", FellBackToFoot = false };

    if (actor.getFlags().get("FH_UnitUID") != null && actor.m.PaleApprovedMountID != null)
        return { OK = actor.m.PaleApprovedMountID != "", Reason = "allocated", FellBackToFoot = false };
    local cand = null;
    try { cand = actor.m.PaleMountCandidate; } catch (e) { cand = null; }

    // Ensure Grandmaster is always recognized as a fixed Unicorn candidate even if spawned directly
    if (cand == null)
    {
        local isGM = false;
        try
        {
            if ("PaleCrusaderBossGrandmaster" in ::Const.EntityType && actor.getType() == ::Const.EntityType.PaleCrusaderBossGrandmaster)
                isGM = true;
        }
        catch (e2) {}
        if (!isGM)
        {
            try
            {
                if (::IO.scriptFilenameByHash(actor.ClassNameHash) == this.GrandmasterScript)
                    isGM = true;
            }
            catch (e3) {}
        }
        if (isGM)
            cand = this.registerCandidate(actor, "pale_crusader_boss_grandmaster", "unicorn");
    }

    if (cand == null)
        return { OK = false, Reason = "not_candidate", FellBackToFoot = false };

    if (cand.Activated)
        return { OK = true, Reason = "", State = M.getState(actor), FellBackToFoot = false };
    if (cand.Rejected)
        return { OK = false, Reason = cand.RejectReason, FellBackToFoot = true };

    if (!(cand.Mount in M.Mounts))
    {
        cand.Rejected = true;
        cand.RejectReason = "mount_not_registered";
        return { OK = false, Reason = cand.RejectReason, FellBackToFoot = true };
    }

    // Check final equipment weight & mount eligibility
    local check = M.checkRide(actor, cand.Mount);
    local mountDef = M.Mounts[cand.Mount];
    local famDef = M.Families[mountDef.Family];
    if (!check.OK || (M.getEffectiveMountProps(cand.Mount).LimitWeight && check.Weight > M.WeightLimit))
    {
        cand.Rejected = true;
        cand.RejectReason = check.Reason != "" ? check.Reason : ("甲重 " + check.Weight + " / " + M.WeightLimit + "，改步战");
        return { OK = false, Reason = cand.RejectReason, Weight = check.Weight, FellBackToFoot = true };
    }

    local unitDef = this.Units[cand.Unit];
    local isChamp = unitDef.Fixed ? false : this.isActorChampion(actor);
    local footXP = actor.m.XP;

    // 1. Grant fixed enemy horsemanship perks BEFORE attach so Hooves (+15% durability) applies immediately
    local perkKeys = this.selectPerksForActor(actor, cand.Unit, cand.Mount, isChamp, footXP);
    local skills = actor.getSkills();
    local addedPerks = [];
    foreach (pk in perkKeys)
    {
        if (pk in this.PerkScripts && !skills.hasSkill(M.Perk[pk]))
        {
            try
            {
                skills.add(::new(this.PerkScripts[pk]));
                addedPerks.push(M.Perk[pk]);
            }
            catch (e4) { ::logWarning("[PaleSovereign.Mounts.Enemies] perk add failed (" + pk + "): " + e4); }
        }
    }

    // 2. Build mount record and fixed enemy saddle armor (FactoryGiven = true prevents duplicate factory armor)
    local rec = M.newRecord(cand.Mount, { Source = "enemy", FactoryGiven = true, Champ = this.bloodlineFor(actor,cand.Unit), TraitChampion=isChamp });
    local armorID = this.getArmorFor(cand.Unit, cand.Mount);
    if (armorID != "" && (armorID in M.Armors) && M.checkArmor(cand.Mount, armorID) == null)
        M.putArmor(rec, M.newArmorRecord(armorID, { Source = "enemy" }));

    // 2b. Optional Lance loadout roll for eligible mounted horse/camel enemies (BEFORE attach so MountFatMax reflects final gear).
    if (!unitDef.Fixed)
        this.maybeEquipEnemyLance(actor, cand.Unit, cand.Mount, isChamp);

    // 3. Attach mount state (refreshDurabilityMax scales durability for Hooves; enemy starts at full durability)
    local state = M.attach(actor, rec, { Unit = cand.Unit, IsEnemyMount = true });
    if (state == null)
    {
        foreach (pid in addedPerks)
            try { skills.removeByID(pid); } catch (e5) {}
        cand.Rejected = true;
        cand.RejectReason = "attach_failed";
        return { OK = false, Reason = cand.RejectReason, FellBackToFoot = true };
    }
    state.Record.Dur = state.Record.DurMax;

    // 4. Apply ×1.25 XP once for random enemy cavalry (§6.1 #4; Grandmaster retains fixed boss XP)
    if (!unitDef.Fixed && !cand.XPApplied)
    {
        actor.m.XP = ::Math.round(footXP * this.XPMult).tointeger();
        cand.XPApplied = true;
    }

    skills.update();
    actor.setDirty(true);
    cand.Activated = true;

    return {
        OK = true,
        Reason = "",
        State = state,
        Perks = perkKeys,
        Armor = armorID,
        Weight = check.Weight,
        FellBackToFoot = false
    };
};

E.activateAllCandidates <- function()
{
    local results = { Activated = 0, Rejected = 0 };
    if (!("Entities" in ::Tactical) || ::Tactical.Entities == null)
        return results;
    local all = ::Tactical.Entities.getAllInstancesAsArray();
    foreach (actor in all)
    {
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive())
            continue;
        local res = this.activateActor(actor);
        if ("FH" in S && "lockOrdinaryMount" in S.FH) S.FH.lockOrdinaryMount(actor);
        if (res.OK)
            ++results.Activated;
        else if (res.FellBackToFoot)
            ++results.Rejected;
    }
    return results;
};

// ───────────────────────── Crusader HQ First-Clear Unicorn Guarantee (§6.5, §5.4) ─────────────────────────
E.isHQUnicornAwarded <- function()
{
    if (!("World" in ::getroottable()) || ::World == null || !("Flags" in ::World) || ::World.Flags == null)
        return false;
    return this.readFlagInt(::World.Flags, this.HQUnicornFlag, 0) != 0;
};

// Grants exactly 1 Unicorn (with blessed_barding) on first Crusader HQ conquest.
// If player stash is full (or _lootTable == null), routes via M.storeRecord() directly to Pending.
E.awardHQUnicorn <- function( _lootTable = null )
{
    if ("FH" in S && "validHQWin" in S.FH && !S.FH.validHQWin()) return null;
    if (this.isHQUnicornAwarded())
        return null;
    if (!("unicorn" in M.Mounts))
    {
        ::logWarning("[PaleSovereign.Mounts.Enemies] unicorn mount definition not loaded yet; cannot award HQ Unicorn.");
        return null;
    }
    local rec = M.newRecord("unicorn", { Source = "hq_reward", FactoryGiven = true });
    if ("blessed_barding" in M.Armors && M.checkArmor("unicorn", "blessed_barding") == null)
    {
        local armorRec = M.newArmorRecord("blessed_barding", { Source = "hq_reward" });
        if (M.putArmor(rec, armorRec))
            rec.FactoryArmorUID <- armorRec.UID;
    }

    if ("World" in ::getroottable() && ::World != null && "Flags" in ::World && ::World.Flags != null)
        ::World.Flags.set(this.HQUnicornFlag, 1);

    local hasStashSpace = false;
    try
    {
        if ("Assets" in ::World && ::World.Assets != null && ::World.Assets.getStash() != null)
            hasStashSpace = ::World.Assets.getStash().hasEmptySlot();
    }
    catch (e) { hasStashSpace = false; }

    if (_lootTable != null && hasStashSpace)
    {
        _lootTable.push(M.makeMountItem(rec));
        return { Record = rec, Delivery = "loot" };
    }

    local storedDirect = M.storeRecord(rec, false);
    return { Record = rec, Delivery = storedDirect ? "stash" : "pending" };
};

// Guard against consuming the once-per-campaign HQ Unicorn flag during arena / no-loot / scenario battles.
E.isLootAllowedInCurrentBattle <- function()
{
    try
    {
        if ("Tactical" in ::getroottable() && ::Tactical != null && "State" in ::Tactical && ::Tactical.State != null)
        {
            local st = ::Tactical.State;
            try
            {
                if (st.isScenarioMode())
                    return false;
            }
            catch (e1) {}
            local props = null;
            try { props = st.m.StrategicProperties; } catch (e2) { props = null; }
            if (props != null)
            {
                local isArena = false;
                local noLoot = false;
                try { isArena = props.IsArenaMode == true; } catch (e3) {}
                try { noLoot = props.IsLootingProhibited == true; } catch (e4) {}
                if (isArena || noLoot)
                    return false;
            }
        }
    }
    catch (e) {}
    return true;
};

// 当前战斗是否在攻打净世圣廷（按战场模板判断，与祭坛结界的判定一致）。
E.isCrusaderHQBattle <- function()
{
    try
    {
        return ::Tactical.State.m.StrategicProperties.LocationTemplate.Template[0] == "tactical.pale_crusader_hq";
    }
    catch (e) {}
    return false;
};

// Deduplicate Grandmaster Unicorn via P1's single post-battle ledger (§5.4, §6.5).
// Never allow generic enemy loot to drop a second Unicorn or separate Unicorn barding.
// 首通坐骑只在攻破圣廷时发（独角兽被打垮也照发）；在别处打赢大团长不发、不核销标记，留到攻破圣廷。
M.on("settle.before", function( _context )
{
    if (_context == null || !("Entry" in _context) || _context.Entry == null)
        return;
    local entry = _context.Entry;
    if (entry.Side != "enemy" || entry.Record == null || entry.Record.Mount != "unicorn")
        return;

    // Suppress generic capture / wreck / separate barding drop so Unicorn can NEVER double-drop.
    _context.Outcome.Result = "none";
    _context.Outcome.DropArmor = false;

    if (_context.Victory && E.isCrusaderHQBattle() && !E.isHQUnicornAwarded() && E.isLootAllowedInCurrentBattle())
        E.awardHQUnicorn(null);
});

// Unicorn retreats to the high altar as light when destroyed; leaves no corpse/remains (§6.5).
M.on("rider.dismounted", function( _context )
{
    if (_context == null || _context.State == null || _context.State.Mount == null)
        return;
    if (_context.State.Mount.ID == "unicorn" && _context.Reason == "destroyed")
    {
        _context.State.NoCorpseDecal <- true;
        M.log(_context.Actor, "的独角兽化作圣光退回主祭坛，未留尸骸");
    }
});

// ───────────────────────── Modern Hooks (Executed in Late Bucket) ─────────────────────────
mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.m.PaleMountCandidate <- null;
    q.m.PaleMountProto <- null;
});

// 重铸恶徒扩展的三种游牧单位和两种野蛮人漏设了头部外观：看上去没有头，打死时取不到头部贴图而报错，
// 生命打空了也死不掉。补上外观；野蛮人的纹身贴图跟体型走，体型重抽后一并换成对应的。
foreach (key in ["rr_nomad_dervish", "rr_nomad_desert_hawk", "rr_nomad_sand_stalker", "rr_barbarian_axe_hurler", "rr_barbarian_ironbreaker"])
    mod.hook("scripts/entity/tactical/enemies/" + key, function(q)
    {
        q.onInit = @(__original) function()
        {
            __original();
            if (this.getSprite("head").HasBrush)
                return;
            local body = this.getSprite("body"), before = body.HasBrush ? body.getBrush().Name : "", tattoo = this.getSprite("tattoo_body");
            local at = before != "" && tattoo.HasBrush ? tattoo.getBrush().Name.find(before) : null, prefix = at != null ? tattoo.getBrush().Name.slice(0, at) : null;
            this.setAppearance();
            if (prefix != null && ::doesBrushExist(prefix + body.getBrush().Name))
                tattoo.setBrush(prefix + body.getBrush().Name);
        };
    });

mod.hook("scripts/entity/tactical/humans/boss/pale_crusader_boss_grandmaster", function(q)
{
    q.create = @(__original) function()
    {
        __original();
        E.registerCandidate(this, "pale_crusader_boss_grandmaster", "unicorn");
    };
});

mod.hook("scripts/entity/world/locations/legendary/pale_crusader_hq_location", function(q)
{
    q.onSpawned = @(__original) function()
    {
        E.BatchDepth += 1;
        local caught = null;
        try { __original(); }
        catch (e) { caught = e; }
        E.BatchDepth = ::Math.max(0, E.BatchDepth - 1);
        if (caught != null)
            throw caught;
        E.finalizeWorldEntity(this, { AllowTheme = false });
    };

    q.onDropLootForPlayer = @(__original) function( _lootTable )
    {
        __original(_lootTable);
        E.awardHQUnicorn(_lootTable);
    };
});

mod.hook("scripts/entity/world/world_entity", function(q)
{
    // Append real cavalry intel & theme tendency when scouting visibility allows troop composition display.
    // Leaving location.getTooltip untouched preserves Lair_Info_Compilation seamlessly.
    q.getTroopComposition = @(__original) function()
    {
        local ret = __original();
        if (ret == null)
            return ret;
        local intel = E.getWorldIntel(this);
        if (intel.TooltipEntries.len() > 0)
            ret.extend(intel.TooltipEntries);
        return ret;
    };

    // Preserve pre-existing and saved parties without re-rolling on load (§6.1 #1).
    q.onDeserialize = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        try
        {
            if (this.m.Troops != null && this.m.Troops.len() > 0)
            {
                foreach (tr in this.m.Troops)
                    if (tr != null && typeof tr == "table")
                        tr.PaleMountDecided <- true;
                local flags = this.getFlags();
                if (flags != null && !E.hasFlagTruthy(flags, E.FlagDone))
                    flags.set(E.FlagDone, 1);
            }
        }
        catch (e) {}
        return ret;
    };
});

mod.hook("scripts/entity/world/location", function(q)
{
    q.createDefenders = @(__original) function()
    {
        local flags = null;
        try { flags = this.getFlags(); } catch (e) { flags = null; }
        local previous = null;
        if (flags != null)
        {
            // Air support belongs to one roster, not the whole lifetime of the camp.
            // A refresh that retains any old troop is incremental and cannot roll twice.
            if (flags.has("PaleFlightSpawnInjected") && !flags.has("FH_RosterID") && !flags.has("FH_ManagedFacility")
                && this.isLocationType(::Const.World.LocationType.Lair) && !this.isLocationType(::Const.World.LocationType.Unique))
            {
                previous = {};
                if (this.m.Troops != null) foreach (tr in this.m.Troops) if (tr != null) previous[tr] <- true;
            }
            flags.remove(E.FlagDone);
            flags.remove(E.FlagTheme);
            flags.remove(E.FlagDay);
        }
        E.BatchDepth += 1;
        local caught = null;
        local ret = null;
        try { ret = __original(); }
        catch (e2) { caught = e2; }
        E.BatchDepth = ::Math.max(0, E.BatchDepth - 1);
        if (caught != null)
            throw caught;

        if (previous != null && this.m.Troops != null && this.m.Troops.len() > 0)
        {
            local fresh = true;
            foreach (tr in this.m.Troops)
                if (tr != null && tr in previous) { fresh = false; break; }
            if (fresh) flags.remove("PaleFlightSpawnInjected");
        }

        // Derive deterministic seed from CombatSeed + DefenderSpawnDay so S/L on the same day is stable,
        // while genuine defender respawns days later advance both day and seed cleanly.
        local cseed = 0;
        try { cseed = this.getCombatSeed(); } catch (e3) { cseed = 0; }
        local sday = 0;
        try { sday = this.m.DefenderSpawnDay; } catch (e4) { sday = 0; }
        local seed = cseed != 0 ? (cseed + sday * 131) : E.readFlagInt(flags, E.FlagSeed, null);
        if (seed == null || seed == 0)
            seed = ::Math.rand(1, 2147483646);
        if (seed < 0) seed = -seed;
        seed = (seed % 2147483646) + 1;
        if (flags != null)
            flags.set(E.FlagSeed, seed);

        local spawnListID = "";
        try
        {
            if (this.m.DefenderSpawnList != null)
            {
                foreach (id, s in ::Const.World.Spawn)
                    if (s == this.m.DefenderSpawnList)
                    {
                        spawnListID = id;
                        break;
                    }
            }
        }
        catch (e5) {}

        E.finalizeWorldEntity(this, { SpawnListID = spawnListID, Seed = seed, Garrison=true });
        return ret;
    };
});

mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.spawn = @(__original) function( _properties )
    {
        local prev = E.DeferringSpawn;
        E.DeferringSpawn = true;
        local caught = null;
        local ret = null;
        try { ret = __original(_properties); }
        catch (e) { caught = e; }
        E.DeferringSpawn = prev;
        if (caught != null)
            throw caught;
        return ret;
    };

    q.setupEntity = @(__original) function( _e, _t )
    {
        local team=_t.Faction, ret=null;
        // Resolve equipment heraldry against the real house. Scripted battles can use
        // PlayerAnimals or Enemy for allegiance, neither of which owns a noble banner.
        if ("FH_Profile" in _t && _t.FH_Profile.Kind=="north" && team!=_t.FH_Profile.Origin)
        {
            _t.FH_EquipmentTeam <- team;
            _t.Faction=_t.FH_Profile.Origin;
            try { ret=__original(_e,_t); }
            catch (ex) { _t.Faction=team; delete _t.FH_EquipmentTeam; throw ex; }
            _t.Faction=team;
            delete _t.FH_EquipmentTeam;
            _e.setFaction(team);
        }
        else ret=__original(_e,_t);
        // When spawned outside full battle initMap (e.g. scripted mid-battle reinforcement or direct test),
        // activate right after Callback + makeMiniboss + assignRandomEquipment finish.
        if ("FH_Profile" in _t && "FH" in S && "approveActor" in S.FH)
            S.FH.approveActor(_e,_t.FH_Profile);
        else if (!E.DeferringSpawn)
        {
            E.activateActor(_e);
            if ("FH" in S && "lockOrdinaryMount" in S.FH) S.FH.lockOrdinaryMount(_e);
        }
        E.syncBloodline(_e);
        if ("FH" in S && "encounterActor" in S.FH)
        {
            S.FH.encounterActor(_e,_t);
            if (!E.DeferringSpawn) S.FH.actionGear(_e);
        }
        if (!_e.isAlliedWithPlayer() && _e.isPlacedOnMap() && S.Flight.isFlyer(_e))
        {
            S.Flight.grantFlightSkills(_e);
            S.Flight.startEntryFlight(_e);
        }
        return ret;
    };
});

mod.hook("scripts/states/tactical_state", function(q)
{
    // Late bucket hook runs AFTER crusader_world.nut HQ gear swaps and castle_garrison postSpawnPaleAllies.
    q.initMap = @(__original) function()
    {
        local prev = E.DeferringSpawn;
        E.DeferringSpawn = true;
        local caught = null;
        local ret = null;
        try { ret = __original(); }
        catch (e) { caught = e; }
        E.DeferringSpawn = prev;
        if (caught != null)
            throw caught;
        E.activateAllCandidates();
        if ("FH" in S && S.FH.Enabled && "actionGear" in S.FH)
            foreach (unit in ::Tactical.Entities.getAllInstancesAsArray()) S.FH.actionGear(unit);
        if ("FH" in S && S.FH.Enabled && S.FH.Active!=null) S.FH.installObjectives(S.FH.Active);
        return ret;
    };
});

// ───────────────────────── AfterHooks Runtime Wiring (Idempotent) ─────────────────────────
E.syncPrototypeMaps <- function()
{
    // 1. Register all mounted subclasses in Reforged's RF_ScriptToTroopMap (prevents Dev_SpawnsInfo crash)
    try
    {
        if ("World" in ::Const && "Spawn" in ::Const.World && "RF_ScriptToTroopMap" in ::Const.World.Spawn
            && ::Const.World.Spawn.RF_ScriptToTroopMap != null)
        {
            local rfMap = ::Const.World.Spawn.RF_ScriptToTroopMap;
            foreach (mScript, bScript in this.MountedToBase)
            {
                if (!(mScript in rfMap) && (bScript in rfMap))
                    rfMap[mScript] <- rfMap[bScript];
            }
        }
    }
    catch (e) {}

    // 2. Register all undead/orc/goblin mounted subclasses in BGP.Necro.RaiseMap (for raise/tame/bind)
    try
    {
        if ("BGP" in ::getroottable() && ::BGP != null && "Necro" in ::BGP && ::BGP.Necro != null && "RaiseMap" in ::BGP.Necro)
        {
            local rMap = ::BGP.Necro.RaiseMap;
            foreach (mScript, bScript in this.MountedToBase)
            {
                if (!(mScript in rMap) && (bScript in rMap))
                    rMap[mScript] <- rMap[bScript];
            }
        }
    }
    catch (e2) {}

    // 3. Register prototypes with sibling mounts_raise.nut if loaded
    try
    {
        if ("Raise" in M && M.Raise != null && "registerPrototype" in M.Raise)
        {
            foreach (mScript, bScript in this.MountedToBase)
                M.Raise.registerPrototype(mScript, bScript);
        }
    }
    catch (e3) {}
};

// Detect active daily Arena or Arena Tournament contract so addUnitsToCombat defers rolling
// until world_state.startCombat rolls every arena combatant once at full tier (ignoring Day 50 gate, no cap).
E.isArenaContractActive <- function()
{
    try
    {
        if ("World" in ::getroottable() && ::World != null && "Contracts" in ::World && ::World.Contracts != null)
        {
            local active = ::World.Contracts.getActiveContract();
            if (active != null)
            {
                local cid = active.getType();
                if (cid == "contract.arena" || cid == "contract.arena_tournament")
                    return true;
            }
        }
    }
    catch (e) {}
    return false;
};

// Roll mounted variants for Southern Arena & Arena Tournament enemies directly at max tier (Days = DayThresholdFull,
// ignoring the Day-50 gate and with no per-round cap; respects MSU EnemyEnabled & EnemyRateMult; leaves pure beasts intact).
E.rollArenaEntities <- function( _entities, _options = null )
{
    if (_entities == null || typeof _entities != "array" || _entities.len() == 0)
        return null;
    local opts = _options != null ? _options : {};
    local enemySlice = [];
    foreach (tr in _entities)
    {
        if (tr == null || typeof tr != "table" || !("Script" in tr) || typeof tr.Script != "string" || tr.Script == "")
            continue;
        local isPlayerFac = false;
        try
        {
            if ("Faction" in tr && (tr.Faction == ::Const.Faction.Player || tr.Faction == ::Const.Faction.PlayerAnimals))
                isPlayerFac = true;
        }
        catch (e) {}
        if (isPlayerFac)
            continue;
        // Normalize any pre-rolled script back to base prototype so arena combatants roll exactly once at full tier.
        local baseScript = this.baseScriptOf(tr.Script);
        if (baseScript != tr.Script)
            tr.Script = baseScript;
        if ("PaleMountDecided" in tr)
            tr.PaleMountDecided = false;
        enemySlice.push(tr);
    }
    if (enemySlice.len() == 0)
        return null;

    local rollOpts = {
        Days = this.DayThresholdFull,
        Force = true,
        RateMult = "RateMult" in opts ? opts.RateMult : null
    };
    if ("Rng" in opts && opts.Rng != null)
        rollOpts.Rng <- opts.Rng;
    else if ("Seed" in opts && opts.Seed != null)
        rollOpts.Seed <- opts.Seed;
    return this.rollTroopArray(enemySlice, rollOpts);
};

E.wrapWorldSpawnFunctions <- function()
{
    if (this.WrappedCommon)
        return;
    if (!("World" in ::Const) || !("Common" in ::Const.World))
        return;
    this.WrappedCommon = true;

    local origAddTroop = ::Const.World.Common.addTroop;
    ::Const.World.Common.addTroop = function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = origAddTroop.acall(args);
        if (ret != null && typeof ret == "table" && "Strength" in ret)
            ret.PaleMountBaseStrength <- ret.Strength;
        return ret;
    };

    local origAssignTroops = ::Const.World.Common.assignTroops;
    ::Const.World.Common.assignTroops = function( ... )
    {
        local party = vargv.len() > 0 ? vargv[0] : null;
        local partyList = vargv.len() > 1 ? vargv[1] : null;
        E.BatchDepth += 1;
        local args = [this];
        args.extend(vargv);
        local caught = null;
        local ret = null;
        try { ret = origAssignTroops.acall(args); }
        catch (e) { caught = e; }
        E.BatchDepth = ::Math.max(0, E.BatchDepth - 1);
        if (caught != null)
            throw caught;

        if (E.BatchDepth == 0 && party != null)
        {
            local spawnListID = "";
            try
            {
                if (partyList != null)
                {
                    foreach (id, s in ::Const.World.Spawn)
                        if (s == partyList)
                        {
                            spawnListID = id;
                            break;
                        }
                }
            }
            catch (e2) {}
            E.finalizeWorldEntity(party, { SpawnListID = spawnListID });
        }
        return ret;
    };

    local origAddUnits = ::Const.World.Common.addUnitsToCombat;
    ::Const.World.Common.addUnitsToCombat = function( ... )
    {
        local into = vargv.len() > 0 ? vargv[0] : null;
        local faction = vargv.len() > 3 ? vargv[3] : null;
        local startIdx = (into != null && typeof into == "array") ? into.len() : 0;
        local args = [this];
        args.extend(vargv);
        local ret = origAddUnits.acall(args);

        if (into != null && typeof into == "array" && into.len() > startIdx)
        {
            local isPlayerFac = false;
            try
            {
                if (faction != null && (faction == ::Const.Faction.Player || faction == ::Const.Faction.PlayerAnimals))
                    isPlayerFac = true;
            }
            catch (e) {}
            if (!isPlayerFac && !E.isArenaContractActive())
            {
                local slice = [];
                for (local i = startIdx; i < into.len(); ++i)
                    slice.push(into[i]);
                E.rollTroopArray(slice, { Days = E.getWorldDays() });
            }
        }
        return ret;
    };
};

E.wrapCrossSystemHelpers <- function()
{
    if (this.WrappedHelpers)
        return;
    this.WrappedHelpers = true;

    // Normalize mounted scripts back to foot prototypes in BGP.Necro.makeDeathInfo
    if ("BGP" in ::getroottable() && ::BGP != null && "Necro" in ::BGP && ::BGP.Necro != null && "makeDeathInfo" in ::BGP.Necro)
    {
        local origDeathInfo = ::BGP.Necro.makeDeathInfo;
        ::BGP.Necro.makeDeathInfo = function( _actor )
        {
            local info = origDeathInfo.call(this, _actor);
            if (info != null && "Script" in info && typeof info.Script == "string")
                info.Script = E.baseScriptOf(info.Script);
            return info;
        };
    }

    // Normalize mounted scripts in PaleSovereign soul / soulbound / elite lookup helpers (when present)
    foreach (fnName in ["soulSpecies", "soulClassOfScript", "isTameEliteScript"])
    {
        if (fnName in S)
        {
            local origFn = S[fnName];
            S[fnName] = function( _script )
            {
                return origFn.call(this, E.baseScriptOf(_script));
            };
        }
    }

    // Defer castle_garrison.nut rolling until after finalizeChampionTroop & base strength scaling finish (§6.1 #1)
    if ("populateCastleUndeadParty" in S)
    {
        local origPop = S.populateCastleUndeadParty;
        S.populateCastleUndeadParty = function( ... )
        {
            local party = vargv.len() > 0 ? vargv[0] : null;
            E.BatchDepth += 1;
            local args = [this];
            args.extend(vargv);
            local caught = null;
            local ret = null;
            try { ret = origPop.acall(args); }
            catch (e) { caught = e; }
            E.BatchDepth = ::Math.max(0, E.BatchDepth - 1);
            if (caught != null)
                throw caught;
            if (party != null)
                E.finalizeWorldEntity(party, { AllowTheme = false, Force = true, Days = E.getWorldDays() });
            return ret;
        };
    }

    // Incrementally roll newly swapped troops after Crusader patrol post-processors complete
    foreach (fnName in ["enforceCrusaderPatrolAuxRatio", "ensureInquisitionSquadElites"])
    {
        if (fnName in S)
        {
            local origCrusFn = S[fnName];
            S[fnName] = function( ... )
            {
                local party = vargv.len() > 0 ? vargv[0] : null;
                E.BatchDepth += 1;
                local args = [this];
                args.extend(vargv);
                local caught = null;
                local ret = null;
                try { ret = origCrusFn.acall(args); }
                catch (e) { caught = e; }
                E.BatchDepth = ::Math.max(0, E.BatchDepth - 1);
                if (caught != null)
                    throw caught;
                if (E.BatchDepth == 0 && party != null)
                    E.finalizeWorldEntity(party, { Incremental = true });
                return ret;
            };
        }
    }

    // Sync Grandmaster & 33-man upgrade on legacy HQ saves
    if ("upgradeExistingCrusaderHQTo33" in S)
    {
        local origUpg = S.upgradeExistingCrusaderHQTo33;
        S.upgradeExistingCrusaderHQTo33 = function( ... )
        {
            local hq = vargv.len() > 0 ? vargv[0] : null;
            E.BatchDepth += 1;
            local args = [this];
            args.extend(vargv);
            local caught = null;
            local ret = null;
            try { ret = origUpg.acall(args); }
            catch (e) { caught = e; }
            E.BatchDepth = ::Math.max(0, E.BatchDepth - 1);
            if (caught != null)
                throw caught;
            if (E.BatchDepth == 0 && hq != null)
                E.finalizeWorldEntity(hq, { Incremental = true, AllowTheme = false });
            return ret;
        };
    }
};

E.installAfterHooks <- function()
{
    this.registerSettings();
    this.syncPrototypeMaps();
    this.wrapWorldSpawnFunctions();
    this.wrapCrossSystemHelpers();
    this.InstalledAfterHooks = true;
};

// Automatically attach into Reforged's AfterHooks bucket (runs after Reforged/DynamicSpawns/AC_PH_Compat/Crusaders)
// AND add idempotent fallbacks on main_menu_state / world_state so no preload changes are required.
try
{
    if ("Reforged" in ::getroottable() && ::Reforged != null && "QueueBucket" in ::Reforged && "AfterHooks" in ::Reforged.QueueBucket)
    {
        ::Reforged.QueueBucket.AfterHooks.push(function()
        {
            E.installAfterHooks();
        });
    }
}
catch (e) {}

mod.hook("scripts/states/main_menu_state", function(q)
{
    q.onInit = @(__original) function()
    {
        E.installAfterHooks();
        return __original();
    };
});

mod.hook("scripts/states/world_state", function(q)
{
    q.init = @(__original) function()
    {
        E.installAfterHooks();
        return __original();
    };

    q.startCombat = @(__original) function( _properties )
    {
        try
        {
            if (_properties != null && ("IsArenaMode" in _properties) && _properties.IsArenaMode == true
                && ("Entities" in _properties) && _properties.Entities != null)
            {
                local seed = ("CombatSeed" in _properties && typeof _properties.CombatSeed == "integer" && _properties.CombatSeed != 0)
                    ? (::Math.abs(_properties.CombatSeed) % 2147483646) + 1
                    : null;
                E.rollArenaEntities(_properties.Entities, seed != null ? { Seed = seed } : null);
            }
        }
        catch (e) { ::logError("[PaleSovereign.Mounts.Enemies] startCombat arena mount roll failed: " + e); }
        return __original(_properties);
    };
});
