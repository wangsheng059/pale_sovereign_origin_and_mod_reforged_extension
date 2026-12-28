// Pale Crusaders world lifecycle: Northern Noble bidirectional alliance, hot-injection, near-town camp placement, HQ spawn, and 3-stage progression.
local S = ::PaleSovereign;
S.spawnEdictCompany <- function( fac, tile, name, template, budget, elite, kind )
{
    local setup=function(p)
    {
        if (kind=="hunt") S.ensureInquisitionSquadElites(p);
        else S.enforceCrusaderPatrolAuxRatio(p,budget);
    };
    if ("FH" in S && S.FH.Ready && S.FH.on("CrusaderLink") && S.crusaderStage()<2 && S.FH.D.Stages[2])
        return S.FH.spawnFromTemplate(S.FH.getHub("holy"),kind=="edict"?"purge":kind,fac,tile,name,template,budget,elite,setup);
    local p=fac.spawnEntity(tile,name,false,template,budget,elite);
    if (p!=null) setup(p);
    return p;
};

local mod = S.Mod;

S.crusaderStage <- function()
{
    return this.get("CrusaderStage");
};

S.getCrusaderFaction <- function()
{
    if (!("FactionManager" in ::World) || ::World.FactionManager == null)
        return null;
    if (!("PaleCrusaders" in ::Const.FactionType))
        return null;
    return ::World.FactionManager.getFactionOfType(::Const.FactionType.PaleCrusaders);
};

S.isNorthernHumanTown <- function( _town )
{
    if (_town == null || ::MSU.isNull(_town) || !_town.isAlive())
        return false;
    if (::isKindOf(_town, "city_state"))
        return false;
    try
    {
        local tid = _town.getTypeID();
        if (tid != null && tid.find("stronghold") != null)
            return false;
    }
    catch (e) {}
    if ("isCastle" in this && this.isCastle(_town))
        return false;
    if (this.conquestSpec(_town).Governed)
        return false;
    local owner = ::World.FactionManager.getFaction(_town.getFaction());
    if (owner == null)
        return false;
    local ft = owner.getType();
    return ft == ::Const.FactionType.Settlement || ft == ::Const.FactionType.NobleHouse;
};

local function addAllySafe( _facA, _idB )
{
    if (_facA == null || _idB == null)
        return;
    try { _facA.addAlly(_idB); }
    catch (e)
    {
        try
        {
            if (_facA.m.Allies.find(_idB) == null)
                _facA.m.Allies.push(_idB);
        }
        catch (e2) {}
    }
}

local function removeAllySafe( _facA, _idB )
{
    if (_facA == null || _idB == null)
        return;
    try
    {
        local idx = _facA.m.Allies.find(_idB);
        while (idx != null)
        {
            _facA.m.Allies.remove(idx);
            idx = _facA.m.Allies.find(_idB);
        }
    }
    catch (e) {}
}

// Bidirectional alliance with all Northern NobleHouse & non-player Northern Settlement factions; permanent hostility to all others.
S.syncCrusaderAlliances <- function( _crusaders = null )
{
    if (!("FactionManager" in ::World) || ::World.FactionManager == null)
        return;
    local crusaders = _crusaders != null ? _crusaders : this.getCrusaderFaction();
    if (crusaders == null)
        return;

    local myID = crusaders.getID();
    addAllySafe(crusaders, 0);
    addAllySafe(crusaders, myID);

    // Collect settlement faction IDs that belong to player strongholds or conquered undead towns.
    local playerOwnedFactionIDs = {};
    try
    {
        foreach (s in ::World.EntityManager.getSettlements())
        {
            if (s == null || !s.isAlive())
                continue;
            local isPlayerTown = ("isCastle" in this && this.isCastle(s)) || this.conquestSpec(s).Governed;
            if (!isPlayerTown)
            {
                try { if (s.getTypeID().find("stronghold") != null) isPlayerTown = true; } catch (e0) {}
            }
            if (isPlayerTown)
                playerOwnedFactionIDs[s.getFaction()] <- true;
        }
    }
    catch (e) {}

    foreach (f in ::World.FactionManager.getFactions())
    {
        if (f == null || f.getID() == myID)
            continue;
        local fid = f.getID();
        local ftype = f.getType();
        local shouldAlly = false;

        if (ftype == ::Const.FactionType.NobleHouse)
        {
            shouldAlly = !(fid in playerOwnedFactionIDs);
        }
        else if (ftype == ::Const.FactionType.Settlement)
        {
            // Exclude Southern settlements, Strongholds, and Pale conquered towns.
            shouldAlly = !(fid in playerOwnedFactionIDs) && !f.isAlliedWithPlayer();
            // Double-check at least one northern town belongs to this settlement faction (or no city_state belongs to it).
            try
            {
                foreach (st in f.getSettlements())
                {
                    if (st != null && ::isKindOf(st, "city_state"))
                    {
                        shouldAlly = false;
                        break;
                    }
                }
                // Wait: Northern towns can be temporarily allied with player in standard origins; check faction type & non-Stronghold instead!
                if (!(fid in playerOwnedFactionIDs))
                {
                    local hasCityState = false;
                    foreach (st2 in f.getSettlements())
                    {
                        if (st2 != null && (::isKindOf(st2, "city_state") || ("isCastle" in this && this.isCastle(st2)) || this.conquestSpec(st2).Governed))
                        {
                            hasCityState = true;
                            break;
                        }
                    }
                    shouldAlly = !hasCityState;
                }
            }
            catch (e2) {}
        }

        if ("FH" in S && "crusaderAlly" in S.FH) shouldAlly = S.FH.crusaderAlly(f,shouldAlly);
        if (shouldAlly)
        {
            addAllySafe(crusaders, fid);
            addAllySafe(f, myID);
        }
        else
        {
            removeAllySafe(crusaders, fid);
            removeAllySafe(f, myID);
        }
    }
};

// ---------------- Stage Caps & Cooldowns (with Day 120+ scaling & post-HQ cap drop without deleting existing entities) ----------------
S.crusaderWorldDays <- function()
{
    try
    {
        if (("World" in ::getroottable()) && ::World != null && ("getTime" in ::World) && ::World.getTime() != null)
            return ::World.getTime().Days;
    }
    catch (e) {}
    return 0;
};

S.crusaderCampCaps <- function()
{
    local stage = this.crusaderStage();
    local days = this.crusaderWorldDays();
    if (stage == 0)
    {
        if (days >= 180)
            return { MaxTotal = 12, MaxSmall = 7, MaxLarge = 6 };
        if (days >= 120)
            return { MaxTotal = 10, MaxSmall = 6, MaxLarge = 5 };
        return { MaxTotal = 8, MaxSmall = 5, MaxLarge = 4 };
    }
    if (stage == 1)
    {
        if (days >= 180)
            return { MaxTotal = 21, MaxSmall = 13, MaxLarge = 10 };
        if (days >= 120)
            return { MaxTotal = 18, MaxSmall = 11, MaxLarge = 9 };
        return { MaxTotal = 15, MaxSmall = 10, MaxLarge = 7 };
    }
    // Stage 2 (after conquering 净世圣廷): cap drops below Stage 1 (existing camps on map are preserved, never deleted).
    if (days >= 180)
        return { MaxTotal = 10, MaxSmall = 6, MaxLarge = 5 };
    if (days >= 120)
        return { MaxTotal = 9, MaxSmall = 6, MaxLarge = 4 };
    return { MaxTotal = 8, MaxSmall = 5, MaxLarge = 4 };
};

S.crusaderPartyCaps <- function()
{
    local stage = this.crusaderStage();
    local days = this.crusaderWorldDays();
    if (stage == 0)
    {
        if (days >= 180)
            return { MaxUnits = 9, MaxHunters = 0 };
        if (days >= 120)
            return { MaxUnits = 8, MaxHunters = 0 };
        return { MaxUnits = 6, MaxHunters = 0 };
    }
    if (stage == 1)
    {
        if (days >= 180)
            return { MaxUnits = 15, MaxHunters = 2 };
        if (days >= 120)
            return { MaxUnits = 13, MaxHunters = 2 };
        return { MaxUnits = 10, MaxHunters = 1 };
    }
    // Stage 2 (after conquering 净世圣廷): patrol cap drops below Stage 1 (existing roaming patrols are preserved, never deleted).
    if (days >= 180)
        return { MaxUnits = 10, MaxHunters = 1 };
    if (days >= 120)
        return { MaxUnits = 9, MaxHunters = 1 };
    return { MaxUnits = 8, MaxHunters = 1 };
};

S.crusaderCampBuildCooldownDays <- function()
{
    local stage = this.crusaderStage();
    local days = this.crusaderWorldDays();
    if (stage == 1)
    {
        if (days >= 180)
            return 3.5;
        if (days >= 120)
            return 4.5;
        return 6.0;
    }
    if (stage == 0)
    {
        if (days >= 180)
            return 5.5;
        if (days >= 120)
            return 6.5;
        return 8.5;
    }
    return 8.5;
};

S.crusaderPatrolSpawnCooldownDays <- function()
{
    local stage = this.crusaderStage();
    local days = this.crusaderWorldDays();
    if (stage == 0)
    {
        if (days >= 180)
            return 0.75;
        if (days >= 120)
            return 0.85;
        return 1.1;
    }
    if (stage == 1)
    {
        if (days >= 180)
            return 0.50;
        if (days >= 120)
            return 0.55;
        return 0.70;
    }
    return 0.85;
};

S.countCrusaderCamps <- function( _faction = null )
{
    local fac = _faction != null ? _faction : this.getCrusaderFaction();
    local small = 0;
    local large = 0;
    local hq = 0;
    if (fac != null)
    {
        foreach (loc in fac.getSettlements())
        {
            if (loc == null || ::MSU.isNull(loc) || !loc.isAlive())
                continue;
            local tid = loc.getTypeID();
            if (tid == "location.pale_crusader_outpost")
                ++small;
            else if (tid == "location.pale_crusader_bastion")
                ++large;
            else if (tid == "location.pale_crusader_hq")
                ++hq;
        }
    }
    return { Small = small, Large = large, Total = small + large, HQ = hq };
};

S.countCrusaderInquisitionUnits <- function( _faction = null )
{
    local fac = _faction != null ? _faction : this.getCrusaderFaction();
    if (fac == null)
        return 0;
    local n = 0;
    foreach (u in fac.getUnits())
    {
        if (u != null && !::MSU.isNull(u) && u.isAlive() && u.getFlags().has("PaleInquisitionSquad"))
            ++n;
    }
    return n;
};

S.isCrusaderCampCooldownReady <- function()
{
    return this.worldHours() >= this.get("CrusaderNextCampHour");
};

S.setCrusaderCampCooldown <- function( _days )
{
    this.set("CrusaderNextCampHour", this.worldHours() + ::Math.round(_days * 24.0));
};

S.isCrusaderPatrolCooldownReady <- function()
{
    return this.worldHours() >= this.get("CrusaderNextPatrolHour");
};

S.setCrusaderPatrolCooldown <- function( _days )
{
    this.set("CrusaderNextPatrolHour", this.worldHours() + ::Math.round(_days * 24.0));
};

S.isCrusaderHuntCooldownReady <- function()
{
    return this.worldHours() >= this.get("CrusaderNextHuntHour");
};

S.setCrusaderHuntCooldown <- function( _days )
{
    this.set("CrusaderNextHuntHour", this.worldHours() + ::Math.round(_days * 24.0));
};

// Promote any Witch Hunter Champion troop entries to world-map miniboss status so champion skull & name show on hover.
S.promoteWitchHunterChampsInTroops <- function( _holder )
{
    if (_holder == null)
        return;
    local troops = null;
    try { troops = _holder.getTroops(); } catch (e) { troops = null; }
    if (troops == null)
        return;
    local def = ("PaleCrusaderWitchHunterChamp" in ::Const.World.Spawn.Troops)
        ? ::Const.World.Spawn.Troops.PaleCrusaderWitchHunterChamp : null;
    if (def == null)
        return;

    for (local i = 0; i < troops.len(); ++i)
    {
        local tr = troops[i];
        if (("Script" in tr) && tr.Script == def.Script && (!("Variant" in tr) || tr.Variant == 0))
        {
            tr.Variant <- 1;
            if (!("Name" in tr) || tr.Name == "")
            {
                local nm = def.NameList[::Math.rand(0, def.NameList.len() - 1)];
                local tl = def.TitleList[::Math.rand(0, def.TitleList.len() - 1)];
                tr.Name <- nm + " · " + tl;
            }
        }
    }
};

// ---------------- Near-Town Non-Blocking Camp Placement ----------------
local function isPassableCampTerrain( _tile, _allowForest = true )
{
    if (_tile == null || _tile.IsOccupied || _tile.HasRoad)
        return false;
    local tt = ::Const.World.TerrainType;
    local t = _tile.Type;
    if (t == tt.Ocean || t == tt.Shore || t == tt.Mountains || ("Impassable" in tt && t == tt.Impassable))
        return false;
    if (!_allowForest && (t == tt.Forest || t == tt.LeaveForest || t == tt.SnowyForest || t == tt.AutumnForest || t == tt.Swamp))
        return false;
    // Do not sit directly adjacent to two or more road hexes (avoids pinching town-gate junctions).
    local adjRoads = 0;
    for (local d = 0; d < 6; ++d)
    {
        if (_tile.hasNextTile(d) && _tile.getNextTile(d).HasRoad)
            ++adjRoads;
    }
    return adjRoads <= 1;
}

S.findCrusaderCampTile <- function( _isBastion, _faction, _ignorePlayerDist = false )
{
    local northernTowns = [];
    local allSettlements = ::World.EntityManager.getSettlements();
    foreach (s in allSettlements)
    {
        if (this.isNorthernHumanTown(s))
            northernTowns.push(s);
    }
    if (northernTowns.len() == 0)
        return null;

    local allLocations = ::World.EntityManager.getLocations();
    local crusaderCamps = [];
    local uniqueSites = [];
    local strongholds = [];
    local hqLoc = null;

    foreach (loc in allLocations)
    {
        if (loc == null || !loc.isAlive())
            continue;
        local tid = loc.getTypeID();
        if (tid == "location.pale_crusader_outpost" || tid == "location.pale_crusader_bastion")
            crusaderCamps.push(loc);
        else if (tid == "location.pale_crusader_hq")
            hqLoc = loc;
        else if (loc.isLocationType(::Const.World.LocationType.Unique) || tid == "location.cultist_legendary_camp")
            uniqueSites.push(loc);
    }
    foreach (s in allSettlements)
    {
        if (s != null && s.isAlive() && (("isCastle" in this && this.isCastle(s)) || s.getTypeID().find("stronghold") != null))
            strongholds.push(s);
    }

    local playerTile = null;
    if (!_ignorePlayerDist && ("State" in ::World) && ::World.State != null && ::World.State.getPlayer() != null && !::MSU.isNull(::World.State.getPlayer()))
        playerTile = ::World.State.getPlayer().getTile();

    // Primary near-town bands first; fallback frontier bands support up to 18-21 camps at Day 120+.
    local bands = _isBastion
        ? [
            { Min = 8, Max = 12, TownUniqueR = 8, CampGap = 8 },
            { Min = 10, Max = 18, TownUniqueR = 8, CampGap = 8 },
            { Min = 11, Max = 22, TownUniqueR = 7, CampGap = 7 },
            { Min = 10, Max = 24, TownUniqueR = 6, CampGap = 6 }
        ]
        : [
            { Min = 6, Max = 9, TownUniqueR = 8, CampGap = 8 },
            { Min = 8, Max = 15, TownUniqueR = 7, CampGap = 7 },
            { Min = 8, Max = 20, TownUniqueR = 6, CampGap = 6 }
        ];
    local mapSize = ::World.getMapSize();

    foreach (band in bands)
    {
        local minTownD = band.Min;
        local maxTownD = band.Max;
        local townUniqueR = band.TownUniqueR;
        local campGap = band.CampGap;
        for (local attempt = 0; attempt < 450; ++attempt)
        {
            local anchorTown = northernTowns[::Math.rand(0, northernTowns.len() - 1)];
            local tTile = anchorTown.getTile();
            local dx = ::Math.rand(-maxTownD, maxTownD);
            local dy = ::Math.rand(-maxTownD, maxTownD);
            local sx = tTile.SquareCoords.X + dx;
            local sy = tTile.SquareCoords.Y + dy;
            if (sx < 3 || sy < 3 || sx >= mapSize.X - 3 || sy >= mapSize.Y - 3)
                continue;
            local cand = ::World.getTileSquare(sx, sy);
            if (!isPassableCampTerrain(cand, !_isBastion))
                continue;

            local dAnchor = cand.getDistanceTo(tTile);
            if (dAnchor < minTownD || dAnchor > maxTownD)
                continue;

            // Enforce minimum distance to ALL settlements AND single-town gate uniqueness.
            local nearestNorthDist = 9999;
            local blocked = false;
            foreach (s in allSettlements)
            {
                if (s == null || !s.isAlive())
                    continue;
                local ds = cand.getDistanceTo(s.getTile());
                if (ds < (_isBastion ? 8 : 6))
                {
                    blocked = true;
                    break;
                }
                if (this.isNorthernHumanTown(s))
                {
                    if (ds < nearestNorthDist)
                        nearestNorthDist = ds;
                    if (ds <= townUniqueR)
                    {
                        foreach (cc in crusaderCamps)
                        {
                            if (cc.getTile().getDistanceTo(s.getTile()) <= townUniqueR)
                            {
                                blocked = true;
                                break;
                            }
                        }
                    }
                }
                if (blocked)
                    break;
            }
            if (blocked || nearestNorthDist < minTownD || nearestNorthDist > maxTownD)
                continue;

            // Inter-camp spacing >= campGap, Stronghold >= 10, Crusader HQ >= 10, other Legendaries >= 8, other Lairs >= 4.
            foreach (cc in crusaderCamps)
            {
                if (cand.getDistanceTo(cc.getTile()) < campGap) { blocked = true; break; }
            }
            if (blocked) continue;

            if (hqLoc != null && cand.getDistanceTo(hqLoc.getTile()) < 10)
                continue;
            foreach (sh in strongholds)
            {
                if (cand.getDistanceTo(sh.getTile()) < 10) { blocked = true; break; }
            }
            if (blocked) continue;

            foreach (uq in uniqueSites)
            {
                if (cand.getDistanceTo(uq.getTile()) < 8) { blocked = true; break; }
            }
            if (blocked) continue;

            foreach (loc in allLocations)
            {
                if (loc != null && loc.isAlive() && cand.getDistanceTo(loc.getTile()) < 4)
                {
                    blocked = true;
                    break;
                }
            }
            if (blocked) continue;

            if (playerTile != null && cand.getDistanceTo(playerTile) < 10)
                continue;

            return cand;
        }
    }
    return null;
};

S.spawnNextCrusaderCamp <- function( _faction, _ignorePlayerDist = false )
{
    if (_faction == null)
        return null;
    local caps = this.crusaderCampCaps();
    local counts = this.countCrusaderCamps(_faction);
    if (counts.Total >= caps.MaxTotal)
        return null;

    local wantBastion = false;
    if (counts.Small >= caps.MaxSmall)
        wantBastion = true;
    else if (counts.Large >= caps.MaxLarge)
        wantBastion = false;
    else
        wantBastion = (this.crusaderStage() >= 1 ? (::Math.rand(1, 100) <= 45) : (counts.Large == 0 && counts.Small >= 2));

    local tile = this.findCrusaderCampTile(wantBastion, _faction, _ignorePlayerDist);
    if (tile == null)
    {
        wantBastion = !wantBastion;
        if ((wantBastion && counts.Large < caps.MaxLarge) || (!wantBastion && counts.Small < caps.MaxSmall))
            tile = this.findCrusaderCampTile(wantBastion, _faction, _ignorePlayerDist);
    }
    if (tile == null)
        return null;

    local script = wantBastion
        ? "scripts/entity/world/locations/pale_crusader_bastion_location"
        : "scripts/entity/world/locations/pale_crusader_outpost_location";
    local camp = ::World.spawnLocation(script, tile.Coords);
    if (camp != null)
    {
        camp.onSpawned();
        camp.setBanner(_faction.getBannerSmall());
        _faction.addSettlement(camp, false);
    }
    return camp;
};

// ---------------- Legendary HQ ("净世圣廷") Placement & Legacy Save 30 -> 33 Champion Upgrade ----------------
S.upgradeExistingCrusaderHQTo33 <- function( _hq )
{
    if (_hq == null || ::MSU.isNull(_hq) || !_hq.isAlive())
        return;
    local flags = _hq.getFlags();
    if (flags.getAsInt("PaleHQ33Upgraded") != 0)
        return;
    local troops = null;
    try { troops = _hq.getTroops(); } catch (e) { troops = null; }
    if (troops == null)
        return;
    if (_hq.m.Resources < 750)
        _hq.m.Resources = 750;
    if (troops.len() == 30)
    {
        local T = ::Const.World.Spawn.Troops;
        local C = ::Const.World.Common;
        if ("PaleCrusaderPaladinExemplar" in T)
            C.addTroop(_hq, { Type = T.PaleCrusaderPaladinExemplar }, false, 100);
        if ("PaleCrusaderHighPriest" in T)
            C.addTroop(_hq, { Type = T.PaleCrusaderHighPriest }, false, 100);
        if ("PaleCrusaderOathbringer" in T)
            C.addTroop(_hq, { Type = T.PaleCrusaderOathbringer }, false, 100);
        this.promoteWitchHunterChampsInTroops(_hq);
        _hq.updateStrength();
    }
    if (troops.len() >= 33)
        flags.set("PaleHQ33Upgraded", 1);
};

S.findCrusaderHQ <- function()
{
    foreach (loc in ::World.EntityManager.getLocations())
    {
        if (loc != null && loc.isAlive() && loc.getTypeID() == "location.pale_crusader_hq")
            return loc;
    }
    return null;
};

S.ensureCrusaderHQ <- function( _faction )
{
    if (_faction == null || this.crusaderStage() >= 2)
        return null;
    local existing = this.findCrusaderHQ();
    if (existing != null)
    {
        local attached = false;
        foreach (s in _faction.getSettlements())
            if (s != null && s.getID() == existing.getID())
                attached = true;
        if (!attached)
            _faction.addSettlement(existing, false);
        this.upgradeExistingCrusaderHQTo33(existing);
        this.set("CrusaderHQSpawned", 1);
        return existing;
    }
    if (this.get("CrusaderHQSpawned") != 0)
        return null;

    local northernTowns = [];
    local allSettlements = ::World.EntityManager.getSettlements();
    foreach (s in allSettlements)
        if (this.isNorthernHumanTown(s))
            northernTowns.push(s);
    if (northernTowns.len() == 0)
        return null;

    local allLocations = ::World.EntityManager.getLocations();
    local uniqueSites = [];
    foreach (loc in allLocations)
    {
        if (loc != null && loc.isAlive() && (loc.isLocationType(::Const.World.LocationType.Unique) || loc.getTypeID() == "location.cultist_legendary_camp"))
            uniqueSites.push(loc);
    }

    local tt = ::Const.World.TerrainType;
    local mapSize = ::World.getMapSize();
    local chosenTile = null;

    foreach (cfg in [
        { MinTown = 10, MaxTown = 24, MinUnique = 15 },
        { MinTown = 8, MaxTown = 30, MinUnique = 10 }
    ])
    {
        for (local i = 0; i < 600; ++i)
        {
            local sx = ::Math.rand(4, mapSize.X - 5);
            local sy = ::Math.rand(::Math.max(4, ::Math.floor(mapSize.Y * 0.35)), mapSize.Y - 5);
            local cand = ::World.getTileSquare(sx, sy);
            if (cand == null || cand.IsOccupied || cand.HasRoad)
                continue;
            local t = cand.Type;
            if (t != tt.Plains && t != tt.Steppe && t != tt.Tundra && t != tt.Hills)
                continue;

            local nearestTown = 9999;
            local tooCloseTown = false;
            foreach (s in allSettlements)
            {
                if (s == null || !s.isAlive())
                    continue;
                local ds = cand.getDistanceTo(s.getTile());
                if (ds < cfg.MinTown) { tooCloseTown = true; break; }
                if (this.isNorthernHumanTown(s) && ds < nearestTown)
                    nearestTown = ds;
            }
            if (tooCloseTown || nearestTown < cfg.MinTown || nearestTown > cfg.MaxTown)
                continue;

            local badUnique = false;
            foreach (uq in uniqueSites)
            {
                if (cand.getDistanceTo(uq.getTile()) < cfg.MinUnique) { badUnique = true; break; }
            }
            if (badUnique) continue;

            local badLoc = false;
            foreach (loc in allLocations)
            {
                if (loc != null && loc.isAlive() && cand.getDistanceTo(loc.getTile()) < 5) { badLoc = true; break; }
            }
            if (badLoc) continue;

            chosenTile = cand;
            break;
        }
        if (chosenTile != null)
            break;
    }

    if (chosenTile == null)
        return null;

    local hq = ::World.spawnLocation("scripts/entity/world/locations/legendary/pale_crusader_hq_location", chosenTile.Coords);
    if (hq != null)
    {
        hq.onSpawned();
        hq.setBanner(_faction.getBannerSmall());
        _faction.addSettlement(hq, false);
        this.set("CrusaderHQSpawned", 1);
    }
    return hq;
};

// ---------------- Patrol & Targeted Inquisition Squad Spawning ----------------
S.pickCrusaderPatrolTiles <- function( _originTile, _count = 3 )
{
    local out = [];
    local candidates = [];
    foreach (s in ::World.EntityManager.getSettlements())
    {
        if (this.isNorthernHumanTown(s))
        {
            local d = _originTile.getDistanceTo(s.getTile());
            if (d >= 5 && d <= 28)
                candidates.push(s.getTile());
        }
    }
    local fac = this.getCrusaderFaction();
    if (fac != null)
    {
        foreach (loc in fac.getSettlements())
        {
            if (loc != null && loc.isAlive() && _originTile.getDistanceTo(loc.getTile()) >= 5)
                candidates.push(loc.getTile());
        }
    }
    while (out.len() < _count && candidates.len() > 0)
        out.push(candidates.remove(::Math.rand(0, candidates.len() - 1)));
    return out;
};

local function pickLandNearTile( _center, _minD, _maxD, _avoidTile = null, _avoidMinD = 12 )
{
    if (_center == null)
        return null;
    local tt = ::Const.World.TerrainType;
    local mapSize = ::World.getMapSize();
    for (local i = 0; i < 200; ++i)
    {
        local sx = _center.SquareCoords.X + ::Math.rand(-_maxD, _maxD);
        local sy = _center.SquareCoords.Y + ::Math.rand(-_maxD, _maxD);
        if (sx < 2 || sy < 2 || sx >= mapSize.X - 2 || sy >= mapSize.Y - 2)
            continue;
        local cand = ::World.getTileSquare(sx, sy);
        if (cand == null || cand.IsOccupied)
            continue;
        if (cand.Type == tt.Ocean || cand.Type == tt.Shore || cand.Type == tt.Mountains || ("Impassable" in tt && cand.Type == tt.Impassable))
            continue;
        local d = cand.getDistanceTo(_center);
        if (d < _minD || d > _maxD)
            continue;
        if (_avoidTile != null && cand.getDistanceTo(_avoidTile) < _avoidMinD)
            continue;
        return cand;
    }
    return null;
}

S.ensureInquisitionSquadElites <- function( _party )
{
    if (_party == null)
        return;
    local troops = _party.getTroops();
    local T = ::Const.World.Spawn.Troops;
    local hasWHC = false;
    local hasPriest = false;
    foreach (tr in troops)
    {
        if (!("Script" in tr))
            continue;
        if (tr.Script.find("pale_crusader_witch_hunter_champion") != null)
            hasWHC = true;
        else if (tr.Script.find("pale_crusader_priest") != null || tr.Script.find("pale_crusader_high_priest") != null)
            hasPriest = true;
    }
    if (!hasWHC)
    {
        if (troops.len() >= 17)
            troops.remove(0);
        ::Const.World.Common.addTroop(_party, { Type = T.PaleCrusaderWitchHunterChamp }, false, 100);
    }
    if (!hasPriest && ("PaleCrusaderPriest" in T))
    {
        if (troops.len() >= 17)
            troops.remove(0);
        ::Const.World.Common.addTroop(_party, { Type = T.PaleCrusaderPriest }, false, 0);
    }
    this.promoteWitchHunterChampsInTroops(_party);
    _party.updateStrength();
};

// Ensure roaming Crusader patrols & Crusade armies always contain 30%-60% Northern Noble + Southern City-State coalition units while preserving Crusader commanders.
S.enforceCrusaderPatrolAuxRatio <- function( _party, _resources = 250 )
{
    if (_party == null)
        return;
    local troops = null;
    try { troops = _party.getTroops(); } catch (e) { troops = null; }
    if (troops == null || troops.len() < 4)
        return;

    local T = ::Const.World.Spawn.Troops;
    local stage = this.crusaderStage();
    local bonusChamp = stage == 1 ? 10 : (stage >= 2 ? 5 : 0);

    local noblePool = [];
    foreach (k in (_resources >= 340
        ? ["RF_FootmanHeavy", "RF_BillmanHeavy", "RF_ArbalesterHeavy", "RF_ManAtArms", "Greatsword", "Sergeant", "Knight", "Footman", "Billman"]
        : ["Footman", "Billman", "Arbalester", "Sergeant", "StandardBearer"]))
    {
        if (k in T)
            noblePool.push(T[k]);
    }
    local southPool = [];
    foreach (k in (_resources >= 280
        ? ["Conscript", "ConscriptPolearm", "Gunner", "Officer", "Assassin"]
        : ["Conscript", "ConscriptPolearm", "Gunner"]))
    {
        if (k in T)
            southPool.push(T[k]);
    }
    local crusPool = [];
    foreach (k in (_resources >= 320
        ? ["PaleCrusaderBattleMonk", "PaleCrusaderPaladin", "PaleCrusaderOathbringer", "PaleCrusaderWitchHunter"]
        : ["PaleCrusaderMonk", "PaleCrusaderBattleMonk", "PaleCrusaderPaladin", "PaleCrusaderWitchHunter"]))
    {
        if (k in T)
            crusPool.push(T[k]);
    }
    if (noblePool.len() == 0 || southPool.len() == 0 || crusPool.len() == 0)
        return;

    local function classifyScript( _s )
    {
        if (_s == null)
            return "noble";
        if (_s.find("pale_crusader_") != null)
            return "crusader";
        if (_s.find("/conscript") != null || _s.find("/gunner") != null || _s.find("/officer") != null
            || _s.find("/assassin") != null || _s.find("/engineer") != null || _s.find("mortar") != null || _s.find("/slave") != null)
            return "south";
        return "noble";
    }

    local n = troops.len();
    local minAux = ::Math.max(1, ::Math.ceil(n * 0.30).tointeger());
    local maxAux = ::Math.max(minAux, ::Math.floor(n * 0.60).tointeger());

    for (local guard = 0; guard < 24; ++guard)
    {
        local crusSwapIdx = [];
        local crusFallbackIdx = [];
        local nobleSwapIdx = [];
        local southSwapIdx = [];
        local nobleCount = 0;
        local southCount = 0;
        local seenPriest = false;

        for (local i = 0; i < troops.len(); ++i)
        {
            local s = ("Script" in troops[i]) ? troops[i].Script : "";
            local kind = classifyScript(s);
            if (kind == "crusader")
            {
                local isLeader = s.find("pale_crusader_high_priest") != null
                    || s.find("pale_crusader_paladin_exemplar") != null
                    || s.find("pale_crusader_witch_hunter_champion") != null;
                if (!isLeader && s.find("pale_crusader_priest") != null && !seenPriest)
                {
                    seenPriest = true;
                    isLeader = true;
                }
                if (isLeader)
                    crusFallbackIdx.push(i);
                else
                    crusSwapIdx.push(i);
            }
            else if (kind == "south")
            {
                ++southCount;
                if (s.find("mortar") == null && s.find("/engineer") == null)
                    southSwapIdx.push(i);
            }
            else
            {
                ++nobleCount;
                if (s.find("rf_squire") == null && s.find("rf_heralds_bodyguard") == null)
                    nobleSwapIdx.push(i);
            }
        }

        local auxCount = nobleCount + southCount;
        if (auxCount < minAux)
        {
            local candidates = crusSwapIdx.len() > 0 ? crusSwapIdx : crusFallbackIdx;
            if (candidates.len() == 0)
                break;
            local rmIdx = candidates[::Math.rand(0, candidates.len() - 1)];
            troops.remove(rmIdx);
            local pickSouth = (southCount < nobleCount) || (southCount == nobleCount && ::Math.rand(1, 100) <= 45);
            local pool = pickSouth ? southPool : noblePool;
            ::Const.World.Common.addTroop(_party, { Type = pool[::Math.rand(0, pool.len() - 1)] }, false, bonusChamp);
            continue;
        }
        if (auxCount > maxAux)
        {
            local pickFromSouth = (southSwapIdx.len() > 0 && (southCount > nobleCount || nobleSwapIdx.len() == 0));
            local candidates = pickFromSouth ? southSwapIdx : nobleSwapIdx;
            if (candidates.len() == 0)
                break;
            local rmIdx = candidates[::Math.rand(0, candidates.len() - 1)];
            troops.remove(rmIdx);
            ::Const.World.Common.addTroop(_party, { Type = crusPool[::Math.rand(0, crusPool.len() - 1)] }, false, bonusChamp);
            continue;
        }
        if (auxCount >= 2 && nobleCount == 0 && southSwapIdx.len() > 0)
        {
            local rmIdx = southSwapIdx[::Math.rand(0, southSwapIdx.len() - 1)];
            troops.remove(rmIdx);
            ::Const.World.Common.addTroop(_party, { Type = noblePool[::Math.rand(0, noblePool.len() - 1)] }, false, bonusChamp);
            continue;
        }
        if (auxCount >= 2 && southCount == 0 && nobleSwapIdx.len() > 0)
        {
            local rmIdx = nobleSwapIdx[::Math.rand(0, nobleSwapIdx.len() - 1)];
            troops.remove(rmIdx);
            ::Const.World.Common.addTroop(_party, { Type = southPool[::Math.rand(0, southPool.len() - 1)] }, false, bonusChamp);
            continue;
        }
        break;
    }

    this.promoteWitchHunterChampsInTroops(_party);
    _party.updateStrength();
};

// Scale Crusader camp Resources after Day 120 using world_entity Flags (100% binary-save compatible, zero stream shift).
S.refreshCrusaderCampLateResources <- function( _camp, _allowDefenderRefresh = true )
{
    if (_camp == null || ::MSU.isNull(_camp) || !_camp.isAlive())
        return;
    local tid = "";
    try { tid = _camp.getTypeID(); } catch (e) { tid = ""; }
    if (tid != "location.pale_crusader_outpost" && tid != "location.pale_crusader_bastion")
        return;

    local isBastion = (tid == "location.pale_crusader_bastion");
    local flags = _camp.getFlags();
    local baseRes = flags.getAsInt("PaleBaseRes");
    if (baseRes <= 0)
    {
        baseRes = _camp.m.Resources;
        if (isBastion)
            baseRes = ::Math.max(360, ::Math.min(440, baseRes));
        else
            baseRes = ::Math.max(240, ::Math.min(280, baseRes));
        flags.set("PaleBaseRes", baseRes);
    }

    local lateMult = this.crusaderLateGameResourceMult();
    local targetRes = ::Math.round(baseRes * lateMult);
    if (targetRes > _camp.m.Resources)
        _camp.m.Resources = targetRes;

    if (!_allowDefenderRefresh)
        return;

    local lastRebuilt = flags.getAsInt("PaleRebuiltRes");
    if (lastRebuilt <= 0)
    {
        lastRebuilt = baseRes;
        flags.set("PaleRebuiltRes", lastRebuilt);
    }

    if (targetRes - lastRebuilt >= 25)
    {
        try
        {
            _camp.createDefenders();
            if (isBastion && this.crusaderStage() >= 1 && ::Math.rand(1, 100) <= 50)
            {
                local hasWHC = false;
                foreach (tr in _camp.getTroops())
                    if (("Script" in tr) && tr.Script.find("pale_crusader_witch_hunter_champion") != null)
                        hasWHC = true;
                if (!hasWHC && ("PaleCrusaderWitchHunterChamp" in ::Const.World.Spawn.Troops))
                    ::Const.World.Common.addTroop(_camp, { Type = ::Const.World.Spawn.Troops.PaleCrusaderWitchHunterChamp }, false, 100);
            }
            this.promoteWitchHunterChampsInTroops(_camp);
            _camp.updateStrength();
            flags.set("PaleRebuiltRes", targetRes);
        }
        catch (e2) {}
    }
};

S.refreshAllCrusaderCampsLateResources <- function( _faction = null )
{
    local fac = _faction != null ? _faction : this.getCrusaderFaction();
    if (fac == null)
        return;
    foreach (loc in fac.getSettlements())
    {
        if (loc != null && !::MSU.isNull(loc) && loc.isAlive())
            this.refreshCrusaderCampLateResources(loc, true);
    }
};

S.spawnInquisitionHunterSquad <- function( _faction, _mult = 1.0, _nearPlayerRing = false )
{
    if (_faction == null)
        return null;
    local player = ("State" in ::World) && ::World.State != null ? ::World.State.getPlayer() : null;
    local playerTile = player != null && !::MSU.isNull(player) ? player.getTile() : null;

    local spawnTile = null;
    local homeCamp = null;
    foreach (loc in _faction.getSettlements())
    {
        if (loc == null || !loc.isAlive())
            continue;
        if (playerTile == null || loc.getTile().getDistanceTo(playerTile) >= 12)
        {
            if (homeCamp == null || (playerTile != null && loc.getTile().getDistanceTo(playerTile) < homeCamp.getTile().getDistanceTo(playerTile)))
                homeCamp = loc;
        }
    }

    if (_nearPlayerRing && playerTile != null)
        spawnTile = pickLandNearTile(playerTile, 14, 22, playerTile, 12);
    if (spawnTile == null && homeCamp != null)
        spawnTile = homeCamp.getTile();
    if (spawnTile == null && playerTile != null)
        spawnTile = pickLandNearTile(playerTile, 14, 24, playerTile, 12);
    if (spawnTile == null)
        return null;

    local stage = this.crusaderStage();
    local lateMult = this.crusaderLateGameResourceMult();
    local res = stage == 1
        ? ::Math.minf(460.0 * lateMult, ::Math.maxf(300.0 * lateMult, 340.0 * _mult * lateMult))
        : ::Math.minf(360.0 * lateMult, ::Math.maxf(230.0 * lateMult, 265.0 * _mult * lateMult));

    local pName = stage == 1 ? "审判猎杀团" : "圣廷复仇猎杀团";
    local party = this.spawnEdictCompany(_faction,spawnTile,pName,::Const.World.Spawn.PaleCrusaderInquisition,::Math.round(res),10,"hunt");
    if (party == null)
        return null;

    party.getFlags().set("PaleInquisitionSquad", true);
    local id=party.getFlags().get("FH_Group");
    local group="FH" in S && S.FH.Enabled && id!=null && id in S.FH.D.Parties?S.FH.D.Parties[id]:null;
    if(group!=null && "Pure" in group && group.Pure)
        party.setDescription("奉《净世讨伐敕令》追击苍白战团的骑兵。圣教执誓者沿路追索，圣廷飞马骑兵从侧翼包抄。");
    else party.setDescription("奉《净世讨伐敕令》追索苍白战团的审判猎杀队，由猎巫人冠军率领随军牧师与圣教精锐组成。");
    party.setMovementSpeed(98.0);

    // Search around the player's initial region anchor (16-tile radius, ~5 days) without per-frame lock-on, then return to camp.
    local c = party.getController();
    local anchorTile = playerTile != null ? playerTile : spawnTile;
    for (local w = 0; w < 5; ++w)
    {
        local searchTile = pickLandNearTile(anchorTile, 3, 15, null, 0);
        if (searchTile != null)
        {
            local mv = ::new("scripts/ai/world/orders/move_order");
            mv.setDestination(searchTile);
            c.addOrder(mv);
            local wt = ::new("scripts/ai/world/orders/wait_order");
            wt.setTime(16.0);
            c.addOrder(wt);
        }
    }
    if (homeCamp != null)
    {
        local back = ::new("scripts/ai/world/orders/move_order");
        back.setDestination(homeCamp.getTile());
        c.addOrder(back);
    }
    c.addOrder(::new("scripts/ai/world/orders/despawn_order"));
    return party;
};

// Shared roaming patrol spawner used by pale_crusader_send_patrol_action and initial/legacy save seeding.
S.spawnCrusaderRoamingPatrol <- function( _faction, _diffMult = 1.0 )
{
    if (_faction == null)
        return null;
    local player = ("State" in ::World) && ::World.State != null ? ::World.State.getPlayer() : null;
    if (player == null || ::MSU.isNull(player))
        return null;
    local caps = this.crusaderPartyCaps();
    if (_faction.getUnits().len() >= caps.MaxUnits)
        return null;

    local settlements = [];
    foreach (s in _faction.getSettlements())
    {
        if (s != null && !::MSU.isNull(s) && s.isAlive())
            settlements.push(s);
    }
    if (settlements.len() == 0)
        return null;

    local origin = settlements[::Math.rand(0, settlements.len() - 1)];
    local stage = this.crusaderStage();
    local mult = _diffMult * this.crusaderIntensityMult();
    local lateMult = this.crusaderLateGameResourceMult();
    local res = 180.0;
    local tmpl = ::Const.World.Spawn.PaleCrusaderPatrol;
    local pName = "圣教军巡逻队";

    if (stage == 0)
    {
        res = ::Math.minf(260.0 * lateMult, ::Math.maxf(150.0 * lateMult, 210.0 * 0.85 * mult * lateMult));
        tmpl = ::Const.World.Spawn.PaleCrusaderPatrol;
        pName = "圣教军巡查队";
    }
    else if (stage == 1)
    {
        res = ::Math.minf(440.0 * lateMult, ::Math.maxf(260.0 * lateMult, 300.0 * 1.20 * mult * lateMult));
        tmpl = ::Math.rand(1, 100) <= 65 ? ::Const.World.Spawn.PaleCrusaderCrusade : ::Const.World.Spawn.PaleCrusaderPatrol;
        pName = tmpl == ::Const.World.Spawn.PaleCrusaderCrusade ? "圣教围剿大军" : "圣教精锐巡逻队";
    }
    else
    {
        res = ::Math.minf(380.0 * lateMult, ::Math.maxf(240.0 * lateMult, 280.0 * 1.10 * mult * lateMult));
        tmpl = ::Math.rand(1, 100) <= 55 ? ::Const.World.Spawn.PaleCrusaderCrusade : ::Const.World.Spawn.PaleCrusaderPatrol;
        pName = "圣廷复仇残部";
    }

    local bonusMiniboss = stage == 1 ? 10 : (stage >= 2 ? 5 : 0);
    local roundedRes = ::Math.round(res);
    local party = this.spawnEdictCompany(_faction,origin.getTile(),pName,tmpl,roundedRes,bonusMiniboss,"patrol");
    if (party == null)
        return null;

    party.setDescription("奉圣廷敕令巡弋荒野的净世圣教军联合讨伐队，随军编入北方贵族与南方城邦正规协军。");
    party.m.IsAttackableByAI = true;
    party.setMovementSpeed(96.0);

    // 4 waypoints x (135s roam + 15s wait) ~= 7.5 in-game days patrol lifetime so steady-state active patrols can reach MaxUnits.
    local c = party.getController();
    local waypoints = this.pickCrusaderPatrolTiles(origin.getTile(), 4);
    foreach (wt in waypoints)
    {
        local move = ::new("scripts/ai/world/orders/roam_order");
        move.setPivot(origin);
        move.setMinRange(4);
        move.setMaxRange(20);
        move.setTime(135.0);
        c.addOrder(move);
        local wait = ::new("scripts/ai/world/orders/wait_order");
        wait.setTime(15.0);
        c.addOrder(wait);
    }
    local retMove = ::new("scripts/ai/world/orders/move_order");
    retMove.setDestination(origin.getTile());
    c.addOrder(retMove);
    c.addOrder(::new("scripts/ai/world/orders/despawn_order"));
    return party;
};

// Spawn immediate Stage 1 edict reinforcements (1 Crusade Army + 1 Inquisition Hunter Squad, strictly >= 12 tiles from player).
S.spawnEdictCrusadeForces <- function()
{
    local fac = this.getCrusaderFaction();
    if (fac == null)
        return 0;
    local player = ("State" in ::World) && ::World.State != null ? ::World.State.getPlayer() : null;
    local playerTile = player != null && !::MSU.isNull(player) ? player.getTile() : null;
    local diffMult = 1.0 + ::Math.minf(0.6, ::World.getTime().Days / 180.0);
    local mult = diffMult * this.crusaderIntensityMult();
    local lateMult = this.crusaderLateGameResourceMult();
    local spawned = 0;

    // 1 Crusade Army from HQ / Bastion or 14-26 tiles away.
    for (local i = 0; i < 1; ++i)
    {
        local st = null;
        local hq = this.findCrusaderHQ();
        if (i == 0 && hq != null && (playerTile == null || hq.getTile().getDistanceTo(playerTile) >= 12))
            st = hq.getTile();
        if (st == null && playerTile != null)
            st = pickLandNearTile(playerTile, 14, 26, playerTile, 12);
        if (st == null && hq != null)
            st = hq.getTile();
        if (st == null)
            continue;

        local res = ::Math.round(::Math.minf(430.0 * lateMult, ::Math.maxf(280.0 * lateMult, 320.0 * mult * lateMult)));
        local army = this.spawnEdictCompany(fac,st,"圣教围剿大军",::Const.World.Spawn.PaleCrusaderCrusade,res,10,"edict");
        if (army != null)
        {
            ++spawned;
            army.getFlags().set("PaleInquisitionSquad", true);
            army.setMovementSpeed(96.0);
            local c = army.getController();
            if (playerTile != null)
            {
                local dest = pickLandNearTile(playerTile, 4, 12, null, 0);
                if (dest != null)
                {
                    local mv = ::new("scripts/ai/world/orders/move_order");
                    mv.setDestination(dest);
                    c.addOrder(mv);
                }
            }
            local wt = ::new("scripts/ai/world/orders/wait_order");
            wt.setTime(30.0);
            c.addOrder(wt);
            c.addOrder(::new("scripts/ai/world/orders/despawn_order"));
        }
    }

    // 1 Inquisition Hunter Squad in the 14-22 tile ring.
    if (this.spawnInquisitionHunterSquad(fac, mult, true) != null)
        ++spawned;

    // Also expand initial Stage 1 camps by 5 new camps immediately.
    for (local k = 0; k < 5; ++k)
        this.spawnNextCrusaderCamp(fac, false);

    return spawned;
};

// ---------------- Faction Initialization & Hot-Injection ----------------
S.ensureCrusadersInitialized <- function( _isNewCampaign = false )
{
    if (!this.isCrusadersEnabled())
        return null;
    if (!("FactionManager" in ::World) || ::World.FactionManager == null || !("EntityManager" in ::World) || ::World.EntityManager == null)
        return null;
    if (::World.EntityManager.getSettlements().len() == 0)
        return null;
    // DynamicSpawns evaluates ::World.State.getPlayer().getStrength() when spawning patrols;
    // defer initialization until both World.State and the player party exist.
    local player = ("State" in ::World) && ::World.State != null ? ::World.State.getPlayer() : null;
    if (player == null || ::MSU.isNull(player))
        return null;

    local fac = this.getCrusaderFaction();
    if (fac == null)
    {
        fac = ::new("scripts/factions/pale_crusader_faction");
        fac.setID(::World.FactionManager.m.Factions.len());
        fac.setName("净世圣教军");
        fac.setDiscovered(true);
        fac.addTrait(::Const.FactionTrait.PaleCrusaders);
        ::World.FactionManager.m.Factions.push(fac);
    }

    this.syncCrusaderAlliances(fac);
    this.ensureCrusaderHQ(fac);
    if ("FH" in this && this.FH.Enabled && !this.FH.Loading) this.FH.ensureHoly();

    if (this.get("CrusaderInitialCamps") == 0)
    {
        local targetInitial = ::Math.rand(7, 8);
        for (local i = 0; i < targetInitial; ++i)
            this.spawnNextCrusaderCamp(fac, _isNewCampaign);
        for (local p = 0; p < 3; ++p)
            this.spawnCrusaderRoamingPatrol(fac, 1.0);
        this.set("CrusaderInitialCamps", 1);
        this.set("CrusaderCapPlus3V1", 1);
        this.setCrusaderCampCooldown(this.crusaderCampBuildCooldownDays());
        this.setCrusaderPatrolCooldown(this.crusaderPatrolSpawnCooldownDays());
    }
    else if (this.get("CrusaderCapPlus3V1") == 0)
    {
        // One-time legacy save top-up: immediately spawn up to +3 camps and +3 patrols under the raised stage caps.
        for (local i = 0; i < 3; ++i)
            this.spawnNextCrusaderCamp(fac, false);
        local diffMult = 1.0 + ::Math.minf(0.6, this.crusaderWorldDays() / 180.0);
        for (local p = 0; p < 3; ++p)
            this.spawnCrusaderRoamingPatrol(fac, diffMult);
        local nowH = this.worldHours();
        local maxCampH = nowH + ::Math.round(this.crusaderCampBuildCooldownDays() * 24.0);
        if (this.get("CrusaderNextCampHour") > maxCampH)
            this.set("CrusaderNextCampHour", maxCampH);
        local maxPatrolH = nowH + ::Math.round(this.crusaderPatrolSpawnCooldownDays() * 24.0);
        if (this.get("CrusaderNextPatrolHour") > maxPatrolH)
            this.set("CrusaderNextPatrolHour", maxPatrolH);
        this.set("CrusaderCapPlus3V1", 1);
    }

    // Legacy save catch-up: if first crisis was already defeated, schedule the Edict shortly after loading onto the world map.
    if (!_isNewCampaign && this.crusaderStage() == 0 && this.get("CrusaderEdictFired") == 0)
    {
        local crisisDone = false;
        try { crisisDone = ::World.Statistics.getFlags().getAsInt("GreaterEvilsDefeated") >= 1; } catch (e) { crisisDone = false; }
        local fallbackDay = this.getCrusaderSetting("PaleCrusaders_DayFallback", 0);
        if (crisisDone || (fallbackDay > 0 && ::World.getTime().Days >= fallbackDay))
        {
            if (this.get("CrusaderEdictReadyHour") == 0)
                this.set("CrusaderEdictReadyHour", ::Math.max(1, this.worldHours()));
        }
    }

    fac.applyBannerAndSprites();
    this.refreshAllCrusaderCampsLateResources(fac);
    this.CrusaderRuntimeReady = true;
    return fac;
};

S.NextCrusaderCheck <- 0.0;
S.LastCrusaderLateScaleDay <- -1;
S.CrusaderRuntimeReady <- false;

S.crusaderWorldTick <- function()
{
    if (!this.isCrusadersEnabled())
        return;
    local now = ::Time.getRealTimeF();
    if (this.NextCrusaderCheck > now)
        return;
    this.NextCrusaderCheck = now + 1.0;

    local fac = this.CrusaderRuntimeReady ? this.getCrusaderFaction() : this.ensureCrusadersInitialized(false);
    if (fac == null)
    {
        this.CrusaderRuntimeReady = false;
        fac = this.ensureCrusadersInitialized(false);
    }
    if (fac == null)
        return;

    if ("FH" in this && this.FH.Ready && this.FH.popEscape()) return;
    local curDay = ::World.getTime().Days;
    if (curDay >= 120 && curDay != this.LastCrusaderLateScaleDay)
    {
        this.LastCrusaderLateScaleDay = curDay;
        this.refreshAllCrusaderCampsLateResources(fac);
    }

    // Check Stage 0 -> Stage 1 crisis completion or day fallback trigger.
    if (this.crusaderStage() == 0 && this.get("CrusaderEdictFired") == 0)
    {
        local readyHour = this.get("CrusaderEdictReadyHour");
        if (readyHour == 0)
        {
            local crisisDone = false;
            try { crisisDone = ::World.Statistics.getFlags().getAsInt("GreaterEvilsDefeated") >= 1; } catch (e) { crisisDone = false; }
            local fallbackDay = this.getCrusaderSetting("PaleCrusaders_DayFallback", 0);
            if (crisisDone)
                this.set("CrusaderEdictReadyHour", ::Math.max(1, this.worldHours() + 28));
            else if (fallbackDay > 0 && ::World.getTime().Days >= fallbackDay)
                this.set("CrusaderEdictReadyHour", ::Math.max(1, this.worldHours() + 2));
        }
        else if (this.worldHours() >= readyHour && !::World.State.isPaused() && !::World.Assets.isCamping())
        {
            if (::World.Events.canFireEvent(true, true) && ::World.Events.fire("event.pale_crusader_inquisition", false))
                this.set("CrusaderEdictFired", 1);
        }
    }
};

// ---------------- Hooks: Faction Manager, World State, Tactical Victory, and Stronghold Siege ----------------
mod.hook("scripts/factions/faction_manager", function(q)
{
    // Do not call S.ensureCrusadersInitialized() in createAlliances: during startNewCampaign()
    // neither World.Assets.m.Origin nor World.State.m.Player exists yet, so DynamicSpawns patrol
    // generation throws "the index 'getStrength' does not exist" when PaleCrusaders_AllOrigins
    // is enabled. Initialization runs cleanly in the world_state.startNewCampaign post-hook instead.
    q.breakNobleHouseAlliances = @(__original) function()
    {
        __original();
        if (S.isCrusadersEnabled())
            S.syncCrusaderAlliances();
    };

    q.breakNorthSouthAlliances = @(__original) function()
    {
        __original();
        if (S.isCrusadersEnabled())
            S.syncCrusaderAlliances();
    };

    q.runSimulation = @(__original) function()
    {
        local crusaders = S.isCrusadersEnabled() ? S.getCrusaderFaction() : null;
        if (crusaders == null)
            return __original();
        local ping = this.__ping;
        this.__ping = function()
        {
            crusaders.update(true, true);
            ping();
        };
        try { __original(); } catch (e) { this.__ping = ping; throw e; }
        this.__ping = ping;
    };
});

mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.update = @(__original) function( _worldState )
    {
        __original(_worldState);
        if (!S.CrusaderRuntimeReady && S.isCrusadersEnabled() && S.getCrusaderFaction() == null)
            S.ensureCrusadersInitialized(false);
    };
});

mod.hook("scripts/states/world_state", function(q)
{
    q.startNewCampaign = @(__original) function()
    {
        __original();
        S.NextCrusaderCheck = 0.0;
        S.CrusaderRuntimeReady = false;
        if (S.isCrusadersEnabled())
            S.ensureCrusadersInitialized(true);
    };

    q.onDeserialize = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        S.NextCrusaderCheck = 0.0;
        S.CrusaderRuntimeReady = false;
        if (S.isCrusadersEnabled())
            S.ensureCrusadersInitialized(false);
        if ("sanitizeConsecratedRosterOnLoad" in S)
            S.sanitizeConsecratedRosterOnLoad();
        return ret;
    };

    q.onUpdate = @(__original) function()
    {
        __original();
        if (this.getPlayer() != null && !::MSU.isNull(this.getPlayer()))
            S.crusaderWorldTick();
    };

    q.startScriptedCombat = @(__original) function( _properties = null, _isPlayerInitiated = true, _isCombatantsVisible = true, _allowFormationPicking = true )
    {
        try
        {
            if (S.isCrusadersEnabled() && _properties != null && ("CombatID" in _properties) && _properties.CombatID == "ConquestAssault" && !("FH_SiegeBossInjected" in _properties)
                && ("Tile" in _properties) && _properties.Tile != null && ("Entities" in _properties) && _properties.Entities != null)
            {
                local town = S.findOriginSupportTownNearTile(_properties.Tile, 1);
                if (town != null)
                    S.injectCrusaderDetachmentIntoAssaultEntities(_properties.Entities, town);
            }
            if (_properties != null && ("LocationTemplate" in _properties) && _properties.LocationTemplate != null
                && ("Template" in _properties.LocationTemplate) && _properties.LocationTemplate.Template != null
                && _properties.LocationTemplate.Template.len() > 0
                && _properties.LocationTemplate.Template[0] == "tactical.pale_crusader_hq"
                && ("PaleCrusaderBossTracks" in ::Const.Music))
            {
                _properties.Music = ::Const.Music.PaleCrusaderBossTracks;
            }
        }
        catch (e) {}
        return __original(_properties, _isPlayerInitiated, _isCombatantsVisible, _allowFormationPicking);
    };

    q.getLocalCombatProperties = @(__original) function( _pos, _ignoreNoEnemies = false )
    {
        local props = __original(_pos, _ignoreNoEnemies);
        if (props != null && S.isCrusadersEnabled())
        {
            local crusaders = S.getCrusaderFaction();
            if (crusaders != null)
            {
                local hasInq = false;
                local hasCrusader = false;
                foreach (p in props.Parties)
                {
                    if (p == null || ::MSU.isNull(p))
                        continue;
                    if (p.getFaction() == crusaders.getID())
                    {
                        hasCrusader = true;
                        if (p.getFlags().has("PaleInquisitionSquad"))
                            hasInq = true;
                    }
                }
                if (hasInq)
                    props.PaleInquisitionFight <- true;
                local isHQ = false;
                try
                {
                    if (("LocationTemplate" in props) && props.LocationTemplate != null
                        && ("Template" in props.LocationTemplate) && props.LocationTemplate.Template != null
                        && props.LocationTemplate.Template.len() > 0
                        && props.LocationTemplate.Template[0] == "tactical.pale_crusader_hq")
                        isHQ = true;
                }
                catch (eHQ) {}
                if (isHQ && ("PaleCrusaderBossTracks" in ::Const.Music))
                    props.Music = ::Const.Music.PaleCrusaderBossTracks;
                else if (hasCrusader && (props.Music == null || props.Music.len() == 0))
                    props.Music = ("PaleCrusaderTracks" in ::Const.Music) ? ::Const.Music.PaleCrusaderTracks : ::Const.Music.NobleTracks;
            }
        }
        return props;
    };
});

// Track defeating 2 Inquisition squads when Option B was chosen -> auto-reveal Crusader HQ from captured edict dispatches!
// Also attach "圣廷祝圣结界" and exact HQ garrison specializations when entering "tactical.pale_crusader_hq".
mod.hook("scripts/states/tactical_state", function(q)
{
    q.initMap = @(__original) function()
    {
        if ("resetCrusaderAuxBattleBanners" in S)
            S.resetCrusaderAuxBattleBanners();
        __original();
        local isHQ = false;
        try
        {
            if (this.m.StrategicProperties != null && ("LocationTemplate" in this.m.StrategicProperties)
                && this.m.StrategicProperties.LocationTemplate != null
                && ("Template" in this.m.StrategicProperties.LocationTemplate)
                && this.m.StrategicProperties.LocationTemplate.Template.len() > 0
                && this.m.StrategicProperties.LocationTemplate.Template[0] == "tactical.pale_crusader_hq")
            {
                isHQ = true;
            }
        }
        catch (e) {}
        if (!isHQ && ("ActiveHQBattle" in S) && S.ActiveHQBattle)
            isHQ = true;
        S.ActiveHQBattle <- false;

        if (!isHQ || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;

        local oathScripts = [
            "scripts/skills/traits/crusader_oaths/pale_co_righteousness_trait",
            "scripts/skills/traits/crusader_oaths/pale_co_fortification_trait",
            "scripts/skills/traits/crusader_oaths/pale_co_wrath_trait",
            "scripts/skills/traits/crusader_oaths/pale_co_distinction_trait"
        ];
        local oathIdx = 0;
        local whIdx = 0;

        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isAlliedWithPlayer())
                continue;
            if (!a.getSkills().hasSkill("effects.pale_crusader_hq_sanctuary"))
                a.getSkills().add(::new("scripts/skills/effects/pale_crusader_hq_sanctuary_effect"));

            local et = a.getType();
            if (et == ::Const.EntityType.PaleCrusaderPaladin)
            {
                // Ensure all 4 HQ T3 Paladins form the shieldwall frontline!
                if (a.getOffhandItem() == null || !a.getOffhandItem().isItemType(::Const.Items.ItemType.Shield))
                {
                    local mh = a.getMainhandItem();
                    if (mh != null && mh.isItemType(::Const.Items.ItemType.TwoHanded))
                    {
                        a.getItems().unequip(mh);
                        a.getItems().equip(::new("scripts/items/weapons/pale_crusader_sword"));
                    }
                    a.getItems().equip(::new("scripts/items/shields/pale_crusader_kite_shield"));
                    a.getSkills().add(::new("scripts/skills/perks/perk_shield_expert"));
                }
            }
            else if (et == ::Const.EntityType.PaleCrusaderOathbringer)
            {
                // Preserve Champion Oathbringer's miniboss oath, while ensuring the 4 regular HQ Oathbringers carry the 4 distinct Crusader Oaths!
                if (!a.getSkills().hasSkill("racial.champion"))
                {
                    foreach (oid in ["trait.pale_co_righteousness", "trait.pale_co_fortification", "trait.pale_co_wrath", "trait.pale_co_honor", "trait.pale_co_valor", "trait.pale_co_endurance", "trait.pale_co_distinction"])
                        a.getSkills().removeByID(oid);
                    local targetOath = oathScripts[oathIdx % oathScripts.len()];
                    ++oathIdx;
                    a.getSkills().add(::new(targetOath));
                }
            }
            else if (et == ::Const.EntityType.PaleCrusaderWitchHunter)
            {
                // Split the 4 HQ Witch Hunters cleanly into 2 Crossbow + 2 Melee!
                local wantXbow = (whIdx % 2) == 0;
                ++whIdx;
                local curMh = a.getMainhandItem();
                local hasXbow = curMh != null && curMh.isItemType(::Const.Items.ItemType.RangedWeapon);
                if (wantXbow != hasXbow)
                {
                    foreach (it in clone a.getItems().getAllItems())
                        if (it.getCurrentSlotType() == ::Const.ItemSlot.Bag)
                            a.getItems().removeFromBag(it);
                        else
                            a.getItems().unequip(it);
                    a.m.ForceCrossbowMode = wantXbow;
                    a.assignRandomEquipment();
                }
            }
            a.setDirty(true);
        }
    };

    q.onBattleEnded = @(__original) function( ... )
    {
        local wasInq = this.m.StrategicProperties != null && ("PaleInquisitionFight" in this.m.StrategicProperties) && this.m.StrategicProperties.PaleInquisitionFight;
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        local playerWon = false;
        try { playerWon = ::World.Statistics.getFlags().getAsInt("LastCombatResult") == 1; } catch (e) { playerWon = false; }
        if (wasInq && playerWon && S.isCrusadersEnabled())
        {
            local kills = S.get("InquisitionDefeated") + 1;
            S.set("InquisitionDefeated", kills);
            if ("FH" in S && S.FH.Ready) S.FH.opinion("hunter."+kills,"hunt");
            if (kills >= 2)
            {
                local hq = S.findCrusaderHQ();
                if (hq != null && !hq.isDiscovered())
                {
                    hq.setDiscovered(true);
                    try { ::World.uncoverFogOfWar(hq.getTile().Pos, 500.0); } catch (e2) {}
                }
            }
        }
        return ret;
    };
});

// ---------------- Near-Camp Town Garrison & Patrol Detachments (10%-25% Crusaders) ----------------
// Matches findCrusaderCampTile near-town rings (Outpost 6-9, Bastion 8-11, HQ <=12); distant towns & frontier camps do not trigger.
S.CrusaderTownSupportRange <- { Outpost = 9, Bastion = 11, HQ = 12 };
S.CrusaderDetachmentHooksInstalled <- false;

S.isEligibleCrusaderSupportTown <- function( _town )
{
    if (!this.isCrusadersEnabled() || !this.isNorthernHumanTown(_town))
        return false;
    if ("FH" in this && this.FH.Enabled && this.FH.D!=null && this.FH.on("CrusaderLink"))
    {
        local owner=_town.getOwner();
        if (owner==null || owner.isNull() || this.FH.inRift(owner.getID())) return false;
    }
    try
    {
        if (_town.getFlags().get("IsMainBase"))
            return false;
    }
    catch (e) {}
    try
    {
        if (("Conquest" in ::getroottable()) && ::Conquest != null && ("isOwnedByPlayer" in ::Conquest) && ::Conquest.isOwnedByPlayer(_town))
            return false;
    }
    catch (e2) {}
    return true;
};

S.findNearbyCrusaderCampForTown <- function( _town )
{
    if (!this.isEligibleCrusaderSupportTown(_town))
        return null;
    local townTile = null;
    try { townTile = _town.getTile(); } catch (e) { townTile = null; }
    if (townTile == null)
        return null;
    local locations = null;
    try { locations = ::World.EntityManager.getLocations(); } catch (e2) { locations = null; }
    if (locations == null)
        return null;

    local best = null;
    local bestDist = 9999;
    foreach (loc in locations)
    {
        if (loc == null || ::MSU.isNull(loc) || !loc.isAlive())
            continue;
        local tid = "";
        try { tid = loc.getTypeID(); } catch (e3) { tid = ""; }
        local maxRange = -1;
        local isBastion = false;
        local isHQ = false;
        if (tid == "location.pale_crusader_outpost")
            maxRange = this.CrusaderTownSupportRange.Outpost;
        else if (tid == "location.pale_crusader_bastion")
        {
            maxRange = this.CrusaderTownSupportRange.Bastion;
            isBastion = true;
        }
        else if (tid == "location.pale_crusader_hq")
        {
            maxRange = this.CrusaderTownSupportRange.HQ;
            isHQ = true;
        }
        if (maxRange < 0)
            continue;
        local d = loc.getTile().getDistanceTo(townTile);
        if (d <= maxRange && d < bestDist)
        {
            bestDist = d;
            best = { Camp = loc, Dist = d, IsBastion = isBastion, IsHQ = isHQ };
        }
    }
    return best;
};

S.findOriginSupportTownNearTile <- function( _tile, _maxDist = 2 )
{
    if (_tile == null || !("EntityManager" in ::World) || ::World.EntityManager == null)
        return null;
    local settlements = null;
    try { settlements = ::World.EntityManager.getSettlements(); } catch (e) { settlements = null; }
    if (settlements == null)
        return null;

    local best = null;
    local bestDist = _maxDist + 1;
    foreach (s in settlements)
    {
        if (!this.isEligibleCrusaderSupportTown(s))
            continue;
        local d = s.getTile().getDistanceTo(_tile);
        if (d <= _maxDist && d < bestDist)
        {
            bestDist = d;
            best = s;
        }
    }
    return best;
};

S.computeCrusaderDetachmentCount <- function( _total )
{
    if (_total <= 2)
        return 0;
    if (_total == 3)
        return ::Math.rand(1, 100) <= 50 ? 1 : 0;
    local minC = ::Math.max(1, ::Math.ceil(_total * 0.10).tointeger());
    local maxC = ::Math.max(minC, ::Math.floor(_total * 0.25).tointeger());
    return ::Math.rand(minC, maxC);
};

S.buildCrusaderDetachmentPool <- function( _resources, _nearInfo )
{
    local pool = [];
    local T = ::Const.World.Spawn.Troops;
    local stage = this.crusaderStage();
    local hasStrongCamp = _nearInfo != null && (_nearInfo.IsBastion || _nearInfo.IsHQ);
    foreach (k in ["PaleCrusaderMonk", "PaleCrusaderWitchHunter"])
    {
        if (k in T)
            pool.push({ Key = k, Type = T[k], Cap = 99 });
    }
    if ((_resources >= 150 || stage >= 1) && ("PaleCrusaderBattleMonk" in T))
        pool.push({ Key = "PaleCrusaderBattleMonk", Type = T.PaleCrusaderBattleMonk, Cap = 99 });
    if (_resources >= 180 || hasStrongCamp)
    {
        if ("PaleCrusaderPaladin" in T)
            pool.push({ Key = "PaleCrusaderPaladin", Type = T.PaleCrusaderPaladin, Cap = 99 });
        if ("PaleCrusaderPriest" in T)
            pool.push({ Key = "PaleCrusaderPriest", Type = T.PaleCrusaderPriest, Cap = 1 });
    }
    if (_resources >= 220 && (stage >= 1 || hasStrongCamp) && ("PaleCrusaderOathbringer" in T))
        pool.push({ Key = "PaleCrusaderOathbringer", Type = T.PaleCrusaderOathbringer, Cap = 99 });
    if (_resources >= 330 && stage >= 1 && hasStrongCamp && ("PaleCrusaderPaladinExemplar" in T))
        pool.push({ Key = "PaleCrusaderPaladinExemplar", Type = T.PaleCrusaderPaladinExemplar, Cap = 1 });
    return pool;
};

S.isNonMilitaryOrExcludedParty <- function( _partyList, _troops )
{
    if (_partyList != null && ("World" in ::getroottable()) && ::World != null && ("Spawn" in ::Const.World))
    {
        local Sp = ::Const.World.Spawn;
        foreach (k in ["Caravan", "NobleCaravan", "SouthernCaravan", "Peasants", "PeasantsSouthern", "Refugees"])
        {
            if ((k in Sp) && Sp[k] == _partyList)
                return true;
        }
    }
    if (_troops != null)
    {
        foreach (e in _troops)
        {
            if (e == null || !("Script" in e) || typeof e.Script != "string")
                continue;
            local sc = e.Script;
            if (sc.find("caravan_donkey") != null || sc.find("caravan_hand") != null || sc.find("/peasant") != null || sc.find("/slave") != null)
                return true;
        }
    }
    return false;
};

S.pickSwappableTownTroopIndices <- function( _troops, _enemyFactionFilter = null )
{
    local primary = [];
    local fallback = [];
    if (_troops == null)
        return { Primary = primary, Fallback = fallback };
    for (local i = 0; i < _troops.len(); ++i)
    {
        local e = _troops[i];
        if (e == null || typeof e != "table" || "FH_UnitUID" in e)
            continue;
        if (_enemyFactionFilter != null && (!("Faction" in e) || e.Faction != _enemyFactionFilter))
            continue;
        local variant = ("Variant" in e && e.Variant != null) ? e.Variant : 0;
        if (variant > 0)
            continue;
        local sc = ("Script" in e && typeof e.Script == "string") ? e.Script : "";
        if (sc.find("pale_crusader_") != null)
            continue;
        if (sc.find("rf_marshal") != null || sc.find("/noble") != null)
            continue;
        fallback.push(i);
        if (sc.find("rf_herald") == null && sc.find("militia_captain") == null && sc.find("standard_bearer") == null && sc.find("/knight") == null)
            primary.push(i);
    }
    return { Primary = primary, Fallback = fallback };
};

S.pickCrusaderFromDetachmentPool <- function( _pool, _pickedCounts )
{
    local avail = [];
    foreach (item in _pool)
    {
        local cur = (item.Key in _pickedCounts) ? _pickedCounts[item.Key] : 0;
        if (cur < item.Cap)
            avail.push(item);
    }
    if (avail.len() == 0)
        return null;
    local chosen = avail[::Math.rand(0, avail.len() - 1)];
    if (chosen.Key in _pickedCounts)
        _pickedCounts[chosen.Key] += 1;
    else
        _pickedCounts[chosen.Key] <- 1;
    return chosen.Type;
};

S.injectCrusaderDetachmentIntoParty <- function( _worldParty, _partyList, _resources )
{
    if (!this.isCrusadersEnabled() || _worldParty == null || ::MSU.isNull(_worldParty) || !::isKindOf(_worldParty, "party"))
        return 0;
    try
    {
        if (_worldParty.getFlags().has("PaleCrusaderDetachment") || _worldParty.getFlags().has("FH_RosterID"))
            return 0;
    }
    catch (e) {}

    local fac = null;
    try { fac = ::World.FactionManager.getFaction(_worldParty.getFaction()); } catch (e2) { fac = null; }
    if (fac == null)
        return 0;
    local ft = fac.getType();
    if (ft != ::Const.FactionType.NobleHouse && ft != ::Const.FactionType.Settlement)
        return 0;

    local troops = null;
    try { troops = _worldParty.getTroops(); } catch (e3) { troops = null; }
    if (troops == null || troops.len() < 3 || this.isNonMilitaryOrExcludedParty(_partyList, troops))
        return 0;

    local originTown = this.findOriginSupportTownNearTile(_worldParty.getTile(), 2);
    if (originTown == null)
        return 0;
    local nearInfo = this.findNearbyCrusaderCampForTown(originTown);
    if (nearInfo == null)
        return 0;

    local existingCrus = 0;
    foreach (e in troops)
    {
        if (e != null && ("Script" in e) && typeof e.Script == "string" && e.Script.find("pale_crusader_") != null)
            ++existingCrus;
    }
    local targetTotal = this.computeCrusaderDetachmentCount(troops.len());
    local toSwap = targetTotal - existingCrus;
    if (toSwap <= 0)
        return 0;

    local pool = this.buildCrusaderDetachmentPool(_resources, nearInfo);
    if (pool.len() == 0)
        return 0;

    local pickedCounts = {};
    local stage = this.crusaderStage();
    local bonusChamp = stage >= 1 ? 10 : 0;
    local swapped = 0;
    for (local s = 0; s < toSwap; ++s)
    {
        local idxs = this.pickSwappableTownTroopIndices(troops, null);
        local cands = idxs.Primary.len() > 0 ? idxs.Primary : idxs.Fallback;
        if (cands.len() == 0)
            break;
        local chosenType = this.pickCrusaderFromDetachmentPool(pool, pickedCounts);
        if (chosenType == null)
            break;
        local rmIdx = cands[::Math.rand(0, cands.len() - 1)];
        troops.remove(rmIdx);
        ::Const.World.Common.addTroop(_worldParty, { Type = chosenType }, false, bonusChamp);
        ++swapped;
    }

    if (swapped > 0)
    {
        try { _worldParty.getFlags().set("PaleCrusaderDetachment", true); } catch (e4) {}
        this.promoteWitchHunterChampsInTroops(_worldParty);
        try { _worldParty.updateStrength(); } catch (e5) {}
    }
    return swapped;
};

S.injectCrusaderDetachmentIntoAssaultEntities <- function( _entities, _town )
{
    if (!this.isCrusadersEnabled() || _entities == null || _town == null)
        return 0;
    local nearInfo = this.findNearbyCrusaderCampForTown(_town);
    if (nearInfo == null)
        return 0;

    local enemyList = [];
    local existingCrus = 0;
    foreach (e in _entities)
    {
        if (e == null || typeof e != "table" || !("Faction" in e) || e.Faction != ::Const.Faction.Enemy)
            continue;
        enemyList.push(e);
        if (("Script" in e) && typeof e.Script == "string" && e.Script.find("pale_crusader_") != null)
            ++existingCrus;
    }
    if (enemyList.len() < 3 || this.isNonMilitaryOrExcludedParty(null, enemyList))
        return 0;

    local resources = 180.0;
    try
    {
        if (("Conquest" in ::getroottable()) && ::Conquest != null && ("getGarrisonStrength" in ::Conquest))
            resources = ::Conquest.getGarrisonStrength(_town);
        else
            resources = _town.getResources() * 1.5;
    }
    catch (e) { resources = 180.0; }

    local targetTotal = this.computeCrusaderDetachmentCount(enemyList.len());
    local toSwap = targetTotal - existingCrus;
    if (toSwap <= 0)
        return 0;

    local pool = this.buildCrusaderDetachmentPool(resources, nearInfo);
    if (pool.len() == 0)
        return 0;

    local pickedCounts = {};
    local stage = this.crusaderStage();
    local bonusChamp = stage >= 1 ? 10 : 0;
    local swapped = 0;
    for (local s = 0; s < toSwap; ++s)
    {
        local idxs = this.pickSwappableTownTroopIndices(_entities, ::Const.Faction.Enemy);
        local cands = idxs.Primary.len() > 0 ? idxs.Primary : idxs.Fallback;
        if (cands.len() == 0)
            break;
        local chosenType = this.pickCrusaderFromDetachmentPool(pool, pickedCounts);
        if (chosenType == null)
            break;
        local swapIdx = cands[::Math.rand(0, cands.len() - 1)];
        local holder = {
            m = { Troops = [] },
            function getTroops() { return this.m.Troops; },
            function getFaction() { return ::Const.Faction.Enemy; }
        };
        ::Const.World.Common.addTroop(holder, { Type = chosenType }, false, bonusChamp);
        if (holder.m.Troops.len() == 0)
            break;
        local newUnit = holder.m.Troops[0];
        newUnit.Party <- null;
        newUnit.Faction <- ::Const.Faction.Enemy;
        _entities[swapIdx] = newUnit;
        ++swapped;
    }
    return swapped;
};

S.installCrusaderDetachmentHooks <- function()
{
    if (this.CrusaderDetachmentHooksInstalled)
        return;
    if (!("World" in ::Const) || !("Common" in ::Const.World) || !("assignTroops" in ::Const.World.Common))
        return;
    this.CrusaderDetachmentHooksInstalled = true;
    local origAssignTroops = ::Const.World.Common.assignTroops;
    ::Const.World.Common.assignTroops = function( _worldParty, _partyList, _resources, _minibossify = 0, _weightMode = 1 )
    {
        local ret = origAssignTroops.call(this, _worldParty, _partyList, _resources, _minibossify, _weightMode);
        try
        {
            if (::PaleSovereign.isCrusadersEnabled())
                ::PaleSovereign.injectCrusaderDetachmentIntoParty(_worldParty, _partyList, _resources);
        }
        catch (e) {}
        return ret;
    };
};

mod.hookTree("scripts/entity/world/settlement", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        try
        {
            if (S.isCrusadersEnabled())
            {
                local nearInfo = S.findNearbyCrusaderCampForTown(this);
                if (nearInfo != null)
                {
                    ret.push({
                        id = 78,
                        type = "text",
                        icon = "ui/icons/special.png",
                        text = "邻近" + nearInfo.Camp.getName() + "：城防驻军与新派巡逻队编入 10%–25% 净世圣教军协防"
                    });
                }
            }
        }
        catch (e) {}
        return ret;
    };
});

// Stronghold final-wave integration: in Stage 1+, human final-wave attackers can be led by Pale Crusader elites.
if ("spawnCastleAttackers" in S)
{
    local baseSpawnCastleAttackers = S.spawnCastleAttackers;
    S.spawnCastleAttackers = function( _contract )
    {
        local totalWaves = ("castleTotalWaves" in this) ? this.castleTotalWaves(_contract) : 3;
        local waveNum = ::Math.max(1, totalWaves - _contract.m.AttacksRemaining + 1);
        local isFinalWave = _contract.m.AttacksRemaining == 1;
        baseSpawnCastleAttackers.call(this, _contract);
        if (isFinalWave && this.isCrusadersEnabled() && this.crusaderStage() >= 1
            && _contract.m.Target != null && !_contract.m.Target.isNull() && ::Math.rand(1, 100) <= 65)
        {
            local party = _contract.m.Target.get();
            local T = ::Const.World.Spawn.Troops;
            if (party != null && ("PaleCrusaderPaladin" in T))
            {
                ::Const.World.Common.addTroop(party, { Type = T.PaleCrusaderPaladin }, false, 15);
                ::Const.World.Common.addTroop(party, { Type = T.PaleCrusaderPriest }, false, 0);
                ::Const.World.Common.addTroop(party, { Type = T.PaleCrusaderWitchHunter }, false, 0);
                party.setDescription("由圣教军圣骑士、牧师与猎巫人领衔的" + (totalWaves > 1 ? ("第" + waveNum + "波") : "") + "古堡讨伐联军。");
                party.updateStrength();
            }
        }
    };
}
