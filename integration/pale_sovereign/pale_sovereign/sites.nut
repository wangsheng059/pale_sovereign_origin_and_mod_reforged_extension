local S = ::PaleSovereign;

S.isAncientSite <- function( _location )
{
    local name = ::IO.scriptFilenameByHash(_location.ClassNameHash);
    return name != null && (name.find("ancient_") != null || name.find("undead_graveyard") != null
        || name.find("undead_crypt") != null || name.find("undead_ruin") != null || name.find("undead_tomb") != null);
};

// 飞升仪式要求通关的传奇地点（按地点脚本名；狩猎场另外认击杀伊吉罗克），首次通关得 2 枚古代魂玉
S.LegendSites <- {
    tundra_elk_location = "Hunt",
    goblin_city_location = "Goblin",
    unique_goblin_city_location = "Goblin",
    black_monolith_location = "Monolith",
    undead_monolith_location = "Monolith"
};

// 其余传奇地点（冰洞/疯子、废弃村庄/血肉村、女巫小屋、水磨坊、沉没图书馆、海妖、黑金字塔、达库尔大祭祀场等），首次通关/完成得 1 枚古代魂玉
S.MinorLegendSites <- {
    icy_cave_location = "IcyCave",
    abandoned_village_location = "AbandonedVillage",
    witch_hut_location = "WitchHut",
    waterwheel_location = "Waterwheel",
    sunken_library_location = "SunkenLibrary",
    kraken_cult_location = "Kraken",
    black_pyramid_location = "BlackPyramid",
    cultist_legendary_location = "CultistCamp",
    fountain_of_youth_location = "FountainOfYouth",
    ancient_statue_location = "AncientStatue",
    ancient_temple_location = "AncientTemple",
    ancient_watchtower_location = "AncientWatchtower",
    artifact_reliquary_location = "ArtifactReliquary",
    land_ship_location = "LandShip",
    meteorite_location = "Meteorite",
    oracle_location = "Oracle",
    unhold_graveyard_location = "UnholdGraveyard",
    vulcano_location = "Vulcano"
};

S.LegendCombatIDs <- {
    HuntingGround = ["major", "Hunt"],
    GoblinCity = ["major", "Goblin"],
    BlackMonolith = ["major", "Monolith"],
    IcyCave = ["minor", "IcyCave"],
    AbandonedVillage = ["minor", "AbandonedVillage"],
    WitchHut = ["minor", "WitchHut"],
    Watermill = ["minor", "Waterwheel"],
    Waterwheel = ["minor", "Waterwheel"],
    SunkenLibrary = ["minor", "SunkenLibrary"],
    Kraken = ["minor", "Kraken"],
    BlackPyramid = ["minor", "BlackPyramid"]
};

S.recordLegend <- function( _location )
{
    if (!this.isActive() || _location == null)
        return;
    local script = ::IO.scriptFilenameByHash(_location.ClassNameHash);
    if (script == null)
        return;
    local fileName = this.scriptBase(script);
    if (fileName in this.LegendSites)
    {
        this.markLegend(this.LegendSites[fileName]);
        return;
    }
    if (fileName in this.MinorLegendSites)
    {
        this.markMinorLegend(this.MinorLegendSites[fileName]);
        return;
    }
    // Generic fallback for any other legendary/unique non-stronghold location cleared by the player.
    if (fileName.find("stronghold_") == 0)
        return;
    local isLegendary = script.find("locations/legendary/") != null;
    if (!isLegendary)
    {
        try
        {
            isLegendary = ("LocationType" in _location.m)
                && (_location.m.LocationType & ::Const.World.LocationType.Unique) != 0
                && !("SettlementType" in _location.m);
        }
        catch (e)
        {
            isLegendary = false;
        }
    }
    if (isLegendary)
        this.markMinorLegend(fileName);
};

// 飞升要求的 3 处传奇地点（首次通关）固定得 2 枚古代魂玉
S.markLegend <- function( _key )
{
    if (!this.isActive() || this.get("Legend." + _key) != 0)
        return;
    this.set("Legend." + _key, 1);
    this.pendingItem("misc/pale_jade_item", 2);
};

// 其余传奇地点（首次通关/完成）固定得 1 枚古代魂玉
S.markMinorLegend <- function( _key )
{
    if (!this.isActive() || this.get("LegendMinor." + _key) != 0)
        return;
    this.set("LegendMinor." + _key, 1);
    this.pendingItem("misc/pale_jade_item", 1);
};

S.siteKey <- function( _tile )
{
    return "Site." + _tile.SquareCoords.X + "." + _tile.SquareCoords.Y + ".";
};

S.registerSite <- function( _tile, _kind, _name, _supply, _cleared )
{
    local key = this.siteKey(_tile);
    if (this.get(key + "Kind") == 0)
    {
        this.set(key + "Kind", _kind);
        this.set(key + "Name", _name);
        this.set(key + "Supply", _supply);
    }
    if (_cleared)
        this.set(key + "Cleared", 1);
};

S.localSite <- function( _kind = 0, _cleared = false )
{
    local feet = ::World.State.getPlayer().getTile();
    local tiles = [feet];
    tiles.extend(this.area(feet).slice(1));
    for (local i = 1; i < tiles.len(); ++i)
    {
        // Include neighbouring tiles even when the cleared location was removed by the engine.
        local tile = tiles[i];
        if (feet.getDistanceTo(tile) != 1)
            break;
        foreach (near in this.area(tile))
        {
            if (feet.getDistanceTo(near) == 2 && tiles.find(near) == null)
                tiles.push(near);
        }
    }
    foreach (tile in tiles)
    {
        local key = this.siteKey(tile);
        local kind = this.get(key + "Kind");
        if (kind == 0 || (_kind != 0 && _kind != kind) || (_cleared && this.get(key + "Cleared") == 0))
            continue;
        return { Key = key, Kind = kind, Name = ::World.Flags.get("Pale." + key + "Name") };
    }
    return null;
};

S.revealAncient <- function( _elite = false, _fresh = false, _focus = true )
{
    local feet = ::World.State.getPlayer().getTile();
    local nearest = null;
    local distance = 100000;
    foreach (loc in ::World.EntityManager.getLocations())
    {
        if (loc == null || !loc.isAlive() || !this.isAncientSite(loc) || (_fresh && (loc.isDiscovered() || loc.getFlags().has("PaleRangerLead"))))
            continue;
        local tile = loc.getTile();
        local d = feet.getDistanceTo(tile);
        if (d < distance && !loc.getFlags().has("PaleEliteLead") && this.get(this.siteKey(tile) + "Inspected") == 0)
        {
            nearest = loc;
            distance = d;
        }
    }
    if (nearest == null)
        return null;
    nearest.setDiscovered(true);
    if (_focus)
        this.focusLocation(nearest);
    this.LastRevealedTile = nearest.getTile().SquareCoords;
    this.registerSite(nearest.getTile(), 1, nearest.getName(), 4, false);
    if (_elite || this.oath() == this.Oath.Champion)
        nearest.getFlags().set("PaleEliteLead", true);
    if (_fresh)
        nearest.getFlags().set("PaleRangerLead", true);
    return nearest.getName();
};

S.LastRevealedTile <- null;

// 按格子坐标找回地点（用于事件稍后再移镜头）
S.locationAt <- function( _x, _y )
{
    foreach (loc in ::World.EntityManager.getLocations())
    {
        if (loc == null || !loc.isAlive())
            continue;
        local c = loc.getTile().SquareCoords;
        if (c.X == _x && c.Y == _y)
            return loc;
    }
    return null;
};

// 1.6.20 揭开周围的战争迷雾并把大地图镜头移到地点上（原版藏宝图事件的做法）
S.focusLocation <- function( _location )
{
    try { ::World.uncoverFogOfWar(_location.getTile().Pos, 500.0); } catch (e) {}
    try { ::World.getCamera().moveTo(_location); } catch (e) { ::logError("[PaleSovereign] 镜头移动: " + e); }
};

S.populateEliteLead <- function( _location )
{
    local flags = _location.getFlags();
    if (!flags.has("PaleEliteLead") || flags.has("PaleEliteSeen") || _location.getTroops().len() == 0)
        return;
    local hasElite = false;
    foreach (troop in _location.getTroops())
    {
        if (this.isTameEliteScript(troop.Script))
        {
            hasElite = true;
            break;
        }
    }
    if (!hasElite)
        ::Const.World.Common.addTroop(_location, { Type = ::Const.World.Spawn.Troops.RF_SkeletonMediumElite }, false);
    flags.set("PaleEliteSeen", true);
};

S.inspectAncient <- function( _site )
{
    if (this.get(_site.Key + "Inspected") != 0)
        return "营地已勘察过这处遗址。";
    local pet = this.mainPet();
    local starter = pet != null && pet.m.PaleID == this.get("StarterID");
    if (this.oath() == this.Oath.Champion && starter && this.get("BannerEvent") == 0)
        return null;

    if (this.oath() == this.Oath.Champion)
    {
        // 魂玉 30%、锁链 60%、其余是陪葬的古钱；掘墓人首领 2 级各 +20 个百分点（50% / 80%）
        local roll = ::Math.rand(1, 100);
        local found = null;
        local scout = this.followerRank("gravekeeper") >= 2;
        local jade = roll <= (scout ? 50 : 30);
        local chain = roll > (scout ? 20 : 40);
        if (jade || chain)
        {
            local needed = jade && chain ? 2 : 1;
            if (::World.Assets.getStash().getNumberOfEmptySlots() < needed)
                return "仓库没有足够的空位，石棺里的东西仍留在遗址里。";
            if (jade)
                this.addMaterials("jade", 1);
            if (chain)
                this.addMaterials("chain", 1);
            found = jade && chain ? "撬开石棺，同时取出古代魂玉和缚魂锁链。"
                : jade ? "撬开石棺，从中取出一枚冰冷的古代魂玉。" : "撬开石棺，从枯骨的腕间解下一条尚能使用的缚魂锁链。";
        }
        else
        {
            local coins = ::Math.rand(200, 300);
            ::World.Assets.addMoney(coins);
            found = "撬开石棺，里面只剩一些陪葬的古钱，折合 " + coins + " 克朗。";
        }
        this.set(_site.Key + "Inspected", 1);
        local lead = this.revealAncient();
        return found + (lead == null ? "" : "墓砖上的残缺铭文指向了 " + lead + "。");
    }

    if (this.oath() == this.Oath.Scourge)
    {
        local before = this.get("Reserve");
        local supply = this.get(_site.Key + "Supply");
        if (this.get(_site.Key + "Kind") == 2)
            supply = (supply / 2).tointeger();
        this.changeReserve(supply);
        this.set(_site.Key + "Inspected", 1);
        local text = "清点地宫角落后，从遗址中回收了 " + (this.get("Reserve") - before) + " 点防腐尸骸。库存 " + before + " → " + this.get("Reserve") + "。";
        local ruins = this.get(_site.Key + "Kind") == 1;
        local scout = this.followerRank("gravekeeper") >= 2;
        if (ruins && ::Math.rand(1, 100) <= (scout ? 30 : 10))
        {
            this.pendingItem("misc/pale_jade_item");
            text += "盗墓贼还从裹尸布里摸到一枚古代魂玉。";
        }
        if (ruins && scout && ::Math.rand(1, 100) <= 20)
        {
            this.pendingItem("misc/pale_chain_item");
            text += "石棺里还留着一条缚魂锁链。";
        }
        return text;
    }
    return "立誓后可勘察这处遗址。";
};

// 1.6.21 头衔各扩充到 15 个以上；骷髅弓手单独一组
S.SkeletonTitles <- ["盐封骷髅", "铜索枯骨", "墓穴哨兵", "锈刃骸骨", "无名骨卒", "荒冢白骨", "古墓卫卒", "帝国残兵", "长墙戍卒", "黄沙枯骨", "碎盾骨兵", "墓道守者", "铁箍骸骨", "魂火骨卒", "旧朝遗骨", "残甲骷髅", "墓土白骨", "沉睡军团"];
S.ArcherTitles <- ["骨弦射手", "墓穴弓卒", "空眶神射", "荒冢弓骸", "白骨箭手", "长墙弓骨", "冷火射手", "无名弓兵", "古墓猎骨", "铜索弓手", "残弓枯骨", "骨羽射手", "夜望弓骸", "沉默箭骨", "旧朝弓卒", "盐封弩手"];
S.ZombieTitles <- ["缝合行尸", "盐渍尸卒", "腐土力士", "裹尸重步", "僵步死士", "墓泥行尸", "黑线尸兵", "无名死者", "盐棺归人", "腐肉盾卫", "沉默尸奴", "乱葬岗客", "铁颚死士", "冻土尸卒", "旧坟苦力", "缝尸残兵", "灰皮行尸", "麻布尸卫"];

S.revealLegendarySites <- function()
{
    foreach (site in ::World.EntityManager.getLocations())
    {
        if (site == null || !site.isAlive())
            continue;
        local name = this.scriptBase(::IO.scriptFilenameByHash(site.ClassNameHash));
        if (name in this.LegendSites && (site.m.LocationType & ::Const.World.LocationType.Unique) != 0
            && this.get("Legend." + this.LegendSites[name]) == 0)
            site.setDiscovered(true);
    }
};

S.recruitCost <- function()
{
    return this.ambitionDone("ranks_of_dead") ? 2 : 3;
};

S.canRecruitUndead <- function( _site, _price = 0 )
{
    local limit = this.permanentUndeadLimit();
    local price = _price > 0 ? _price : this.recruitCost();
    return (_site == null || this.get(_site.Key + "Recruited") == 0)
        && this.get("Reserve") >= price && price > 0 && (limit == null || this.undead().len() < limit)
        && ::World.getPlayerRoster().getSize() < ::World.Assets.getBrothersMax();
};

// _kind："skeleton" / "archer" / "zombie"（旧调用传 true / false 也认）；属性、天赋星和特质见 undead_recruits.nut
S.recruitUndead <- function( _site, _kind, _price = 0, _levels = 0 )
{
    if (!this.canRecruitUndead(_site, _price))
        return false;
    local bro = this.createUndead(_kind);
    this.changeReserve(-(_price > 0 ? _price : this.recruitCost()));
    if (_site != null)
        this.set(_site.Key + "Recruited", 1);
    if (_levels > 0)
        this.castleTrain(bro, _levels);
    ::World.Assets.updateFormation(true);
    return true;
};

S.nearTown <- function( _range, _smith = false )
{
    local feet = ::World.State.getPlayer().getTile();
    local nearest = null;
    local distance = _range + 1;
    foreach (town in ::World.EntityManager.getSettlements())
    {
        if (town == null || !town.isAlive())
            continue;
        local faction = ::World.FactionManager.getFaction(town.getFaction());
        if (faction != null && faction.getType() == ::Const.FactionType.Player)
            continue;
        if (_smith && !town.hasBuilding("building.weaponsmith") && !town.hasBuilding("building.weaponsmith_oriental")
            && !town.hasBuilding("building.armorsmith") && !town.hasBuilding("building.armorsmith_oriental"))
            continue;
        local d = feet.getDistanceTo(town.getTile());
        if (d < distance)
        {
            nearest = town;
            distance = d;
        }
    }
    return nearest;
};

S.worldHours <- function()
{
    local time = ::World.getTime();
    return time.Days * 24 + time.Hours;
};

S.terrainForCrown <- function()
{
    local terrain = ::World.State.getPlayer().getTile().Type;
    return this.localSite(1) != null || terrain == ::Const.World.TerrainType.Mountains || terrain == ::Const.World.TerrainType.Desert;
};

S.startPatrolFight <- function()
{
    local props = ::World.State.getLocalCombatProperties(::World.State.getPlayer().getPos());
    props.CombatID = "PaleLantern";
    props.Entities = [];
    foreach (troop in [::Const.World.Spawn.Troops.Militia, ::Const.World.Spawn.Troops.Militia, ::Const.World.Spawn.Troops.MilitiaVeteran])
    {
        local enemy = clone troop;
        enemy.Faction <- ::Const.Faction.Enemy;
        props.Entities.push(enemy);
    }
    ::World.State.startScriptedCombat(props, false, false, true);
};
