// Строительство пристроек в своих поселениях.
// Правила местности взяты из того, как ванильные поселения строят эти же пристройки (чуть мягче).

local T = ::Const.World.TerrainType;
local forests = [ T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest ];
local open = [ T.Plains, T.Hills, T.Steppe, T.Tundra, T.Snow ];
local all = clone open;
all.extend(forests);
all.push(T.Swamp);
local south = [ T.Desert, T.Oasis, T.Steppe, T.Plains, T.Hills ];

::Conquest.Buildings <- [
	{ Key = "lumber_camp",       Name = "Лесопилка", En = "Lumber Camp",            Cost = 1500, Days = 5, Terrain = all,                                  Near = forests },
	{ Key = "hunters_cabin",     Name = "Хижина охотника", En = "Hunter's Cabin",      Cost = 1000, Days = 4, Terrain = all,                                  Near = forests },
	{ Key = "fletchers_hut",     Name = "Хижина лучника", En = "Fletcher's Hut",       Cost = 1500, Days = 5, Terrain = all,                                  Near = [] },
	{ Key = "gatherers_hut",     Name = "Хижина собирателя", En = "Gatherer's Hut",    Cost = 800,  Days = 3, Terrain = all,                                  Near = [] },
	{ Key = "herbalists_grove",  Name = "Роща травника", En = "Herbalist's Grove",        Cost = 1200, Days = 4, Terrain = all,                                  Near = [] },
	{ Key = "wheat_fields",      Name = "Пшеничные поля", En = "Wheat Fields",       Cost = 1000, Days = 4, Terrain = [ T.Plains, T.Steppe, T.Tundra ],     Near = [] },
	{ Key = "orchard",           Name = "Сад", En = "Orchard",                  Cost = 1000, Days = 4, Terrain = [ T.Plains, T.Hills ],                Near = [] },
	{ Key = "pig_farm",          Name = "Свиноферма", En = "Pig Farm",           Cost = 1000, Days = 4, Terrain = [ T.Plains, T.Hills, T.Tundra, T.Swamp ], Near = [] },
	{ Key = "goat_herd",         Name = "Козье стадо", En = "Goat Herd",          Cost = 900,  Days = 3, Terrain = open,                                 Near = [] },
	{ Key = "beekeeper",         Name = "Пасека", En = "Beekeeper",               Cost = 1000, Days = 4, Terrain = [ T.Plains, T.Hills, T.Steppe ],      Near = [] },
	{ Key = "brewery",           Name = "Пивоварня", En = "Brewery",            Cost = 1800, Days = 6, Terrain = open,                                 Near = [] },
	{ Key = "winery",            Name = "Винодельня", En = "Winery",           Cost = 2000, Days = 6, Terrain = open,                                 Near = [] },
	{ Key = "leather_tanner",    Name = "Кожевня", En = "Leather Tannery",              Cost = 1500, Days = 5, Terrain = open,                                 Near = [] },
	{ Key = "wool_spinner",      Name = "Прядильня", En = "Wool Spinner",            Cost = 1200, Days = 4, Terrain = [ T.Plains, T.Tundra, T.Steppe ],     Near = [] },
	{ Key = "workshop",          Name = "Мастерская", En = "Workshop",           Cost = 2000, Days = 6, Terrain = open,                                 Near = [] },
	{ Key = "surface_iron_vein", Name = "Железная жила", En = "Iron Vein",        Cost = 2500, Days = 7, Terrain = open,                                 Near = [] },
	{ Key = "surface_copper_vein", Name = "Медная жила", En = "Copper Vein",        Cost = 2200, Days = 7, Terrain = open,                                 Near = [] },
	{ Key = "ore_smelters",      Name = "Плавильня", En = "Ore Smelter",            Cost = 2500, Days = 7, Terrain = open,                                 Near = [] },
	{ Key = "blast_furnace",     Name = "Доменная печь", En = "Blast Furnace",        Cost = 3000, Days = 8, Terrain = open,                                 Near = [] },
	{ Key = "salt_mine",         Name = "Соляная шахта", En = "Salt Mine",        Cost = 2500, Days = 7, Terrain = open,                                 Near = [ T.Hills ] },
	{ Key = "gem_mine",          Name = "Самоцветная шахта", En = "Gem Mine",    Cost = 3500, Days = 9, Terrain = open,                                 Near = [ T.Hills ] },
	{ Key = "trapper",           Name = "Лагерь трапперов", En = "Trappers' Camp",     Cost = 1000, Days = 4, Terrain = [ T.Hills, T.Snow, T.Tundra, T.Plains ], Near = [] },
	{ Key = "peat_pit",          Name = "Торфяник", En = "Peat Pit",             Cost = 800,  Days = 3, Terrain = [ T.Swamp, T.Plains, T.Tundra ],      Near = [] },
	{ Key = "mushroom_grove",    Name = "Грибная роща", En = "Mushroom Grove",         Cost = 900,  Days = 3, Terrain = [ T.Swamp ],                          Near = [] },
	{ Key = "fishing_huts",      Name = "Рыбацкие хижины", En = "Fishing Huts",      Cost = 900,  Days = 3, Terrain = open,                                 Near = [ T.Shore ] },
	{ Key = "amber_collector",   Name = "Сборщики янтаря", En = "Amber Collectors",      Cost = 1500, Days = 5, Terrain = open,                                 Near = [ T.Shore ] },
	{ Key = "militia_trainingcamp", Name = "Лагерь ополчения", En = "Militia Camp",  Cost = 2500, Days = 7, Terrain = open,                                 Near = [], Road = true },
	{ Key = "wooden_watchtower", Name = "Деревянная башня", En = "Wooden Watchtower",     Cost = 1500, Days = 5, Terrain = open,                                 Near = [], Distance = 2, Road = true },
	{ Key = "fortified_outpost", Name = "Укреплённый форпост", En = "Fortified Outpost",  Cost = 4000, Days = 10, Terrain = open,                                Near = [], Road = true },
	{ Key = "incense_dryer",     Name = "Сушильня благовоний", En = "Incense Dryer",  Cost = 2000, Days = 6, Terrain = south,                                Near = [] },
	{ Key = "silk_farm",         Name = "Шелковичная ферма", En = "Silk Farm",    Cost = 2000, Days = 6, Terrain = south,                                Near = [] },
	{ Key = "plantation",        Name = "Плантация", En = "Plantation",            Cost = 1800, Days = 6, Terrain = south,                                Near = [] },
	{ Key = "dye_maker",         Name = "Красильня", En = "Dye Maker",            Cost = 1500, Days = 5, Terrain = [ T.Hills, T.Steppe, T.Tundra, T.Desert, T.Oasis ], Near = [] }
];

::Conquest.MaxExtraLocations <- 3;  // сколько пристроек можно добавить сверх ванильного лимита

::Conquest.getBuilding <- function( _key )
{
	foreach( b in ::Conquest.Buildings )
	{
		if (b.Key == _key)
		{
			return b;
		}
	}

	return null;
}

::Conquest.getScript <- function( _b )
{
	return "scripts/entity/world/attached_location/" + _b.Key + "_location";
}

::Conquest.getCost <- function( _b )
{
	return ::Math.round(_b.Cost * ::Const.Difficulty.BuyPriceMult[::World.Assets.getEconomicDifficulty()]);
}

::Conquest.getLocationLimit <- function( _s )
{
	return _s.m.AttachedLocationsMax + ::Conquest.MaxExtraLocations;
}

// Есть ли рядом с поселением клетка нужной местности (грубая проверка, чтобы не предлагать заведомо невозможное).
::Conquest.isTerrainNearby <- function( _s, _b )
{
	local myTile = _s.getTile();
	local r = 2 + ("Distance" in _b ? _b.Distance : 1);

	for( local x = myTile.SquareCoords.X - r; x <= myTile.SquareCoords.X + r; x = ++x )
	{
		for( local y = myTile.SquareCoords.Y - r; y <= myTile.SquareCoords.Y + r; y = ++y )
		{
			if (!::World.isValidTileSquare(x, y))
			{
				continue;
			}

			local tile = ::World.getTileSquare(x, y);

			if (tile.IsOccupied || _b.Terrain.find(tile.Type) == null)
			{
				continue;
			}

			if (_b.Near.len() == 0)
			{
				return true;
			}

			for( local i = 0; i < 6; i = ++i )
			{
				if (tile.hasNextTile(i) && _b.Near.find(tile.getNextTile(i).Type) != null)
				{
					return true;
				}
			}
		}
	}

	return false;
}

// Что можно построить в этом поселении прямо сейчас.
::Conquest.getBuildable <- function( _s )
{
	local ret = [];

	if (_s.getAttachedLocations().len() >= ::Conquest.getLocationLimit(_s))
	{
		return ret;
	}

	foreach( b in ::Conquest.Buildings )
	{
		if (::Conquest.hasLocation(_s, "attached_location." + b.Key))
		{
			continue;
		}

		if (!::Conquest.isTerrainNearby(_s, b))
		{
			continue;
		}

		ret.push(b);
	}

	return ret;
}

::Conquest.getRuined <- function( _s )
{
	local ret = [];

	foreach( a in _s.getAttachedLocations() )
	{
		if (!a.isActive() && a.isUsable() && a.getFlags().get("FH_ManagedFacility") != true)
		{
			ret.push(a);
		}
	}

	return ret;
}

::Conquest.getRepairCost <- function( _s )
{
	return ::Conquest.getRuined(_s).len() * 400;
}

::Conquest.getConstruction <- function( _s )
{
	local key = _s.getFlags().get("ConquestBuild");

	if (key == false || key == "")
	{
		return null;
	}

	local isTown = _s.getFlags().get("ConquestBuildKind") == "town";
	return {
		Building = isTown ? ::Conquest.getTownBuilding(key) : ::Conquest.getBuilding(key),
		IsTown = isTown,
		Day = _s.getFlags().get("ConquestBuildDay")
	};
}

::Conquest.orderBuilding <- function( _s, _b, _isTown = false )
{
	if (_b == null || !::Conquest.isOwnedByPlayer(_s) || ::Conquest.getConstruction(_s) != null || ::Conquest.isBesieged(_s)) return false;
	local price = ::Conquest.getCost(_b);
	if (price < 0 || ::World.Assets.getMoney() < price) return false;
	::World.Assets.addMoney(-price);
	_s.getFlags().set("ConquestBuild", _b.Key);
	_s.getFlags().set("ConquestBuildKind", _isTown ? "town" : "location");
	_s.getFlags().set("ConquestBuildDay", ::World.getTime().Days + _b.Days);
	_s.getFlags().set("ConquestBuildPaid", price);
	_s.getFlags().set("ConquestLastResult", "");
	::logInfo("[Conquest] " + _s.getName() + ": заказано " + _b.Key);
}

::Conquest.repairAll <- function( _s )
{
	if (!::Conquest.isOwnedByPlayer(_s)) return false;
	local ruined = ::Conquest.getRuined(_s), price = 400 * ruined.len();
	if (price == 0 || ::World.Assets.getMoney() < price) return false;
	::World.Assets.addMoney(-price);
	foreach( a in ruined )
	{
		a.setActive(true);
	}

	_s.updateProduce();
	_s.updateShop(true);
}

// Вызывается из onUpdate поселения: когда срок вышел, ставим пристройку на карту.
::Conquest.updateConstruction <- function( _s )
{
	local c = ::Conquest.getConstruction(_s);

	if (c == null || ::World.getTime().Days < c.Day)
	{
		return;
	}

	local flags = _s.getFlags();
	flags.set("ConquestBuild", "");

	if (c.Building == null)
	{
		return;
	}

	local b = c.Building;

	if (c.IsTown)
	{
		::Conquest.finishTownBuilding(_s, b);
		return;
	}

	local before = _s.getAttachedLocations().len();
	local oldMax = _s.m.AttachedLocationsMax;
	_s.m.AttachedLocationsMax = before + 1;
	_s.buildAttachedLocation(1, ::Conquest.getScript(b), b.Terrain, b.Near, "Distance" in b ? b.Distance : 1, "Road" in b && b.Road);
	_s.m.AttachedLocationsMax = oldMax;

	if (_s.getAttachedLocations().len() > before)
	{
		local loc = _s.getAttachedLocations()[_s.getAttachedLocations().len() - 1];
		loc.setFaction(_s.getFaction());
		loc.setActive(true);
		_s.updateProduce();
		_s.updateShop(true);
		flags.set("ConquestLastResult", ::Conquest.N(b) + ::Conquest.T("built"));
		::logInfo("[Conquest] " + _s.getName() + ": построено " + b.Key);
	}
	else
	{
		::World.Assets.addMoney(flags.get("ConquestBuildPaid"));
		flags.set("ConquestLastResult", ::Conquest.N(b) + ::Conquest.T("no_room"));
		::logInfo("[Conquest] " + _s.getName() + ": не удалось построить " + b.Key);
	}
}

::Conquest.join <- function( _list )
{
	local ret = "";

	foreach( i, s in _list )
	{
		ret = ret + (i == 0 ? "" : ", ") + s;
	}

	return ret;
}

// В отличие от ванильного hasAttachedLocation учитывает и разрушенные пристройки.
::Conquest.hasLocation <- function( _s, _id )
{
	foreach( a in _s.getAttachedLocations() )
	{
		if (a.getTypeID() == _id)
		{
			return true;
		}
	}

	return false;
}
