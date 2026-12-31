// Undead Citadel (Stronghold) & Undead City (Conquest) tiered undead garrison,
// 4-touchpoint Stronghold undead conversion, biome flavor pools, Black Pyramid
// Mummy encapsulation, Mausoleum coffin defense, and hard tier caps.
local S = ::PaleSovereign;

S.CastleTierCosts <- {
    [1] = 12,
    [2] = 18,
    [3] = 26,
    [4] = 42,
    [5] = 65
};

S.CastleTierCaps <- {
    [1] = { T3 = 0, T4 = 0, T5 = 0 },
    [2] = { T3 = 2, T4 = 0, T5 = 0 },
    [3] = { T3 = 99, T4 = 2, T5 = 0 },
    [4] = { T3 = 99, T4 = 3, T5 = 1 }
};

// True Champion (crown icon + racial.champion) promotion rules per level:
// Lv 1: 0% | Lv 2: T3 12% (max 1, ~23%/squad) | Lv 3: T4 18%, T3 10% (max 1, ~51%/squad) |
// Lv 4: sole T5 100% guaranteed Champion + T4 18%, T3 10% (max 1 extra, ~67%/squad).
S.CastleChampionRules <- {
    [1] = { T5Chance = 0,   T4Chance = 0,  T3Chance = 0,  MaxNonT5 = 0 },
    [2] = { T5Chance = 0,   T4Chance = 0,  T3Chance = 12, MaxNonT5 = 1 },
    [3] = { T5Chance = 0,   T4Chance = 18, T3Chance = 10, MaxNonT5 = 1 },
    [4] = { T5Chance = 100, T4Chance = 18, T3Chance = 10, MaxNonT5 = 1 }
};

S.ChampionBiomeNames <- {
    desert = ["哈赫特", "阿蒙霍特", "塞提斯", "门卡拉", "纳尔迈", "卡赫摩斯"],
    snow = ["哈拉尔", "乌尔夫", "斯格尔德", "伊瓦尔", "奥姆", "格里姆"],
    heartland = ["卡修斯", "瓦莱里乌斯", "奥勒留", "塞维鲁", "提比略", "马库斯"]
};

S.ChampionMonsterNames <- {
    LesserFleshGolem = ["碎骨巨骸", "缝合灾兽", "血肉苦力王"],
    GreaterFleshGolem = ["深渊巨傀", "血肉暴君", "百骸巨像"],
    RF_Hollenhund = ["冥渊头狼", "噬魂魔獒", "灰烬猎犬"]
};

S.ChampionUnitTitles <- {
    PalePharaohMummy = "不朽法老",
    PaleMummyGuard = "陵墓圣卫",
    RF_SkeletonLegatus = "不朽军团长",
    RF_SkeletonCenturion = "铁冠百夫长",
    RF_SkeletonHeavyElite = "金甲禁卫",
    SkeletonHeavy = "古帝铁卫",
    SkeletonHeavyPolearm = "古帝戟卫",
    RF_SkeletonDecanus = "苍白十夫长",
    SkeletonPriest = "死寂大祭司",
    RR_SkeletonChief = "焦骨督军",
    RR_SkeletonAsh = "灰烬神射",
    RR_SkeletonExecutioner = "断头行刑官",
    RR_SkeletonWarrior = "焦骨剑卫",
    RR_SkeletonSkullWarrior = "焦骨颅卫",
    RR_SkeletonBerserker = "狂骨屠夫",
    RR_SkeletonArcher = "冥火猎手",
    RF_DraugrHero = "霜冢古王",
    RF_DraugrHuskarl = "寒铁亲卫",
    RF_DraugrShaman = "凛冬骨巫",
    RF_DraugrWarrior = "冻土狂魂",
    RF_Banshee = "恸哭怨主",
    Ghost = "无根幽魂",
    RF_VampireLord = "血月亲王",
    RF_ZombieHero = "荒冢死骑",
    ZombieKnight = "腐铁骑士",
    RF_ZombieOrcWarrior = "腐骨战狂",
    ZombieTreasureHunter = "古墓夺宝王",
    LesserFleshGolem = "血肉恶兽",
    GreaterFleshGolem = "百骸巨神",
    RF_Hollenhund = "冥焰魔犬"
};

S.MummyGuardTitles <- [
    "陵墓卫士", "裹布守卫", "古墓禁兵", "防腐侍卫"
];

S.PharaohMummyTitles <- [
    "法老之怒", "石棺之王", "古墓统领", "不腐督军"
];

S.OverlordTitles <- {
    desert = "法老之怒",
    heartland = "古帝督军",
    snow = "霜冢领主"
};

S.CastleRelicMummyTitle <- "黑色金字塔圣王";

// Register dedicated World.Spawn.Troops entries for Pale ally mummies so saves
// serialize cleanly without ever mutating global Troops.Vampire.
S.registerPaleAllyTroops <- function()
{
    if (!("Const" in ::getroottable()) || !("World" in ::Const) || !("Spawn" in ::Const.World) || !("Troops" in ::Const.World.Spawn))
        return;
    local troops = ::Const.World.Spawn.Troops;
    if (!("Vampire" in troops))
        return;

    if (!("PaleMummyGuard" in troops))
    {
        local mg = clone troops.Vampire;
        mg.Script <- "scripts/entity/tactical/enemies/black_pyramid_mummy";
        mg.Variant <- 0;
        mg.Strength <- 42;
        mg.Cost <- 42;
        mg.NameList <- ("AncientDeadNames" in ::Const.Strings) ? ::Const.Strings.AncientDeadNames : ["古墓卫士"];
        mg.TitleList <- this.MummyGuardTitles;
        troops.PaleMummyGuard <- mg;
    }

    if (!("PalePharaohMummy" in troops))
    {
        local pm = clone troops.Vampire;
        pm.Script <- "scripts/entity/tactical/enemies/black_pyramid_mummy";
        pm.Variant <- 0;
        pm.Strength <- 65;
        pm.Cost <- 65;
        pm.NameList <- ("AncientDeadNames" in ::Const.Strings) ? ::Const.Strings.AncientDeadNames : ["法老统领"];
        pm.TitleList <- this.PharaohMummyTitles;
        troops.PalePharaohMummy <- pm;
    }
};
S.registerPaleAllyTroops();

// Completed Stronghold tier: while upgrading, keep previous completed tier.
S.effectiveCastleTier <- function( _castle )
{
    if (_castle == null || ::MSU.isNull(_castle))
        return 1;
    local sz = _castle.getSize();
    local upgrading = false;
    try { upgrading = _castle.isUpgrading(); } catch (e) { upgrading = false; }
    if (upgrading)
        sz -= 1;
    return ::Math.max(1, ::Math.min(4, sz));
};

// Detect settlement/castle biome flavor: "desert" | "snow" | "heartland".
S.settlementBiome <- function( _town )
{
    if (_town == null || ::MSU.isNull(_town))
        return "heartland";

    local isCityState = false;
    try { isCityState = ::isKindOf(_town, "city_state"); } catch (e) {}
    if (isCityState)
        return "desert";

    local flags = null;
    try { flags = _town.getFlags(); } catch (e) {}
    if (flags != null)
    {
        try
        {
            if (flags.get("IsOnSnow") == true)
                return "snow";
            if (flags.get("IsOnDesert") == true || flags.get("IsSouthern") == true)
                return "desert";
        }
        catch (e) {}
    }

    local tile = null;
    try { tile = _town.getTile(); } catch (e) {}
    if (tile == null)
        return "heartland";

    local tt = ::Const.World.TerrainType;
    local desertHits = 0;
    local snowHits = 0;
    local localType = tile.Type;

    if (localType == tt.Snow || localType == tt.SnowyForest || localType == tt.Tundra)
        snowHits += 3;
    if (localType == tt.Desert || localType == tt.Oasis || localType == tt.Steppe || localType == tt.Badlands)
        desertHits += 3;

    try
    {
        for (local i = 0; i < 6; ++i)
        {
            if (!tile.hasNextTile(i))
                continue;
            local nt = tile.getNextTile(i).Type;
            if (nt == tt.Snow || nt == tt.SnowyForest || nt == tt.Tundra)
                ++snowHits;
            else if (nt == tt.Desert || nt == tt.Oasis || nt == tt.Steppe || nt == tt.Badlands)
                ++desertHits;
        }
    }
    catch (e) {}

    if (snowHits >= 3 && snowHits >= desertHits)
        return "snow";
    if (desertHits >= 3)
        return "desert";
    return "heartland";
};

S.castleStashHasItem <- function( _castle, _itemID )
{
    if (_castle == null || ::MSU.isNull(_castle))
        return false;
    try
    {
        local stashes = [];
        try { if (_castle.getStash() != null) stashes.push(_castle.getStash()); } catch (e1) {}
        try
        {
            local wh = _castle.getWarehouse();
            if (wh != null && ("getStash" in wh) && wh.getStash() != null && stashes.find(wh.getStash()) == null)
                stashes.push(wh.getStash());
        }
        catch (e2) {}
        try { if (_castle.m.Stash != null && stashes.find(_castle.m.Stash) == null) stashes.push(_castle.m.Stash); } catch (e3) {}

        foreach (st in stashes)
        {
            foreach (item in st.getItems())
                if (item != null && item.getID() == _itemID)
                    return true;
        }
    }
    catch (e) {}
    return false;
};

S.castleHasActiveLocation <- function( _castle, _locID )
{
    if (!this.isCastle(_castle))
        return false;
    try
    {
        local loc = _castle.getLocation(_locID);
        return loc != null && loc.isActive();
    }
    catch (e)
    {
        return false;
    }
};

// Static unit pools per biome and tier (never includes Necromancer to avoid
// competing with Scourge mentor for corpse resurrection).
S.BiomeUnitPools <- {
    desert = {
        [1] = ["ZombieNomad", "SkeletonLight"],
        [2] = ["RR_SkeletonAncient", "SkeletonMedium", "SkeletonMediumPolearm"],
        [3] = ["ZombieTreasureHunter", "RR_SkeletonArcher", "RR_SkeletonBerserker", "SkeletonHeavy"],
        [4] = ["PaleMummyGuard", "RR_SkeletonExecutioner", "RR_SkeletonWarrior", "SkeletonPriest"],
        [5] = ["PalePharaohMummy", "RR_SkeletonAsh", "RR_SkeletonChief"]
    },
    heartland = {
        [1] = ["Zombie", "SkeletonLight"],
        [2] = ["ZombieYeoman", "SkeletonMedium", "SkeletonMediumPolearm"],
        [3] = ["RF_SkeletonDecanus", "SkeletonHeavy", "SkeletonHeavyPolearm", "ZombieKnight", "RR_SkeletonArcher"],
        [4] = ["RF_SkeletonHeavyElite", "RF_SkeletonCenturion", "SkeletonPriest"],
        [5] = ["RF_SkeletonLegatus"]
    },
    heartland_scourge = {
        [4] = ["RF_ZombieHero", "LesserFleshGolem", "SkeletonPriest"],
        [5] = ["GreaterFleshGolem", "RF_VampireLord"]
    },
    snow = {
        [1] = ["RF_DraugrThrall", "Zombie"],
        [2] = ["RF_DraugrThrallBodyguard", "ZombieYeoman", "SkeletonMediumPolearm"],
        [3] = ["RF_DraugrWarrior", "Ghost", "RR_SkeletonBerserker", "ZombieKnight"],
        [4] = ["RF_DraugrHuskarl", "RF_DraugrShaman", "RF_Banshee", "RF_ZombieOrcWarrior"],
        [5] = ["RF_DraugrHero", "GreaterFleshGolem"]
    }
};

S.getPoolUnits <- function( _biome, _tier, _oathValue )
{
    if (_biome == "heartland" && _oathValue == this.Oath.Scourge && _tier >= 4)
        return this.BiomeUnitPools.heartland_scourge[_tier];
    local b = (_biome in this.BiomeUnitPools) ? _biome : "heartland";
    return this.BiomeUnitPools[b][_tier];
};

S.pickPoolUnit <- function( _biome, _tier, _oathValue, _idx )
{
    local list = this.getPoolUnits(_biome, _tier, _oathValue);
    return list[_idx % list.len()];
};

// Enforce strict global hard caps across every level regardless of day, military
// bonus, buildings, or Black Pyramid relics.
// Rules: Lv1: 0 T3/T4/T5 | Lv2: T3<=2, 0 T4/T5 | Lv3: T4<=2, 0 T5 | Lv4: T4<=3, T5<=1.
S.enforceTierCaps <- function( _slots, _level, _allowT5, _biome = "heartland", _oathValue = 1 )
{
    local lv = ::Math.max(1, ::Math.min(4, _level));
    local cap = this.CastleTierCaps[lv];
    local maxT5 = _allowT5 ? cap.T5 : 0;
    local maxT4 = cap.T4;
    local maxT3 = cap.T3;

    local c5 = 0;
    local c4 = 0;
    local c3 = 0;
    local idx = 0;

    foreach (slot in _slots)
    {
        if (slot.Tier == 5)
        {
            if (c5 < maxT5)
                ++c5;
            else
            {
                slot.Tier = 4;
                slot.Key = this.pickPoolUnit(_biome, 4, _oathValue, idx);
                slot.RelicBuff <- false;
            }
        }
        if (slot.Tier == 4)
        {
            if (c4 < maxT4)
                ++c4;
            else
            {
                slot.Tier = 3;
                slot.Key = this.pickPoolUnit(_biome, 3, _oathValue, idx);
                slot.RelicBuff <- false;
            }
        }
        if (slot.Tier == 3)
        {
            if (c3 < maxT3)
                ++c3;
            else
            {
                slot.Tier = 2;
                slot.Key = this.pickPoolUnit(_biome, 2, _oathValue, idx);
                slot.RelicBuff <- false;
            }
        }
        ++idx;
    }
    return _slots;
};

S.makeTierSlots <- function( _counts, _biome, _oathValue )
{
    local slots = [];
    local seq = 0;
    for (local t = 5; t >= 1; --t)
    {
        local n = (t in _counts) ? _counts[t] : 0;
        for (local i = 0; i < n; ++i)
        {
            slots.push({
                Tier = t,
                Key = this.pickPoolUnit(_biome, t, _oathValue, i),
                Role = "",
                RelicBuff = false,
                IsChampion = false
            });
            ++seq;
        }
    }
    return slots;
};

// Build Conquest Undead City garrison slots (Level 1..4 x Campaign Days).
// Regular Conquest pools never spawn wild T5; the sole T5 at Level 4 is the
// stationed PaleGovernor coffin or Scourge PaleOverlord.
S.buildConquestGarrisonSlots <- function( _town, _levelOverride = -1, _daysOverride = -1 )
{
    local level = _levelOverride >= 0 ? _levelOverride : ::Conquest.getGarrisonLevel(_town);
    level = ::Math.max(0, ::Math.min(4, level));
    if (level <= 0)
        return [];

    local days = _daysOverride >= 0 ? _daysOverride : ::World.getTime().Days;
    local biome = this.settlementBiome(_town);
    local oathVal = this.oath();
    local counts = { [1] = 0, [2] = 0, [3] = 0, [4] = 0, [5] = 0 };

    if (level == 1)
    {
        if (days < 60) { counts[1] = 5; }
        else if (days < 110) { counts[1] = 3; counts[2] = 2; }
        else { counts[1] = 2; counts[2] = 4; }
    }
    else if (level == 2)
    {
        if (days < 60) { counts[1] = 3; counts[2] = 3; counts[3] = 1; }
        else if (days < 110) { counts[1] = 1; counts[2] = 4; counts[3] = 2; }
        else { counts[2] = 6; counts[3] = 2; }
    }
    else if (level == 3)
    {
        if (days < 60) { counts[1] = 1; counts[2] = 5; counts[3] = 2; counts[4] = 1; }
        else if (days < 110) { counts[2] = 4; counts[3] = 3; counts[4] = 2; }
        else { counts[2] = 4; counts[3] = 4; counts[4] = 2; }
    }
    else
    {
        if (days < 60) { counts[2] = 4; counts[3] = 4; counts[4] = 2; }
        else if (days < 110) { counts[2] = 4; counts[3] = 4; counts[4] = 3; }
        else { counts[2] = 3; counts[3] = 5; counts[4] = 3; }
    }

    local isMil = false;
    try { isMil = _town.isMilitary(); } catch (e) {}
    if (isMil)
    {
        if (level <= 2)
            counts[2] += 1;
        else
            counts[3] += 1;
    }

    local slots = this.makeTierSlots(counts, biome, oathVal);
    slots = this.enforceTierCaps(slots, level, false, biome, oathVal);
    return this.rollSlotChampions(slots, level);
};

// Build Stronghold Undead Citadel slots (Tier 1..4 + same-tier building/relic swaps).
S.buildCastleUndeadSlots <- function( _castle, _role = "guard" )
{
    local tier = this.effectiveCastleTier(_castle);
    local biome = this.settlementBiome(_castle);
    local oathVal = this.oath();
    local counts = { [1] = 0, [2] = 0, [3] = 0, [4] = 0, [5] = 0 };

    if (tier == 1)
    {
        counts[1] = 2; counts[2] = 4;
    }
    else if (tier == 2)
    {
        counts[2] = 6; counts[3] = 2;
    }
    else if (tier == 3)
    {
        counts[2] = 5; counts[3] = 3; counts[4] = 2;
    }
    else
    {
        counts[2] = 3; counts[3] = 5; counts[4] = 3; counts[5] = 1;
    }

    // Bone Drill Yard (renamed Militia Training Camp) adds +1 T2 only.
    if (this.castleHasActiveLocation(_castle, "attached_location.militia_trainingcamp"))
        counts[2] += 1;

    local slots = this.makeTierSlots(counts, biome, oathVal);

    local hasSalt = this.castleHas(_castle, "pale_salt_cellar");
    local hasFurnace = this.castleHas(_castle, "pale_soul_furnace");
    local hasMummyCard = this.castleStashHasItem(_castle, "misc.mummy_card");
    local hasWolfCard = this.castleStashHasItem(_castle, "misc.wolf_card");
    local unlockMummy = hasMummyCard || hasSalt || biome == "desert";

    // Same-tier flavor replacements (never increase high-tier counts).
    local t5MummyUsed = false;
    if (unlockMummy)
    {
        if (tier >= 4)
        {
            foreach (slot in slots)
                if (slot.Tier == 5)
                {
                    slot.Key = "PalePharaohMummy";
                    slot.RelicBuff <- hasMummyCard;
                    t5MummyUsed = true;
                    break;
                }
        }
        if (tier >= 3)
        {
            foreach (slot in slots)
                if (slot.Tier == 4)
                {
                    slot.Key = "PaleMummyGuard";
                    slot.Role = "mummy_swap";
                    break;
                }
        }
    }

    if (hasFurnace)
    {
        if (tier >= 2)
        {
            foreach (slot in slots)
                if (slot.Tier == 3 && slot.Role == "")
                {
                    slot.Key = "RR_SkeletonArcher";
                    slot.Role = "furnace_t3";
                    break;
                }
        }
        if (tier >= 3)
        {
            foreach (slot in slots)
                if (slot.Tier == 4 && slot.Role == "")
                {
                    slot.Key = "RR_SkeletonExecutioner";
                    slot.Role = "furnace_t4";
                    break;
                }
        }
        if (tier >= 4 && !t5MummyUsed)
        {
            foreach (slot in slots)
                if (slot.Tier == 5)
                {
                    slot.Key = "RR_SkeletonChief";
                    slot.Role = "furnace_t5";
                    break;
                }
        }
    }

    if (hasWolfCard && tier >= 2)
    {
        foreach (slot in slots)
            if (slot.Tier == 3 && slot.Role == "")
            {
                slot.Key = "RF_Hollenhund";
                slot.Role = "wolf_relic";
                break;
            }
    }

    // Re-enforce global hard caps as a final invariant guarantee.
    slots = this.enforceTierCaps(slots, tier, true, biome, oathVal);
    if (_role=="guard" && this.get("FH.BlackVeterans")>0)
    {
        local added=0;
        foreach (u in slots) if (u.Tier<5 && added<2)
        {
            u.Key="RF_SkeletonHeavyElite";
            ++added;
        }
    }

    if (_role == "caravan")
    {
        // Caravan escort uses ~60% of the roster and swaps bulky Flesh Golems for humanoid undead.
        local targetLen = ::Math.max(4, ::Math.min(7, ::Math.round(slots.len() * 0.6)));
        local trimmed = [];
        // Keep a balanced slice from front/middle/back rather than dropping all T2 line holders.
        for (local i = 0; i < slots.len() && trimmed.len() < targetLen; ++i)
        {
            local src = slots[i];
            if (src.Tier == 5)
                continue;
            local item = clone src;
            if (item.Key == "GreaterFleshGolem")
                item.Key = "RF_SkeletonHeavyElite";
            else if (item.Key == "LesserFleshGolem")
                item.Key = "SkeletonHeavy";
            trimmed.push(item);
        }
        local caravanLevel = ::Math.min(tier, 3);
        trimmed = this.enforceTierCaps(trimmed, caravanLevel, false, biome, oathVal);
        return this.rollSlotChampions(trimmed, caravanLevel);
    }

    return this.rollSlotChampions(slots, tier);
};

S.rollSlotChampions <- function( _slots, _level )
{
    local lv = ::Math.max(1, ::Math.min(4, _level));
    local rule = this.CastleChampionRules[lv];
    local nonT5Champs = 0;

    foreach (slot in _slots)
    {
        slot.IsChampion <- false;
        if (slot.Tier == 5)
        {
            if (rule.T5Chance >= 100 || (rule.T5Chance > 0 && ::Math.rand(1, 100) <= rule.T5Chance))
                slot.IsChampion <- true;
        }
        else if (slot.Tier == 4 && nonT5Champs < rule.MaxNonT5)
        {
            if (rule.T4Chance > 0 && ::Math.rand(1, 100) <= rule.T4Chance)
            {
                slot.IsChampion <- true;
                ++nonT5Champs;
            }
        }
        else if (slot.Tier == 3 && nonT5Champs < rule.MaxNonT5)
        {
            if (rule.T3Chance > 0 && ::Math.rand(1, 100) <= rule.T3Chance)
            {
                slot.IsChampion <- true;
                ++nonT5Champs;
            }
        }
    }
    return _slots;
};

S.rollUndeadChampionName <- function( _unitKey, _biome = "heartland", _presetName = "" )
{
    if (typeof _presetName == "string" && _presetName != "")
        return _presetName;
    if (_unitKey in this.ChampionMonsterNames)
    {
        local mPool = this.ChampionMonsterNames[_unitKey];
        local mBase = mPool[::Math.rand(0, mPool.len() - 1)];
        local mTitle = (_unitKey in this.ChampionUnitTitles) ? this.ChampionUnitTitles[_unitKey] : "冥渊统领";
        return mBase + "·" + mTitle;
    }
    local bKey = (_biome in this.ChampionBiomeNames) ? _biome : "heartland";
    local nPool = this.ChampionBiomeNames[bKey];
    local baseName = nPool[::Math.rand(0, nPool.len() - 1)];
    local title = (_unitKey in this.ChampionUnitTitles) ? this.ChampionUnitTitles[_unitKey] : "白骨骁将";
    return baseName + "·" + title;
};

S.finalizeChampionTroop <- function( _troop, _unitKey, _biome = "heartland", _presetName = "" )
{
    if (_troop == null)
        return;
    _troop.Variant <- 1;
    _troop.PaleChampion <- true;
    _troop.Name <- this.rollUndeadChampionName(_unitKey, _biome, _presetName);
    local baseStr = ("Strength" in _troop) ? _troop.Strength : (("Cost" in _troop) ? _troop.Cost : 30);
    _troop.Strength <- ::Math.max(baseStr, ::Math.round(baseStr * 1.35));

    // Ensure valid EntityIcon index so world_entity.getTroopComposition() never indexes out of bounds.
    try
    {
        if ("EntityIcon" in ::Const)
        {
            local validId = ("ID" in _troop) && typeof _troop.ID == "integer" && _troop.ID >= 0 && _troop.ID < ::Const.EntityIcon.len();
            if (!validId && "EntityType" in ::Const && "SkeletonHeavy" in ::Const.EntityType)
                _troop.ID <- ::Const.EntityType.SkeletonHeavy;
        }
    }
    catch (e) {}
};

// Safely materialize a World.Spawn.Troops template with fallback guarantees.
S.makeUndeadTroop <- function( _unitKey, _tierCost, _relicBuff = false )
{
    this.registerPaleAllyTroops();
    local troops = ::Const.World.Spawn.Troops;
    local fallbacks = {
        ZombieTreasureHunter = { Base = "ZombieNomad", Script = "scripts/entity/tactical/enemies/zombie_treasure_hunter" },
        LesserFleshGolem = { Base = "ZombieKnight", Script = "scripts/entity/tactical/enemies/lesser_flesh_golem", EntityType = "LesserFleshGolem" },
        GreaterFleshGolem = { Base = "ZombieKnight", Script = "scripts/entity/tactical/enemies/greater_flesh_golem", EntityType = "GreaterFleshGolem" },
        PaleMummyGuard = { Base = "Vampire", Script = "scripts/entity/tactical/enemies/black_pyramid_mummy", Profile = "mummy_guard" },
        PalePharaohMummy = { Base = "Vampire", Script = "scripts/entity/tactical/enemies/black_pyramid_mummy", Profile = "pharaoh_mummy" }
    };

    local src = null;
    local customProfile = "";

    if (_unitKey in troops)
    {
        src = clone troops[_unitKey];
        if (_unitKey == "PaleMummyGuard")
            customProfile = "mummy_guard";
        else if (_unitKey == "PalePharaohMummy")
            customProfile = "pharaoh_mummy";
        else if (_unitKey == "RR_SkeletonAsh")
            customProfile = "ash_ally";
    }
    else if (_unitKey in fallbacks)
    {
        local fb = fallbacks[_unitKey];
        if (fb.Base in troops)
        {
            src = clone troops[fb.Base];
            src.Script = fb.Script;
            if ("EntityType" in fb && fb.EntityType in ::Const.EntityType)
                src.ID = ::Const.EntityType[fb.EntityType];
            if ("Profile" in fb)
                customProfile = fb.Profile;
        }
    }

    if (src == null)
    {
        local fbKey = _tierCost >= 42 ? "SkeletonHeavy" : (_tierCost >= 26 ? "SkeletonHeavy" : (_tierCost >= 18 ? "SkeletonMedium" : "SkeletonLight"));
        src = clone troops[fbKey];
    }

    src.Variant <- 0;
    src.Cost <- _tierCost;
    src.Strength <- _tierCost;
    src.PaleAlly <- true;
    if (customProfile != "")
        src.PaleProfile <- customProfile;
    if (_relicBuff)
        src.PaleRelicBuff <- true;
    return src;
};

S.populateCastleUndeadParty <- function( _party, _castle, _targetStrength, _role = "guard" )
{
    if (_party == null || ::MSU.isNull(_party) || _castle == null || ::MSU.isNull(_castle))
        return;

    local kept = [];
    if (_role == "caravan" && _party.m.Troops != null)
    {
        local hands = 0;
        foreach (tr in _party.m.Troops)
        {
            local script = ("Script" in tr && tr.Script != null) ? tr.Script : "";
            if (script.find("caravan_donkey") != null)
                kept.push(tr);
            else if (script.find("caravan_hand") != null && hands < 2)
            {
                kept.push(tr);
                ++hands;
            }
        }
    }

    _party.m.Troops.clear();
    foreach (k in kept)
        _party.m.Troops.push(k);

    local slots = this.buildCastleUndeadSlots(_castle, _role);
    local biome = this.settlementBiome(_castle);
    local natural = 0;
    foreach (slot in slots)
    {
        local cost = this.CastleTierCosts[slot.Tier];
        local relicBuff = ("RelicBuff" in slot) && slot.RelicBuff;
        local troop = this.makeUndeadTroop(slot.Key, cost, relicBuff);
        ::Const.World.Common.addTroop(_party, { Type = troop }, false);
        local pushed = _party.m.Troops[_party.m.Troops.len() - 1];
        if (("IsChampion" in slot) && slot.IsChampion)
        {
            local preset = (relicBuff && slot.Key == "PalePharaohMummy") ? this.CastleRelicMummyTitle : "";
            this.finalizeChampionTroop(pushed, slot.Key, biome, preset);
        }
        natural += ("Strength" in pushed) ? pushed.Strength : cost;
    }

    // Align worldmap Strength with targetStrength without bloating tactical headcount.
    local desired = ::Math.max(natural, ::Math.round(_targetStrength));
    if (natural > 0 && desired > natural)
    {
        local scale = desired.tofloat() / natural.tofloat();
        foreach (tr in _party.m.Troops)
        {
            if ("PaleAlly" in tr && tr.PaleAlly)
                tr.Strength = ::Math.max(tr.Cost, ::Math.round(tr.Cost * scale));
        }
    }

    _party.updateStrength();
    _party.getFlags().set("PaleUndeadParty", true);
    _party.getFlags().set("PaleUndeadRole", _role);
    _party.getFlags().set(::Stronghold.Flags.BaseID, _castle.getID());
};

// Append Conquest Undead City garrison (+ optional Scourge T5 Overlord) to ConquestSiege.
S.appendConquestGarrisonToCombat <- function( _properties, _town )
{
    local biome = this.settlementBiome(_town);
    local slots = this.buildConquestGarrisonSlots(_town);
    foreach (slot in slots)
    {
        local cost = this.CastleTierCosts[slot.Tier];
        local soldier = this.makeUndeadTroop(slot.Key, cost, false);
        if (("IsChampion" in slot) && slot.IsChampion)
            this.finalizeChampionTroop(soldier, slot.Key, biome, "");
        soldier.Faction <- ::Const.Faction.PlayerAnimals;
        _properties.Entities.push(soldier);
    }

    local flags = _town.getFlags();
    if (this.oath() == this.Oath.Scourge && flags.get("PaleOverlord") == true && flags.get("PaleGarrisonHungry") != true)
    {
        local lordKey = biome == "desert" ? "PalePharaohMummy" : (biome == "snow" ? "RF_DraugrHero" : "RF_SkeletonLegatus");
        local lord = this.makeUndeadTroop(lordKey, this.CastleTierCosts[5], false);
        local lordName = flags.get("PaleOverlordName");
        local presetName = (typeof lordName == "string" && lordName != "") ? lordName : "";
        // Level 4 Undead City sole T5 Overlord is always a true Champion.
        this.finalizeChampionTroop(lord, lordKey, biome, presetName);
        lord.Faction <- ::Const.Faction.PlayerAnimals;
        _properties.Entities.push(lord);
    }
};

// Scourge-path symmetric Level 4 Conquest upgrade: appoint named T5 Overlord for 1 Jade.
S.consecrateTownOverlord <- function( _town )
{
    if (!this.isActive() || this.oath() != this.Oath.Scourge || _town == null || ::MSU.isNull(_town))
        return "当前无法敕封古墓督军。";
    local flags = _town.getFlags();
    if (!this.conquestSpec(_town).Governed || flags.getAsInt("ConquestGarrison") < 3)
        return "需先将亡灵驻军升至 3 级。";
    if (flags.get("PaleOverlord") == true)
        return "此城已有古墓督军坐镇。";
    if (!this.takeItems("misc.pale_jade", 1))
        return "古代魂玉不足（需要 1 枚）。";
    local biome = this.settlementBiome(_town);
    local title = (biome in this.OverlordTitles) ? this.OverlordTitles[biome] : "古帝督军";
    local cityName = _town.getName();
    local stripIdx = cityName.find("（亡者之城）");
    if (stripIdx != null)
        cityName = cityName.slice(0, stripIdx);
    local fullName = cityName + "·" + title;
    flags.set("PaleOverlord", true);
    flags.set("PaleOverlordName", fullName);
    flags.set("ConquestLastResult", "消耗 1 枚古代魂玉，敕封 " + fullName + " 镇守此城，驻军强度升至 4 级。");
    return "幽绿魂火照亮了城门。" + fullName + " 已受封接掌城防：驻军强度升至 4 级，守城战亲率 T5 禁卫出战。";
};

// Return bone-tower skeleton script scaled by completed Stronghold tier (capped at 4/battle).
S.castleTowerSkeletonScript <- function( _castle )
{
    local tier = this.effectiveCastleTier(_castle);
    if (tier <= 2)
        return "scripts/entity/tactical/enemies/skeleton_light";
    if (tier == 3)
        return "scripts/entity/tactical/enemies/skeleton_medium";
    return "scripts/entity/tactical/enemies/skeleton_heavy";
};

// Lock all items on an allied undead garrison actor so players cannot farm gear.
S.lockAllyLoot <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return;
    try
    {
        foreach (item in _entity.getItems().getAllItems())
        {
            if (item == null)
                continue;
            try { item.m.IsDroppedAsLoot = false; } catch (e1) {}
            item.isDroppedAsLoot <- @() false;
        }
    }
    catch (e) {}
};

S.equipSafely <- function( _entity, _scriptPath )
{
    try
    {
        local item = ::new(_scriptPath);
        if (item != null)
        {
            _entity.getItems().equip(item);
            try { item.m.IsDroppedAsLoot = false; } catch (e1) {}
            item.isDroppedAsLoot <- @() false;
        }
    }
    catch (e) {}
};

S.replaceArmorSafely <- function( _entity, _slot, _scriptPath )
{
    try
    {
        local oldItem = _entity.getItems().getItemAtSlot(_slot);
        if (oldItem != null)
            _entity.getItems().unequip(oldItem);
    }
    catch (e) {}
    this.equipSafely(_entity, _scriptPath);
};

// Apply tiered Black Pyramid Mummy appearance, nerfed balanced stats, and skills.
S.applyPaleMummyProfile <- function( _entity, _isPharaoh, _relicBuff = false, _isChamp = false )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return;

    _entity.getFlags().add("isChampionMummy_confirmed");
    _entity.getFlags().add("isChampionMummy");
    _entity.getFlags().set("PaleRaised", true);

    local df = _entity.getSkills().getSkillByID("actives.darkflight");
    if (df != null)
        df.removeSelf();

    local headVariant = ::Math.rand(8, 13);
    local headStr = format("%02d", headVariant);
    try { _entity.m.MummyHead = headStr; } catch (e1) {}

    _entity.m.BodySprites = ["bust_skeleton_body_08", "bust_skeleton_body_08", "bust_skeleton_body_08"];
    _entity.m.HeadSprites = ["bust_skeleton_head_" + headStr, "bust_skeleton_head_" + headStr, "bust_skeleton_head_" + headStr];
    try { _entity.m.VampireBloodHeadSprites = [["bust_base_undead"], ["bust_base_undead"], ["bust_base_undead"]]; } catch (e2) {}

    try
    {
        _entity.getSprite("body").setBrush("bust_skeleton_body_08");
        if (_entity.hasSprite("head"))
            _entity.getSprite("head").setBrush("bust_skeleton_head_" + headStr);
    }
    catch (e) {}

    foreach (nm in ["hair", "beard", "beard_top", "head_detail", "body_detail", "dirt", "body_blood", "rf_vampire_blood_head", "old_rf_vampire_blood_head"])
    {
        if (_entity.hasSprite(nm))
        {
            _entity.getSprite(nm).Visible = false;
            _entity.getSprite(nm).Alpha = 0;
        }
    }
    foreach (nm in ["old_body", "old_head"])
    {
        if (_entity.hasSprite(nm))
        {
            _entity.getSprite(nm).Visible = false;
            _entity.getSprite(nm).Alpha = 0;
            _entity.getSprite(nm).setBrush("bust_base_undead");
        }
    }

    local b = _entity.getBaseProperties();
    b.IsImmuneToPoison = true;
    b.IsImmuneToBleeding = true;
    b.ActionPoints = 9;
    b.Bravery = 200;

    if (_isPharaoh)
    {
        // Account for racial.champion (+35% HP, +15% MS, +25-56% MD, +15% DMG) when _isChamp is active
        // so Champion Pharaoh lands around ~345 HP / 87-93 MS / 31-39 MD instead of double-dipping.
        b.Hitpoints = _isChamp ? 205 : 275;
        b.MeleeSkill = (_isChamp ? 76 : 84) + (_relicBuff ? 5 : 0);
        b.MeleeDefense = (_isChamp ? 20 : 24) + (_relicBuff ? 5 : 0);
        b.RangedDefense = _isChamp ? 16 : 20;
        b.DamageDirectMult = _isChamp ? 1.10 : 1.15;
        b.Initiative = 70;
        if (_relicBuff)
            _entity.setName(this.CastleRelicMummyTitle);
        else if (_entity.getName() == "" || _entity.getName() == ::Const.Strings.EntityName[::Const.EntityType.Vampire])
            _entity.setName("法老木乃伊统领");
        local pharaohWeapon = _isChamp ? "scripts/items/weapons/named/named_khopesh" : "scripts/items/weapons/ancient/crypt_cleaver";
        this.replaceArmorSafely(_entity, ::Const.ItemSlot.Mainhand, pharaohWeapon);
        if (_entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == null)
            this.replaceArmorSafely(_entity, ::Const.ItemSlot.Mainhand, "scripts/items/weapons/ancient/crypt_cleaver");
        this.replaceArmorSafely(_entity, ::Const.ItemSlot.Body, "scripts/items/armor/ancient/ancient_plated_scale_hauberk");
        this.replaceArmorSafely(_entity, ::Const.ItemSlot.Head, "scripts/items/helmets/ancient/ancient_honorguard_helmet");
    }
    else
    {
        b.Hitpoints = 155;
        b.MeleeSkill = 74;
        b.MeleeDefense = 18;
        b.RangedDefense = 15;
        b.DamageDirectMult = 1.0;
        b.Initiative = 65;
        if (_entity.getName() == "" || _entity.getName() == ::Const.Strings.EntityName[::Const.EntityType.Vampire])
            _entity.setName("古墓木乃伊卫士");
        local guardWeapon = _isChamp ? "scripts/items/weapons/named/named_khopesh" : "scripts/items/weapons/ancient/ancient_sword";
        this.replaceArmorSafely(_entity, ::Const.ItemSlot.Mainhand, guardWeapon);
        if (_entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == null)
            this.replaceArmorSafely(_entity, ::Const.ItemSlot.Mainhand, "scripts/items/weapons/ancient/ancient_sword");
        this.replaceArmorSafely(_entity, ::Const.ItemSlot.Body, "scripts/items/armor/ancient/ancient_scale_harness");
        this.replaceArmorSafely(_entity, ::Const.ItemSlot.Head, "scripts/items/helmets/ancient/ancient_legionary_helmet");
    }

    _entity.setHitpoints(b.Hitpoints);
    _entity.setActionPoints(b.ActionPoints);

    // Clamp head/body armor condition cleanly if script items exist.
    local targetBodyArmor = _isPharaoh ? 280 : 180;
    local targetHeadArmor = _isPharaoh ? 250 : 150;
    try
    {
        local bodyItem = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Body);
        if (bodyItem != null)
        {
            bodyItem.m.ArmorMax = targetBodyArmor;
            bodyItem.m.Armor = targetBodyArmor;
            bodyItem.m.ConditionMax = targetBodyArmor;
            bodyItem.m.Condition = targetBodyArmor;
        }
        local headItem = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Head);
        if (headItem != null)
        {
            headItem.m.ArmorMax = targetHeadArmor;
            headItem.m.Armor = targetHeadArmor;
            headItem.m.ConditionMax = targetHeadArmor;
            headItem.m.Condition = targetHeadArmor;
        }
    }
    catch (e) {}

    // Use skeleton melee AI unless overridden by player control.
    local isControlled = false;
    try { isControlled = _entity.isPlayerControlled(); } catch (e) {}
    if (!isControlled)
    {
        _entity.m.AIAgent = ::new("scripts/ai/tactical/agents/skeleton_melee_agent");
        _entity.m.AIAgent.setActor(_entity);
    }

    local skills = _entity.getSkills();
    local miasma = skills.getSkillByID("effects.mummy_miasma_aura");
    if (miasma == null)
    {
        miasma = ::new("scripts/skills/effects/mummy_miasma_aura_skill");
        skills.add(miasma);
    }
    if (miasma != null)
    {
        try { miasma.m.DamageThreshold = _isPharaoh ? 180 : 150; } catch (e) {}
    }

    local perkPaths = _isPharaoh
        ? ["battle_forged", "steel_brow", "colossus", "underdog", "fearsome", "uc_grave_cold"]
        : ["battle_forged", "steel_brow", "uc_grave_cold"];
    foreach (pk in perkPaths)
    {
        if (!skills.hasSkill("perk." + pk))
        {
            try { skills.add(::new("scripts/skills/perks/perk_" + pk)); } catch (e) {}
        }
    }

    skills.update();
    this.lockAllyLoot(_entity);
};

S.applyAshAllyProfile <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return;
    local b = _entity.getBaseProperties();
    b.ActionPoints = 9;
    b.RangedSkill = 88;
    _entity.setActionPoints(9);
    _entity.getSkills().update();
    this.lockAllyLoot(_entity);
};

S.isPlayerRosterMember <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return false;
    local roster = ::World.getPlayerRoster();
    if (roster == null)
        return false;
    foreach (bro in roster.getAll())
        if (::MSU.isEqual(bro, _entity))
            return true;
    return false;
};

S.isTrackedBattlePet <- function( _entity )
{
    if (this.Battle == null)
        return false;
    if ("Governor" in this.Battle && this.Battle.Governor != null && ::MSU.isEqual(this.Battle.Governor.Entity, _entity))
        return true;
    if ("MausoleumPets" in this.Battle && this.Battle.MausoleumPets != null)
        foreach (mp in this.Battle.MausoleumPets)
            if (::MSU.isEqual(mp.Entity, _entity))
                return true;
    return false;
};

// Post-spawn tactical setup for all allied undead garrison actors.
S.postSpawnPaleAllies <- function()
{
    if (!this.isActive() || !("Tactical" in ::getroottable()) || ::Tactical.Entities == null)
        return;
    local strategic = null;
    try { strategic = ::Tactical.State.getStrategicProperties(); } catch (e) {}
    local isDefenseCombat = strategic != null && (strategic.CombatID == "Stronghold" || strategic.CombatID == "ConquestSiege");

    local actors = ::Tactical.Entities.getAllInstancesAsArray();
    foreach (entity in actors)
    {
        if (entity == null || ::MSU.isNull(entity) || !entity.isAlive())
            continue;
        if (!entity.isAlliedWithPlayer())
            continue;
        if (this.isPlayerRosterMember(entity) || this.isTrackedBattlePet(entity))
            continue;

        local wt = null;
        try { wt = entity.getWorldTroop(); } catch (e) {}
        local isPaleAlly = (wt != null && ("PaleAlly" in wt) && wt.PaleAlly == true);
        if (!isPaleAlly && !isDefenseCombat)
            continue;

        local scriptPath = "";
        try { scriptPath = ::IO.scriptFilenameByHash(entity.ClassNameHash); } catch (e) {}
        if (scriptPath == null)
            scriptPath = "";
        local profile = (wt != null && ("PaleProfile" in wt)) ? wt.PaleProfile : "";
        local costVal = (wt != null && ("Cost" in wt)) ? wt.Cost : 0;
        local relicBuff = (wt != null && ("PaleRelicBuff" in wt)) && wt.PaleRelicBuff == true;

        // Recover profile from script path + cost after save/load round-trips.
        if (profile == "")
        {
            if (scriptPath.find("black_pyramid_mummy") != null)
                profile = (costVal >= 55) ? "pharaoh_mummy" : "mummy_guard";
            else if (scriptPath.find("rr_skeleton_ash") != null)
                profile = "ash_ally";
        }

        local isMini = false;
        try { isMini = entity.isMiniboss(); } catch (e0) { try { isMini = entity.m.IsMiniboss == true; } catch (e1) {} }
        local isChamp = (wt != null && ((("PaleChampion" in wt) && wt.PaleChampion == true) || (("Variant" in wt) && wt.Variant > 0)))
            || isMini;
        local wasFullHp = true;
        try { wasFullHp = entity.getHitpointsPct() >= 0.99; } catch (e) { wasFullHp = true; }

        entity.getFlags().set("PaleRaised", true);

        if (profile == "mummy_guard")
            this.applyPaleMummyProfile(entity, false, false, isChamp);
        else if (profile == "pharaoh_mummy")
            this.applyPaleMummyProfile(entity, true, relicBuff, isChamp);
        else if (profile == "ash_ally")
            this.applyAshAllyProfile(entity);

        if (isChamp)
        {
            entity.m.IsMiniboss = true;
            entity.m.IsGeneratingKillName = false;
            try
            {
                if (!entity.getSkills().hasSkill("racial.champion"))
                    entity.getSkills().add(::new("scripts/skills/racial/champion_racial"));
            }
            catch (e) {}
            try
            {
                if (entity.hasSprite("miniboss"))
                {
                    entity.getSprite("miniboss").setBrush("bust_miniboss");
                    entity.getSprite("miniboss").Visible = true;
                }
            }
            catch (e) {}
            if (wt != null && ("Name" in wt) && typeof wt.Name == "string" && wt.Name != "" && !relicBuff)
                entity.setName(wt.Name);
            try
            {
                entity.getSkills().update();
                if (wasFullHp)
                    entity.setHitpoints(entity.getHitpointsMax());
            }
            catch (e) {}
        }

        this.lockAllyLoot(entity);
    }
};

// Mausoleum coffin deployment helper for Stronghold siege battles.
// Replaces up to 1 (Lv2-3) or 2 (Lv4) highest-cost regular guard slots so headcount/power stays capped.
S.injectMausoleumDefenders <- function( _properties, _castle )
{
    if (!this.castleHas(_castle, "pale_mausoleum"))
        return;
    local tier = this.effectiveCastleTier(_castle);
    local maxCoffins = tier >= 4 ? 2 : (tier >= 2 ? 1 : 0);
    if (maxCoffins <= 0)
        return;
    local coffins = this.castleTombs(_castle);
    if (coffins.len() == 0)
        return;

    local count = ::Math.min(maxCoffins, coffins.len());
    for (local i = 0; i < count; ++i)
    {
        local coffin = coffins[i];
        // Remove 1 highest-cost regular StrongholdGuards entry to keep elite count capped.
        local dropIdx = -1;
        local dropCost = -1;
        for (local j = 0; j < _properties.Entities.len(); ++j)
        {
            local e = _properties.Entities[j];
            local isGuard = false;
            try { isGuard = ("Party" in e) && e.Party != null && e.Party.getFlags().get(::Stronghold.Flags.StrongholdGuards); } catch (err) {}
            if (!isGuard)
                continue;
            local c = ("Cost" in e) ? e.Cost : 0;
            if (c > dropCost)
            {
                dropCost = c;
                dropIdx = j;
            }
        }
        if (dropIdx >= 0)
            _properties.Entities.remove(dropIdx);

        local troop = clone ::Const.World.Spawn.Troops.SkeletonLight;
        troop.Script = coffin.getScript();
        troop.Faction <- ::Const.Faction.PlayerAnimals;
        local capCastle = _castle;
        local capCoffin = coffin;
        troop.Callback <- function( _entity, _data )
        {
            _entity.setItem(capCoffin);
            _entity.setName(capCoffin.m.Name);
            _entity.setVariant(capCoffin.getVariant());
            capCoffin.setEntity(_entity);
            if (S.Battle != null)
            {
                if (!("MausoleumPets" in S.Battle) || S.Battle.MausoleumPets == null)
                    S.Battle.MausoleumPets <- [];
                S.Battle.MausoleumPets.push({
                    Town = capCastle, Pet = capCoffin, Entity = _entity, EntityID = _entity.getID(),
                    Died = false, Settled = false
                });
            }
        };
        _properties.Entities.push(troop);
    }
};

S.settleMausoleumPets <- function()
{
    if (this.Battle == null || !("MausoleumPets" in this.Battle) || this.Battle.MausoleumPets == null)
        return;
    foreach (entry in this.Battle.MausoleumPets)
    {
        if (entry == null || entry.Settled)
            continue;
        local town = entry.Town;
        local pet = entry.Pet;
        if (entry.Died)
        {
            if (town != null && !::MSU.isNull(town))
                town.m.Stash.remove(pet);
            this.petSet(pet, "Tomb", "");
            entry.Settled = true;
            continue;
        }
        local entity = entry.Entity;
        if (entity == null || ::MSU.isNull(entity) || !entity.isAlive())
            continue;
        pet.m.Wounds = ::Math.max(0, ::Math.floor((1.0 - entity.getHitpointsPct()) * 100.0));
        entry.Settled = true;
    }
};

// Locate Stronghold castle under defense for CombatID == "Stronghold".
S.findDefendedCastle <- function()
{
    local siege = this.castleSiege();
    if (siege != null && this.isCastle(siege.m.Home))
        return siege.m.Home;
    local player = ::World.State != null ? ::World.State.getPlayer() : null;
    if (player == null || ::MSU.isNull(player))
        return null;
    foreach (castle in this.castles())
        if (castle.getTile().getDistanceTo(player.getTile()) <= 2)
            return castle;
    return null;
};

// Legacy save hot-migration: convert any existing human Stronghold parties to undead.
S.migrateCastleParties <- function()
{
    if (!this.isActive() || !("Stronghold" in ::getroottable()))
        return;
    local faction = ::Stronghold.getPlayerFaction();
    if (faction == null)
        return;
    local units = null;
    try { units = faction.m.Units; } catch (e) {}
    if (units == null)
        return;

    foreach (party in units)
    {
        if (party == null || ::MSU.isNull(party) || !party.isAlive())
            continue;
        local flags = party.getFlags();
        if (flags.get("PaleUndeadParty") == true)
            continue;
        local baseID = flags.get(::Stronghold.Flags.BaseID);
        local castle = null;
        if (typeof baseID == "integer" && baseID > 0)
            castle = ::World.getEntityByID(baseID);
        if (!this.isCastle(castle))
        {
            local castles = this.castles();
            if (castles.len() > 0)
                castle = castles[0];
        }
        if (!this.isCastle(castle))
            continue;

        local role = "guard";
        if (flags.get("IsCaravan") == true || flags.get("Stronghold_Caravan") == true)
            role = "caravan";
        else if (flags.get("Stronghold_Patrol") == true)
            role = "patrol";
        else if (flags.get("Stronghold_Mercenaries") == true)
            role = "mercenaries";
        else if (!flags.get(::Stronghold.Flags.StrongholdGuards))
            continue;

        local strength = ::Math.max(100, party.getStrength());
        this.populateCastleUndeadParty(party, castle, strength, role);
        if (role == "guard")
        {
            party.setName(castle.getName() + "的骸骨禁卫");
            party.setDescription(format("一队镇守%s的亡灵禁卫。", castle.getSizeName()));
            party.setFootprintType(::Const.World.FootprintsType.Undead);
        }
        else if (role == "patrol")
        {
            party.setName(castle.getName() + "的冥途巡逻队");
            party.setDescription("一队沿道路巡视领地的亡灵军团。");
            party.setFootprintType(::Const.World.FootprintsType.Undead);
            party.getSprite("body").setBrush(castle.m.TroopSprites);
        }
        else if (role == "mercenaries")
        {
            party.setName(castle.getName() + "冥卫团");
            party.setDescription("一队奉导师诏令随军出征的古堡亡灵精锐。");
            party.setFootprintType(::Const.World.FootprintsType.Undead);
            party.getSprite("body").setBrush(castle.m.TroopSprites);
        }
        else if (role == "caravan")
        {
            party.setName(castle.getName() + "的运尸车队");
            party.setDescription("从古堡出发，由盗墓贼赶车、亡灵护卫押运的车队。");
        }
    }
};

// ---------------------------------------------------------------------------
// Stronghold 4-touchpoint hooks (scoped strictly to S.isActive() && S.isCastle)
// ---------------------------------------------------------------------------

// Touchpoint 1: Base guards (stronghold_guard_base_action).
S.Mod.hook("scripts/factions/actions/stronghold_guard_base_action", function(q)
{
    q.onExecute = @(__original) function( _faction )
    {
        local castle = this.m.PlayerBase;
        local result = __original(_faction);
        if (!S.isActive() || !S.isCastle(castle))
            return result;
        foreach (unit in _faction.m.Units)
        {
            if (unit == null || ::MSU.isNull(unit) || !unit.isAlive())
                continue;
            local flags = unit.getFlags();
            if (!flags.get(::Stronghold.Flags.StrongholdGuards) || flags.get(::Stronghold.Flags.BaseID) != castle.getID())
                continue;
            if (flags.get("PaleUndeadParty") == true)
                continue;
            local strength = ::Stronghold.Misc.GuardStrength * (S.effectiveCastleTier(castle) + 1);
            S.populateCastleUndeadParty(unit, castle, strength, "guard");
            unit.setName(castle.getName() + "的骸骨禁卫");
            unit.setDescription(format("一队镇守%s的亡灵禁卫。", castle.getSizeName()));
            unit.setFootprintType(::Const.World.FootprintsType.Undead);
            unit.getSprite("body").setBrush(castle.m.TroopSprites);
        }
        return result;
    };
});

// Touchpoint 2: Road patrols (stronghold_patrol_roads_action) + undead road network.
S.Mod.hook("scripts/factions/actions/stronghold_patrol_roads_action", function(q)
{
    q.onUpdate = @(__original) function( _faction )
    {
        if (!S.isActive())
            return __original(_faction);
        local playerFaction = ::Stronghold.getPlayerFaction();
        local playerBases = _faction.getDevelopedBases();
        local nonIsolated = [];
        local settlements = ::World.EntityManager.getSettlements();

        foreach (playerBase in playerBases)
        {
            if (playerBase.isIsolated() || !::Stronghold.isCooldownExpired(playerBase, "TimeUntilNextPatrol") || playerBase.isUpgrading())
                continue;
            local isPaleCastle = S.isCastle(playerBase);
            local connected = [];
            foreach (settlement in settlements)
            {
                if (settlement == null || !settlement.isAlive() || settlement.getID() == playerBase.getID())
                    continue;
                if (!playerBase.isConnectedToByRoads(settlement))
                    continue;
                local owner = settlement.getOwner();
                local ok = false;
                if (isPaleCastle)
                {
                    if (S.isCastle(settlement) || S.scriptBase(::IO.scriptFilenameByHash(settlement.ClassNameHash)) == "stronghold_hamlet")
                        ok = true;
                    else if ("Conquest" in ::getroottable() && ::Conquest.isOwnedByPlayer(settlement))
                        ok = true;
                    else if (owner == null || owner.isAlliedWith(playerFaction.getID()))
                        ok = true;
                }
                else
                {
                    if (owner != null && owner.m.Type == ::Const.FactionType.Player && !settlement.isMainBase())
                        ok = false;
                    else if (owner == null || owner.isAlliedWith(playerFaction.getID()))
                        ok = true;
                }
                if (ok)
                    connected.push(settlement);
            }
            local minConn = isPaleCastle ? 1 : 3;
            if (connected.len() >= minConn)
                nonIsolated.push({ Base = playerBase, Connected = connected });
        }
        if (nonIsolated.len() == 0)
            return;
        this.m.Settlements <- ::MSU.Array.rand(nonIsolated);
        this.m.Score = 100;
    };

    q.onExecute = @(__original) function( _faction )
    {
        local castle = (this.m.Settlements != null && "Base" in this.m.Settlements) ? this.m.Settlements.Base : null;
        local preUnits = [];
        if (S.isActive() && S.isCastle(castle))
            foreach (u in _faction.m.Units)
                if (u != null && !::MSU.isNull(u))
                    preUnits.push(u.getID());

        local result = __original(_faction);
        if (!S.isActive() || !S.isCastle(castle))
            return result;

        foreach (u in _faction.m.Units)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive())
                continue;
            if (preUnits.find(u.getID()) != null)
                continue;
            if (!u.getFlags().get("Stronghold_Patrol"))
                continue;
            local strength = ::Stronghold.Misc.PatrolStrength * S.effectiveCastleTier(castle);
            S.populateCastleUndeadParty(u, castle, strength, "patrol");
            u.setName(castle.getName() + "的冥途巡逻队");
            u.setDescription("一队沿道路巡视领地的亡灵军团。");
            u.setFootprintType(::Const.World.FootprintsType.Undead);
            u.getSprite("body").setBrush(castle.m.TroopSprites);
        }
        return result;
    };
});

// Touchpoint 3a: Auto caravans (stronghold_send_caravan_action).
S.Mod.hook("scripts/factions/actions/stronghold_send_caravan_action", function(q)
{
    q.getValidSettlements = @(__original) function( _idx, _settlement )
    {
        if (S.isActive() && S.isCastle(this.m.PlayerBase) && _settlement != null && _settlement.isAlive()
            && !_settlement.getFlags().get("IsPlayerBase")
            && this.m.PlayerBase.isConnectedToByRoads(_settlement)
            && "Conquest" in ::getroottable() && S.conquestSpec(_settlement).Tax)
            return true;
        return __original(_idx, _settlement);
    };

    q.onExecute = @(__original) function( _faction )
    {
        local castle = this.m.PlayerBase;
        local preUnits = [];
        if (S.isActive() && S.isCastle(castle))
            foreach (u in _faction.m.Units)
                if (u != null && !::MSU.isNull(u))
                    preUnits.push(u.getID());

        local result = __original(_faction);
        if (!S.isActive() || !S.isCastle(castle))
            return result;

        foreach (u in _faction.m.Units)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || preUnits.find(u.getID()) != null)
                continue;
            if (!u.getFlags().get("IsCaravan"))
                continue;
            local strength = ::Stronghold.Misc.CaravanStrength * S.effectiveCastleTier(castle);
            S.populateCastleUndeadParty(u, castle, strength, "caravan");
            u.setName(castle.getName() + "的运尸车队");
            u.setDescription("从古堡出发，由盗墓贼赶车、亡灵护卫押运的车队。");
        }
        return result;
    };
});

// Touchpoint 3b & 4b: Gift mission caravan & following mercenaries (stronghold_screen_misc_module).
S.Mod.hook("scripts/ui/screens/stronghold/modules/stronghold_screen_misc_module", function(q)
{
    q.getMercenariesUIData = @(__original) function()
    {
        local ret = __original();
        if (S.isActive() && S.isCastle(this.getTown()) && ret != null && ("Requirements" in ret))
        {
            local state=S.retinueHireStatus();
            if (state.Replaces!=null) ret.Requirements.NoMercenaries=true;
            if (state.Free>=S.retinueLimit()) ret.Requirements.NoMercenaries=false;
            ret.Duration=S.retinueHireTerm();
            ret.PaleHireText <- S.retinueHireText(state);
            ret.PaleHireBlocked <- state.Block!="";
            ret.PaleReplace <- state.Replaces!=null;
        }
        return ret;
    };

    q.onSendGift = @(__original) function( _target )
    {
        local castle = this.getTown();
        local playerFaction = ::Stronghold.getPlayerFaction();
        local preUnits = [];
        if (S.isActive() && S.isCastle(castle) && playerFaction != null)
            foreach (u in playerFaction.m.Units)
                if (u != null && !::MSU.isNull(u))
                    preUnits.push(u.getID());

        local result = __original(_target);
        if (!S.isActive() || !S.isCastle(castle) || playerFaction == null)
            return result;

        local targetName = (_target != null && "SettlementID" in _target) ? ::World.getEntityByID(_target.SettlementID).getName() : "目标城镇";
        foreach (u in playerFaction.m.Units)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || preUnits.find(u.getID()) != null)
                continue;
            if (!u.getFlags().get("Stronghold_Caravan"))
                continue;
            local strength = (::Stronghold.Misc.CaravanStrength * S.effectiveCastleTier(castle)) + (_target.ReputationGain * 10);
            S.populateCastleUndeadParty(u, castle, strength, "caravan");
            u.setName(castle.getName() + "的苍白使团");
            u.setDescription("向" + targetName + "押送贡礼的古堡车队。");
        }
        return result;
    };

    q.onHireMercenaries = @(__original) function()
    {
        local castle = this.getTown();
        if (S.isActive() && S.isCastle(castle))
        {
            local data=this.getMercenariesUIData();
            if (data.PaleHireBlocked || !data.Requirements.Unlocked || !data.Requirements.NoMercenaries || ::World.Assets.getMoney()<data.Price)
            {
                this.updateData(["Assets", "MiscModule"]);
                return;
            }
        }
        local playerFaction = ::Stronghold.getPlayerFaction();
        local preUnits = [];
        if (S.isActive() && S.isCastle(castle) && playerFaction != null)
            foreach (u in clone playerFaction.m.Units)
                if (u != null && !::MSU.isNull(u))
                    preUnits.push(u.getID());

        local result = __original();
        if (!S.isActive() || !S.isCastle(castle) || playerFaction == null)
            return result;

        foreach (u in clone playerFaction.m.Units)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || preUnits.find(u.getID()) != null)
                continue;
            if (!u.getFlags().get("Stronghold_Mercenaries"))
                continue;
            S.populateCastleUndeadParty(u, castle, 200, "mercenaries");
            local controller=u.getController();
            if (controller!=null)
            {
                controller.clearOrders();
                local follow=::new("scripts/ai/world/orders/stronghold_follow_order");
                follow.setDuration(S.retinueHireTerm());
                controller.addOrder(follow);
            }
            S.recordRetinueHire(u);
            u.setName(castle.getName() + "冥卫团");
            u.setDescription("一队奉导师诏令随军出征的古堡亡灵精锐。");
            u.setFootprintType(::Const.World.FootprintsType.Undead);
            u.getSprite("body").setBrush(castle.m.TroopSprites);
        }
        this.updateData(["Assets", "MiscModule"]);
        return result;
    };
});

// Touchpoint 4b (contract reward): Freed mercenaries contract -> Ghostguard detachment.
S.Mod.hook("scripts/contracts/contracts/stronghold_free_mercenaries_contract", function(q)
{
    q.spawnMercenaries = @(__original) function()
    {
        local castle = this.getHome();
        local playerFaction = ::Stronghold.getPlayerFaction();
        local preUnits = [];
        if (S.isActive() && S.isCastle(castle) && playerFaction != null)
            foreach (u in playerFaction.m.Units)
                if (u != null && !::MSU.isNull(u))
                    preUnits.push(u.getID());

        local result = __original();
        if (!S.isActive() || !S.isCastle(castle) || playerFaction == null)
            return result;

        foreach (u in playerFaction.m.Units)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || preUnits.find(u.getID()) != null)
                continue;
            if (!u.getFlags().get("Stronghold_Mercenaries"))
                continue;
            S.populateCastleUndeadParty(u, castle, 200, "mercenaries");
            u.setName(castle.getName() + "冥卫团");
            u.setDescription("一队奉导师诏令随军出征的古堡亡灵精锐。");
            u.setFootprintType(::Const.World.FootprintsType.Undead);
            u.getSprite("body").setBrush(castle.m.TroopSprites);
        }
        return result;
    };
});

// Friendly miasma immunity for living allies (mentor, graverobbers, human bros).
S.wrapFriendlyMiasmaOnTiles <- function( _centerTile )
{
    if (_centerTile == null)
        return;
    local tiles = [_centerTile];
    for (local i = 0; i < 6; ++i)
        if (_centerTile.hasNextTile(i))
            tiles.push(_centerTile.getNextTile(i));
    foreach (tile in tiles)
    {
        local effect = tile.Properties.Effect;
        if (S.groundEffectKind(effect) == "miasma" && !("PaleFriendlyMiasma" in effect))
        {
            local prevApp = "Applicable" in effect ? effect.Applicable : null;
            effect.PaleFriendlyMiasma <- true;
            effect.Applicable <- function( _a )
            {
                if (_a == null || ::MSU.isNull(_a))
                    return false;
                if (_a.isAlliedWithPlayer())
                    return false;
                return prevApp != null ? prevApp.call(this, _a) : !_a.getFlags().has("undead");
            };
        }
    }
};

S.Mod.hook("scripts/skills/effects/mummy_miasma_aura_skill", function(q)
{
    q._releaseMiasma = @(__original) function( _actor )
    {
        local result = __original(_actor);
        if (_actor != null && !::MSU.isNull(_actor) && _actor.isAlliedWithPlayer())
            S.wrapFriendlyMiasmaOnTiles(_actor.getTile());
        return result;
    };
});

S.Mod.hook("scripts/skills/actives/miasma_skill", function(q)
{
    q.onUse = @(__original) function( _user, _targetTile )
    {
        local result = __original(_user, _targetTile);
        if (_user != null && !::MSU.isNull(_user) && _user.isAlliedWithPlayer())
            S.wrapFriendlyMiasmaOnTiles(_targetTile);
        return result;
    };
});

// Prevent allied Black Pyramid Mummies from dropping boss rings, gold ingots, or mummy_card on death.
S.Mod.hook("scripts/entity/tactical/enemies/black_pyramid_mummy", function(q)
{
    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
    {
        if (this.isAlliedWithPlayer() || this.getFlags().get("PaleRaised") == true)
        {
            this.vampire.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }
        return __original(_killer, _skill, _tile, _fatalityType);
    };
});

// Stronghold siege combat: Mausoleum coffin substitution + unlock manual control of undead allies.
S.Mod.hook("scripts/states/world_state", function(q)
{
    q.startScriptedCombat = @(__original) function( _properties = null, _isPlayerInitiated = true, _isCombatantsVisible = true, _allowFormationPicking = true )
    {
        if (S.isActive() && _properties != null && _properties.CombatID == "Stronghold")
        {
            local castle = S.findDefendedCastle();
            if (castle != null)
            {
                if (::Stronghold.Mod.ModSettings.getSetting("BaseFight.ControlAlliesDuringBaseAttacks").getValue())
                {
                    foreach (e in _properties.Entities)
                    {
                        local isGuard = false;
                        try { isGuard = ("Party" in e) && e.Party != null && e.Party.getFlags().get(::Stronghold.Flags.StrongholdGuards); } catch (err) {}
                        if (!isGuard)
                            continue;
                        local origCb = ("Callback" in e) ? e.Callback : null;
                        e.Callback <- function( _entity, _tag )
                        {
                            if (origCb != null)
                                origCb(_entity, _tag);
                            if (_entity == null || ::MSU.isNull(_entity))
                                return;
                            _entity.setFaction(2);
                            _entity.isPlayerControlled = @() true;
                            _entity.setAIAgent(::new("scripts/ai/tactical/player_agent"));
                            _entity.m.AIAgent.setActor(_entity);
                            _entity.isGuest <- @() true;
                            _entity.getFlags().set("PaleRaised", true);
                            S.lockAllyLoot(_entity);
                        };
                    }
                }
                S.injectMausoleumDefenders(_properties, castle);
            }
        }
        return __original(_properties, _isPlayerInitiated, _isCombatantsVisible, _allowFormationPicking);
    };

    q.onCombatFinished = @(__original) function()
    {
        S.settleMausoleumPets();
        return __original();
    };

    q.onUpdate = @(__original) function()
    {
        __original();
        if (S.isActive())
            S.flushPendingConquestEvent();
    };

    q.onDeserialize = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        if (S.isActive())
            S.restoreFollowingPatrols();
        return ret;
    };
});

// ---------------------------------------------------------------------------
// World-map Patrol Requisition & Dismissal (Ctrl+K), 1-Retinue Cap, Daily
// Upkeep (1 Preserved Corpse + 300 Crowns/day), and Hover Tooltip Hints
// ---------------------------------------------------------------------------

S.PatrolDailyCorpseCost <- 1;
S.PatrolDailyMoneyCost <- 300;
S.PatrolCommandRadius <- 2;
S.PendingConquestTown <- null;
S.PendingConquestUntil <- 0;

S.findPartyHomeCastle <- function( _party )
{
    if (_party == null || ::MSU.isNull(_party))
        return null;
    local baseID = _party.getFlags().get(::Stronghold.Flags.BaseID);
    if (typeof baseID == "integer" && baseID > 0)
    {
        local c = ::World.getEntityByID(baseID);
        if (this.isCastle(c) && c.isAlive())
            return c;
    }
    local list = this.castles();
    if (list.len() == 0)
        return null;
    local best = list[0];
    try
    {
        local pt = _party.getTile();
        local bestDist = best.getTile().getDistanceTo(pt);
        foreach (c in list)
        {
            local d = c.getTile().getDistanceTo(pt);
            if (d < bestDist)
            {
                best = c;
                bestDist = d;
            }
        }
    }
    catch (e) {}
    return best;
};

S.isPaleRetinueParty <- function( _party )
{
    if (_party == null || ::MSU.isNull(_party) || !_party.isAlive())
        return false;
    local flags = _party.getFlags();
    if (flags.get("PalePatrolFollowing") == true)
        return true;
    if (flags.get("Stronghold_Mercenaries") == true)
    {
        if (flags.get("PaleUndeadParty") == true)
            return true;
        return this.findPartyHomeCastle(_party) != null;
    }
    return false;
};

S.isCommandableCastleParty <- function( _party )
{
    if (_party != null && !::MSU.isNull(_party) && _party.isAlive() && _party.getFlags().has("FH_Retinue")) return true;
    if (_party == null || ::MSU.isNull(_party) || !_party.isAlive())
        return false;
    local flags = _party.getFlags();
    if (flags.get("IsCaravan") == true || flags.get("Stronghold_Caravan") == true || flags.get(::Stronghold.Flags.StrongholdGuards) == true)
        return false;
    if (flags.get("Stronghold_Patrol") != true && flags.get("PalePatrolFollowing") != true && flags.get("Stronghold_Mercenaries") != true)
        return false;
    if (flags.get("PaleUndeadParty") == true)
        return true;
    return this.findPartyHomeCastle(_party) != null;
};

S.getPlayerStrongholdUnits <- function()
{
    if (!("Stronghold" in ::getroottable()))
        return null;
    local faction = ::Stronghold.getPlayerFaction();
    if (faction == null)
        return null;
    try
    {
        if ("getUnits" in faction)
            return faction.getUnits();
    }
    catch (e1) {}
    try
    {
        return faction.m.Units;
    }
    catch (e2) {}
    return null;
};

// The next paid detachment belongs to the company, not its source or surviving party.
S.retinueHireDay <- function()
{
    local day=::World.getTime().Days;
    if ("FH" in this && this.FH.Enabled && this.FH.D!=null) day=::Math.max(day,this.FH.D.Day);
    return day;
};
S.retinueHireInterval <- function()
{
    return ::Math.max(10,this.MSU.ModSettings.getSetting("PaleRetinueHireDays").getValue().tointeger());
};
S.retinueHireWait <- function()
{
    return ::Math.max(0,::World.Flags.getAsInt("PaleNextRetinueHireDay")-this.retinueHireDay());
};
// A paid contract has a term independent of the shared hire interval.
S.retinueHireTerm <- function()
{
    return ::Math.max(1,this.MSU.ModSettings.getSetting("PaleRetinueHireTerm").getValue().tointeger());
};
S.retinueHireStatus <- function()
{
    local state={ Wait=this.retinueHireWait(), Block="", Replaces=null, Free=0 };
    foreach (p in this.getActiveRetinueParties())
    {
        if (p.getFlags().getAsInt("PalePaidRetinueEnd")>0) state.Replaces=p;
        else ++state.Free;
    }
    if (state.Wait>0) state.Block="下次可雇佣或征调　·　第 "+::World.Flags.getAsInt("PaleNextRetinueHireDay")+" 天（还需 "+state.Wait+" 天）。";
    else if (state.Replaces!=null && state.Replaces.isInCombat()) state.Block="现有随军部队正在交战，战后方可换队。";
    else if (state.Free>=this.retinueLimit()) state.Block="全团随军名额已满。";
    return state;
};
S.retinueHireText <- function( state=null )
{
    if (state==null) state=this.retinueHireStatus();
    if (state.Block!="") return state.Block;
    local label="付费随军 "+this.retinueHireTerm()+" 天，共用 "+this.retinueHireInterval()+" 天雇佣冷却。";
    if (state.Replaces!=null) label+="新队入列后，「"+state.Replaces.getName()+"」自动归建。";
    return label;
};
S.recordRetinueHire <- function( party )
{
    local day=this.retinueHireDay(), end=day+this.retinueHireTerm();
    party.getFlags().set("PalePaidRetinueEnd",end);
    ::World.Flags.set("PaleNextRetinueHireDay",day+this.retinueHireInterval());
    foreach (old in this.getActiveRetinueParties())
    {
        if (old.getID()==party.getID() || old.getFlags().getAsInt("PalePaidRetinueEnd")<=0) continue;
        this.releasePatrolToCastle(old);
    }
    return end;
};
S.expireRetinue <- function( party, day )
{
    if (party==null || ::MSU.isNull(party) || !party.isAlive() || party.isInCombat()) return false;
    local end=party.getFlags().getAsInt("PalePaidRetinueEnd");
    if (end<=0 || day<end) return false;
    this.releasePatrolToCastle(party);
    return true;
};
S.retinueLimit <- function()
{
    return "FH" in this && "RetinueRegistry" in this.FH ? this.FH.RetinueRegistry.limit() : 1;
};
S.getActiveRetinueParties <- function()
{
    if (this.isActive() && "FH" in this && this.FH.Enabled) return this.FH.RetinueRegistry.list();
    local ret = [];
    if (!this.isActive())
        return ret;
    local units = this.getPlayerStrongholdUnits();
    if (units == null)
        return ret;
    foreach (u in units)
    {
        if (this.isPaleRetinueParty(u))
            ret.push(u);
    }
    return ret;
};

S.getNearbyCommandableParties <- function( _maxDist = 2 )
{
    local ret = [];
    if (!this.isActive() || ::World.State == null)
        return ret;
    local player = ::World.State.getPlayer();
    if (player == null || ::MSU.isNull(player))
        return ret;
    local units = "FH" in this && this.FH.Enabled ? this.FH.RetinueRegistry.list(false) : this.getPlayerStrongholdUnits();
    if (units == null)
        return ret;
    local pTile = player.getTile();
    foreach (u in units)
    {
        if (!this.isCommandableCastleParty(u))
            continue;
        local d = 999;
        try { d = u.getTile().getDistanceTo(pTile); } catch (e) { d = 999; }
        if (d <= _maxDist)
            ret.push({ Party = u, Distance = d, IsFollowing = this.isPaleRetinueParty(u) });
    }
    // Sort non-following road patrols first when adjacent, then by distance.
    ret.sort(function( _a, _b )
    {
        if (_a.IsFollowing != _b.IsFollowing)
            return _a.IsFollowing ? 1 : -1;
        return _a.Distance <=> _b.Distance;
    });
    return ret.map(@(entry) entry.Party);
};

S.requisitionPatrol <- function( _party )
{
    if (!this.isCommandableCastleParty(_party))
        return "这支部队已不在附近，无法传令。";
    if (this.isPaleRetinueParty(_party))
        return "「" + _party.getName() + "」已在随军序列之中。";
    local hire=this.retinueHireStatus();
    if (hire.Block!="") return hire.Block;
    if (_party.getTile().getDistanceTo(::World.State.getPlayer().getTile())>this.PatrolCommandRadius) return "请靠近巡逻队后再传令。";
    if (_party.getFlags().has("FH_Retinue"))
        return this.FH.activateEscort(_party) ? "已征调「"+_party.getName()+"」，预付首日军资。" : "征调失败，请检查名额、距离与军资。";
    if (this.get("Reserve") < this.PatrolDailyCorpseCost || ::World.Assets.getMoney() < this.PatrolDailyMoneyCost)
        return "军资不足：征调巡逻队随军需预付首日维持（1 点防腐尸骸与 300 克朗）。";

    local castle = this.findPartyHomeCastle(_party);
    local flags = _party.getFlags();
    if (flags.get("PaleUndeadParty") != true && castle != null)
        this.populateCastleUndeadParty(_party, castle, ::Math.max(100, _party.getStrength()), "patrol");

    this.changeReserve(-this.PatrolDailyCorpseCost);
    ::World.Assets.addMoney(-this.PatrolDailyMoneyCost);
    try { ::World.State.updateTopbarAssets(); } catch (e) {}

    local castleName = castle != null ? castle.getName() : "亡灵古堡";
    flags.set("PalePatrolFollowing", true);
    flags.set("PaleReturning", false);
    flags.set("PaleFollowPaidDay", ::World.getTime().Days);

    _party.setName(castleName + "的随军巡逻队");
    _party.setDescription("一队奉导师军令脱离巡道、随军出征的古堡亡灵军团。");
    _party.setFootprintType(::Const.World.FootprintsType.Undead);
    _party.setMovementSpeed(165);
    try
    {
        local player = ::World.State != null ? ::World.State.getPlayer() : null;
        if (player != null && !::MSU.isNull(player) && _party.getTile().getDistanceTo(player.getTile()) <= this.PatrolCommandRadius)
            _party.setPos(player.getPos());
    }
    catch (e) {}

    local c = _party.getController();
    if (c != null)
    {
        try { c.getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false); } catch (e) {}
        try { c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false); } catch (e) {}
        c.clearOrders();
        local follow = ::new("scripts/ai/world/orders/stronghold_follow_order");
        follow.setDuration(9999);
        c.addOrder(follow);
    }

    this.recordRetinueHire(_party);
    local count = _party.getTroops().len();
    return "导师举起法杖，幽绿魂火在路旁列阵的枯骨眼眶中骤然齐亮。「" + _party.getName() + "」（共 " + count + " 具亡灵）已脱离原定巡道，并入战团随军出征！\n\n（已预付今日维持：防腐尸骸 −1、克朗 −300；此后每日消耗 1 点防腐尸骸与 300 克朗，剩余防腐尸骸 " + this.get("Reserve") + " / " + this.reserveLimit() + "，克朗 " + ::World.Assets.getMoney() + "）";
};

S.releasePatrolToCastle <- function( _party, _autoUnpaid = false )
{
    if (_party == null || ::MSU.isNull(_party) || !_party.isAlive())
        return "这支部队已不在大地图上。";
    if (_party.getFlags().has("FH_Retinue"))
    {
        local label=_party.getName();
        return this.FH.releaseEscort(_party.getFlags().get("FH_Retinue")) ? "「"+label+"」已经归建。" : "这支队伍已经离开。";
    }
    local castle = this.findPartyHomeCastle(_party);
    local castleName = castle != null ? castle.getName() : "亡灵古堡";
    local flags = _party.getFlags();
    local wasMerc = flags.get("Stronghold_Mercenaries") == true;
    flags.remove("PalePaidRetinueEnd");

    flags.set("PalePatrolFollowing", false);
    if (wasMerc)
    {
        flags.set("Stronghold_Mercenaries", false);
        flags.set("Stronghold_Patrol", true);
    }
    flags.set("PaleReturning", true);

    _party.setName(castleName + (wasMerc ? "冥卫团（归建中）" : "的冥途巡逻队"));
    _party.setDescription("一队脱离随军序列、奉命返回古堡归建的亡灵军团。");
    _party.setMovementSpeed(100);

    local c = _party.getController();
    if (c != null)
    {
        try { c.getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false); } catch (e) {}
        try { c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false); } catch (e) {}
        c.clearOrders();
        if (castle != null && !::MSU.isNull(castle) && castle.isAlive() && _party.getTile().ID != castle.getTile().ID)
        {
            local move = ::new("scripts/ai/world/orders/move_order");
            move.setDestination(castle.getTile());
            move.setRoadsOnly(false);
            c.addOrder(move);
        }
        c.addOrder(::new("scripts/ai/world/orders/despawn_order"));
    }

    if (_autoUnpaid)
        return "防腐尸骸或克朗不足以维持随军魂火，「" + _party.getName() + "」已自行调头返回" + castleName + "归建。";
    return "导师轻叩法杖，随行的枯骨队列无声收拢兵刃，调头朝" + castleName + "的方向迈步而去。\n\n（已解除随军状态，空出 1 队随军编制位）";
};

S.restoreFollowingPatrols <- function()
{
    if (!this.isActive())
        return;
    local units = this.getPlayerStrongholdUnits();
    if (units == null)
        return;
    foreach (u in units)
    {
        if (u == null || ::MSU.isNull(u) || !u.isAlive())
            continue;
        if (u.getFlags().get("PalePatrolFollowing") == true)
        {
            u.setMovementSpeed(165);
            local c = u.getController();
            if (c != null)
            {
                try { c.getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false); } catch (e) {}
                try { c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false); } catch (e) {}
            }
        }
    }
};

S.upkeepFollowingPatrols <- function()
{
    if (!this.isActive())
        return;
    this.restoreFollowingPatrols();
    local units = this.getPlayerStrongholdUnits();
    if (units == null)
        return;
    local today = this.retinueHireDay();
    local list = clone units;
    foreach (u in list)
    {
        if (u == null || ::MSU.isNull(u) || !u.isAlive())
            continue;
        local flags = u.getFlags();
        if (flags.has("FH_Retinue") || this.expireRetinue(u,today) || flags.get("PalePatrolFollowing") != true)
            continue;
        if (today <= flags.getAsInt("PaleFollowPaidDay"))
            continue;
        if (this.get("Reserve") >= this.PatrolDailyCorpseCost && ::World.Assets.getMoney() >= this.PatrolDailyMoneyCost)
        {
            this.changeReserve(-this.PatrolDailyCorpseCost);
            ::World.Assets.addMoney(-this.PatrolDailyMoneyCost);
            flags.set("PaleFollowPaidDay", today);
            try { ::World.State.updateTopbarAssets(); } catch (e) {}
        }
        else
        {
            this.releasePatrolToCastle(u, true);
        }
    }
};

if (S.DailyHooks.find(S.upkeepFollowingPatrols) == null)
    S.DailyHooks.push(S.upkeepFollowingPatrols);

S.getPatrolCommandKeyLabel <- function()
{
    try
    {
        if ("MSU" in this && this.MSU != null)
        {
            local kb = this.MSU.Keybinds.getKeybind("command_patrol");
            if (kb != null)
            {
                local label = kb.getKeyCombinationsCapitalized();
                if (label != "")
                    return label;
            }
        }
    }
    catch (e) {}
    try
    {
        if ("Conquest" in ::getroottable() && "Mod" in ::Conquest)
        {
            local ckb = ::Conquest.Mod.Keybinds.getKeybind("assault");
            if (ckb != null)
            {
                local clabel = ckb.getKeyCombinationsCapitalized();
                if (clabel != "")
                    return clabel;
            }
        }
    }
    catch (e) {}
    return "Ctrl+K";
};

S.patrolSharesConquestKey <- function()
{
    if (!("Conquest" in ::getroottable()) || !("Mod" in ::Conquest) || !("MSU" in this) || this.MSU == null)
        return false;
    try
    {
        local pkb = this.MSU.Keybinds.getKeybind("command_patrol");
        local ckb = ::Conquest.Mod.Keybinds.getKeybind("assault");
        if (pkb == null || ckb == null)
            return false;
        local cRaw = ckb.getRawKeyCombinations();
        foreach (k in pkb.getRawKeyCombinations())
            if (cRaw.find(k) != null)
                return true;
    }
    catch (e) {}
    return false;
};

S.flushPendingConquestEvent <- function()
{
    if (this.PendingConquestTown == null)
        return;
    if (::Time.getRealTimeF() > this.PendingConquestUntil)
    {
        this.PendingConquestTown = null;
        this.PendingConquestUntil = 0;
        return;
    }
    local ref = this.PendingConquestTown;
    if (ref.isNull() || !("Conquest" in ::getroottable()))
    {
        this.PendingConquestTown = null;
        this.PendingConquestUntil = 0;
        return;
    }
    if (!this.canOpenManualEvent())
        return;
    local town = ref.get();
    this.PendingConquestTown = null;
    this.PendingConquestUntil = 0;
    if (town != null && town.isAlive())
    {
        ::Conquest.openSite(town);
    }
};

S.openPatrolCommandDialog <- function( _nearTown = null )
{
    if (!this.isActive() || !this.canOpenManualEvent())
        return false;
    local parties = this.getNearbyCommandableParties(this.PatrolCommandRadius);
    if (parties.len() == 0)
        return false;
    local ev = ::World.Events.getEvent("event.pale_patrol_command");
    if (ev == null)
        return false;
    ev.m.NearTown = (_nearTown != null && !::MSU.isNull(_nearTown)) ? ::WeakTableRef(_nearTown) : null;
    ev.m.ResultText = "";
    return ::World.Events.fire("event.pale_patrol_command", false);
};

S.buildPatrolCommandScreen <- function( _screen, _event )
{
    local parties = this.getNearbyCommandableParties(this.PatrolCommandRadius);
    local activeRetinues = this.getActiveRetinueParties();
    local reserve = this.get("Reserve");
    local reserveMax = this.reserveLimit();
    local money = ::World.Assets.getMoney();

    local lines = [];
    lines.push("[img]gfx/ui/events/pale/fort_court.jpg[/img]幽绿的魂火在路侧静静摇曳，古堡派出的亡灵队列停步听候导师的号令。");
    lines.push("当前随军编制：" + activeRetinues.len() + " / " + this.retinueLimit() + " 队（含冥卫团和免费贡赋）\n付费随军每日维持：1 点防腐尸骸 + 300 克朗（现有防腐尸骸 " + reserve + " / " + reserveMax + "，克朗 " + money + "）");

    if (parties.len() == 0)
    {
        lines.push("附近 2 格内已无听调的古堡巡逻队或随军部队。");
    }
    else
    {
        foreach (p in parties)
        {
            local castle = this.findPartyHomeCastle(p);
            local cName = castle != null ? castle.getName() : "亡灵古堡";
            local tCount = p.getTroops().len();
            local champNames = [];
            foreach (tr in p.getTroops())
            {
                if (("Variant" in tr) && tr.Variant > 0 && ("Name" in tr) && tr.Name != "")
                    champNames.push("★" + tr.Name);
            }
            local champTag = champNames.len() > 0 ? ("｜冠军：" + champNames.reduce(@(a, b) a + "、" + b)) : "";
            local stateStr = p.getFlags().get("PalePatrolFollowing") == true
                ? "随军出征中（每日 1 防腐尸骸 + 300 克朗）"
                : (p.getFlags().get("Stronghold_Mercenaries") == true
                    ? "冥卫团奉诏随军中"
                    : (p.getFlags().get("PaleReturning") == true ? "返回" + cName + "归建中" : "沿道巡视领地中"));
            lines.push("· 【" + p.getName() + "】（所属：" + cName + "｜兵力：" + tCount + " 具亡灵" + champTag + "｜状态：" + stateStr + "）");
        }
    }

    local nearTown = (_event.m.NearTown != null && !_event.m.NearTown.isNull()) ? _event.m.NearTown.get() : null;
    if (nearTown != null && nearTown.isAlive() && ("Conquest" in ::getroottable()))
    {
        local targetTown = nearTown;
        local isOwned = ::Conquest.isOwnedByPlayer(targetTown);
        _screen.Options.push({
            Text = (isOwned ? "【领地】管理附近的 " : "【攻城】攻打附近的 ") + targetTown.getName(),
            function getResult( _ev )
            {
                S.PendingConquestTown = ::WeakTableRef(targetTown);
                S.PendingConquestUntil = ::Time.getRealTimeF() + 3.0;
                return 0;
            }
        });
    }

    local canAfford = reserve >= this.PatrolDailyCorpseCost && money >= this.PatrolDailyMoneyCost;
    local hire=this.retinueHireStatus();
    local capFull=hire.Free>=this.retinueLimit();
    local blockedByTime=!capFull && hire.Block!="";
    lines.push(this.retinueHireText(hire));
    local blockedByCap = false;
    local blockedByCost = false;

    foreach (p in parties)
    {
        local party = p;
        if (this.isPaleRetinueParty(party))
        {
            _screen.Options.push({
                Text = "命「" + party.getName() + "」解除随军、返回驻地归建",
                function getResult( _ev )
                {
                    _ev.m.ResultText = S.releasePatrolToCastle(party, false);
                    return "Result";
                }
            });
        }
        else
        {
            if (blockedByTime) continue;
            if (capFull)
            {
                blockedByCap = true;
            }
            else if (!canAfford)
            {
                blockedByCost = true;
            }
            else
            {
                _screen.Options.push({
                    Text = "传令「" + party.getName() + "」随军出征（预付今日 1 点防腐尸骸、300 克朗）",
                    function getResult( _ev )
                    {
                        _ev.m.ResultText = S.requisitionPatrol(party);
                        return "Result";
                    }
                });
            }
        }
    }

    if (blockedByCap && activeRetinues.len() > 0)
        lines.push("（提示：当前已有「" + activeRetinues[0].getName() + "」等队伍占满随军编制，需先命其归建后才能征调其他巡逻队。）");
    else if (blockedByCost)
        lines.push("（提示：征调巡逻队需至少 1 点防腐尸骸与 300 克朗以支付首日维持。）");

    _screen.Text = lines.reduce(@(a, b) a + "\n\n" + b);

    _screen.Options.push({
        Text = "收起军令。",
        function getResult( _ev )
        {
            return 0;
        }
    });
};

S.installPatrolCommandKeybind <- function()
{
    if ("PatrolKeybindInstalled" in this && this.PatrolKeybindInstalled)
        return;
    this.PatrolKeybindInstalled <- true;

    if ("MSU" in this && this.MSU != null)
    {
        this.MSU.Keybinds.addSQKeybind("command_patrol", "ctrl+k", ::MSU.Key.State.World, function()
        {
            if (!S.isActive())
                return false;
            if ("FH" in S && S.FH.Ready) return S.FH.nearby("command_patrol");
            return S.openPatrolCommandDialog(null);
        }, "古堡随军军令", null, "在冥途巡逻队或冥卫团 2 格内打开征调与归建菜单。每日消耗 1 点防腐尸骸和 300 克朗，默认服役 15 天。付费随军全团共用至少 10 天冷却，期满可换队，新队入列后旧队自动归建。默认与征战共用 Ctrl+K。");
    }

};
S.installPatrolCommandKeybind();

// World-map hover tooltip hints for Pale Castle patrols & retinues.
S.Mod.hook("scripts/entity/world/party", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (!S.isActive() || ret == null || !S.isCommandableCastleParty(this))
            return ret;

        local keyLabel = S.getPatrolCommandKeyLabel();
        local flags = this.getFlags();
        if (flags.get("PalePatrolFollowing") == true)
        {
            ret.push({
                id = 60,
                type = "hint",
                icon = "ui/icons/special.png",
                text = "随军出征中：按 [" + keyLabel + "] 可下令解除随军、返回驻地归建"
            });
            ret.push({
                id = 61,
                type = "hint",
                icon = "ui/icons/asset_daily_money.png",
                text = "每日维持：1 点防腐尸骸 + 300 克朗（不足时自动归建）"
            });
        }
        else if (flags.get("Stronghold_Mercenaries") == true)
        {
            ret.push({
                id = 60,
                type = "hint",
                icon = "ui/icons/special.png",
                text = "奉诏随军中（占 1 队随军上限）：按 [" + keyLabel + "] 可提前命其归建"
            });
        }
        else if (flags.get("PaleReturning") == true)
        {
            ret.push({
                id = 60,
                type = "hint",
                icon = "ui/icons/special.png",
                text = S.retinueHireWait()>0 ? S.retinueHireText() : "归建返城中，靠近至 2 格内按 [" + keyLabel + "] 可重新征调随军"
            });
            ret.push({
                id = 61,
                type = "hint",
                icon = "ui/icons/asset_daily_money.png",
                text = "随军维持　每日 1 点防腐尸骸 + 300 克朗"
            });
        }
        else
        {
            ret.push({
                id = 60,
                type = "hint",
                icon = "ui/icons/special.png",
                text = S.retinueHireWait()>0 ? S.retinueHireText() : "靠近至 2 格内按 [" + keyLabel + "] 可征调随军出征（上限 " + S.retinueLimit()+" 队）"
            });
            ret.push({
                id = 61,
                type = "hint",
                icon = "ui/icons/asset_daily_money.png",
                text = "随军维持：每日 1 点防腐尸骸 + 300 克朗"
            });
        }
        return ret;
    };
});

S.Mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.spawn = @(__original) function( _properties )
    {
        local result = __original(_properties);
        S.postSpawnPaleAllies();
        return result;
    };
});

S.Mod.hook("scripts/states/tactical_state", function(q)
{
    q.onBattleEnded = @(__original) function( ... )
    {
        S.settleMausoleumPets();
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };
});

// Hook death tracking for Mausoleum coffin pets alongside Governor.
S.Mod.hookTree("scripts/entity/tactical/actor", function(q)
{
    q.kill = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local result = __original.acall(args);
        if (!this.isAlive() && S.Battle != null && "MausoleumPets" in S.Battle && S.Battle.MausoleumPets != null)
        {
            foreach (entry in S.Battle.MausoleumPets)
                if (entry != null && !entry.Settled && entry.EntityID == this.getID())
                    entry.Died = true;
        }
        return result;
    };
});
