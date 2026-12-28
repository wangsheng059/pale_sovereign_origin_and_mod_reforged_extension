local S = ::PaleSovereign;

S.castleSiege <- function()
{
    if (!this.isActive() || !("Contracts" in ::World) || ::World.Contracts == null)
        return null;
    local contract = ::World.Contracts.m.Active;
    return contract != null && ::isKindOf(contract, "stronghold_defeat_assailant_contract")
        && contract.m.Flags.get("PaleCastle") == true ? contract : null;
};

S.castleAssailant <- function( _town )
{
    local result = null;
    local best = 99999;
    local isolated = _town.getTile();
    foreach (faction in ::World.FactionManager.getFactions())
    {
        if (faction == null)
            continue;
        local type = faction.getType();
        local human = type == ::Const.FactionType.NobleHouse || type == ::Const.FactionType.OrientalCityState;
        if (!human && type != ::Const.FactionType.Bandits && type != ::Const.FactionType.OrientalBandits)
            continue;
        foreach (loc in faction.getSettlements())
        {
            if (loc == null || !loc.isAlive() || loc.getID() == _town.getID() || _town.isIsolatedFromLocation(loc))
                continue;
            local distance = isolated.getDistanceTo(loc.getTile());
            local score = distance + (!human && distance <= 18 ? 20 : distance > 18 ? 1000 : 0);
            if (score >= best)
                continue;
            best = score;
            result = { Site = loc, Faction = faction, Human = human };
        }
    }
    return result;
};

S.holyTroop <- function( _script, _fallback )
{
    local troops = ::Const.World.Spawn.Troops;
    local key = (_fallback in troops) ? _fallback : "Footman";
    if (_script.find("oathbringer") != null && ("Oathbringer" in troops))
        key = "Oathbringer";
    local troop = clone troops[key];
    troop.Script <- _script;
    troop.Variant <- 0;
    return troop;
};

S.forceEnemyTroopChampion <- function( _tr, _def, _isSouthern = false, _factionName = "" )
{
    if (_tr == null)
        return;
    local cost = ("Cost" in _tr) ? _tr.Cost : (("Cost" in _def) ? _def.Cost : 30);
    _tr.Variant <- 1;
    _tr.Strength <- ::Math.round(cost * 1.35);

    local hasName = ("Name" in _tr) && typeof _tr.Name == "string" && _tr.Name != "";
    if (!hasName)
    {
        local baseName = "";
        if (_def != null && ("NameList" in _def) && _def.NameList != null && _def.NameList.len() > 0)
        {
            if (("Strings" in ::Const) && ("generateName" in ::Const.Strings))
                baseName = ::Const.Strings.generateName(_def.NameList);
            else
                baseName = _def.NameList[::Math.rand(0, _def.NameList.len() - 1)];
        }
        if (baseName == "")
        {
            local fbNames = _isSouthern
                ? ["哈立德", "塔里克", "卡西姆", "法鲁克", "萨利姆", "拉希德"]
                : ["罗兰", "康拉德", "齐格弗里德", "乌尔里希", "戈弗雷", "海因里希"];
            baseName = fbNames[::Math.rand(0, fbNames.len() - 1)];
        }
        local title = "";
        if (_def != null && ("TitleList" in _def) && _def.TitleList != null && _def.TitleList.len() > 0)
            title = _def.TitleList[::Math.rand(0, _def.TitleList.len() - 1)];
        if (title == "")
            title = _isSouthern ? "烈日先锋" : "讨伐统领";
        _tr.Name <- baseName + " " + title;
    }

    if (_tr.Name.find("%") != null)
    {
        local fn = (_factionName != null && _factionName != "") ? _factionName : (_isSouthern ? "南方城邦" : "贵族领");
        if ("buildTextFromTemplate" in ::getroottable())
            _tr.Name <- ::buildTextFromTemplate(_tr.Name, [["factionname", fn]]);
        local idx = _tr.Name.find("%factionname%");
        if (idx != null)
            _tr.Name <- _tr.Name.slice(0, idx) + fn + _tr.Name.slice(idx + 13);
    }
};

// Approved A-Table wave counts & per-wave siege parameters:
// Lv 1: 1 wave  (15-18 men, ~295-345 res, >=1 champ, 1 Witch Hunter, no top T4/T5 knight/marshal)
// Lv 2: 2 waves (18-22 men, ~450->540 res, 1->2 champs, 1 WH + 1 Monk)
// Lv 3: 2 waves (25-30 men, ~900->1130 res, 3->4 champs, 1 WH + 1 Monk + 1 Oathbringer)
// Lv 4: 2 waves (31-36 men, ~1420->1950 res, 5->7 champs, 2 WH + 1 Monk + 2 Oathbringers)
S.CastleSiegeWaveTable <- {
    [1] = {
        Waves = 1,
        ExcludeTopElites = true,
        WaveSpecs = [
            { ResMin = 295, ResMax = 345, MinUnits = 15, MaxUnits = 18, MinChamps = 1 }
        ],
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"]
        ]
    },
    [2] = {
        Waves = 2,
        ExcludeTopElites = false,
        WaveSpecs = [
            { ResMin = 440, ResMax = 465, MinUnits = 18, MaxUnits = 20, MinChamps = 1 },
            { ResMin = 525, ResMax = 555, MinUnits = 20, MaxUnits = 22, MinChamps = 2 }
        ],
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"]
        ]
    },
    [3] = {
        Waves = 2,
        ExcludeTopElites = false,
        WaveSpecs = [
            { ResMin = 885,  ResMax = 925,  MinUnits = 25, MaxUnits = 28, MinChamps = 3 },
            { ResMin = 1105, ResMax = 1155, MinUnits = 27, MaxUnits = 30, MinChamps = 4 }
        ],
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    },
    [4] = {
        Waves = 2,
        ExcludeTopElites = false,
        WaveSpecs = [
            { ResMin = 1390, ResMax = 1450, MinUnits = 31, MaxUnits = 34, MinChamps = 5 },
            { ResMin = 1910, ResMax = 1990, MinUnits = 34, MaxUnits = 36, MinChamps = 7 }
        ],
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    }
};

// Daily non-upgrade camp raids on completed Pale Castles scale by completed tier 1..4.
S.CastleRaidTierTable <- {
    [1] = { ResMin = 295,  ResMax = 345,  MinUnits = 15, MaxUnits = 18, ChampsMin = 1, ChampsMax = 1, ExcludeTopElites = true },
    [2] = { ResMin = 460,  ResMax = 530,  MinUnits = 18, MaxUnits = 22, ChampsMin = 1, ChampsMax = 2, ExcludeTopElites = false },
    [3] = { ResMin = 900,  ResMax = 1050, MinUnits = 24, MaxUnits = 28, ChampsMin = 3, ChampsMax = 3, ExcludeTopElites = false },
    [4] = { ResMin = 1400, ResMax = 1650, MinUnits = 28, MaxUnits = 34, ChampsMin = 4, ChampsMax = 5, ExcludeTopElites = false }
};

S.TopEliteExcludedKeys <- {
    RF_KnightAnointed = true,
    RF_Marshal = true,
    Knight = true,
    RF_BanditBaron = true,
    OrcWarlord = true,
    BarbarianChosen = true,
    RF_VampireLord = true,
    RF_ZombieOrcWarlord = true,
    Mortar = true
};

S.castleDesiredWaves <- function( _targetLevel, _rawBattleCount )
{
    if (_rawBattleCount <= 0)
        return 0;
    local lv = ::Math.max(1, ::Math.min(4, _targetLevel != null ? _targetLevel : 1));
    local cfgWaves = this.CastleSiegeWaveTable[lv].Waves;
    return ::Math.min(_rawBattleCount, cfgWaves);
};

S.castleTotalWaves <- function( _contract )
{
    if (_contract == null)
        return 2;
    if (_contract.m.Flags.has("PaleTotalWaves"))
        return ::Math.max(0, _contract.m.Flags.getAsInt("PaleTotalWaves"));
    local rawWaves = 2;
    try
    {
        if (_contract.m.TargetLevel != null && (_contract.m.TargetLevel in ::Stronghold.BaseTiers))
            rawWaves = ::Math.max(0, ::Stronghold.BaseTiers[_contract.m.TargetLevel].BattleCount);
    }
    catch (e) {}
    local desired = this.castleDesiredWaves(_contract.m.TargetLevel, rawWaves);
    local held = ::Math.max(0, _contract.m.Flags.getAsInt("PaleWavesHeld"));
    local rem = ::Math.max(0, _contract.m.AttacksRemaining);
    local inferred = held + rem + (_contract.m.HasSpawnedUnit ? 1 : 0);
    local total = inferred > 0 ? inferred : desired;
    _contract.m.Flags.set("PaleTotalWaves", total);
    return total;
};

S.getTieredSiegeSpecs <- function( _factionType, _excludeTopElites = false )
{
    local FT = ::Const.FactionType;
    local raw = [];
    if (_factionType == FT.NobleHouse)
    {
        raw = _excludeTopElites ? [
            { Key = "Greatsword", Max = 2 }, { Key = "RF_ManAtArms", Max = 2 },
            { Key = "Sergeant", Max = 1 }, { Key = "StandardBearer", Max = 1 },
            { Key = "RF_FootmanHeavy", Max = 5 }, { Key = "RF_BillmanHeavy", Max = 4 },
            { Key = "RF_ArbalesterHeavy", Max = 3 }, { Key = "Footman", Max = 6 },
            { Key = "Billman", Max = 5 }, { Key = "Arbalester", Max = 4 }
        ] : [
            { Key = "RF_KnightAnointed", Max = 4 }, { Key = "Knight", Max = 5 },
            { Key = "RF_Marshal", Max = 2 }, { Key = "Greatsword", Max = 8 },
            { Key = "RF_ManAtArms", Max = 8 }, { Key = "RF_FootmanHeavy", Max = 8 },
            { Key = "RF_BillmanHeavy", Max = 7 }, { Key = "RF_ArbalesterHeavy", Max = 6 },
            { Key = "Sergeant", Max = 2 }, { Key = "StandardBearer", Max = 1 }
        ];
    }
    else if (_factionType == FT.OrientalCityState)
    {
        raw = _excludeTopElites ? [
            { Key = "Officer", Max = 1 }, { Key = "Gladiator", Max = 1 },
            { Key = "Assassin", Max = 1 }, { Key = "Gunner", Max = 2 },
            { Key = "Conscript", Max = 10 }, { Key = "ConscriptPolearm", Max = 5 }
        ] : [
            { Key = "Gladiator", Max = 6 }, { Key = "Officer", Max = 5 },
            { Key = "Assassin", Max = 6 }, { Key = "Gunner", Max = 5 },
            { Key = "Mortar", Max = 2 }, { Key = "Conscript", Max = 10 }
        ];
    }
    else
    {
        local faction = ::Stronghold.getHostileFaction();
        if (faction != null && ("getEliteSiegeSpecs" in faction))
            raw = faction.getEliteSiegeSpecs(_factionType);
        else
            raw = [
                { Key = "RF_BanditBaron", Max = 2 }, { Key = "BanditLeader", Max = 3 },
                { Key = "HedgeKnight", Max = 2 }, { Key = "RF_BanditHighwayman", Max = 6 },
                { Key = "RF_BanditMarauder", Max = 8 }, { Key = "BanditRaider", Max = 10 }
            ];
        if (_excludeTopElites)
            raw = raw.filter(@(_, sp) !(sp.Key in S.TopEliteExcludedKeys));
    }
    return raw;
};

S.getChampionFallbackKeys <- function( _factionType, _excludeTopElites = false )
{
    local FT = ::Const.FactionType;
    local keys = ["BanditLeader", "HedgeKnight"];
    if (_factionType == FT.NobleHouse)
        keys = _excludeTopElites ? ["Greatsword", "RF_ManAtArms", "Footman"] : ["RF_KnightAnointed", "Knight", "Greatsword", "RF_ManAtArms"];
    else if (_factionType == FT.OrientalCityState)
        keys = _excludeTopElites ? ["Officer", "Gladiator"] : ["Gladiator", "Officer", "Assassin"];
    else if (_factionType == FT.Barbarians)
        keys = _excludeTopElites ? ["BarbarianChampion", "BarbarianMarauder"] : ["BarbarianChosen", "BarbarianChampion"];
    else if (_factionType == FT.Orcs)
        keys = _excludeTopElites ? ["OrcWarrior", "OrcBerserker"] : ["OrcWarlord", "OrcWarrior"];
    else if (_factionType == FT.Goblins)
        keys = ["GoblinOverseer", "GoblinShaman", "GoblinAmbusher"];
    else if (_factionType == FT.OrientalBandits)
        keys = _excludeTopElites ? ["NomadLeader", "DesertStalker"] : ["Executioner", "DesertDevil", "NomadLeader", "DesertStalker"];
    else if (_factionType == FT.Zombies || _factionType == FT.Undead)
        keys = _excludeTopElites ? ["ZombieKnight", "RF_ZombieHero"] : ["RF_VampireLord", "RF_ZombieHero", "ZombieKnight", "Vampire", "RF_Banshee"];
    else if (_factionType == FT.Bandits)
        keys = _excludeTopElites ? ["BanditLeader", "RF_BanditMarauder"] : ["RF_BanditBaron", "BanditLeader", "HedgeKnight"];
    return keys;
};

// Apply only to construction/upgrade waves, after contract scaling.
S.castleUpgradeBudget <- function(level, day, original)
{
    if (day <= 100 || (level != 2 && level != 3)) return original;
    local ramp = ::Math.min(50, day - 100) / 50.0;
    return original * (1.0 + ramp * (level == 2 ? 0.15 : 0.10));
};

S.castleWaveSpecialists <- function(level, finalWave, human, south)
{
    local list = human ? clone this.CastleSiegeWaveTable[level].Holy : [];
    if (level == 4 && finalWave)
    {
        // Reserve existing seats before rolling the core. Keep all champion slots.
        for (local i = 0; i < 2; ++i)
            list.push(["scripts/entity/tactical/humans/pale_siege_rf_man_at_arms", "RF_ManAtArms"]);
        local pole = south ? "ConscriptPolearm" : "RF_BillmanHeavy";
        for (local i = 0; i < 3; ++i)
            list.push([::Const.World.Spawn.Troops[pole].Script, pole]);
        if (!human) list.push(["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"]);
    }
    return list.len() ? list : null;
};

S.spawnTieredSiegeParty <- function( _faction, _tile, _name, _template, _targetRes, _minUnits, _maxUnits, _minChamps, _factionType, _excludeTopElites = false, _holyList = null, _upgradeBudget = 0.0 )
{
    local party = ::World.spawnEntity("scripts/entity/world/party", _tile.Coords);
    party.setFaction(_faction.getID());
    party.setName(_name);

    local holyCount = (_holyList != null) ? _holyList.len() : 0;
    local coreMin = ::Math.max(6, _minUnits - holyCount);
    local coreMax = ::Math.max(coreMin, _maxUnits - holyCount);
    local holyCostEst = holyCount * 32.0;
    local coreTargetRes = ::Math.max(120.0, _targetRes.tofloat() - holyCostEst);

    local figure = "";
    local usedDynamic = false;
    if (_template != null && ("DynamicSpawns" in ::getroottable()) && ::DynamicSpawns != null)
    {
        try
        {
            local eliteDyn = ::DynamicSpawns.Static.retrieveDynamicParty(_template, coreTargetRes, party);
            if (eliteDyn != null)
            {
                eliteDyn.HardMax = coreMax;
                eliteDyn.UpgradeChance = _excludeTopElites ? 60 : 100;
                eliteDyn.spawn(coreTargetRes);
                foreach (tr in eliteDyn.getTroops())
                {
                    for (local i = 0; i < tr.Num; ++i)
                        ::Const.World.Common.addTroop(party, tr, false, 0);
                }
                figure = eliteDyn.getFigure();
                try { party.m.MovementSpeedMult = eliteDyn.MovementSpeedMult; } catch (_e) {}
                try { party.m.VisibilityMult = eliteDyn.VisibilityMult; } catch (_e) {}
                try { party.m.VisionMult = eliteDyn.VisionMult; } catch (_e) {}
                usedDynamic = true;
            }
        }
        catch (e) { usedDynamic = false; }
    }

    if (!usedDynamic && _template != null)
    {
        // Defer the fallback's ordinary rolls until upgrades and champions are final.
        local enemies=this.Mounts.Enemies, depth=enemies.BatchDepth, t=null;
        ++enemies.BatchDepth;
        try { t=_faction.assignTroops(party,_template,coreTargetRes); }
        catch (e) { enemies.BatchDepth=depth; throw e; }
        enemies.BatchDepth=depth;
        if (t != null && ("Body" in t))
            figure = t.Body;
    }

    local T = ::Const.World.Spawn.Troops;
    local specs = this.getTieredSiegeSpecs(_factionType, _excludeTopElites);
    local pool = [];
    foreach (sp in specs)
    {
        if ((sp.Key in T) && typeof T[sp.Key] == "table" && ("Script" in T[sp.Key]) && ("Cost" in T[sp.Key]))
            pool.push({ Key = sp.Key, Def = T[sp.Key], Max = sp.Max });
    }

    // If _excludeTopElites is active, downgrade any top elites that DynamicSpawns rolled.
    if (_excludeTopElites && pool.len() > 0 && party.m.Troops != null)
    {
        local excludedScripts = {};
        foreach (ek, _ in this.TopEliteExcludedKeys)
            if ((ek in T) && ("Script" in T[ek]))
                excludedScripts[T[ek].Script] <- true;
        for (local i = party.m.Troops.len() - 1; i >= 0; --i)
        {
            local tr = party.m.Troops[i];
            if (("Script" in tr) && (tr.Script in excludedScripts))
            {
                party.m.Troops.remove(i);
                ::Const.World.Common.addTroop(party, { Type = pool[0].Def }, false, 0);
            }
        }
    }

    // Pad up to coreMin.
    if (pool.len() > 0 && party.m.Troops != null)
    {
        local guardPad = 0;
        while (party.m.Troops.len() < coreMin && guardPad < 45)
        {
            ++guardPad;
            local counts = {};
            foreach (tr in party.m.Troops)
                if ("Script" in tr)
                    counts[tr.Script] <- ((tr.Script in counts) ? counts[tr.Script] : 0) + 1;
            local cands = [];
            foreach (it in pool)
            {
                local cur = (it.Def.Script in counts) ? counts[it.Def.Script] : 0;
                if (cur < it.Max)
                    cands.push(it.Def);
            }
            if (cands.len() == 0)
                cands.push(pool[pool.len() - 1].Def);
            ::Const.World.Common.addTroop(party, { Type = cands[::Math.rand(0, cands.len() - 1)] }, false, 0);
        }
    }

    // Clamp down to coreMax.
    if (party.m.Troops != null)
    {
        while (party.m.Troops.len() > coreMax)
        {
            local lowIdx = -1;
            local lowCost = 99999;
            for (local i = 0; i < party.m.Troops.len(); ++i)
            {
                local tr = party.m.Troops[i];
                if (("Variant" in tr) && tr.Variant > 0)
                    continue;
                local c = ("Cost" in tr) ? tr.Cost : 0;
                if (c < lowCost) { lowCost = c; lowIdx = i; }
            }
            if (lowIdx < 0)
                break;
            party.m.Troops.remove(lowIdx);
        }
    }

    party.updateStrength();

    // Keep the original roll and headcount. Spend the late allowance on
    // one-for-one upgrades even when the minimum roster exceeds its target.
    if (pool.len() > 0 && party.m.Troops != null)
    {
        local guardUp = 0;
        while (guardUp < 45)
        {
            local extra = party.m.Strength >= coreTargetRes * 0.96;
            if (extra && _upgradeBudget < 1.0) break;
            ++guardUp;
            local lowIdx = -1;
            local lowCost = 99999;
            for (local i = 0; i < party.m.Troops.len(); ++i)
            {
                local tr = party.m.Troops[i];
                if (("Variant" in tr) && tr.Variant > 0)
                    continue;
                local c = ("Cost" in tr) ? tr.Cost : 0;
                if (c < lowCost) { lowCost = c; lowIdx = i; }
            }
            if (lowIdx < 0)
                break;
            local counts = {};
            foreach (tr in party.m.Troops)
                if ("Script" in tr)
                    counts[tr.Script] <- ((tr.Script in counts) ? counts[tr.Script] : 0) + 1;
            local cands = [];
            foreach (it in pool)
            {
                if (it.Def.Cost <= lowCost)
                    continue;
                if (extra && (it.Def.Cost - lowCost > _upgradeBudget || it.Def.Strength <= party.m.Troops[lowIdx].Strength))
                    continue;
                local cur = (it.Def.Script in counts) ? counts[it.Def.Script] : 0;
                if (cur < it.Max)
                    cands.push(it.Def);
            }
            if (cands.len() == 0)
                break;
            local pick = cands[::Math.rand(0, cands.len() - 1)];
            if (extra) _upgradeBudget -= pick.Cost - lowCost;
            party.m.Troops.remove(lowIdx);
            ::Const.World.Common.addTroop(party, { Type = pick }, false, 0);
            party.updateStrength();
        }
    }

    // Guarantee at least _minChamps true Champions strictly in-place.
    if (_minChamps > 0 && party.m.Troops != null)
    {
        local champCount = 0;
        foreach (tr in party.m.Troops)
            if (("Variant" in tr) && tr.Variant > 0)
                ++champCount;

        local eligibleByScript = {};
        foreach (k, def in T)
        {
            if (_excludeTopElites && (k in this.TopEliteExcludedKeys))
                continue;
            if (typeof def == "table" && ("Script" in def) && ("Variant" in def) && def.Variant > 0)
            {
                if (!(def.Script in eligibleByScript) || def.Variant > eligibleByScript[def.Script].Variant)
                    eligibleByScript[def.Script] <- def;
            }
        }

        local isSouthern = _factionType == ::Const.FactionType.OrientalCityState || _factionType == ::Const.FactionType.OrientalBandits;
        local factionName = ("getName" in _faction) ? _faction.getName() : "";

        local guardC1 = 0;
        while (champCount < _minChamps && guardC1 < 16)
        {
            ++guardC1;
            local bestIdx = -1;
            local bestCost = -1;
            local bestDef = null;
            for (local i = 0; i < party.m.Troops.len(); ++i)
            {
                local tr = party.m.Troops[i];
                if (("Variant" in tr) && tr.Variant > 0)
                    continue;
                if (("Script" in tr) && (tr.Script in eligibleByScript))
                {
                    local c = ("Cost" in tr) ? tr.Cost : 0;
                    if (c > bestCost) { bestCost = c; bestIdx = i; bestDef = eligibleByScript[tr.Script]; }
                }
            }
            if (bestIdx < 0 || bestDef == null)
                break;
            party.m.Troops.remove(bestIdx);
            local added = ::Const.World.Common.addTroop(party, { Type = bestDef }, false, 200);
            local pushed = (added != null && typeof added == "table" && ("Script" in added))
                ? added
                : (party.m.Troops.len() > 0 ? party.m.Troops[party.m.Troops.len() - 1] : null);
            if (pushed != null)
            {
                if (!("Variant" in pushed) || pushed.Variant <= 0 || !("Name" in pushed) || pushed.Name == "" || pushed.Name.find("%") != null)
                    this.forceEnemyTroopChampion(pushed, bestDef, isSouthern, factionName);
                if (("Variant" in pushed) && pushed.Variant > 0)
                    ++champCount;
            }
        }

        if (champCount < _minChamps)
        {
            local fbKeys = this.getChampionFallbackKeys(_factionType, _excludeTopElites);
            local validFb = [];
            foreach (nm in fbKeys)
                if ((nm in T) && ("Variant" in T[nm]) && T[nm].Variant > 0)
                    validFb.push(T[nm]);
            if (validFb.len() > 0)
            {
                local guardC2 = 0;
                while (champCount < _minChamps && guardC2 < 16)
                {
                    ++guardC2;
                    local lowIdx = -1;
                    local lowCost = 99999;
                    for (local i = 0; i < party.m.Troops.len(); ++i)
                    {
                        local tr = party.m.Troops[i];
                        if (("Variant" in tr) && tr.Variant > 0)
                            continue;
                        local c = ("Cost" in tr) ? tr.Cost : 0;
                        if (c < lowCost) { lowCost = c; lowIdx = i; }
                    }
                    if (lowIdx >= 0)
                        party.m.Troops.remove(lowIdx);
                    local pickDef = validFb[(guardC2 - 1) % validFb.len()];
                    local added = ::Const.World.Common.addTroop(party, { Type = pickDef }, false, 200);
                    local pushed = (added != null && typeof added == "table" && ("Script" in added))
                        ? added
                        : (party.m.Troops.len() > 0 ? party.m.Troops[party.m.Troops.len() - 1] : null);
                    if (pushed != null)
                    {
                        if (!("Variant" in pushed) || pushed.Variant <= 0 || !("Name" in pushed) || pushed.Name == "" || pushed.Name.find("%") != null)
                            this.forceEnemyTroopChampion(pushed, pickDef, isSouthern, factionName);
                        if (("Variant" in pushed) && pushed.Variant > 0)
                            ++champCount;
                    }
                }
            }
        }
    }

    // Append Holy Inquisition specialists so final headcount lands inside [_minUnits, _maxUnits].
    if (_holyList != null)
    {
        foreach (hs in _holyList)
            ::Const.World.Common.addTroop(party, { Type = this.holyTroop(hs[0], hs[1]) }, false, 0);
    }

    // The temporary hostile faction masks the actual supplier. Keep the siege's
    // reserved seats and headcount, rolling only the ordinary mount variants.
    this.Mounts.Enemies.finalizeWorldEntity(party,{AllowTheme=false, SiegeOrigin=_factionType});
    party.getSprite("base").setBrush(_faction.m.Base);
    if (figure != null && figure != "")
        party.getSprite("body").setBrush(figure);
    if (_faction.m.BannerPrefix != "")
        party.getSprite("banner").setBrush(_faction.m.BannerPrefix + (_faction.m.Banner < 10 ? "0" + _faction.m.Banner : _faction.m.Banner));

    party.updateStrength();
    _faction.addUnit(party);
    return party;
};

S.spawnCastleAttackers <- function( _contract )
{
    local town = _contract.m.Home;
    local homeTile = town.getTile();
    local source = this.castleAssailant(town);
    local faction = ::Stronghold.getHostileFaction();
    local human = source == null || source.Human;
    local southern = source != null && source.Faction.getType() == ::Const.FactionType.OrientalCityState;
    local origin = source == null ? homeTile : source.Site.getTile();
    local template = southern ? ::Const.World.Spawn.Southern : human ? ::Const.World.Spawn.Noble : ::Const.World.Spawn.BanditRaiders;
    if (source != null)
        faction.copyLooks(source.Faction);

    local targetLv = ::Math.max(1, ::Math.min(4, _contract.m.TargetLevel != null ? _contract.m.TargetLevel : 1));
    local tierCfg = this.CastleSiegeWaveTable[targetLv];
    local totalWaves = this.castleTotalWaves(_contract);
    local wave = ::Math.max(1, totalWaves - _contract.m.AttacksRemaining + 1);
    local wIdx = ::Math.min(tierCfg.WaveSpecs.len() - 1, wave - 1);
    local wSpec = tierCfg.WaveSpecs[wIdx];

    local diffMult = _contract.getScaledDifficultyMult();
    local targetRes = ::Math.rand(wSpec.ResMin, wSpec.ResMax) * diffMult;
    local fType = source != null ? source.Faction.getType() : (human ? ::Const.FactionType.NobleHouse : ::Const.FactionType.Bandits);
    local holyList = this.castleWaveSpecialists(targetLv, _contract.m.AttacksRemaining == 1, human, southern);
    local bonus = this.castleUpgradeBudget(targetLv, ::World.getTime().Days, targetRes) - targetRes;

    local party = this.spawnTieredSiegeParty(
        faction, origin, human ? "古堡讨伐军" : "强盗攻城队", template,
        targetRes, wSpec.MinUnits, wSpec.MaxUnits, wSpec.MinChamps,
        fType, tierCfg.ExcludeTopElites, holyList, bonus
    );

    local humanDesc = targetLv == 1
        ? "猎巫人率领的先遣讨伐队。"
        : (targetLv == 4 ? "猎巫人、执誓者与随军僧侣统率的圣火审判军团。" : "猎巫人与随军僧侣带领的讨伐军。");
    party.setDescription(human ? humanDesc : "企图夺取古堡的强盗。");
    party.setMovementSpeed(70.0);
    party.setAttackableByAI(false);
    party.setVisibleInFogOfWar(true);
    party.setImportant(true);
    party.setDiscovered(true);
    party.getSprite("selection").Visible = true;
    if (source != null)
        party.getSprite("banner").setBrush(source.Site.getBanner());

    _contract.m.Destination = ::WeakTableRef(town);
    _contract.m.Target = ::WeakTableRef(party);
    _contract.m.HasSpawnedUnit = true;
    --_contract.m.AttacksRemaining;
    local controller = party.getController();
    controller.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
    controller.getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false);
    local destroy = ::new("scripts/ai/world/orders/stronghold_destroy_order");
    destroy.setTargetTile(homeTile);
    destroy.setTargetID(town.getID());
    destroy.setTime(120.0);
    controller.addOrder(destroy);
    controller.addOrder(::new("scripts/ai/world/orders/despawn_order"));
};

// Scale daily non-upgrade Stronghold camp raids by Pale Castle completed tier 1..4.
S.Mod.hook("scripts/factions/actions/stronghold_send_attacker_action", function(q)
{
    q.onExecute = @(__original) function( _faction )
    {
        local targetRef = this.m.TargetBase;
        local castle = (targetRef != null && ("get" in targetRef)) ? targetRef.get() : targetRef;
        if (!S.isActive() || !S.isCastle(castle))
            return __original(_faction);

        local tier = ("effectiveCastleTier" in S) ? S.effectiveCastleTier(castle) : ::Math.max(1, ::Math.min(4, castle.getSize()));
        local rSpec = S.CastleRaidTierTable[tier];
        local diffMult = this.getScaledDifficultyMult() * ::Stronghold.Misc.BaseRaidStrengthMultiplier;
        local hostile = ::Stronghold.getHostileFaction();
        local hasOrig = ("spawnCompactEliteSiegeParty" in hostile);
        local origSpawn = hasOrig ? hostile.spawnCompactEliteSiegeParty : null;

        hostile.spawnCompactEliteSiegeParty <- function( _tile, _name, _uniqueName, _template, _baseResources, _factionType = null, _minChampions = 2 )
        {
            local targetRes = ::Math.rand(rSpec.ResMin, rSpec.ResMax) * diffMult;
            local minChamps = ::Math.rand(rSpec.ChampsMin, rSpec.ChampsMax);
            return S.spawnTieredSiegeParty(this, _tile, _name, _template, targetRes, rSpec.MinUnits, rSpec.MaxUnits, minChamps, _factionType, rSpec.ExcludeTopElites, null);
        };

        try
        {
            local res = __original(_faction);
            if (hasOrig)
                hostile.spawnCompactEliteSiegeParty = origSpawn;
            return res;
        }
        catch (e)
        {
            if (hasOrig)
                hostile.spawnCompactEliteSiegeParty = origSpawn;
            throw e;
        }
    };
});

S.castleDefenseLoot = function( _strategic, _count )
{
    local siege = this.castleSiege();
    if (siege == null || _strategic == null)
        return false;
    if (_strategic.CombatID != "Stronghold" || !("StrongholdBattleUID" in _strategic)
        || siege.m.Flags.get("SH_Defense") != _strategic.StrongholdBattleUID) return false;
    local totalWaves = this.castleTotalWaves(siege);
    local wave = ::Math.max(1, totalWaves - siege.m.AttacksRemaining);
    siege.m.Flags.set("PaleWaveCorpses" + wave, _count);
    return true;
};

S.castleFinishSiege <- function( _contract )
{
    local maxWaves = ::Math.max(this.castleTotalWaves(_contract), 3);
    local corpses = 0;
    for (local i = 1; i <= maxWaves; ++i)
        corpses += _contract.m.Flags.getAsInt("PaleWaveCorpses" + i);
    this.changeReserve(corpses);
};

S.castleRetrySiege <- function( _contract )
{
    local home = _contract.m.Home;
    if (_contract.m.Target != null && !_contract.m.Target.isNull())
        _contract.m.Target.die();
    local totalWaves = this.castleTotalWaves(_contract);
    local held = _contract.m.Flags.getAsInt("PaleWavesHeld");
    held = (held / 2).tointeger();
    _contract.m.Flags.set("PaleWavesHeld", held);
    local maxWaves = ::Math.max(totalWaves, 3);
    for (local i = held + 1; i <= maxWaves; ++i)
        _contract.m.Flags.remove("PaleWaveCorpses" + i);
    _contract.m.AttacksRemaining = ::Math.max(0, totalWaves - held);
    home.getFlags().remove("BuildInterrupted");
    home.getFlags().remove("UpgradeInterrupted");
    home.getFlags().remove("UnderAttackBy");
    _contract.m.HasSpawnedUnit = false;
    _contract.m.Target = null;
    _contract.m.TimeOfNextAttack = ::Time.getVirtualTimeF() + ::World.getTime().SecondsPerDay;
    _contract.setState("Running");
};

S.CastleSiegeText <- {
    StartBody = "第一块墓石刚被抬上地基，消息就已经顺着商道传开了。附近村落的钟声连敲了一整夜，教堂执事在布道台上点名诅咒这座尚未落成的古堡，猎巫人带着随军僧侣在各处集市募兵，连山里的强盗也闻风而动，盘算着趁墙垣还没合拢时抢先下手。骷髅们不知疲倦地搬运石料，行尸用双手把灰浆抹进石缝，盗墓贼则在工地四周挖出浅沟，插满削尖的木桩，又在木桩之间埋好了绊索。夜里工地上从不点火，可干活的声响一刻也没有停过，路过的商队宁可绕上半天的远路。导师站在半截城墙上，望着远处一缕缕升起的炊烟，神情平静，像是在估算一笔早已算清的账。活人总会来的，他们越是恐惧，送上门来的尸骸就越多。等到城墙合拢的那一天，每一个倒在墙下的讨伐者，都会变成这座古堡的第一批守军。",
    Fail = "[img]gfx/ui/events/pale/fort_loss.jpg[/img]来敌趁着守军被拖在外围的空当冲进了工地。等战团赶回来时，脚手架已经烧成一地焦黑的木炭，刚砌好的墙垣被撞开了好几道缺口，堆在一旁的石料滚得满坡都是。几具负责搬运的骷髅被砸成了碎骨，混在瓦砾里，分不清哪块是石头、哪块是肋骨。缺口边还插着一面猎巫人的小旗，旗杆上钉着一张写满经文的羊皮纸，墨迹被烟熏得发黑。盗墓贼们骂骂咧咧地扑灭余火，清点着被抢走的工具和材料，嘴里把讨伐者的祖宗挨个问候了一遍。好在地基深埋在土里，已经完工的厅堂也还屹立不倒，敌人终究没能把它连根拔起。导师在废墟间走了一圈，用法杖拨开一块熏黑的墓碑，吩咐亡灵们天亮之前把缺口重新垒起来。讨伐者明天还会再来，到那时，城墙下只会多出更多的尸骸。\n\n（施工进度退回一半，已完工的建筑仍在。明日继续抵御围攻。）",
    WaveBody = "[img]gfx/ui/events/pale/fort_wave.jpg[/img]最后一名讨伐者倒在墙根下时，天边已经泛起了灰白。城墙下横七竖八地躺满了尸体，碎裂的圣徽和折断的长矛散落在泥泞里，几面绣着圣火纹章的旗帜被踩进血水，再也辨不出原来的颜色。骷髅们沉默地回到缺口处站定，仿佛这场厮杀从未发生过；行尸拖着残缺的躯体，把敌人的尸首一具具拽进古堡的庭院，在墙角码成齐整的一排。盗墓贼们忙着剥下还算完好的锁甲，顺手把死人的钱袋塞进怀里，为一枚镶着假宝石的戒指争了半天。导师俯身察看几具保存完好的尸体，吩咐手下先用盐把它们腌起来，免得放坏了。缺口处的血迹还没干，新砌的石块就已经压了上去。远处的山脊上，又有新的火把一支接一支地亮起。活人还没有死心，下一波讨伐军已经在路上了，而古堡的城墙也还没有合拢。",
    WinBody = "城墙下堆积的尸体已经填平了壕沟，猎巫人的银十字架和强盗的破斧头混在同一摊血泥里，谁也分不清彼此，也没人想去分清。古堡终于合上了最后一道城门，沉重的门闩落下时，整座山头都跟着震了一震。骷髅们在城垛上一字排开，魂火在暮色中连成一线，远远望去，像是在山头上点起了一圈永不熄灭的鬼火。盗墓贼们在庭院里生起了第一堆篝火，难得地撬开了一桶麦酒，为自己还活着干了一杯，又往火里扔了一面缴来的圣火旗。导师独自登上最高的塔楼，俯视着脚下这片刚被鲜血浸透的土地。从今往后，这里就是亡者的据点。讨伐者的尸骸会被腌好入库，而他们留下的恐惧，会替古堡守住每一条通往这里的道路。"
};

S.getCastleSiegeStartText <- function( _total )
{
    local tail = _total <= 0
        ? "（古堡周边暂无敌军来犯，工程将直接完工。）"
        : _total == 1
            ? "（两天后敌军抵达，共 1 波。守住古堡后，讨伐者的遗骸都归战团。）"
            : "（两天后第一波敌军抵达，此后每隔一天一波，共 " + _total + " 波。守住古堡后，讨伐者的遗骸都归战团。）";
    return this.CastleSiegeText.StartBody + "\n\n" + tail;
};

S.getCastleSiegeWaveText <- function( _total, _remaining )
{
    return this.CastleSiegeText.WaveBody + "\n\n（守住全部 " + _total + " 波后，各波讨伐者的遗骸一并归入防腐尸骸。剩余 " + _remaining + " 波，下一波敌军将在一天后抵达。）";
};

S.getCastleSiegeWinText <- function( _total )
{
    if (_total <= 0)
        return "[img]gfx/ui/events/pale/fort_victory.jpg[/img]古堡周边暂无敌军敢来进犯。骷髅们沉默地合上最后一道城门，魂火在暮色中连成一线。导师独自登上最高的塔楼，俯视着脚下这片死寂的土地。从今往后，这里就是亡者的据点。\n\n（古堡顺利落成。）";
    if (_total == 1)
        return "[img]gfx/ui/events/pale/fort_victory.jpg[/img]讨伐军溃散时，连随军僧侣都扔下了圣典，提着袍角逃进了雾里。" + this.CastleSiegeText.WinBody + "\n\n（讨伐者的遗骸全部归入防腐尸骸。）";
    return "[img]gfx/ui/events/pale/fort_victory.jpg[/img]最后一波讨伐军溃散时，连随军僧侣都扔下了圣典，提着袍角逃进了雾里。" + this.CastleSiegeText.WinBody + "\n\n（" + _total + " 波讨伐者的遗骸全部归入防腐尸骸。）";
};

S.Mod.hook("scripts/contracts/contracts/stronghold_defeat_assailant_contract", function(q)
{
    q.start = @(__original) function()
    {
        local result = __original();
        if (S.isActive() && S.isCastle(this.m.Home))
        {
            local rawWaves = ::Math.max(0, this.m.AttacksRemaining);
            local totalWaves = S.castleDesiredWaves(this.m.TargetLevel, rawWaves);
            this.m.Flags.set("PaleCastle", true);
            this.m.Flags.set("PaleTotalWaves", totalWaves);
            this.m.Flags.set("PaleWavesHeld", 0);
            this.m.AttacksRemaining = totalWaves;
            this.m.TimeOfNextAttack = ::Time.getVirtualTimeF() + 2 * ::World.getTime().SecondsPerDay;
            this.m.Name = "防守古堡";
            this.m.BulletpointsObjectives = [
                totalWaves > 0 ? ("抵御 " + totalWaves + " 波攻击。") : "完成古堡工程。"
            ];
        }
        return result;
    };

    q.spawnNewAttackers = @(__original) function()
    {
        if (this.m.Flags.get("PaleCastle") == true)
            S.spawnCastleAttackers(this);
        else
            __original();
    };

    q.createStates = @(__original) function()
    {
        __original();
        foreach (state in this.m.States)
        {
            if (state.ID != "Running")
                continue;
            local update = state.update;
            local won = state.onCombatVictory;
            state.update = function()
            {
                local contract = this.Contract;
                if (contract.m.Flags.get("PaleCastle") != true)
                    return update.call(this);
                if (contract.m.Flags.get("Introduced") != true)
                {
                    contract.setScreen("Under_Construction");
                    ::World.Contracts.m.LastShown = contract;
                    ::World.Contracts.m.IsEventVisible = true;
                    ::World.State.showEventScreen(contract, true, true);
                    return;
                }
                local flags = contract.m.Home.getFlags();
                if (flags.get("BuildInterrupted") == true || flags.get("UpgradeInterrupted") == true)
                {
                    contract.setScreen("FailureInterrupt");
                    ::World.Contracts.showActiveContract();
                    return;
                }
                local totalWaves = S.castleTotalWaves(contract);
                if (totalWaves <= 0 || (!contract.m.HasSpawnedUnit && contract.m.AttacksRemaining <= 0))
                {
                    contract.setScreen("Victory_None_Left");
                    ::World.Contracts.showActiveContract();
                    return;
                }
                if (contract.m.HasSpawnedUnit && (contract.m.Target == null || contract.m.Target.isNull() || !contract.m.Target.isAlive()))
                {
                    contract.m.Flags.set("PaleWavesHeld", ::Math.max(0, totalWaves - contract.m.AttacksRemaining));
                    contract.m.HasSpawnedUnit = false;
                    contract.m.Target = null;
                    contract.setScreen(contract.m.AttacksRemaining <= 0 ? "Victory_None_Left" : "Victory_More_Left");
                    ::World.Contracts.showActiveContract();
                    return;
                }
                if (!contract.m.HasSpawnedUnit && contract.m.AttacksRemaining > 0 && ::Time.getVirtualTimeF() >= contract.m.TimeOfNextAttack)
                {
                    contract.setScreen("Enemies_Incoming");
                    ::World.Contracts.showActiveContract();
                }
            };
            state.onCombatVictory = function( _id )
            {
                if (::Stronghold.isDefense(this.Contract, _id) && this.Contract.m.Flags.get("PaleCastle") == true)
                {
                    local totalWaves = S.castleTotalWaves(this.Contract);
                    this.Contract.m.Flags.set("PaleWavesHeld", ::Math.max(0, totalWaves - this.Contract.m.AttacksRemaining));
                }
                return won.call(this, _id);
            };
        }
    };

    q.createScreens = @(__original) function()
    {
        __original();
        foreach (screen in this.m.Screens)
        {
            if (screen.ID == "Under_Construction")
            {
                local start = screen.start;
                screen.start = function()
                {
                    start.call(this);
                    if (this.Contract.m.Flags.get("PaleCastle") == true)
                    {
                        local totalWaves = S.castleTotalWaves(this.Contract);
                        this.Text = "[img]gfx/ui/events/pale/fort_start.jpg[/img]" + S.getCastleSiegeStartText(totalWaves);
                        this.Contract.m.BulletpointsObjectives = [
                            totalWaves > 0 ? ("抵御 " + totalWaves + " 波攻击。") : "完成古堡工程。"
                        ];
                    }
                };
            }
            if (screen.ID == "FailureInterrupt" || screen.ID == "FailureBuild")
            {
                local start = screen.start;
                local apply = screen.Options[0].getResult;
                screen.start = function()
                {
                    if (this.Contract.m.Flags.get("PaleCastle") != true)
                        return start.call(this);
                    this.Text = S.CastleSiegeText.Fail;
                };
                screen.Options[0].getResult = function()
                {
                    if (this.Contract.m.Flags.get("PaleCastle") != true)
                        return apply.call(this);
                    S.castleRetrySiege(this.Contract);
                    return 0;
                };
            }
            if (screen.ID == "Victory_More_Left" || screen.ID == "Victory_None_Left")
            {
                local last = screen.ID == "Victory_None_Left";
                local victoryStart = screen.start;
                screen.start = function()
                {
                    victoryStart.call(this);
                    if (this.Contract.m.Flags.get("PaleCastle") == true)
                    {
                        local totalWaves = S.castleTotalWaves(this.Contract);
                        this.Text = last ? S.getCastleSiegeWinText(totalWaves) : S.getCastleSiegeWaveText(totalWaves, this.Contract.m.AttacksRemaining);
                    }
                };
                local apply = screen.Options[0].getResult;
                screen.Options[0].getResult = function()
                {
                    if (this.Contract.m.Flags.get("PaleCastle") != true)
                        return apply.call(this);
                    if (last)
                        S.castleFinishSiege(this.Contract);
                    local result = apply.call(this);
                    if (!last)
                        this.Contract.m.TimeOfNextAttack = ::Time.getVirtualTimeF() + ::World.getTime().SecondsPerDay;
                    return result;
                };
            }
        }
    };
});

S.spawnCastleSkeleton <- function( _actor )
{
    if (this.Battle == null || this.Battle.BoneRound == ::Time.getRound() || !_actor.isPlayerControlled() || !_actor.isPlacedOnMap())
        return;
    if (!("BoneSpawnCount" in this.Battle))
        this.Battle.BoneSpawnCount <- 0;
    if (this.Battle.BoneSpawnCount >= 4)
        return;
    local strategic = ::Tactical.State.getStrategicProperties();
    local siege = this.castleSiege();
    if (siege == null || strategic == null || strategic.CombatID != "Stronghold" || !this.castleHasTower(siege.m.Home))
        return;
    local tile = ::BGP.Champion.findSpawnTile(_actor.getTile());
    if (tile == null)
        return;
    this.Battle.BoneRound = ::Time.getRound();
    local scriptPath = ("castleTowerSkeletonScript" in this)
        ? this.castleTowerSkeletonScript(siege.m.Home)
        : "scripts/entity/tactical/enemies/skeleton_light";
    local skeleton = ::Tactical.spawnEntity(scriptPath, tile.Coords.X, tile.Coords.Y);
    if (skeleton == null)
        return;
    this.Battle.BoneSpawnCount += 1;
    skeleton.setFaction(::Const.Faction.PlayerAnimals);
    skeleton.getFlags().set("PaleRaised", true);
    if ("lockAllyLoot" in this)
        this.lockAllyLoot(skeleton);
    this.addBattleBoons(skeleton);
    skeleton.riseFromGround();
};

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onTurnStart = @(__original) function()
    {
        __original();
        if (S.Battle != null && this.isPlayerControlled() && S.Battle.BoneRound != ::Time.getRound())
        {
            local combat = ::Tactical.State.getStrategicProperties();
            if (combat != null && combat.CombatID == "Stronghold")
                S.deferBattleSpawn(this, S.spawnCastleSkeleton);
        }
    };
});
