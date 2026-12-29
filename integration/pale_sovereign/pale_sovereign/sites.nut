local S = ::PaleSovereign;

S.isNormalWildCamp <- function( _location )
{
    if (_location == null)
        return false;
    try
    {
        return _location.isLocationType(::Const.World.LocationType.Lair)
            && !_location.isLocationType(::Const.World.LocationType.Unique);
    }
    catch (e)
    {
        return false;
    }
};

S.isAncientSite <- function( _location )
{
    if (_location == null)
        return false;
    try
    {
        if (_location.isLocationType(::Const.World.LocationType.Unique))
            return false;
    }
    catch (e) {}
    local name = ::IO.scriptFilenameByHash(_location.ClassNameHash);
    return name != null && (name.find("ancient_") != null || name.find("undead_graveyard") != null
        || name.find("undead_crypt") != null || name.find("undead_ruin") != null || name.find("undead_tomb") != null
        || name.find("undead_necromancers_lair") != null || name.find("undead_buried_castle") != null
        || name.find("undead_hideout") != null || name.find("undead_mass_grave") != null
        || name.find("undead_necropolis") != null || name.find("undead_vampire_coven") != null
        || name.find("rf_draugr_barrows") != null
        || name.find("rf_draugr_crypt") != null || name.find("rf_draugr_fane") != null);
};

// Matches vanilla/Reforged location.nut named-item spawn chance formula for normal Lairs.
S.calcCampNamedChance <- function( _location )
{
    if (!this.isNormalWildCamp(_location))
        return 0;
    local tile = _location.getTile();
    local nearest = 9000;
    foreach (s in ::World.EntityManager.getSettlements())
    {
        if (s == null || !s.isAlive())
            continue;
        local d = tile.getDistanceTo(s.getTile());
        if (d < nearest)
            nearest = d;
    }
    local res = 0;
    try { res = _location.getResources(); }
    catch (e) { try { res = _location.m.Resources; } catch (e2) { res = 0; } }
    local raw = (res + nearest * 4.0) / 5.0 - 37.0;
    return ::Math.max(0, ::Math.min(100, ::Math.round(raw)));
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
    if (_location.getFlags().get("FH_ManagedFacility") == true) return;
    if (("FH" in this && "courtLegendIsManaged" in this.FH && this.FH.courtLegendIsManaged())
        && (fileName == "goblin_city_location" || fileName == "unique_goblin_city_location")) return;
    if (fileName == "pale_crusader_hq_location")
        return; // Pale Crusader HQ drops its 2 guaranteed Ancient Soul Jades directly in onDropLootForPlayer.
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
S.markLegend <- function( _key, _courtVerified = false )
{
    if (_key=="Monolith" && !_courtVerified && "FH" in this && this.FH.Enabled && this.FH.on("UndeadHub") && this.FH.getHub("undead")!=null) return;
    local managed = _key == "Goblin" && "FH" in this && "courtLegendIsManaged" in this.FH && this.FH.courtLegendIsManaged();
    if (managed && !_courtVerified) return;
    if (!this.isActive() || this.get("Legend." + _key) != 0)
        return;
    this.set("Legend." + _key, 1);
    if (this.Battle != null)
        this.Battle.ClearedLegend = true;
    this.followerAwardXP("gravekeeper", 4);
    this.pendingItem("misc/pale_jade_item", managed ? 3 : 2);
};

// 其余传奇地点（首次通关/完成）固定得 1 枚古代魂玉
S.markMinorLegend <- function( _key )
{
    if (!this.isActive() || this.get("LegendMinor." + _key) != 0)
        return;
    this.set("LegendMinor." + _key, 1);
    if (this.Battle != null)
        this.Battle.ClearedLegend = true;
    this.followerAwardXP("gravekeeper", 4);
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

// Fallback site registration on combat victory when battlefield_location.onSpawned() did not fire
// or a camp battle did not register via queuePostCampLoot().
S.registerVictorySite <- function()
{
    if (!this.isActive() || this.Battle == null || ::World.Statistics.getFlags().getAsInt("LastCombatResult") != 1)
        return false;
    if ("SiteRegistered" in this.Battle && this.Battle.SiteRegistered)
        return false;
    local player = ::World.State != null ? ::World.State.getPlayer() : null;
    if (player == null || ::MSU.isNull(player))
        return false;
    local pt = player.getTile();
    local bestBf = null;
    local bestDist = 99;
    foreach (loc in ::World.EntityManager.getLocations())
    {
        if (loc == null || !loc.isAlive() || loc.ClassName != "battlefield_location")
            continue;
        local lt = loc.getTile();
        local d = pt.getDistanceTo(lt);
        if (d <= 1 && d < bestDist && this.get(this.siteKey(lt) + "Kind") == 0)
        {
            bestBf = loc;
            bestDist = d;
        }
    }
    local siteTile = bestBf != null ? bestBf.getTile() : pt;
    local siteName = bestBf != null ? bestBf.getName() : "战场";
    this.registerSite(siteTile, 2, siteName, this.Battle.Uncollected, true);
    this.Battle.SiteRegistered <- true;
    return true;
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

S.revealAncient <- function( _elite = false, _fresh = false, _focus = true, _followerMarked = false )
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
    if (_followerMarked)
        nearest.getFlags().set("PaleFollowerMarked", true);
    return nearest.getName();
};

// Reveal nearest undiscovered (or nearest alive) Pale Crusader outpost/bastion on world map.
S.revealCrusaderCamp <- function( _focus = true )
{
    local feet = ::World.State.getPlayer().getTile();
    local nearestUndisc = null;
    local distUndisc = 100000;
    local nearestAny = null;
    local distAny = 100000;
    foreach (loc in ::World.EntityManager.getLocations())
    {
        if (loc == null || !loc.isAlive())
            continue;
        local tid = "";
        try { tid = loc.getTypeID(); } catch (e) { tid = ""; }
        if (tid != "location.pale_crusader_outpost" && tid != "location.pale_crusader_bastion" && tid != "location.pale_crusader_hq")
            continue;
        local d = feet.getDistanceTo(loc.getTile());
        if (!loc.isDiscovered() && d < distUndisc)
        {
            nearestUndisc = loc;
            distUndisc = d;
        }
        if (d < distAny)
        {
            nearestAny = loc;
            distAny = d;
        }
    }
    local chosen = nearestUndisc != null ? nearestUndisc : nearestAny;
    if (chosen == null)
        return null;
    chosen.setDiscovered(true);
    if (_focus)
        this.focusLocation(chosen);
    return chosen.getName();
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
    if (_location.getFlags().get("FH_ManagedFacility") == true || _location.getFlags().has("FH_RosterID")) return;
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

S.AncientTreasurePool <- [
    ["loot/ancient_gold_coins_item", "古代金币"],
    ["loot/golden_chalice_item", "黄金圣杯"],
    ["loot/gemstones_item", "未切宝石"],
    ["loot/signet_ring_item", "古帝国印戒"],
    ["loot/ornate_tome_item", "华丽古籍"],
    ["loot/silver_bowl_item", "银质礼碗"],
    ["weapons/ancient/ancient_sword", "古代长剑"]
];

S.AncientHighTreasurePool <- [
    ["loot/ancient_gold_coins_item", "古代金币"],
    ["loot/golden_chalice_item", "黄金圣杯"],
    ["loot/gemstones_item", "未切宝石"],
    ["loot/jeweled_crown_item", "镶宝王冠"],
    ["loot/ornate_tome_item", "华丽古籍"]
];

// Process all normal wild camp drops (named-item chance formula + follower-marked guarantee)
// and queue automatic post-battle scavenging popup events.
S.queuePostCampLoot <- function( _location )
{
    if (_location != null && (_location.getFlags().get("FH_ManagedFacility") == true || _location.getFlags().has("FH_RosterID"))) return;
    if (this.Battle == null || this.Battle.CampLooted || _location == null || !_location.isAlive()
        || _location.getTroops().len() != 0 || ::World.Statistics.getFlags().getAsInt("LastCombatResult") != 1)
        return;

    local isNormalCamp = this.isNormalWildCamp(_location);
    local isUndead = this.isUndeadCamp(_location);
    local isAncient = this.isAncientSite(_location);
    if (!isNormalCamp && !isUndead && !isAncient)
        return;

    this.Battle.CampLooted = true;
    local gotUndead = false;
    if (!this.Battle.UndeadCampLooted && isUndead)
    {
        this.Battle.UndeadCampLooted = true;
        this.pendingItem("misc/pale_bound_undead_item");
        gotUndead = true;
    }

    local gotChain = false;
    local gotJade = false;
    local gotGhost = false;
    local followerMarked = _location.getFlags().has("PaleFollowerMarked") && (isUndead || isAncient);

    if (isNormalCamp)
    {
        this.Battle.ClearedCamp = true;
        this.Battle.ClearedFollowerMarked = followerMarked;
        this.set("CampsCleared", this.get("CampsCleared") + 1);
        this.followerAwardXP("gravekeeper", followerMarked ? 4 : 2);

        local baseChance = this.calcCampNamedChance(_location);
        local gkLv = this.followerLevel("gravekeeper");
        local gkBonus = gkLv >= 6 ? 20 : (gkLv >= 4 ? 10 : 0);
        local histJade = (isAncient && ("historianRuinJadeBonus" in this)) ? this.historianRuinJadeBonus() : 0;
        local chainChance = ::Math.min(100, baseChance + gkBonus);
        local jadeChance = ::Math.min(100, baseChance + gkBonus + histJade);
        local ghostChance = baseChance; // Strictly no follower bonus on Unrooted Ghost drop chance.

        if (chainChance > 0 && ::Math.rand(1, 100) <= chainChance)
        {
            this.pendingItem("misc/pale_chain_item");
            gotChain = true;
        }
        if (jadeChance > 0 && ::Math.rand(1, 100) <= jadeChance)
        {
            this.pendingItem("misc/pale_jade_item");
            gotJade = true;
        }
        if (ghostChance > 0 && ::Math.rand(1, 100) <= ghostChance)
        {
            this.pendingItem("misc/pale_bound_ghost_item");
            gotGhost = true;
        }
    }

    if (isAncient)
    {
        local tile = _location.getTile();
        local siteKey = this.siteKey(tile);
        this.registerSite(tile, 1, _location.getName(), 4, true);
        this.Battle.SiteRegistered <- true;
        this.set(siteKey + "Inspected", 1);
        if (!this.Battle.AncientCleared)
        {
            this.Battle.AncientCleared = true;
            this.set("AncientRuinWins", this.get("AncientRuinWins") + 1);
        }

        local lines = [];
        local coins = ::Math.rand(200, 350);
        local gkLv = this.followerLevel("gravekeeper");
        local gkDoubleCoins = followerMarked && gkLv >= 2;
        local gkBonusAntique = followerMarked && gkLv >= 3;
        if (gkDoubleCoins)
            coins *= 2;
        ::World.Assets.addMoney(coins);
        lines.push("· 古币 " + coins + " 克朗" + (gkDoubleCoins ? "（掘墓人首领随从标记翻倍）" : ""));

        local t1 = this.AncientTreasurePool[::Math.rand(0, this.AncientTreasurePool.len() - 1)];
        this.pendingItem(t1[0]);
        lines.push("· 古代宝物：" + t1[1]);

        if (gkBonusAntique)
        {
            local t2 = this.AncientHighTreasurePool[::Math.rand(0, this.AncientHighTreasurePool.len() - 1)];
            this.pendingItem(t2[0]);
            lines.push("· 随从标记额外古董：" + t2[1]);
        }
        if (gkLv >= 5)
        {
            local gkItem = ::Math.rand(0, 1) == 0 ? ["weapons/ancient/ancient_sword", "古代长剑"] : ["loot/ancient_gold_coins_item", "古代金币"];
            this.pendingItem(gkItem[0]);
            lines.push("· 掘墓人首领 5 级额外搜得：" + gkItem[1]);
        }
        if ("hasCraft" in this && this.hasCraft("historian"))
        {
            this.pendingItem("loot/ancient_gold_coins_item");
            lines.push("· 历史学家辨识密藏：额外古代金币 ×1（古代遗址古代魂玉掉率 +5%）");
        }
        if (this.oath() == this.Oath.Scourge)
        {
            local before = this.get("Reserve");
            this.changeReserve(4);
            local gained = this.get("Reserve") - before;
            if (gained > 0)
                lines.push("· 回收防腐尸骸 +" + gained + "（库存 " + before + " → " + this.get("Reserve") + "）");
        }
        if (gotChain)
            lines.push("· 缚魂锁链 ×1");
        if (gotJade)
            lines.push("· 古代魂玉 ×1");
        if (gotGhost)
            lines.push("· 封魂灵匣（无根幽魂）×1（仓库右键使用可收编）");
        if (gotUndead)
            lines.push("· 受缚亡灵 ×1（仓库右键使用可收编）");

        local summary = "";
        foreach (i, ln in lines)
            summary += (i == 0 ? "" : "\n") + ln;

        ::World.Flags.set("Pale.RuinPopupName", _location.getName());
        ::World.Flags.set("Pale.RuinPopupSiteKey", siteKey);
        ::World.Flags.set("Pale.RuinPopupSummary", summary);
        this.set("RuinPopupPending", 1);

        local pet = this.mainPet();
        local starter = pet != null && pet.m.PaleID == this.get("StarterID");
        if (this.oath() == this.Oath.Champion && starter && this.get("BannerEvent") == 0)
            this.set("BannerPopupPending", 1);
    }
    else
    {
        if (isUndead || isNormalCamp)
        {
            this.registerSite(_location.getTile(), isUndead ? 1 : 2, _location.getName(), isUndead ? 4 : this.Battle.Uncollected, true);
            this.Battle.SiteRegistered <- true;
        }
        if (gotChain || gotJade || gotGhost)
        {
            local lines = [];
            if (gotChain)
                lines.push("· 缚魂锁链 ×1");
            if (gotJade)
                lines.push("· 古代魂玉 ×1");
            if (gotGhost)
                lines.push("· 封魂灵匣（无根幽魂）×1（仓库右键使用可收编）");
            if (gotUndead)
                lines.push("· 受缚亡灵 ×1（仓库右键使用可收编）");
            local summary = "";
            foreach (i, ln in lines)
                summary += (i == 0 ? "" : "\n") + ln;
            ::World.Flags.set("Pale.CampPopupName", _location.getName());
            ::World.Flags.set("Pale.CampPopupSummary", summary);
            this.set("CampPopupPending", 1);
        }
    }
};

// Deprecated: ancient ruins now auto-scavenge via post-battle popup events.
S.inspectAncient <- function( _site )
{
    return "古代遗址攻破后自动搜刮。";
};

// 1.6.21 头衔各扩充到 15 个以上；现结合形貌与营地习性各扩充至 32 个
S.SkeletonTitles <- [
    "盐封骷髅", "铜索枯骨", "墓穴哨兵", "锈刃骸骨", "无名骨卒", "荒冢白骨", "古墓卫卒", "帝国残兵",
    "长墙戍卒", "黄沙枯骨", "碎盾骨兵", "墓道守者", "铁箍骸骨", "魂火骨卒", "旧朝遗骨", "残甲骷髅",
    "墓土白骨", "沉睡军团", "朝东枯骨", "守夜白骨", "执令骸骨", "拾骨残卒", "银丝骨卫", "符肋枯兵",
    "不寐骨哨", "旧阵骸卒", "磨盾白骨", "叩齿枯卒", "深冢骨兵", "冷焰骸卫", "披锈骨卒", "定桩枯骨"
];
S.ArcherTitles <- [
    "骨弦射手", "墓穴弓卒", "空眶神射", "荒冢弓骸", "白骨箭手", "长墙弓骨", "冷火射手", "无名弓兵",
    "古墓猎骨", "铜索弓手", "残弓枯骨", "骨羽射手", "夜望弓骸", "沉默箭骨", "旧朝弓卒", "盐封弩手",
    "无息弓骸", "护弦枯骨", "削箭骨卒", "高岗骨哨", "听风弓骨", "平弦死射", "绑囊弓骸", "射鸦枯骨",
    "夜削箭骨", "歪首弓卒", "盐筋弓骸", "冷眶猎骨", "孤靶弓卒", "拾羽骸骨", "定弦白骨", "望远弓骸"
];
S.ZombieTitles <- [
    "缝合行尸", "盐渍尸卒", "腐土力士", "裹尸重步", "僵步死士", "墓泥行尸", "黑线尸兵", "无名死者",
    "盐棺归人", "腐肉盾卫", "沉默尸奴", "乱葬岗客", "铁颚死士", "冻土尸卒", "旧坟苦力", "缝尸残兵",
    "灰皮行尸", "麻布尸卫", "粗盐重躯", "麻絮僵卒", "补线尸卫", "淋雨孤尸", "扛箱死徒", "熏肉尸兵",
    "守锅行尸", "不瞬死士", "填缺尸卒", "浸透盐尸", "迟钝重尸", "负重尸奴", "缠布死卒", "黑针行尸"
];
S.GhostTitles <- [
    "无根孤魂", "荒墓游灵", "冷雾幽影", "断碑残灵", "无名幽魂", "夜风哀灵", "旧陵孤影", "寒霜游魂",
    "漂泊怨灵", "古冢幽火", "雾中客", "失名幽影", "荒野哀魂", "苍白游灵", "墓道残响", "空灯幽魂",
    "悬剑寒灵", "离地半尺魂", "透箭幽影", "冰酒游魂", "无甲孤灵", "栖树冷魂", "踏水虚影", "霜柄幽魂",
    "灵匣残魂", "穿雾孤影", "惊犬寒灵", "凝霜游魂", "避火幽灵", "轻烟死士", "无痕冷影", "听风孤魂"
];

S.revealLegendarySites <- function()
{
    foreach (site in ::World.EntityManager.getLocations())
    {
        if (site == null || !site.isAlive())
            continue;
        local script = ::IO.scriptFilenameByHash(site.ClassNameHash);
        if (script == null)
            continue;
        local name = this.scriptBase(script);
        if (name in this.LegendSites && (site.m.LocationType & ::Const.World.LocationType.Unique) != 0
            && this.get("Legend." + this.LegendSites[name]) == 0)
            site.setDiscovered(true);
    }
};

S.recruitCost <- function()
{
    return this.ambitionDone("ranks_of_dead") ? 3 : 4;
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
