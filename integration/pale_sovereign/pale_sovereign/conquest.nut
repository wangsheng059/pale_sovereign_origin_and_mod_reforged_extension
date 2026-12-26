local S = ::PaleSovereign;
local C = ::Conquest;

C.canTarget <- function( _town )
{
    if (_town == null || ::MSU.isNull(_town) || !_town.isAlive() || !_town.isActive())
        return false;
    local owner = _town.getOwner();
    return owner == null || ::MSU.isNull(owner) || owner.getType() != ::Const.FactionType.Player;
};

C.getNearbySettlement = function()
{
    local player = ::World.State.getPlayer();
    local nearest = null;
    local distance = 2;
    foreach (town in ::World.EntityManager.getSettlements())
    {
        if (!C.canTarget(town))
            continue;
        local d = town.getTile().getDistanceTo(player.getTile());
        if (d < distance)
        {
            distance = d;
            nearest = town;
        }
    }
    return nearest;
};

S.conquestMode = function( _town )
{
    if (!S.isActive() || _town == null || ::MSU.isNull(_town))
        return 0;
    local mode = _town.getFlags().getAsInt("PaleConquestMode");
    return mode > 0 && C.isOwnedByPlayer(_town) ? mode : 0;
};

S.conquestTownReserveBonus <- function( _town )
{
    return this.ambitionDone("castle_taken") && _town != null && _town.isMilitary() ? 60 : 30;
};

S.conquestChoose <- function( _town, _mode )
{
    if (_town == null || !C.isOwnedByPlayer(_town) || _town.getFlags().get("PaleConquestPending") != true)
        return null;
    local flags = _town.getFlags();
    local contracts = clone _town.getContracts();
    local cap = this.conquestTownReserveBonus(_town);
    flags.set("PaleConquestMode", _mode);
    flags.set("PaleConquestPending", false);
    if (_mode == 1)
        return "城中的钟照常敲响，集市照常开张，只是再没人敢抬头直视城门上的骷髅。恐惧税使税收 +25%，城镇每周失去 1 点繁荣度。防腐尸骸上限 +" + cap + "。";

    foreach (contract in contracts)
        if (!contract.isActive())
            ::World.Contracts.removeContract(contract);
    this.changeReserve(20);
    local affected = {};
    foreach (neighbor in ::World.EntityManager.getSettlements())
    {
        if (neighbor == _town || !neighbor.isAlive() || !C.canTarget(neighbor) || C.isOwnedByPlayer(neighbor)
            || neighbor.getTile().getDistanceTo(_town.getTile()) > 10)
            continue;
        local faction = neighbor.getFactionOfType(::Const.FactionType.Settlement);
        if (faction == null)
            faction = C.getDefenderFaction(neighbor);
        if (faction == null || faction.getID() in affected)
            continue;
        affected[faction.getID()] <- true;
        faction.addPlayerRelation(-20.0, "相邻城镇成了亡者之城");
        neighbor.updatePlayerRelation();
    }
    _town.updateRoster(true);
    local label = _town.getLabel("name");
    if (label != null)
        label.Text = _town.getName();
    return "这一夜过后，城里再也听不到活人的声音。城镇成为亡者之城：收集 20 点防腐尸骸，防腐尸骸上限 +" + cap + "，周边定居点关系 −20。这里此后不再有活人招募、合同或税收。";
};

S.conquestChoices <- function( _screen, _town )
{
    local cap = this.conquestTownReserveBonus(_town);
    foreach (mode in [1, 2])
    {
        local decision = mode;
        _screen.Options.push({
            Text = decision == 1 ? "统治 · 恐惧税 +25%，每周繁荣度 −1，防腐尸骸上限 +" + cap : "屠城 · 建立亡者之城，收集 20 点尸骸，防腐尸骸上限 +" + cap,
            function getResult( _event )
            {
                local text = S.conquestChoose(_town, decision);
                if (text == null)
                    return 0;
                local art = decision == 1 ? "conquest_rule" : "conquest_raze";
                _event.m.PaleConquestResult <- "[img]gfx/ui/events/pale/" + art + ".jpg[/img]" + text;
                return "PaleConquestResult";
            }
        });
    }
};

S.conquestResultScreen <- function()
{
    return {
        ID = "PaleConquestResult",
        Text = "",
        Image = "",
        Banner = "",
        List = [],
        Characters = [],
        Options = [{
            Text = "就这么办。",
            function getResult( _event )
            {
                return 0;
            }
        }],
        function start( _event )
        {
            this.Text = _event.m.PaleConquestResult;
            this.Banner = "ui/banners/" + ::World.Assets.getBanner() + "s.png";
        }
    };
};

S.Mod.hook("scripts/events/events/conquest_assault_event", function(q)
{
    q.create = @(__original) function()
    {
        __original();
        foreach (screen in this.m.Screens)
        {
            if (screen.ID != "Victory")
                continue;
            local start = screen.start;
            screen.start = function( _event )
            {
                if (!S.isActive() || _event.m.Town == null || _event.m.Town.isNull())
                    return start.call(this, _event);
                local town = _event.m.Town.get();
                if (!C.isOwnedByPlayer(town))
                {
                    start.call(this, _event);
                    town.getFlags().set("PaleConquestPending", true);
                }
                this.Options = [];
                this.Text = "[img]gfx/ui/events/pale/conquest_choice.jpg[/img]城门的铁闩被枯骨从内侧抬起，沉重的门扇在一片死寂中缓缓敞开。守军的旗帜被踩进了泥水，残存的士兵早已扔下武器，和满城的居民一起伏在冰冷的街石上，连抽泣都压得极低。骷髅沿着主街排成两列，空洞的眼眶齐齐转向城中；行尸拖着脚步，把躲在屋檐下的伤者一个个拽出来，丢到广场中央。城墙上的守夜钟没人再敢去敲，只剩风从钟口灌进去，发出一阵阵低哑的呜咽。盗墓贼们已经在打量哪几户人家的地窖最深，哪座教堂底下的墓穴最值钱。导师缓步走过跪伏的人群，法杖顶端的魂火从一张张惨白的脸上掠过，没有人敢抬头。这座城往后是照常开市纳税，靠恐惧苟延残喘地过日子，还是就此归于寂静，让每一具尸骸都走进亡者的队列？活人们屏住呼吸，静候导师的裁决。";
                S.conquestChoices(this, town);
            };
        }
        this.m.Screens.push(S.conquestResultScreen());
    };
});

S.Mod.hookTree("scripts/entity/world/settlement", function(q)
{
    q.getUIInformation = @(__original) function()
    {
        local info = __original();
        if (!C.canTarget(this))
        {
            if ("ConquestOwned" in info) delete info.ConquestOwned;
            if ("ConquestLabel" in info) delete info.ConquestLabel;
        }
        return info;
    };

    q.updateRoster = @(__original) function( _force = false )
    {
        if (S.conquestMode(this) != 2)
            return __original(_force);
        local roster = ::World.getRoster(this.getID());
        if (roster != null)
            roster.clear();
    };

    q.getContracts = @(__original) function()
    {
        local mode = S.conquestMode(this);
        if (mode == 2)
            return ("getPaleTownContracts" in S) ? S.getPaleTownContracts(this, false, []) : [];
        local raw = __original();
        if (mode == 1 && ("getPaleTownContracts" in S))
            return S.getPaleTownContracts(this, true, raw);
        return raw;
    };

    q.getName = @(__original) function()
    {
        local name = __original();
        return S.conquestMode(this) == 2 ? name + "（亡者之城）" : name;
    };
});

S.Mod.hook("scripts/ui/screens/world/modules/world_town_screen/town_main_dialog_module", function(q)
{
    q.onConquestButtonPressed = @(__original) function()
    {
        if (C.canTarget(::World.State.getCurrentTown()))
            __original();
    };
});

S.Mod.hook("scripts/factions/settlement_faction", function(q)
{
    q.isReadyForContract = @(__original) function()
    {
        return (this.m.Settlements.len() == 0 || S.conquestMode(this.m.Settlements[0]) != 2) && __original();
    };
});

local tax = C.getTax;
C.getTax = function( _town )
{
    local mode = S.conquestMode(_town);
    return mode == 2 ? 0 : mode == 1 ? ::Math.round(tax(_town) * 1.25) : tax(_town);
};

local upkeep = C.getGarrisonUpkeep;
C.getGarrisonUpkeep = function()
{
    local total = upkeep();
    if (S.isActive())
        foreach (town in C.getOwnedSettlements())
            if (S.conquestMode(town) > 0)
                total -= C.Garrison[C.getGarrisonLevel(town)].Upkeep;
    return total;
};

local getGarrison = C.getGarrisonLevel;
local maxGarrison = C.Garrison.len() - 1;
local championGarrison = clone C.Garrison[maxGarrison];
championGarrison.Name = "勇士统领的亡灵驻军";
championGarrison.En = championGarrison.Name;
championGarrison.Resources += C.Garrison[maxGarrison].Resources - C.Garrison[maxGarrison - 1].Resources;
championGarrison.HoldChance = ::Math.min(95, championGarrison.HoldChance + 15);
C.Garrison.push(championGarrison);
C.getGarrisonLevel = function( _town )
{
    local flags = _town.getFlags();
    local hasChampion = S.oath() == S.Oath.Champion && flags.get("PaleGovernor") == true;
    local hasOverlord = S.oath() == S.Oath.Scourge && flags.get("PaleOverlord") == true;
    local bonus = S.conquestMode(_town) > 0 && (hasChampion || hasOverlord)
        && flags.get("PaleGarrisonHungry") != true ? 1 : 0;
    return ::Math.min(maxGarrison, getGarrison(_town)) + bonus;
};

local undeadHireCosts = [5, 10, 15];
local hireGarrison = C.hireGarrison;
C.hireGarrison = function( _town )
{
    local level = getGarrison(_town);
    if (level >= maxGarrison)
        return;
    if (S.conquestMode(_town) == 0)
        return hireGarrison(_town);
    if (!S.changeReserve(-undeadHireCosts[level]))
        return false;

    local flags = _town.getFlags();
    flags.set("ConquestGarrison", level + 1);
    flags.set("ConquestLastResult", "已消耗 " + undeadHireCosts[level] + " 点尸骸，亡灵驻军升至 " + (level + 1) + " 级。");
    return true;
};

local taxes = C.updateTaxes;
C.updateTaxes = function()
{
    local flags = ::World.Statistics.getFlags();
    local before = flags.get("ConquestLastTaxDay");
    taxes();
    if (!S.isActive() || before == false || before == flags.get("ConquestLastTaxDay"))
        return;
    foreach (town in C.getOwnedSettlements())
    {
        local mode = S.conquestMode(town);
        if (mode == 0)
            continue;
        local localFlags = town.getFlags();
        if (mode == 1)
        {
            if (("hasNobleDiplomacy" in S) && S.hasNobleDiplomacy())
            {
                local skip = localFlags.get("PaleNobleProsperitySkip") == true;
                localFlags.set("PaleNobleProsperitySkip", !skip);
                if (!skip)
                    localFlags.set("ConquestProsperity", ::Math.max(0, C.getProsperity(town) - 1));
            }
            else
            {
                localFlags.set("ConquestProsperity", ::Math.max(0, C.getProsperity(town) - 1));
            }
        }
        local level = getGarrison(town);
        local hasLeader = localFlags.get("PaleGovernor") == true || localFlags.get("PaleOverlord") == true;
        if (level > 0 || hasLeader)
        {
            if (localFlags.get("PaleFreeUpkeepWeek") == true)
            {
                localFlags.set("PaleFreeUpkeepWeek", false);
                localFlags.set("PaleGarrisonHungry", false);
                localFlags.set("ConquestLastResult", "边疆巡狩带回充沛尸源，本周免除亡灵驻军的 3 点防腐尸骸维护。");
            }
            else
            {
                local paid = S.changeReserve(-3);
                localFlags.set("PaleGarrisonHungry", !paid && level == 0);
                if (!paid)
                {
                    localFlags.set("ConquestGarrison", ::Math.max(0, level - 1));
                    localFlags.set("ConquestLastResult", "本周防腐尸骸不足，一部分驻军烂得再也站不起来。亡灵驻军降级。");
                }
            }
        }
    }
};

S.CemeteryDef <- {
    Key = "pale_cemetery", Name = "墓园", En = "墓园", Days = 2, Cost = 500,
    Terrain = [::Const.World.TerrainType.Plains, ::Const.World.TerrainType.Steppe, ::Const.World.TerrainType.Hills,
        ::Const.World.TerrainType.Forest, ::Const.World.TerrainType.AutumnForest, ::Const.World.TerrainType.Farmland,
        ::Const.World.TerrainType.Snow, ::Const.World.TerrainType.Badlands, ::Const.World.TerrainType.Desert],
    Near = [], Distance = 2
};
C.Buildings.push(S.CemeteryDef);

local buildable = C.getBuildable;
C.getBuildable = function( _town )
{
    local result = buildable(_town);
    return S.conquestMode(_town) > 0 ? result : result.filter(@(_, def) def.Key != "pale_cemetery");
};

S.conquestDay = function()
{
    if ("refreshAllConquestContracts" in S)
        S.refreshAllConquestContracts(false);
    foreach (town in C.getOwnedSettlements())
        if (S.conquestMode(town) > 0)
            foreach (attached in town.getActiveAttachedLocations())
                if (attached.getTypeID() == "attached_location.pale_cemetery")
                {
                    S.changeReserve(4);
                    // 天灾路线：墓园每天 10% 产出 1 枚古代魂玉
                    if (S.oath() == S.Oath.Scourge && ::Math.rand(1, 100) <= 10)
                        S.pendingItem("misc/pale_jade_item");
                }
};

// 1.6.12：每座统治或屠城的城镇防腐尸骸上限 +30（完成「城堡易主」后城堡 +60）
S.conquestReserveBonus = function()
{
    local bonus = 0;
    foreach (town in ::World.EntityManager.getSettlements())
        if (town != null && town.isAlive() && S.conquestMode(town) > 0)
            bonus += this.conquestTownReserveBonus(town);
    return bonus;
};

// 野心「城堡易主」：记录亡灵主宰攻下的城堡数
local capture = C.capture;
C.capture = function( _s )
{
    local castle = S.isActive() && !C.isOwnedByPlayer(_s) && _s.isMilitary();
    capture(_s);
    if (castle && C.isOwnedByPlayer(_s))
        S.set("CastleConquests", S.get("CastleConquests") + 1);
};

S.findPaleTown = function()
{
    local town = C.getNearbySettlement();
    return town != null && S.conquestMode(town) > 0 ? town : null;
};

S.conquestRecruitPanel <- function( _screen )
{
    local town = this.findPaleTown();
    _screen.Text = "街道上再无人声。集市的摊位还支着褪色的篷布，上面积了一层灰，酒馆的招牌在风里吱呀摇晃，却再没有人推门进去。城中每一扇窗户都黑着，只有墓园那边终夜亮着幽绿的魂火。几条野狗起初还在巷子里游荡，没过几天也夹着尾巴逃出了城，连乌鸦都不肯落在屋顶上。从前的居民如今在广场上排成整齐的队列，有的还系着围裙，有的手里攥着生前没来得及放下的锄头。导师的随从在空置的房屋间穿行，把新编入列的死者逐一登记造册：骨架完整的送去磨利兵器，皮肉尚存的就地缝补，实在拼不起来的便腌进盐桶，留作日后的材料。城门口的旧告示还没被撕掉，上面写着这座城的名字和赋税的章程，如今读来倒像一篇墓志铭。这里再也不需要税吏和征兵官，死者自会应召。";
    if (town == null || this.conquestMode(town) != 2)
    {
        _screen.Text = "需要在一座亡者之城旁边。";
        return;
    }
    this.recruitPoolPanel(_screen, town, this.recruitCost(), 0);
};

// Approved B-Table: Undead City / Ruled Town counter-siege scaling by garrison level 0..4.
// Lv 0-1: 1.25x (Holy 1.5625x), MinRes 240, 14-18 men, >=1 Champ, no top T4/T5 Knights/Marshals/Mortars, Holy: 1 WH + 1 Oathbringer
// Lv 2:   1.45x (Holy 1.8125x), MinRes 350, 18-22 men, >=2 Champs, Holy: 1 WH + 1 Monk + 1 Oathbringer
// Lv 3:   1.70x (Holy 2.125x),  MinRes 480, 22-27 men, >=3 Champs, Holy: 1 WH + 1 Monk + 2 Oathbringers
// Lv 4:   2.00x (Holy 2.50x),   MinRes 680, 26-32 men, >=4 Champs (Holy >=5 Champs), Holy: 2 WH + 1 Monk + 2 Oathbringers
S.ConquestSiegeTable <- {
    [0] = {
        Mult = 1.25, MinRes = 240.0, MinUnits = 14, MaxUnits = 18, MinChamps = 1, HolyChamps = 1, ExcludeTopElites = true,
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    },
    [1] = {
        Mult = 1.25, MinRes = 240.0, MinUnits = 14, MaxUnits = 18, MinChamps = 1, HolyChamps = 1, ExcludeTopElites = true,
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    },
    [2] = {
        Mult = 1.45, MinRes = 350.0, MinUnits = 18, MaxUnits = 22, MinChamps = 2, HolyChamps = 2, ExcludeTopElites = false,
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    },
    [3] = {
        Mult = 1.70, MinRes = 480.0, MinUnits = 22, MaxUnits = 27, MinChamps = 3, HolyChamps = 3, ExcludeTopElites = false,
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    },
    [4] = {
        Mult = 2.00, MinRes = 680.0, MinUnits = 26, MaxUnits = 32, MinChamps = 4, HolyChamps = 5, ExcludeTopElites = false,
        Holy = [
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_witch_hunter", "MilitiaVeteran"],
            ["scripts/entity/tactical/humans/pale_siege_monk", "StandardBearer"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"],
            ["scripts/entity/tactical/humans/oathbringer", "Knight"]
        ]
    }
};

S.ConquestExcludedEliteKeys <- {
    RF_KnightAnointed = true,
    RF_Marshal = true,
    Knight = true,
    Mortar = true
};

S.getConquestSiegeSpecs <- function( _isSouthern, _excludeTopElites )
{
    if ("getTieredSiegeSpecs" in this)
    {
        local ft = _isSouthern ? ::Const.FactionType.OrientalCityState : ::Const.FactionType.NobleHouse;
        return this.getTieredSiegeSpecs(ft, _excludeTopElites);
    }
    if (_isSouthern)
    {
        return _excludeTopElites ? [
            { Key = "Officer", Max = 1 }, { Key = "Gladiator", Max = 1 },
            { Key = "Assassin", Max = 1 }, { Key = "Gunner", Max = 2 },
            { Key = "Conscript", Max = 10 }, { Key = "ConscriptPolearm", Max = 5 }
        ] : [
            { Key = "Gladiator", Max = 6 }, { Key = "Officer", Max = 5 },
            { Key = "Assassin", Max = 6 }, { Key = "Gunner", Max = 5 },
            { Key = "Mortar", Max = 2 }, { Key = "Conscript", Max = 10 }
        ];
    }
    return _excludeTopElites ? [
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
};

S.makeConquestEnemyTroop <- function( _def )
{
    local tr = clone _def;
    tr.Faction <- ::Const.Faction.Enemy;
    tr.Variant <- 0;
    tr.Name <- "";
    if (!("Cost" in tr))
        tr.Cost <- ("Strength" in tr) ? tr.Strength : 20;
    if (!("Strength" in tr))
        tr.Strength <- tr.Cost;
    return tr;
};

S.makeConquestHolyTroop <- function( _script, _fallback )
{
    local tr = null;
    if ("holyTroop" in this)
        tr = this.holyTroop(_script, _fallback);
    else
    {
        local troops = ::Const.World.Spawn.Troops;
        local key = (_fallback in troops) ? _fallback : "Footman";
        if (_script.find("oathbringer") != null && ("Oathbringer" in troops))
            key = "Oathbringer";
        tr = clone troops[key];
        tr.Script <- _script;
    }
    tr.Faction <- ::Const.Faction.Enemy;
    tr.Variant <- 0;
    tr.Name <- "";
    if (!("Cost" in tr))
        tr.Cost <- 32;
    if (!("Strength" in tr))
        tr.Strength <- tr.Cost;
    return tr;
};

S.promoteConquestTroopChampion <- function( _tr, _def, _isSouthern, _factionName )
{
    if ("forceEnemyTroopChampion" in this)
    {
        this.forceEnemyTroopChampion(_tr, _def, _isSouthern, _factionName);
        _tr.Faction <- ::Const.Faction.Enemy;
        return;
    }
    local cost = ("Cost" in _tr) ? _tr.Cost : (("Cost" in _def) ? _def.Cost : 30);
    _tr.Faction <- ::Const.Faction.Enemy;
    _tr.Variant <- 1;
    _tr.Strength <- ::Math.round(cost * 1.35);
    local fbNames = _isSouthern
        ? ["哈立德", "塔里克", "卡西姆", "法鲁克", "萨利姆", "拉希德"]
        : ["罗兰", "康拉德", "齐格弗里德", "乌尔里希", "戈弗雷", "海因里希"];
    local baseName = fbNames[::Math.rand(0, fbNames.len() - 1)];
    local title = (_def != null && ("TitleList" in _def) && _def.TitleList != null && _def.TitleList.len() > 0)
        ? _def.TitleList[::Math.rand(0, _def.TitleList.len() - 1)]
        : (_isSouthern ? "烈日先锋" : "讨伐统领");
    _tr.Name <- baseName + " " + title;
    local idx = _tr.Name.find("%factionname%");
    if (idx != null)
    {
        local fn = (_factionName != null && _factionName != "") ? _factionName : (_isSouthern ? "南方城邦" : "贵族领");
        _tr.Name <- _tr.Name.slice(0, idx) + fn + _tr.Name.slice(idx + 13);
    }
};

S.shapeConquestSiegeEnemies <- function( _enemies, _town, _targetRes )
{
    local gLv = ::Math.max(0, ::Math.min(4, C.getGarrisonLevel(_town)));
    local spec = this.ConquestSiegeTable[gLv];
    local isHoly = _town.getFlags().get("PaleHolySiege") == true;
    local siegeFaction = C.getSiegeFaction(_town);
    local factionName = siegeFaction != null ? siegeFaction.getName() : "";
    local isSouthern = ::isKindOf(_town, "city_state")
        || (("isSouthern" in _town) && _town.isSouthern())
        || (siegeFaction != null && siegeFaction.getType() == ::Const.FactionType.OrientalCityState);

    local holyList = isHoly ? spec.Holy : null;
    local holyCount = holyList != null ? holyList.len() : 0;
    local weakenMult = _town.getFlags().get("PaleSiegeWeakened") == true ? 0.80 : 1.0;
    local coreMin = ::Math.max(4, ::Math.round((spec.MinUnits - holyCount) * weakenMult));
    local coreMax = ::Math.max(coreMin, ::Math.round((spec.MaxUnits - holyCount) * weakenMult));
    local coreTargetRes = ::Math.max(85.0, _targetRes.tofloat() - holyCount * 32.0);

    local T = ::Const.World.Spawn.Troops;
    local specs = this.getConquestSiegeSpecs(isSouthern, spec.ExcludeTopElites);
    local pool = [];
    foreach (sp in specs)
    {
        if ((sp.Key in T) && typeof T[sp.Key] == "table" && ("Script" in T[sp.Key]) && ("Cost" in T[sp.Key]))
            pool.push({ Key = sp.Key, Def = T[sp.Key], Max = sp.Max });
    }

    local excludedScripts = {};
    if (spec.ExcludeTopElites)
    {
        foreach (ek, _ in this.ConquestExcludedEliteKeys)
            if ((ek in T) && ("Script" in T[ek]))
                excludedScripts[T[ek].Script] <- true;
    }

    local list = [];
    if (_enemies != null)
    {
        foreach (raw in _enemies)
        {
            if (raw == null || typeof raw != "table" || !("Script" in raw))
                continue;
            if (spec.ExcludeTopElites && (raw.Script in excludedScripts) && pool.len() > 0)
            {
                list.push(this.makeConquestEnemyTroop(pool[0].Def));
                continue;
            }
            local tr = clone raw;
            tr.Faction <- ::Const.Faction.Enemy;
            if (!("Variant" in tr))
                tr.Variant <- 0;
            if (!("Cost" in tr))
                tr.Cost <- ("Strength" in tr) ? tr.Strength : 20;
            if (!("Strength" in tr))
                tr.Strength <- tr.Cost;
            if (!("Name" in tr) || typeof tr.Name != "string")
                tr.Name <- "";
            if (tr.Variant > 0 && tr.Name == "")
                tr.Variant <- 0;
            if (tr.Name.find("%factionname%") != null)
            {
                local fn = factionName != "" ? factionName : (isSouthern ? "南方城邦" : "贵族领");
                local idx = tr.Name.find("%factionname%");
                tr.Name <- tr.Name.slice(0, idx) + fn + tr.Name.slice(idx + 13);
            }
            list.push(tr);
        }
    }

    // Pad up to coreMin.
    if (pool.len() > 0)
    {
        local guardPad = 0;
        while (list.len() < coreMin && guardPad < 45)
        {
            ++guardPad;
            local counts = {};
            foreach (tr in list)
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
            list.push(this.makeConquestEnemyTroop(cands[::Math.rand(0, cands.len() - 1)]));
        }
    }

    // Clamp down to coreMax (prefer removing non-champions first).
    while (list.len() > coreMax)
    {
        local lowIdx = -1;
        local lowCost = 99999;
        for (local i = 0; i < list.len(); ++i)
        {
            if (list[i].Variant > 0)
                continue;
            if (list[i].Cost < lowCost) { lowCost = list[i].Cost; lowIdx = i; }
        }
        if (lowIdx < 0)
        {
            for (local i = 0; i < list.len(); ++i)
                if (list[i].Cost < lowCost) { lowCost = list[i].Cost; lowIdx = i; }
        }
        if (lowIdx < 0)
            break;
        list.remove(lowIdx);
    }

    // 1-for-1 elite upgrade toward coreTargetRes without inflating headcount.
    if (pool.len() > 0 && list.len() > 0)
    {
        local calcStr = function( _arr )
        {
            local s = 0.0;
            foreach (u in _arr)
                s += u.Strength;
            return s;
        };
        local guardUp = 0;
        while (calcStr(list) < coreTargetRes * 0.96 && guardUp < 45)
        {
            ++guardUp;
            local lowIdx = -1;
            local lowCost = 99999;
            for (local i = 0; i < list.len(); ++i)
            {
                if (list[i].Variant > 0)
                    continue;
                if (list[i].Cost < lowCost) { lowCost = list[i].Cost; lowIdx = i; }
            }
            if (lowIdx < 0)
                break;
            local counts = {};
            foreach (tr in list)
                counts[tr.Script] <- ((tr.Script in counts) ? counts[tr.Script] : 0) + 1;
            local cands = [];
            foreach (it in pool)
            {
                if (it.Def.Cost <= lowCost)
                    continue;
                local cur = (it.Def.Script in counts) ? counts[it.Def.Script] : 0;
                if (cur < it.Max)
                    cands.push(it.Def);
            }
            if (cands.len() == 0)
                break;
            local pick = cands[::Math.rand(0, cands.len() - 1)];
            list[lowIdx] = this.makeConquestEnemyTroop(pick);
        }
    }

    // Guarantee targetChamps true Champions strictly in-place.
    local targetChamps = isHoly ? spec.HolyChamps : spec.MinChamps;
    if (targetChamps > 0 && list.len() > 0)
    {
        local champCount = 0;
        foreach (tr in list)
            if (tr.Variant > 0)
                ++champCount;

        local eligibleByScript = {};
        foreach (k, def in T)
        {
            if (spec.ExcludeTopElites && (k in this.ConquestExcludedEliteKeys))
                continue;
            if (typeof def == "table" && ("Script" in def) && ("Variant" in def) && def.Variant > 0)
            {
                if (!(def.Script in eligibleByScript) || def.Variant > eligibleByScript[def.Script].Variant)
                    eligibleByScript[def.Script] <- def;
            }
        }

        local guardC1 = 0;
        while (champCount < targetChamps && guardC1 < 16)
        {
            ++guardC1;
            local bestIdx = -1;
            local bestCost = -1;
            local bestDef = null;
            for (local i = 0; i < list.len(); ++i)
            {
                if (list[i].Variant > 0)
                    continue;
                if (list[i].Script in eligibleByScript)
                {
                    if (list[i].Cost > bestCost)
                    {
                        bestCost = list[i].Cost;
                        bestIdx = i;
                        bestDef = eligibleByScript[list[i].Script];
                    }
                }
            }
            if (bestIdx < 0 || bestDef == null)
                break;
            this.promoteConquestTroopChampion(list[bestIdx], bestDef, isSouthern, factionName);
            ++champCount;
        }

        if (champCount < targetChamps)
        {
            local fbKeys = isSouthern
                ? (spec.ExcludeTopElites ? ["Officer", "Gladiator"] : ["Gladiator", "Officer", "Assassin"])
                : (spec.ExcludeTopElites ? ["Greatsword", "RF_ManAtArms", "Footman"] : ["RF_KnightAnointed", "Knight", "Greatsword", "RF_ManAtArms"]);
            local validFb = [];
            foreach (nm in fbKeys)
                if ((nm in T) && ("Variant" in T[nm]) && T[nm].Variant > 0)
                    validFb.push(T[nm]);
            if (validFb.len() > 0)
            {
                local guardC2 = 0;
                while (champCount < targetChamps && guardC2 < 16 && list.len() > 0)
                {
                    ++guardC2;
                    local lowIdx = -1;
                    local lowCost = 99999;
                    for (local i = 0; i < list.len(); ++i)
                    {
                        if (list[i].Variant > 0)
                            continue;
                        if (list[i].Cost < lowCost) { lowCost = list[i].Cost; lowIdx = i; }
                    }
                    local pickDef = validFb[(guardC2 - 1) % validFb.len()];
                    local newTr = this.makeConquestEnemyTroop(pickDef);
                    this.promoteConquestTroopChampion(newTr, pickDef, isSouthern, factionName);
                    if (lowIdx >= 0)
                        list[lowIdx] = newTr;
                    else
                        break;
                    ++champCount;
                }
            }
        }
    }

    // Append tiered Holy Inquisition specialists inside [spec.MinUnits, spec.MaxUnits].
    if (holyList != null)
    {
        foreach (hs in holyList)
            list.push(this.makeConquestHolyTroop(hs[0], hs[1]));
    }

    return list;
};

local updateSiegesBase = C.updateSieges;
C.updateSieges = function()
{
    if (S.isActive())
    {
        local today = ::World.getTime().Days;
        foreach (s in C.getOwnedSettlements())
        {
            if (s == null || ::MSU.isNull(s))
                continue;
            local delayUntil = s.getFlags().getAsInt("PaleSiegeDelayUntil");
            if (delayUntil > today && !C.isBesieged(s))
            {
                local minCapture = delayUntil - C.SiegeGraceDays;
                local curCapture = s.getFlags().getAsInt("ConquestCaptureDay");
                if (curCapture < minCapture)
                    s.getFlags().set("ConquestCaptureDay", minCapture);
            }
        }
    }
    return updateSiegesBase();
};

local startSiege = C.startSiege;
C.startSiege = function( _town, _faction )
{
    local flags = _town.getFlags();
    if (S.isActive() && !C.isBesieged(_town) && ::World.getTime().Days < flags.getAsInt("PaleSiegeDelayUntil"))
        return;
    local holy = S.conquestMode(_town) > 0 && flags.getAsInt("ConquestFormerOwner") == _faction.getID() && ::Math.rand(1, 100) <= 50;
    flags.set("PaleHolySiege", holy);
    flags.set("PaleSiegeWeakened", false);
    startSiege(_town, _faction);
    if (holy)
    {
        local gLv = ::Math.max(0, ::Math.min(4, C.getGarrisonLevel(_town)));
        local leaders = gLv >= 2 ? "猎巫人、随军僧侣与执誓者" : "猎巫人与执誓者";
        flags.set("ConquestLastResult", "城外燃起了圣火。" + leaders + "率圣火讨伐军前来收复失地，兵力 +25%。");
    }
};

local strength = C.getSiegeStrength;
C.getSiegeStrength = function( _town )
{
    local raw = strength(_town);
    if (S.conquestMode(_town) <= 0)
        return raw;
    local gLv = ::Math.max(0, ::Math.min(4, C.getGarrisonLevel(_town)));
    local spec = S.ConquestSiegeTable[gLv];
    local baseNoMult = raw / 1.3;
    local scaled = ::Math.max(baseNoMult * spec.Mult, spec.MinRes);
    local mult = (_town.getFlags().get("PaleHolySiege") == true ? 1.25 : 1.0)
        * (_town.getFlags().get("PaleSiegeWeakened") == true ? 0.80 : 1.0);
    return scaled * mult;
};

local repelled = C.onSiegeRepelled;
C.onSiegeRepelled = function( _town, _player )
{
    if (S.isActive() && _town.getFlags().get("PaleHolySiege") == true)
        S.pendingItem("misc/pale_chain_item");
    _town.getFlags().set("PaleHolySiege", false);
    _town.getFlags().set("PaleSiegeWeakened", false);
    return repelled(_town, _player);
};

local siegeLost = C.onSiegeLost;
C.onSiegeLost = function( _town )
{
    local flags = _town.getFlags();
    local result = siegeLost(_town);
    if (S.isActive() && !C.isOwnedByPlayer(_town))
    {
        flags.set("PaleConquestMode", 0);
        flags.set("PaleConquestPending", false);
        flags.set("PaleHolySiege", false);
        flags.set("PaleSiegeWeakened", false);
        flags.set("PaleSiegeDelayUntil", 0);
        flags.set("PaleFreeUpkeepWeek", false);
        flags.remove("PaleOverlord");
        flags.remove("PaleOverlordName");
        S.returnGovernor(_town);
        S.clearRecruitPool(_town);
        local label = _town.getLabel("name");
        if (label != null)
            label.Text = _town.getName();
    }
    return result;
};

S.ConquestDefense <- null;
local startDefense = C.startSiegeBattle;
C.startSiegeBattle = function( _town )
{
    if (S.conquestMode(_town) == 0)
        return startDefense(_town);
    S.ConquestDefense = _town;
    try
    {
        local result = startDefense(_town);
        S.ConquestDefense = null;
        return result;
    }
    catch(e)
    {
        S.ConquestDefense = null;
        throw e;
    }
};

S.Mod.hook("scripts/states/world_state", function(q)
{
    q.startScriptedCombat = @(__original) function( _properties = null, _isPlayerInitiated = true, _isCombatantsVisible = true, _allowFormationPicking = true )
    {
        if (_properties != null && _properties.CombatID == "ConquestSiege" && S.ConquestDefense != null)
        {
            local town = S.ConquestDefense;
            local enemies = _properties.Entities.filter(@(_, entity) entity.Faction == ::Const.Faction.Enemy);
            enemies = S.shapeConquestSiegeEnemies(enemies, town, C.getSiegeStrength(town));
            if ("appendConquestGarrisonToCombat" in S)
            {
                local gProps = { Entities = [] };
                S.appendConquestGarrisonToCombat(gProps, town);
                foreach (soldier in gProps.Entities)
                    enemies.push(soldier);
            }
            else
            {
                local resources = C.Garrison[C.getGarrisonLevel(town)].Resources;
                if (resources > 0)
                {
                    local count = ::Math.max(2, (resources / 14).tointeger());
                    for (local i = 0; i < count; ++i)
                    {
                        local soldier = clone ::Const.World.Spawn.Troops[i % 2 == 0 ? "SkeletonLight" : "Zombie"];
                        soldier.Faction <- ::Const.Faction.PlayerAnimals;
                        enemies.push(soldier);
                    }
                }
            }
            _properties.Entities = enemies;
            if (town.getFlags().get("PaleGovernor") == true)
                S.addGovernorToCombat(_properties, town);
        }
        return __original(_properties, _isPlayerInitiated, _isCombatantsVisible, _allowFormationPicking);
    };
});

S.Mod.hook("scripts/events/events/conquest_manage_event", function(q)
{
    q.create = @(__original) function()
    {
        __original();
        foreach (screen in this.m.Screens)
        {
            if (screen.ID != "A")
                continue;
            local start = screen.start;
            screen.start = function( _event )
            {
                start.call(this, _event);
                local town = _event.m.Town.get();
                local mode = S.conquestMode(town);
                if (mode == 0 && (!S.isActive() || town.getFlags().get("PaleConquestPending") != true))
                {
                    if (getGarrison(town) >= maxGarrison)
                        this.Options = this.Options.filter(@(_, option) option.Text.find(C.T("opt_garrison")) != 0);
                    return;
                }
                if (mode == 0)
                {
                    this.Options.insert(0, { Text = "决定城镇的命运", function getResult( _event ) {
                        C.PendingEvent = "event.pale_conquest_choice"; C.Target = ::WeakTableRef(town); return 0;
                    } });
                    return;
                }
                local status = this.Text.find("\n" + C.T("manage_garrison"));
                if (status != null)
                {
                    local nextLine = this.Text.find("\n", status + 1);
                    local suffix = nextLine == null ? "" : this.Text.slice(nextLine);
                    this.Text = this.Text.slice(0, status) + "\n亡灵驻军 " + C.getGarrisonLevel(town) + " 级，每周消耗 3 点防腐尸骸。" + suffix;
                }
                local cap = S.conquestTownReserveBonus(town);
                this.Text += mode == 1 ? "\n\n统治 · 恐惧税 +25%，繁荣度每周 −1，防腐尸骸上限 +" + cap + "。" : "\n\n亡者之城 · 可从待选名单征召常驻亡灵，无活人招募、合同或税收，防腐尸骸上限 +" + cap + "。";
                this.Options = this.Options.filter(@(_, option) option.Text.find(C.T("opt_garrison")) != 0);
                this.Options.insert(this.Options.len() - 1, {
                    Text = "管理亡灵驻防",
                    function getResult( _event ) { return "PaleDefense"; }
                });
            };
        }

        this.m.Screens.push({
            ID = "PaleDefense",
            Text = "",
            Banner = "",
            Characters = [],
            Options = [],
            function start( _event )
            {
                local town = _event.m.Town.get();
                local mode = S.conquestMode(town);
                local level = getGarrison(town);
                this.Banner = "ui/banners/" + ::World.Assets.getBanner() + "s.png";
                local strength = C.getGarrisonLevel(town);
                local art = "fort_barracks";
                foreach (site in town.getActiveAttachedLocations())
                    if (site.getTypeID() == "attached_location.pale_cemetery")
                    {
                        art = "town_cemetery";
                        break;
                    }
                this.Text = "[img]gfx/ui/events/pale/" + art + ".jpg[/img]亡灵驻军 " + level + " 级";
                if (strength > level)
                    this.Text += "（勇士坐镇后 " + strength + " 级）";
                this.Text += "。防腐尸骸储备 " + S.get("Reserve") + " 点。驻军每周消耗 3 点防腐尸骸。";
                this.Options = [];
                if (mode > 0 && level < maxGarrison)
                {
                    local price = undeadHireCosts[level];
                    local text = "增编至 " + (level + 1) + " 级（" + price + " 点尸骸）";
                    if (S.get("Reserve") >= price)
                    {
                        this.Options.push({
                            Text = text,
                            function getResult( _event )
                            {
                                C.hireGarrison(town);
                                return "PaleDefense";
                            }
                        });
                    }
                    else
                        this.Text += "\n" + text + "，当前储备不足。";
                }
                if (mode == 2)
                {
                    this.Options.push({
                        Text = "征召常驻亡灵",
                        function getResult( _event )
                        {
                            S.CastlePage = "conquest_recruit";
                            return 0;
                        }
                    });
                }
                if (mode > 0 && S.oath() == S.Oath.Champion)
                {
                    this.Options.push({
                        Text = "勇士坐镇",
                        function getResult( _event )
                        {
                            S.CastlePage = "conquest_governor";
                            return 0;
                        }
                    });
                }
                if (mode > 0 && S.oath() == S.Oath.Scourge && level >= maxGarrison)
                {
                    local flags = town.getFlags();
                    if (flags.get("PaleOverlord") == true)
                    {
                        local oName = flags.get("PaleOverlordName");
                        this.Text += "\n\n古墓督军：" + (typeof oName == "string" && oName != "" ? oName : "已敕封") + "（驻军 4 级）。";
                    }
                    else
                    {
                        this.Options.push({
                            Text = "敕封古墓督军（消耗 1 枚古代魂玉）",
                            function getResult( _event )
                            {
                                local msg = S.consecrateTownOverlord(town);
                                town.getFlags().set("ConquestLastResult", msg);
                                return "PaleDefense";
                            }
                        });
                    }
                }
                this.Options.push({
                    Text = "返回城镇管理",
                    function getResult( _event ) { return "A"; }
                });
            }
        });
    };
});
