// Общая логика: фракция игрока, поиск города рядом, захват.

::Conquest.RealmScript <- "scripts/factions/conquest_realm_faction";

::Conquest.getRealm <- function( _create = false )
{
	foreach( f in ::World.FactionManager.getFactions() )
	{
		if (f != null && ::isKindOf(f, "conquest_realm_faction"))
		{
			return f;
		}
	}

	if (!_create)
	{
		return null;
	}

	local fm = ::World.FactionManager;
	local f = ::new(::Conquest.RealmScript);
	f.setID(fm.m.Factions.len());
	f.setName(::World.Assets.getName());
	f.setDescription(::Conquest.T("realm_desc") + ::World.Assets.getName() + ".");
	f.setMotto(::Conquest.T("realm_motto"));
	f.setDiscovered(true);
	f.setBanner(::World.Assets.getBannerID());
	fm.m.Factions.push(f);
	f.setPlayerRelation(100.0);
	::logInfo("[Conquest] создана фракция игрока, ID " + f.getID());
	return f;
}

::Conquest.isOwnedByPlayer <- function( _s )
{
	// getOwner() отдаёт WeakTableRef, isKindOf по нему не работает, поэтому сравниваем ID.
	local o = _s.getOwner();

	if (o == null || o.isNull())
	{
		return false;
	}

	// The owner is a weak reference. Resolve its current faction slot before
	// checking the class instead of scanning every faction for each price.
	local id = o.getID(), factions = ::World.FactionManager.getFactions();
	if (typeof id == "integer" && id >= 0 && id < factions.len())
	{
		local f = factions[id];
		if (f != null && f.getID() == id)
			return ::isKindOf(f, "conquest_realm_faction");
	}
	// Preserve compatibility with campaigns that reorder the faction list.
	local realm = ::Conquest.getRealm();
	return realm != null && id == realm.getID();
}

// Ближайшее поселение рядом с отрядом (на той же клетке или соседней).
::Conquest.getNearbySettlement <- function()
{
	local player = ::World.State.getPlayer();
	local best = null;
	local bestDist = 9999;

	foreach( s in ::World.EntityManager.getSettlements() )
	{
		if (!::Conquest.canTarget(s))
		{
			continue;
		}

		local d = s.getTile().getDistanceTo(player.getTile());

		if (d <= 1 && d < bestDist)
		{
			best = s;
			bestDist = d;
		}
	}

	return best;
}

::Conquest.getDefenderFaction <- function( _s )
{
	// Возвращаем саму фракцию, а не WeakTableRef, чтобы везде с ней можно было работать одинаково.
	local o = _s.getOwner();

	if (o != null && !o.isNull())
	{
		return o.get();
	}

	return ::World.FactionManager.getFaction(_s.getFaction());
}

// Сила гарнизона: ресурсы поселения + время кампании.
::Conquest.getGarrisonStrength <- function( _s )
{
	local d = 1.0 + ::Math.minf(2.0, ::World.getTime().Days * 0.0115);
	return _s.getResources() * 1.2 * d * ::Const.Difficulty.EnemyMult[::World.Assets.getCombatDifficulty()];
}

::Conquest.getGarrisonTemplate <- function( _s )
{
	if (::isKindOf(_s, "city_state"))
	{
		return ::Const.World.Spawn.Southern;
	}

	if (_s.isMilitary() || _s.getFlags().get("FH_Kind") == "north")
	{
		return ::Const.World.Spawn.Noble;
	}

	return ::Const.World.Spawn.Militia;
}

// Объявление войны: отношения с хозяином и самим поселением падают.
::Conquest.onAssaultStarted <- function( _s )
{
	local reason = ::Conquest.T("assault_reason") + _s.getName();
	local owner = _s.getOwner();

	if (owner != null && !owner.isNull() && !::Conquest.isOwnedByPlayer(_s))
	{
		owner.addPlayerRelation(-::Math.max(60.0, owner.getPlayerRelation()), reason);
	}

	local civ = _s.getFactionOfType(::Const.FactionType.Settlement);

	if (civ != null)
	{
		civ.addPlayerRelationEx(-::Math.max(40.0, civ.getPlayerRelation()), reason);
	}

	::World.Assets.addMoralReputation(-5);
}

::Conquest.startAssault <- function( _s )
{
	local p = ::World.State.getLocalCombatProperties(::World.State.getPlayer().getPos(), true);
	p.CombatID = "ConquestAssault";
	p.Parties = [];
	p.Entities = [];
	p.TerrainTemplate = ::Const.World.TerrainTacticalTemplate[_s.getTile().TacticalType];
	p.Tile = _s.getTile();
	p.LocationTemplate = clone ::Const.Tactical.LocationTemplate;
	p.LocationTemplate.Template = clone p.LocationTemplate.Template;
	local isSouth = ::isKindOf(_s, "city_state");
	local isFort = _s.isMilitary() || _s.getFlags().get("FH_Kind") == "north";
	p.LocationTemplate.Template[0] = isSouth ? "tactical.fh_desert_citadel" : (isFort ? "tactical.fh_castle_siege" : "tactical.human_camp");
	p.LocationTemplate.Fortification = isFort || isSouth ? ::Const.Tactical.FortificationType.Walls : ::Const.Tactical.FortificationType.Palisade;
	p.LocationTemplate.CutDownTrees = true;
	p.LocationTemplate.AdditionalRadius = 5;
	p.PlayerDeploymentType = ::Const.Tactical.DeploymentType.Edge;
	p.EnemyDeploymentType = ::Const.Tactical.DeploymentType.Center;
	p.IsAutoAssigningBases = false;
	p.IsFleeingProhibited = false;

	local defender = ::Conquest.getDefenderFaction(_s);
	local hasBoss = "FactionBossTracks" in ::Const.Music;

	if (isSouth)
	{
		p.Music = hasBoss && "SouthernCity" in ::Const.Music.FactionBossTracks ? ::Const.Music.FactionBossTracks.SouthernCity : ::Const.Music.OrientalCityStateTracks;
	}
	else if (isFort)
	{
		p.Music = hasBoss && "NobleCitadel" in ::Const.Music.FactionBossTracks ? ::Const.Music.FactionBossTracks.NobleCitadel : ::Const.Music.NobleTracks;
	}
	else
	{
		p.Music = "TownRaidTracks" in ::Const.Music ? ::Const.Music.TownRaidTracks : ::Const.Music.CivilianTracks;
	}

	local banner = defender != null ? defender.getBannerSmall() : "";
	p.EnemyBanners = banner != "" ? [ banner ] : [ "banner_noble_11" ];
	local r = ::Conquest.Battle;
	if (r != null && "deploy" in ::Conquest.Adapter && ::Conquest.Adapter.deploy(_s, r, p))
	{
		if (p.Entities.len() == 0) return false;
	}
	else ::Const.World.Common.addUnitsToCombat(p.Entities, ::Conquest.getGarrisonTemplate(_s), ::Conquest.getGarrisonStrength(_s), ::Const.Faction.Enemy);
	// Как во встроенных событиях: без окна выбора боя, иначе оно прячется под окном события.
	return ::World.State.startScriptedCombat(p, false, false, true);
}

// Передача поселения новому хозяину (игроку при захвате, знати при потере).
::Conquest.applyTransfer <- function( _s, _newOwner )
{
	local old = [];

	foreach( id in clone _s.getFactions() )
	{
		local f = ::World.FactionManager.getFaction(id);

		if (f == null || f.getType() == ::Const.FactionType.Settlement || f.getID() == _newOwner.getID())
		{
			continue;
		}

		old.push(f);
	}

	foreach( f in old )
	{
		f.removeSettlement(_s);
		_s.removeFaction(f.getID());

	}

	_newOwner.addSettlement(_s, true);

	// Если у поселения нет своей «гражданской» фракции (замки, города-государства),
	// владелец становится и основной фракцией.
	local civ = _s.getFactionOfType(::Const.FactionType.Settlement);
	local main = civ != null ? civ : _newOwner;
	_s.m.Factions.remove(_s.m.Factions.find(main.getID()));
	_s.m.Factions.insert(0, main.getID());
	_s.setFaction(main.getID());

	foreach( a in _s.getAttachedLocations() )
	{
		a.setFaction(main.getID());
	}

	if (civ != null)
	{
		foreach( f in old )
		{
			civ.removeAlly(f.getID());
			f.removeAlly(civ.getID());
		}

		civ.addAlly(_newOwner.getID());
		_newOwner.addAlly(civ.getID());
	}

	return civ;
}

// Захват: поселение уходит от старых владельцев к фракции игрока.
::Conquest.capture <- function( _s )
{
	if (!::Conquest.canTarget(_s) || ::Conquest.isOwnedByPlayer(_s)) return;
	local former = ::Conquest.getDefenderFaction(_s);
	local realm = ::Conquest.getRealm(true);
	local flags = _s.getFlags();
	local civ = ::Conquest.transfer(_s, realm);
	if (!::Conquest.isOwnedByPlayer(_s)) return;

	if (former != null && former.getID() != realm.getID() && former.getType() != ::Const.FactionType.Settlement)
	{
		flags.set("ConquestFormerOwner", former.getID());
	}

	flags.set("ConquestCaptureDay", ::World.getTime().Days);

	if (civ != null)
	{
		civ.setPlayerRelation(::Math.maxf(civ.getPlayerRelation(), 70.0));
	}

	::logInfo("[Conquest] захвачено: " + _s.getName());
}

::Conquest.syncBanners <- function()
{
	local realm = ::Conquest.getRealm();

	if (realm != null)
	{
		realm.syncBanner();
	}
}
