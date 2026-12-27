// Здания внутри поселения (кузница, бронник и т.д.). У поселения 6 ячеек, как на экране города.

::Conquest.TownBuildings <- [
	{ Key = "weaponsmith",  Name = "Оружейник", En = "Weaponsmith",      Cost = 4000, Days = 8, South = "weaponsmith_oriental" },
	{ Key = "armorsmith",   Name = "Бронник", En = "Armorer",        Cost = 4000, Days = 8, South = "armorsmith_oriental" },
	{ Key = "fletcher",     Name = "Лучный мастер", En = "Fletcher",  Cost = 2500, Days = 6 },
	{ Key = "tavern",       Name = "Таверна", En = "Tavern",        Cost = 2000, Days = 5 },
	{ Key = "temple",       Name = "Храм", En = "Temple",           Cost = 3000, Days = 7, South = "temple_oriental" },
	{ Key = "training_hall", Name = "Тренировочный зал", En = "Training Hall", Cost = 5000, Days = 10 },
	{ Key = "barber",       Name = "Цирюльник", En = "Barber",      Cost = 1500, Days = 4 },
	{ Key = "kennel",       Name = "Псарня", En = "Kennel",         Cost = 2500, Days = 6 },
	{ Key = "alchemist",    Name = "Алхимик", En = "Alchemist",        Cost = 3500, Days = 8 },
	{ Key = "taxidermist",  Name = "Таксидермист", En = "Taxidermist",   Cost = 3000, Days = 7, South = "taxidermist_oriental" }
];

::Conquest.getTownBuilding <- function( _key )
{
	foreach( b in ::Conquest.TownBuildings )
	{
		if (b.Key == _key)
		{
			return b;
		}
	}

	return null;
}

::Conquest.getTownBuildingScript <- function( _s, _b )
{
	local key = ::isKindOf(_s, "city_state") && ("South" in _b) ? _b.South : _b.Key;
	return "scripts/entity/world/settlements/buildings/" + key + "_building";
}

::Conquest.hasTownBuilding <- function( _s, _b )
{
	if (_s.hasBuilding("building." + _b.Key))
	{
		return true;
	}

	return ("South" in _b) && _s.hasBuilding("building." + _b.South);
}

::Conquest.getFreeTownSlots <- function( _s )
{
	local n = 0;

	foreach( b in _s.m.Buildings )
	{
		if (b == null)
		{
			n++;
		}
	}

	return n;
}

::Conquest.getBuildableTown <- function( _s )
{
	local ret = [];

	if (::Conquest.getFreeTownSlots(_s) == 0)
	{
		return ret;
	}

	foreach( b in ::Conquest.TownBuildings )
	{
		if (!::Conquest.hasTownBuilding(_s, b))
		{
			ret.push(b);
		}
	}

	return ret;
}

::Conquest.finishTownBuilding <- function( _s, _b )
{
	local flags = _s.getFlags();

	if (::Conquest.getFreeTownSlots(_s) == 0 || ::Conquest.hasTownBuilding(_s, _b))
	{
		::World.Assets.addMoney(flags.get("ConquestBuildPaid"));
		flags.set("ConquestLastResult", ::Conquest.N(_b) + ::Conquest.T("no_slot"));
		return;
	}

	_s.addBuilding(::new(::Conquest.getTownBuildingScript(_s, _b)));
	_s.updateShop(true);
	flags.set("ConquestLastResult", ::Conquest.N(_b) + ::Conquest.T("built"));
	::logInfo("[Conquest] " + _s.getName() + ": построено здание " + _b.Key);
}
