local S = ::PaleSovereign;

// =================================================================================================
// Netherworld Orders ("冥府军令"):
//  0. Undeadify Pale Castle & Undead City contract employers + 3 Lv.3 Stronghold unlock contracts
//  A. 4 repeatable Pale Castle contracts (A1-A4)
//  B. 4 repeatable Undead City / Fear-Tax Ruled Town contracts (B1-B4)
// =================================================================================================

S.PaleCastleContractScripts <- [
    { Script = "scripts/contracts/contracts/pale_excavate_tomb_contract", Type = "contract.pale_excavate_tomb", MinTier = 1, MinSkull = 1, MaxSkull = 3 },
    { Script = "scripts/contracts/contracts/pale_hunt_vessel_contract", Type = "contract.pale_hunt_vessel", MinTier = 1, MinSkull = 2, MaxSkull = 3 },
    { Script = "scripts/contracts/contracts/pale_escort_salt_caravan_contract", Type = "contract.pale_escort_salt_caravan", MinTier = 1, MinSkull = 1, MaxSkull = 2 },
    { Script = "scripts/contracts/contracts/pale_destroy_inquisition_outpost_contract", Type = "contract.pale_destroy_inquisition_outpost", MinTier = 1, MinSkull = 2, MaxSkull = 3 }
];

S.PaleConquestContractScripts <- [
    { Script = "scripts/contracts/contracts/pale_intercept_vanguard_contract", Type = "contract.pale_intercept_vanguard", MinSkull = 1, MaxSkull = 3 },
    { Script = "scripts/contracts/contracts/pale_reclaim_treasury_contract", Type = "contract.pale_reclaim_treasury", MinSkull = 1, MaxSkull = 2 },
    { Script = "scripts/contracts/contracts/pale_purge_corpse_thieves_contract", Type = "contract.pale_purge_corpse_thieves", MinSkull = 1, MaxSkull = 2 },
    { Script = "scripts/contracts/contracts/pale_patrol_dead_border_contract", Type = "contract.pale_patrol_dead_border", MinSkull = 2, MaxSkull = 3 }
];

S.isPaleContract <- function( _c )
{
    if (_c == null || ::MSU.isNull(_c))
        return false;
    try
    {
        if (("isPaleContract" in _c) && _c.isPaleContract())
            return true;
    }
    catch (e) {}
    try
    {
        local t = _c.getType();
        if (typeof t == "string" && t.find("contract.pale_") == 0)
            return true;
    }
    catch (e) {}
    return false;
};

S.styleUndeadSteward <- function( _char, _title )
{
    if (_char == null || ::MSU.isNull(_char))
        return;
    _char.setTitle(_title);
    local items = _char.getItems();
    if (items == null)
        return;
    local oldBody = items.getItemAtSlot(::Const.ItemSlot.Body);
    if (oldBody != null)
        items.unequip(oldBody);
    local oldHead = items.getItemAtSlot(::Const.ItemSlot.Head);
    if (oldHead != null)
        items.unequip(oldHead);
    foreach (armorPath in ["scripts/items/armor/cultist_leather_robe", "scripts/items/armor/monk_robe"])
    {
        try
        {
            local bodyItem = ::new(armorPath);
            if (bodyItem != null)
            {
                items.equip(bodyItem);
                break;
            }
        }
        catch (e) {}
    }
    foreach (helmPath in ["scripts/items/helmets/cultist_leather_hood", "scripts/items/helmets/hood"])
    {
        try
        {
            local headItem = ::new(helmPath);
            if (headItem != null)
            {
                items.equip(headItem);
                break;
            }
        }
        catch (e) {}
    }
};

S.ensureFactionEmployerID <- function( _faction, _title )
{
    if (_faction == null)
        return 0;
    try { _faction.onUpdateRoster(); } catch (e) {}
    local roster = _faction.getRoster();
    if (roster != null && roster.getSize() < 1)
    {
        local c = roster.create("scripts/entity/tactical/humans/noble");
        c.setFaction(_faction.getID());
        c.setAppearance();
        this.styleUndeadSteward(c, _title);
    }
    else if (roster != null && S.isActive())
    {
        foreach (c in roster.getAll())
            this.styleUndeadSteward(c, _title);
    }
    local pick = _faction.getRandomCharacter();
    return pick != null ? pick.getID() : 0;
};

S.rollPaleContractDifficulty <- function( _tier, _minSkull = 1, _maxSkull = 3 )
{
    local t = ::Math.max(0, ::Math.min(4, _tier));
    local roll = ::Math.rand(1, 100);
    local skulls = 1;
    if (t <= 1)
        skulls = roll <= 65 ? 1 : 2;
    else if (t == 2)
        skulls = roll <= 25 ? 1 : (roll <= 85 ? 2 : 3);
    else if (t == 3)
        skulls = roll <= 40 ? 2 : 3;
    else
        skulls = roll <= 20 ? 2 : 3;
    skulls = ::Math.max(_minSkull, ::Math.min(_maxSkull, skulls));
    local mult = skulls == 1 ? (::Math.rand(76, 86) * 0.01)
        : (skulls == 2 ? (::Math.rand(96, 107) * 0.01) : (::Math.rand(118, 132) * 0.01));
    return { Skulls = skulls, Mult = mult };
};

S.openPaleContractsAt <- function( _home )
{
    local out = [];
    if (_home == null || ::MSU.isNull(_home) || !("Contracts" in ::World) || ::World.Contracts == null)
        return out;
    local hid = _home.getID();
    local active = ::World.Contracts.getActiveContract();
    if (active != null && this.isPaleContract(active) && active.getHome() != null && !active.getHome().isNull() && active.getHome().getID() == hid)
        out.push(active);
    foreach (c in ::World.Contracts.getOpenContracts())
    {
        if (c == null || !this.isPaleContract(c))
            continue;
        local h = c.getHome();
        if (h != null && !h.isNull() && h.getID() == hid && out.find(c) == null)
            out.push(c);
    }
    return out;
};

S.spawnSinglePaleContract <- function( _home, _faction, _pool, _tier, _stewardTitle )
{
    if (_home == null || _faction == null || !("Contracts" in ::World) || ::World.Contracts == null)
        return null;
    local existingTypes = {};
    foreach (c in this.openPaleContractsAt(_home))
        existingTypes[c.getType()] <- true;
    local active = ::World.Contracts.getActiveContract();
    if (active != null && this.isPaleContract(active))
        existingTypes[active.getType()] <- true;

    local cands = [];
    foreach (def in _pool)
    {
        if (("MinTier" in def) && _tier < def.MinTier)
            continue;
        if (def.Type in existingTypes)
            continue;
        cands.push(def);
    }
    if (cands.len() == 0)
        return null;

    local pick = cands[::Math.rand(0, cands.len() - 1)];
    local diff = this.rollPaleContractDifficulty(_tier, pick.MinSkull, pick.MaxSkull);
    local empID = this.ensureFactionEmployerID(_faction, _stewardTitle);
    local contract = ::new(pick.Script);
    contract.setFaction(_faction.getID());
    contract.setHome(_home);
    contract.setOrigin(_home);
    if (empID != 0)
        contract.setEmployerID(empID);
    contract.m.DifficultyMult = diff.Mult;
    contract.m.Flags.set("PaleSkulls", diff.Skulls);
    contract.m.Flags.set("PaleHomeTier", _tier);
    ::World.Contracts.addContract(contract);
    return contract;
};

S.refreshCastleContracts <- function( _castle, _forceInit = false )
{
    if (!this.isActive() || !("Stronghold" in ::getroottable()) || !this.isCastle(_castle) || !_castle.isAlive() || _castle.isUpgrading())
        return;
    local pf = ::Stronghold.getPlayerFaction();
    if (pf == null)
        return;
    local flags = _castle.getFlags();
    local today = ::World.getTime().Days;
    local tier = ("effectiveCastleTier" in this) ? this.effectiveCastleTier(_castle) : ::Math.max(1, ::Math.min(4, _castle.getSize()));
    local desired = tier >= 2 ? 2 : 1;
    local cur = this.openPaleContractsAt(_castle);
    local nextDay = flags.getAsInt("PaleContractNextDay");
    local firstTime = flags.get("PaleContractInit") != true;

    if (!firstTime && !_forceInit && today < nextDay && cur.len() > 0)
        return;
    if (!firstTime && today < nextDay && cur.len() >= desired)
        return;

    flags.set("PaleContractInit", true);
    if (today >= nextDay || nextDay == 0)
        flags.set("PaleContractNextDay", today + ::Math.rand(4, 5));

    local active = ::World.Contracts.getActiveContract();
    local toFill = desired - cur.len();
    for (local i = 0; i < toFill; ++i)
    {
        if (active != null && this.isPaleContract(active) && active.getHome() != null && !active.getHome().isNull() && active.getHome().getID() == _castle.getID() && desired <= 1)
            break;
        this.spawnSinglePaleContract(_castle, pf, this.PaleCastleContractScripts, tier, "·古堡死寂录事");
    }
};

S.refreshConquestTownContracts <- function( _town, _forceInit = false )
{
    if (!this.isActive() || !("Conquest" in ::getroottable()) || _town == null || ::MSU.isNull(_town) || !_town.isAlive())
        return;
    local spec = this.conquestSpec(_town);
    if (!spec.Governed)
        return;
    local realm = ::Conquest.getRealm(true);
    if (realm == null)
        return;
    local flags = _town.getFlags();
    local today = ::World.getTime().Days;
    local gLv = ::Math.max(0, ::Math.min(4, ::Conquest.getGarrisonLevel(_town)));
    local desired = spec.Undead ? (gLv >= 2 ? 2 : ::Math.rand(1, 2)) : 1;
    local cur = this.openPaleContractsAt(_town);
    local nextDay = flags.getAsInt("PaleContractNextDay");
    local firstTime = flags.get("PaleContractInit") != true;

    if (!firstTime && !_forceInit && today < nextDay && cur.len() > 0)
        return;
    if (!firstTime && today < nextDay && cur.len() >= desired)
        return;

    flags.set("PaleContractInit", true);
    if (today >= nextDay || nextDay == 0)
        flags.set("PaleContractNextDay", today + ::Math.rand(4, 5));

    local toFill = desired - cur.len();
    for (local i = 0; i < toFill; ++i)
        this.spawnSinglePaleContract(_town, realm, this.PaleConquestContractScripts, ::Math.max(1, gLv), "·冥府执政录事");
};

S.refreshAllConquestContracts <- function( _forceInit = false )
{
    if (!this.isActive() || !("Conquest" in ::getroottable()))
        return;
    foreach (town in ::Conquest.getOwnedSettlements())
        if (this.conquestSpec(town).Governed)
            this.refreshConquestTownContracts(town, _forceInit);
};

S.getPaleTownContracts <- function( _town, _includeRaw, _rawList )
{
    local active = ("Contracts" in ::World && ::World.Contracts != null) ? ::World.Contracts.getActiveContract() : null;
    local out = [];
    if (_includeRaw && _rawList != null)
    {
        foreach (c in _rawList)
            if (c != null && out.find(c) == null)
                out.push(c);
    }
    if (!("Contracts" in ::World) || ::World.Contracts == null)
        return out;
    local hid = _town.getID();
    foreach (c in ::World.Contracts.getOpenContracts())
    {
        if (c == null || !this.isPaleContract(c))
            continue;
        if (active != null && ::MSU.isEqual(c, active))
            continue;
        local h = c.getHome();
        if (h != null && !h.isNull() && h.getID() == hid && out.find(c) == null)
            out.push(c);
    }
    return out;
};

S.isContractDoubleHarvestActive <- function()
{
    if (!this.isActive() || !("Contracts" in ::World) || ::World.Contracts == null)
        return false;
    local active = ::World.Contracts.getActiveContract();
    return active != null && active.getType() == "contract.pale_patrol_dead_border";
};

// ---------------- Tomb Elite Recruitment Sub-page (for castles without pale_dead_barracks) ----------------
S.castleTombRecruitsPanel <- function( _event, _screen )
{
    local town = this.castleHere();
    if (town == null)
    {
        _screen.Text = "这里没有已完工的古堡。";
        return "fort_barracks";
    }
    local roster = this.recruitRoster(town, false);
    local elites = [];
    if (roster != null)
    {
        foreach (bro in roster.getAll())
            if (bro != null && bro.getFlags().get("PaleTombElite") == true)
                elites.push(bro);
    }
    _screen.Text = "从封存古冢深处抬回的铅封石棺就停在古堡偏殿。棺中沉睡着骨相完好、战意凝练的九星中阶古亡灵，只需注入 3 点防腐尸骸即可当场唤起入列。\n\n"
        + "防腐尸骸　" + this.get("Reserve") + " / " + this.reserveLimit();
    if (elites.len() == 0)
    {
        _screen.Text += "\n\n偏殿里的古冢石棺已尽数启封。";
        return "fort_barracks";
    }
    local price = 3;
    local bonusLv = town.getFlags().get("PaleBarracksUpgraded") == true ? 2 : 0;
    local canRecruit = this.canRecruitUndead(null, price);
    if (!canRecruit)
    {
        local limit = this.permanentUndeadLimit();
        if (this.get("Reserve") < price)
            _screen.Text += "\n\n防腐尸骸不足（每名需 3 点）。";
        else if (limit != null && this.undead().len() >= limit)
            _screen.Text += "\n\n常驻亡灵已达当前誓约上限（" + limit + " 名）。";
        else
            _screen.Text += "\n\n战团名册已满。";
    }
    foreach (idx, bro in elites)
    {
        local candidate = bro;
        _screen.Text += "\n\n" + this.recruitCandidateText(candidate, idx + 1);
        if (!canRecruit)
            continue;
        local unitLabel = ("recruitCandidateUnitLabel" in this) ? this.recruitCandidateUnitLabel(candidate) : this.UndeadKinds[this.undeadKindOf(candidate.getFlags().get("PaleUndeadKind"))].Name;
        this.option(_screen, "启封唤起 " + (idx + 1) + " 号 · 【古冢奇才】" + unitLabel + "（" + price + " 点尸骸）", function()
        {
            local nm = candidate.getName();
            return S.recruitCandidate(town, candidate, price, bonusLv) ? (nm + " 震碎铅封站起身来，向导师俯首入列。") : "无法唤起。";
        });
    }
    return "fort_barracks";
};

if ("addPage" in S)
    S.addPage("x_castle_tomb_recruits", "古冢石棺偏殿", "fort_barracks", @(_event, _screen) S.castleTombRecruitsPanel(_event, _screen), "@castle");

// ---------------- All-Coffin Full Wound Clear + Exact Flat 1000 XP Helper (Contract A2 Bonus Bounty) ----------------
S.grantFlatCoffinXP <- function( _pet, _xp )
{
    if (_pet == null)
        return;
    _pet.m.Wounds = 0;
    local maxXP = ("LevelXP" in ::Const && ::Const.LevelXP.len() > 0) ? ::Const.LevelXP[::Const.LevelXP.len() - 1] : 999999;
    local appliedFlat = false;
    try
    {
        if (_pet.m.Level < ::Const.LevelXP.len())
        {
            _pet.m.XP = ::Math.min(maxXP, _pet.m.XP + _xp);
            _pet.updateLevel();
        }
        appliedFlat = true;
    }
    catch (e)
    {
        appliedFlat = false;
    }
    if (!appliedFlat)
        _pet.addXP(_xp);
    _pet.updateCompanion();
};

S.healAndEmpowerAllCoffins <- function( _xp = 1000 )
{
    local visited = {};
    local count = 0;
    foreach (pet in this.companyCoffins())
    {
        if (pet == null)
            continue;
        local pid = this.petID(pet);
        if (pid in visited)
            continue;
        visited[pid] <- true;
        this.grantFlatCoffinXP(pet, _xp);
        ++count;
    }
    if ("Stronghold" in ::getroottable())
    {
        foreach (castle in this.castles())
        {
            foreach (pet in this.castleTombs(castle))
            {
                if (pet == null)
                    continue;
                local pid = this.petID(pet);
                if (pid in visited)
                    continue;
                visited[pid] <- true;
                this.grantFlatCoffinXP(pet, _xp);
                ++count;
            }
        }
    }
    if (("Conquest" in ::getroottable()) && ("loadGovernor" in this) && ("storeGovernor" in this))
    {
        foreach (town in ::Conquest.getOwnedSettlements())
        {
            if (town != null && !::MSU.isNull(town) && town.getFlags().get("PaleGovernor") == true)
            {
                local gov = this.loadGovernor(town);
                if (gov != null)
                {
                    this.grantFlatCoffinXP(gov, _xp);
                    this.storeGovernor(town, gov);
                    ++count;
                }
            }
        }
    }
    return count;
};

// Track Contract A2 target vessel slaying & soul-binding in combat
S.KillHooks.push(function( _killer, _victim )
{
    if (_victim == null || ::MSU.isNull(_victim))
        return;
    local vFlags = _victim.getFlags();
    if (vFlags.get("PaleVesselLeader") != true)
        return;
    ::World.Flags.set("Pale.ContractVesselSlain", 1);
    local mark = this.Battle != null ? this.Battle.Mark : null;
    if ((mark != null && mark.Target == _victim.getID()) || this.oath() != this.Oath.Champion)
        ::World.Flags.set("Pale.ContractVesselBonus", 1);
});

// Also credit A2 bonus if the player marks ANY bindable vessel during an active A2 contract battle
local markSoulForContract = S.markSoul;
S.markSoul = function( _target )
{
    local ok = markSoulForContract.call(this, _target);
    if (ok && ("Contracts" in ::World) && ::World.Contracts != null)
    {
        local active = ::World.Contracts.getActiveContract();
        if (active != null && active.getType() == "contract.pale_hunt_vessel")
            ::World.Flags.set("Pale.ContractVesselBonus", 1);
    }
    return ok;
};

// Track Contract B4 border patrol enemy kills
S.KillHooks.push(function( _killer, _victim )
{
    if (!this.isActive() || _victim == null || ::MSU.isNull(_victim) || !("Contracts" in ::World) || ::World.Contracts == null)
        return;
    local active = ::World.Contracts.getActiveContract();
    if (active == null || active.getType() != "contract.pale_patrol_dead_border")
        return;
    local chief = this.chief();
    if (chief != null && !_victim.isAlliedWith(chief))
        active.m.Flags.set("Heads", active.m.Flags.getAsInt("Heads") + 1);
});

// ---------------- Spawn Helpers for A1-A4 and B1-B4 ----------------
S.findHostileHumanFactionNear <- function( _home, _preferSouthern = null )
{
    local wantSouth = _preferSouthern != null ? _preferSouthern
        : (::isKindOf(_home, "city_state") || (_home.getFlags().get("IsSouthern") == true));
    local best = null;
    local bestScore = 99999;
    foreach (f in ::World.FactionManager.getFactions())
    {
        if (f == null)
            continue;
        local ft = f.getType();
        if (ft != ::Const.FactionType.NobleHouse && ft != ::Const.FactionType.OrientalCityState)
            continue;
        local isSouth = ft == ::Const.FactionType.OrientalCityState;
        foreach (s in f.getSettlements())
        {
            if (s == null || !s.isAlive())
                continue;
            local d = _home.getTile().getDistanceTo(s.getTile());
            local score = d + (isSouth != wantSouth ? 40 : 0);
            if (score < bestScore)
            {
                bestScore = score;
                best = f;
            }
        }
    }
    if (best == null)
        best = ::World.FactionManager.getFactionOfType(::Const.FactionType.Bandits);
    return best;
};

S.findSpawnTileAround <- function( _contract, _centerTile, _minDist, _maxDist, _allowRoad = false )
{
    local disallowed = [
        ::Const.World.TerrainType.Ocean,
        ::Const.World.TerrainType.Shore,
        ::Const.World.TerrainType.Mountains,
        ::Const.World.TerrainType.Impassable
    ];
    local tile = _contract.getTileToSpawnLocation(_centerTile, _minDist, _maxDist, disallowed, false);
    if (tile == null)
        tile = _contract.getTileToSpawnLocation(_centerTile, ::Math.max(4, _minDist - 2), _maxDist + 6, disallowed, false);
    return tile;
};

// A1: Spawn biome-matched sealed ancient tomb
S.spawnContractAncientTomb <- function( _contract, _home, _skulls )
{
    local tile = this.findSpawnTileAround(_contract, _home.getTile(), 6, 13);
    if (tile == null)
        return null;
    local biome = ("castleBiome" in this && this.isCastle(_home)) ? this.castleBiome(_home) : "temperate";
    local locScript = "scripts/entity/world/locations/undead_crypt_location";
    if (biome == "desert")
        locScript = "scripts/entity/world/locations/undead_buried_castle_location";
    else if (biome == "snow" && ("RF_Draugr" in ::Const.FactionType))
    {
        try
        {
            local probe = ::new("scripts/entity/world/locations/rf_draugr_barrows_location");
            if (probe != null)
                locScript = "scripts/entity/world/locations/rf_draugr_barrows_location";
        }
        catch (e) {}
    }

    local camp = ::World.spawnLocation(locScript, tile.Coords);
    if (camp == null)
        return null;
    local undeadFaction = ::World.FactionManager.getFactionOfType(::Const.FactionType.Undead);
    if (biome == "snow" && ("RF_Draugr" in ::Const.FactionType))
    {
        local df = ::World.FactionManager.getFactionOfType(::Const.FactionType.RF_Draugr);
        if (df != null)
            undeadFaction = df;
    }
    if (undeadFaction != null)
        camp.setFaction(undeadFaction.getID());
    camp.onSpawned();
    camp.clearTroops();
    local res = (155 + _skulls * 65) * _contract.getDifficultyMult() * _contract.getScaledDifficultyMult();
    camp.m.Resources = ::Math.round(res);

    local T = ::Const.World.Spawn.Troops;
    local C = ::Const.World.Common;
    local tombNames = biome == "desert"
        ? ["黄沙封存王陵", "黑曜古王朝秘冢", "沉沙圣甲墓室"]
        : (biome == "snow" ? ["霜封古战魂石冢", "凛冬先王秘陵", "冻土埋骨古窟"] : ["铅封古军团秘冢", "旧帝国埋骨地宫", "寂灭将星古墓"]);
    camp.m.Name = ::World.EntityManager.getUniqueLocationName(tombNames);

    if (biome == "snow" && ("RF_Draugr" in ::Const.FactionType) && ("RF_DraugrThrall" in T))
    {
        local dList = ("RF_DraugrBarrows" in ::Const.World.Spawn) ? ::Const.World.Spawn.RF_DraugrBarrows : ::Const.World.Spawn.UndeadArmy;
        _contract.addUnitsToEntity(camp, dList, res);
    }
    else
    {
        _contract.addUnitsToEntity(camp, ::Const.World.Spawn.UndeadArmy, res * (biome == "desert" ? 0.72 : 1.0));
        if (biome == "desert")
        {
            if ("PaleMummyGuard" in T)
            {
                local mCount = _skulls >= 2 ? 2 : 1;
                for (local i = 0; i < mCount; ++i)
                    C.addTroop(camp, { Type = T.PaleMummyGuard }, false, 0);
            }
            if (_skulls >= 3 && ("PalePharaohMummy" in T))
                C.addTroop(camp, { Type = T.PalePharaohMummy }, false, 60);
        }
        else if (_skulls >= 3 && ("SkeletonPriest" in T))
        {
            C.addTroop(camp, { Type = T.SkeletonPriest }, false, 0);
        }
    }
    camp.updateStrength();
    camp.setDiscovered(true);
    ::World.uncoverFogOfWar(camp.getTile().Pos, 500.0);
    return camp;
};

// A2: Spawn roaming party led by a soul-bindable elite vessel
S.spawnContractVesselParty <- function( _contract, _home, _skulls )
{
    local tile = this.findSpawnTileAround(_contract, _home.getTile(), 5, 11);
    if (tile == null)
        return null;
    local faction = this.findHostileHumanFactionNear(_home);
    local isSouth = faction != null && faction.getType() == ::Const.FactionType.OrientalCityState;
    local spawnFact = ("Stronghold" in ::getroottable() && ::Stronghold.getHostileFaction() != null)
        ? ::Stronghold.getHostileFaction() : faction;
    if ("Stronghold" in ::getroottable() && spawnFact == ::Stronghold.getHostileFaction() && faction != null)
        try { spawnFact.copyLooks(faction); } catch (e) {}

    local res = (150 + _skulls * 60) * _contract.getDifficultyMult() * _contract.getScaledDifficultyMult();
    local list = isSouth ? ::Const.World.Spawn.Southern : ::Const.World.Spawn.Noble;
    local pName = isSouth ? "镀金宿体卫队" : "精锐宿体巡游队";
    local party = spawnFact.spawnEntity(tile, pName, false, list, res);
    if (party == null)
        return null;

    local T = ::Const.World.Spawn.Troops;
    local leaderKeys = isSouth ? ["Gladiator", "Officer", "Assassin"] : ["Knight", "HedgeKnight", "Swordmaster", "Oathbringer"];
    local chosenDef = null;
    foreach (k in leaderKeys)
    {
        if (k in T)
        {
            chosenDef = T[k];
            if (::Math.rand(1, 100) <= 55)
                break;
        }
    }
    if (chosenDef != null)
    {
        local leaderEntry = ::Const.World.Common.addTroop(party, { Type = chosenDef }, false, _skulls >= 3 ? 100 : 35);
        if (leaderEntry != null)
        {
            if (_skulls >= 3 && ("forceEnemyTroopChampion" in this))
                this.forceEnemyTroopChampion(leaderEntry, chosenDef, isSouth, faction != null ? faction.getName() : "");
            local prevCb = ("Callback" in leaderEntry) ? leaderEntry.Callback : null;
            leaderEntry.Callback <- function( _e, _d )
            {
                if (prevCb != null)
                    prevCb(_e, _d);
                _e.getFlags().set("PaleVesselLeader", true);
            };
        }
    }
    party.updateStrength();
    party.setDescription("这支精锐队伍的统领血气与战意极其凝练，正是缚魂锁链梦寐以求的上佳宿体。");
    party.setAttackableByAI(false);
    party.setVisibleInFogOfWar(true);
    party.setDiscovered(true);
    local c = party.getController();
    c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
    local roam = ::new("scripts/ai/world/orders/roam_order");
    roam.setPivot(_home);
    roam.setMinRange(4);
    roam.setMaxRange(9);
    roam.setAllTerrainAvailable();
    roam.setTerrain(::Const.World.TerrainType.Ocean, false);
    roam.setTerrain(::Const.World.TerrainType.Shore, false);
    roam.setTerrain(::Const.World.TerrainType.Mountains, false);
    c.addOrder(roam);
    return party;
};

// A3: Pick destination & spawn undead salt caravan + ambushers
S.findSaltCaravanDestination <- function( _home )
{
    local bestOwned = null;
    local bestOwnedDist = 99999;
    local fallback = null;
    local fallbackDist = 99999;
    foreach (s in ::World.EntityManager.getSettlements())
    {
        if (s == null || !s.isAlive() || s.getID() == _home.getID() || _home.isIsolatedFromLocation(s))
            continue;
        local d = _home.getTile().getDistanceTo(s.getTile());
        if (d < 7 || d > 28)
            continue;
        local owned = this.isCastle(s) || ("Conquest" in ::getroottable() && this.conquestSpec(s).Governed);
        if (owned && d < bestOwnedDist)
        {
            bestOwnedDist = d;
            bestOwned = s;
        }
        else if (d >= 8 && d <= 22 && d < fallbackDist)
        {
            fallbackDist = d;
            fallback = s;
        }
    }
    if (bestOwned != null)
        return bestOwned;
    if (fallback != null)
        return fallback;
    foreach (s in ::World.EntityManager.getSettlements())
    {
        if (s != null && s.isAlive() && s.getID() != _home.getID() && !_home.isIsolatedFromLocation(s))
            return s;
    }
    return null;
};

S.spawnSaltCaravanAndAmbush <- function( _contract, _home, _dest, _skulls )
{
    local pf = ("Stronghold" in ::getroottable()) ? ::Stronghold.getPlayerFaction() : null;
    if (pf == null || _dest == null)
        return null;
    local caravan = pf.spawnEntity(_home.getTile(), _home.getName() + "冥途盐车", false, ::Const.World.Spawn.Caravan, 120);
    if (caravan == null)
        return null;
    if ("populateCastleUndeadParty" in this && this.isCastle(_home))
        this.populateCastleUndeadParty(caravan, _home, 140, "caravan");
    caravan.setName(_home.getName() + "冥途盐车");
    caravan.setDescription("满载粗盐与防腐尸骸的亡灵辎重车队，正沿荒道押往交接点。");
    caravan.setFootprintType(::Const.World.FootprintsType.Undead);
    try { caravan.getSprite("body").setBrush("cart_02"); } catch (e) {}
    caravan.setMovementSpeed(54.0);
    caravan.setVisibleInFogOfWar(true);
    caravan.setImportant(true);
    caravan.setDiscovered(true);

    local cc = caravan.getController();
    cc.clearOrders();
    cc.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
    cc.getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false);
    local move = ::new("scripts/ai/world/orders/move_order");
    move.setDestination(_dest.getTile());
    move.setRoadsOnly(false);
    cc.addOrder(move);

    // Spawn Inquisition / Noble ambushers along the route toward _dest
    local midTile = this.findSpawnTileAround(_contract, _dest.getTile(), 3, 7);
    if (midTile == null)
        midTile = this.findSpawnTileAround(_contract, _home.getTile(), 5, 9);
    local ambusher = null;
    if (midTile != null)
    {
        local hFact = this.findHostileHumanFactionNear(_home);
        local spawnFact = ::Stronghold.getHostileFaction() != null ? ::Stronghold.getHostileFaction() : hFact;
        if (spawnFact == ::Stronghold.getHostileFaction() && hFact != null)
            try { spawnFact.copyLooks(hFact); } catch (e) {}
        local res = (135 + _skulls * 55) * _contract.getDifficultyMult() * _contract.getScaledDifficultyMult();
        local isSouth = hFact != null && hFact.getType() == ::Const.FactionType.OrientalCityState;
        ambusher = spawnFact.spawnEntity(midTile, isSouth ? "截道烈日追猎队" : "猎巫劫车伏兵", false,
            isSouth ? ::Const.World.Spawn.Southern : ::Const.World.Spawn.Noble, res);
        if (ambusher != null)
        {
            if ("holyTroop" in this)
            {
                local wh = this.holyTroop("scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran");
                wh.Party <- ::WeakTableRef(ambusher);
                wh.Faction <- ambusher.getFaction();
                ambusher.getTroops().push(wh);
                if (_skulls >= 2)
                {
                    local ob = this.holyTroop("scripts/entity/tactical/humans/oathbringer", "Knight");
                    ob.Party <- ::WeakTableRef(ambusher);
                    ob.Faction <- ambusher.getFaction();
                    ambusher.getTroops().push(ob);
                }
                ambusher.updateStrength();
            }
            ambusher.setAttackableByAI(true);
            ambusher.setVisibleInFogOfWar(true);
            ambusher.setDiscovered(true);
            local ac = ambusher.getController();
            ac.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
            local intercept = ::new("scripts/ai/world/orders/intercept_order");
            intercept.setTarget(caravan);
            ac.addOrder(intercept);
        }
    }
    return { Caravan = caravan, Ambusher = ambusher };
};

// A4: Spawn Inquisition / Crusader forward siege camp near Pale Castle
S.spawnContractInquisitionCamp <- function( _contract, _home, _skulls )
{
    local tile = this.findSpawnTileAround(_contract, _home.getTile(), 6, 12);
    if (tile == null)
        return null;
    local camp = ::World.spawnLocation("scripts/entity/world/locations/pale_inquisition_forward_camp_location", tile.Coords);
    if (camp == null)
        return null;

    local crusaderFact = ("getCrusaderFaction" in this) ? this.getCrusaderFaction() : null;
    local hFact = crusaderFact != null ? crusaderFact : this.findHostileHumanFactionNear(_home, false);
    local enemyFact = ("Stronghold" in ::getroottable() && ::Stronghold.getHostileFaction() != null)
        ? ::Stronghold.getHostileFaction() : hFact;
    if (enemyFact != null)
    {
        camp.setFaction(enemyFact.getID());
        if (hFact != null)
            camp.setBanner(hFact.getBannerSmall());
    }
    camp.onSpawned();
    camp.clearTroops();
    local res = (175 + _skulls * 70) * _contract.getDifficultyMult() * _contract.getScaledDifficultyMult();
    camp.m.Resources = ::Math.round(res);

    local spawnList = ("PaleCrusaderOutpostSmall" in ::Const.World.Spawn)
        ? ::Const.World.Spawn.PaleCrusaderOutpostSmall : ::Const.World.Spawn.Noble;
    _contract.addUnitsToEntity(camp, spawnList, res * 0.80);

    if ("holyTroop" in this)
    {
        local specs = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"]
        ];
        if (_skulls >= 3)
            specs.push(["scripts/entity/tactical/humans/oathbringer", "Knight"]);
        foreach (sp in specs)
        {
            local tr = this.holyTroop(sp[0], sp[1]);
            tr.Faction <- camp.getFaction();
            camp.getTroops().push(tr);
        }
    }
    if ("promoteWitchHunterChampsInTroops" in this && _skulls >= 3)
        this.promoteWitchHunterChampsInTroops(camp);
    camp.updateStrength();
    camp.setDiscovered(true);
    ::World.uncoverFogOfWar(camp.getTile().Pos, 500.0);
    return camp;
};

// B1 / B2 / B4: Spawn hostile Noble/Southern detachment near Undead City / Ruled Town
S.spawnConquestEnemyParty <- function( _contract, _home, _skulls, _role )
{
    local tile = this.findSpawnTileAround(_contract, _home.getTile(), 5, 11);
    if (tile == null)
        return null;
    local avenger = ("Conquest" in ::getroottable()) ? ::Conquest.findAvenger(_home) : null;
    if (avenger == null)
        avenger = this.findHostileHumanFactionNear(_home);
    if (avenger == null)
        return null;
    local isSouth = avenger.getType() == ::Const.FactionType.OrientalCityState || ::isKindOf(_home, "city_state");
    local spawnList = isSouth ? ::Const.World.Spawn.Southern : ::Const.World.Spawn.Noble;
    local baseRes = _role == "vanguard" ? (160 + _skulls * 65)
        : (_role == "treasury" ? (130 + _skulls * 55) : (135 + _skulls * 55));
    local res = baseRes * _contract.getDifficultyMult() * _contract.getScaledDifficultyMult();

    local pName = _role == "vanguard" ? (isSouth ? "收复失地先锋军" : "复仇讨伐先遣军")
        : (_role == "treasury" ? (this.conquestSpec(_home).Tax ? "抗税武装庄园队" : "流亡贵族金库车队")
        : (isSouth ? "边疆游弋哨骑" : "死域边疆侦缉队"));
    local party = avenger.spawnEntity(tile, pName, false, spawnList, res);
    if (party == null)
        return null;

    if (_role == "treasury" && this.conquestSpec(_home).Undead)
    {
        try { party.getSprite("body").setBrush(isSouth ? "cart_03" : "cart_01"); } catch (e) {}
        party.setMovementSpeed(62.0);
    }
    party.setAttackableByAI(false);
    party.setVisibleInFogOfWar(true);
    party.setDiscovered(true);

    local c = party.getController();
    c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
    if (_role == "treasury" && _contract.m.Destination != null && !_contract.m.Destination.isNull())
    {
        c.getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false);
        local move = ::new("scripts/ai/world/orders/move_order");
        move.setDestination(_contract.m.Destination.getTile());
        c.addOrder(move);
    }
    else
    {
        local roam = ::new("scripts/ai/world/orders/roam_order");
        roam.setPivot(_home);
        roam.setMinRange(4);
        roam.setMaxRange(9);
        roam.setAllTerrainAvailable();
        roam.setTerrain(::Const.World.TerrainType.Ocean, false);
        roam.setTerrain(::Const.World.TerrainType.Shore, false);
        roam.setTerrain(::Const.World.TerrainType.Mountains, false);
        c.addOrder(roam);
    }
    return party;
};

// B3: Spawn Nachzehrer pack or rogue Necromancer / Graverobber corpse-thieves near city
S.spawnCorpseThievesParty <- function( _contract, _home, _skulls )
{
    local tile = this.findSpawnTileAround(_contract, _home.getTile(), 4, 9);
    if (tile == null)
        return null;
    local useGhouls = ::Math.rand(1, 100) <= 55;
    local fType = useGhouls ? ::Const.FactionType.Beasts : ::Const.FactionType.Zombies;
    local faction = ::World.FactionManager.getFactionOfType(fType);
    if (faction == null)
        faction = ::World.FactionManager.getFactionOfType(::Const.FactionType.Bandits);
    local res = (130 + _skulls * 55) * _contract.getDifficultyMult() * _contract.getScaledDifficultyMult();
    local list = useGhouls ? ::Const.World.Spawn.Ghouls : ::Const.World.Spawn.Necromancer;
    local pName = useGhouls ? "刨坟食尸鬼群" : "流窜盗尸死灵党";
    local party = faction.spawnEntity(tile, pName, false, list, res);
    if (party == null)
        return null;
    party.setDescription(useGhouls ? "一群循着防腐盐卤与尸臭潜至城郊偷啃墓园遗骸的饥饿食尸鬼。" : "一伙妄图盗掘城郊墓园储备尸源的野生死灵学徒与掘墓匪帮。");
    party.setAttackableByAI(false);
    party.setVisibleInFogOfWar(true);
    party.setDiscovered(true);
    local c = party.getController();
    c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
    local roam = ::new("scripts/ai/world/orders/roam_order");
    roam.setPivot(_home);
    roam.setMinRange(3);
    roam.setMaxRange(7);
    roam.setAllTerrainAvailable();
    roam.setTerrain(::Const.World.TerrainType.Ocean, false);
    roam.setTerrain(::Const.World.TerrainType.Shore, false);
    roam.setTerrain(::Const.World.TerrainType.Mountains, false);
    c.addOrder(roam);
    return party;
};

// ---------------- Hooks: Stronghold & Conquest Factions, Bases, Raid Immunity, and 3 Lv.3 Unlock Contracts ----------------
if ("Stronghold" in ::getroottable())
{
    S.Mod.hook("scripts/factions/stronghold_player_faction", function(q)
    {
        q.onUpdateRoster = @(__original) function()
        {
            __original();
            if (!S.isActive())
                return;
            local roster = this.getRoster();
            if (roster != null)
            {
                foreach (c in roster.getAll())
                    S.styleUndeadSteward(c, "·古堡死寂录事");
            }
        };

        q.updateQuests = @(__original) function()
        {
            __original();
            if (!S.isActive())
                return;
            foreach (castle in this.getMainBases())
                if (S.isCastle(castle) && castle.isAlive() && !castle.isUpgrading())
                    S.refreshCastleContracts(castle, false);
        };
    });

    S.Mod.hook("scripts/entity/world/settlements/stronghold_player_base", function(q)
    {
        q.onEnter = @(__original) function()
        {
            local ok = __original();
            if (S.isActive() && S.isCastle(this) && !this.isUpgrading())
                S.refreshCastleContracts(this, false);
            return ok;
        };

        q.getContracts = @(__original) function()
        {
            local list = __original();
            if (!S.isActive() || !S.isCastle(this))
                return list;
            local myID = this.getID();
            return list.filter(function( _, _c )
            {
                if (_c == null)
                    return false;
                local h = _c.getHome();
                return h == null || h.isNull() || h.getID() == myID;
            });
        };
    });

    // Contract A4 reward: 15-day immunity to stronghold_send_attacker_action raids
    S.Mod.hook("scripts/factions/actions/stronghold_send_attacker_action", function(q)
    {
        q.onUpdate = @(__original) function( _faction )
        {
            if (S.isActive())
            {
                local today = ::World.getTime().Days;
                foreach (castle in S.castles())
                {
                    local until = castle.getFlags().getAsInt("PaleRaidImmuneUntil");
                    if (until > today)
                        ::Stronghold.setCooldown(castle, "AttackedCooldown", ::Math.max(1, until - today));
                }
            }
            __original(_faction);
            if (S.isActive() && this.m.TargetBase != null && !this.m.TargetBase.isNull())
            {
                local tb = this.m.TargetBase.get();
                if (S.isCastle(tb) && ::World.getTime().Days < tb.getFlags().getAsInt("PaleRaidImmuneUntil"))
                {
                    this.m.Score = 0;
                    this.m.TargetBase = null;
                    this.m.EnemyBase = null;
                }
            }
        };
    });

    // 0. Re-skin Stronghold's 3 Lv.3 unlock contracts to undead Pale Castle flavor when S.isActive()
    S.Mod.hook("scripts/contracts/contracts/stronghold_free_mercenaries_contract", function(q)
    {
        q.create = @(__original) function()
        {
            if (S.isActive())
                this.m.Title = "收编覆灭军团";
            __original();
            if (!S.isActive())
                return;
            this.m.Name = "收编覆灭军团";
            foreach (sc in this.m.Screens)
            {
                sc.Title = "收编覆灭军团";
                if (sc.ID == "Task")
                    sc.Text = "古堡骨鸦带回密报：一队北方领主的武装车队正押运着一批从古战场掘出、尚未焚毁的甲士遗骸与战魂封瓮前往圣堂销毁。\n死寂录事低声禀报：若能半途截杀押运队、夺回这批战魂封瓮，古堡便可常备一支听候导师调遣的【冥卫团】。切勿放跑太多活口走漏风声。";
                else if (sc.ID == "Overview_Building")
                    sc.Text = "在贵族押运车队抵达终点圣堂前截杀他们，夺回古战场甲士遗骸，莫让超过 3 名押运兵逃脱！";
                else if (sc.ID == "TalkingToTheSurvivors")
                    sc.Text = "[img]gfx/ui/events/pale/fort_barracks.jpg[/img]押运车队已被尽数歼灭。撬开钉满驱魔铜钉的木箱后，一具具披着旧日重甲的枯骨在导师杖下缓缓起身，沉默地排成整齐的冥卫队列，静候归入古堡听调。";
                else if (sc.ID == "Success1")
                    sc.Text = "[img]gfx/ui/events/pale/fort_barracks.jpg[/img]这支重获魂火的覆灭军团已编入古堡外围卫戍。今后可在古堡征调【冥卫团】随军出征，与其他付费分队共用雇佣冷却。";
            }
        };
    });

    S.Mod.hook("scripts/contracts/contracts/stronghold_free_trainer_contract", function(q)
    {
        q.create = @(__original) function()
        {
            if (S.isActive())
                this.m.Title = "唤醒霜冢武魂";
            __original();
            if (!S.isActive())
                return;
            this.m.Name = "唤醒霜冢武魂";
            foreach (sc in this.m.Screens)
            {
                sc.Title = "唤醒霜冢武魂";
                if (sc.ID == "Task")
                    sc.Text = "从极北冻土抓获的俘虏供出一处被冰雪掩埋的古战魂试炼冢——昔日北境诸王的武技宗师便葬在那里，残存的不灭战意仍在风雪中锤炼闯入者的剑锋。若能派精锐击败守冢武魂、将其战魂拘回古堡校场，便能开启高阶【骸骨演武】！";
                else if (sc.ID == "Overview_Building")
                    sc.Text = "前往冰封北境寻获霜冢试炼地，折服守冢古武魂。";
                else if (sc.ID == "Success1")
                    sc.Text = "[img]gfx/ui/events/pale/fort_barracks.jpg[/img]霜冢宗师的苍白战魂已被锚定在古堡骸骨校场的石碑之中。今后你的部属可在古堡接受更高阶的实战锤炼！";
            }
        };
    });

    S.Mod.hook("scripts/contracts/contracts/stronghold_find_waterskin_recipe_contract", function(q)
    {
        q.create = @(__original) function()
        {
            if (S.isActive())
                this.m.Title = "夺取古墓秘药";
            __original();
            if (!S.isActive())
                return;
            this.m.Name = "夺取古墓秘药";
            foreach (sc in this.m.Screens)
            {
                sc.Title = "夺取古墓秘药";
                if (sc.ID == "Task")
                    sc.Text = "古堡防腐师在整理古籍残卷时发现了一处秘窟线索：某座远古祭司石窟中封存着一份不朽生机秘药的原初羊皮古卷。将其夺回古堡，地窖便可自行调配恢复青春与伤势的禁忌秘药。";
                else if (sc.ID == "Overview_Building")
                    sc.Text = "前往荒野深处的远古秘窟，夺回不朽秘药古卷。";
                else if (sc.ID == "Success1")
                    sc.Text = "[img]gfx/ui/events/pale/reserve_salt.jpg[/img]防腐师与随军学者破译了染血的古卷铭文。古堡地窖已掌握禁忌秘药的熬制仪轨！";
            }
        };
    });
}

if ("Conquest" in ::getroottable())
{
    S.Mod.hook("scripts/factions/conquest_realm_faction", function(q)
    {
        q.onUpdateRoster = @(__original) function()
        {
            __original();
            if (!S.isActive())
                return;
            local roster = this.getRoster();
            if (roster != null && roster.getSize() < 1)
            {
                local c = roster.create("scripts/entity/tactical/humans/noble");
                c.setFaction(this.getID());
                c.setAppearance();
                S.styleUndeadSteward(c, "·冥府执政录事");
            }
            else if (roster != null)
            {
                foreach (c in roster.getAll())
                    S.styleUndeadSteward(c, "·冥府执政录事");
            }
        };
    });

    S.Mod.hookTree("scripts/entity/world/settlement", function(q)
    {
        q.onEnter = @(__original) function()
        {
            local ok = __original();
            if (S.isActive() && S.conquestSpec(this).Governed)
                S.refreshConquestTownContracts(this, false);
            return ok;
        };
    });
}
