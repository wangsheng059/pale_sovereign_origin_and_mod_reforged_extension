// Гарнизон и ответные осады.
// Всё состояние хранится во флагах поселения и World.Statistics (они сохраняются в сейве).

::Conquest.Garrison <- [
	{ Name = "нет", En = "none",             HireCost = 0,    Upkeep = 0,   HoldChance = 0,  Resources = 0 },
	{ Name = "дозор", En = "watch",           HireCost = 1500, Upkeep = 60,  HoldChance = 25, Resources = 60 },
	{ Name = "стража", En = "guard",          HireCost = 3500, Upkeep = 140, HoldChance = 50, Resources = 120 },
	{ Name = "крепкий гарнизон", En = "strong garrison", HireCost = 7000, Upkeep = 260, HoldChance = 75, Resources = 200 }
];

::Conquest.SiegeGraceDays <- 10;   // столько дней после захвата город не трогают
::Conquest.SiegeDeadlineDays <- 3; // столько дней есть, чтобы прийти на помощь
::Conquest.SiegeDailyChance <- 4;  // % в день на каждый город (минус 1% за уровень гарнизона)

::Conquest.getGarrisonLevel <- function( _s )
{
	local g = _s.getFlags().get("ConquestGarrison");
	return g == false ? 0 : g;
}

::Conquest.getGarrisonUpkeep <- function()
{
	local total = 0;

	foreach( s in ::Conquest.getOwnedSettlements() )
	{
		total += ::Conquest.Garrison[::Conquest.getGarrisonLevel(s)].Upkeep;
	}

	return total;
}

::Conquest.hireGarrison <- function( _s )
{
	local lvl = ::Conquest.getGarrisonLevel(_s) + 1;
	if (!::Conquest.isOwnedByPlayer(_s) || lvl >= ::Conquest.Garrison.len() || ::World.Assets.getMoney() < ::Conquest.Garrison[lvl].HireCost) return false;
	::World.Assets.addMoney(-::Conquest.Garrison[lvl].HireCost);
	_s.getFlags().set("ConquestGarrison", lvl);
	_s.getFlags().set("ConquestLastResult", ::Conquest.T("garrison_up") + ::Conquest.N(::Conquest.Garrison[lvl]) + ".");
}

// --- Осады ---

::Conquest.isBesieged <- function( _s )
{
	local f = _s.getFlags().get("ConquestSiegeFaction");
	return f != false && f >= 0;
}

::Conquest.getSiegeFaction <- function( _s )
{
	return ::Conquest.isBesieged(_s) ? ::World.FactionManager.getFaction(_s.getFlags().get("ConquestSiegeFaction")) : null;
}

// Кто придёт отбивать: бывший хозяин, иначе ближайший знатный дом (или город-государство на юге).
::Conquest.findAvenger <- function( _s )
{
	local fm = ::World.FactionManager;
	local id = _s.getFlags().get("ConquestFormerOwner");

	if (id != false)
	{
		local f = fm.getFaction(id);

		if (f != null && f.isActive() && f.getSettlements().len() != 0)
		{
			return f;
		}
	}

	local ftype = ::isKindOf(_s, "city_state") ? ::Const.FactionType.OrientalCityState : ::Const.FactionType.NobleHouse;
	local best = null;
	local bestDist = 9999;

	foreach( f in fm.getFactionsOfType(ftype) )
	{
		foreach( s in f.getSettlements() )
		{
			local d = s.getTile().getDistanceTo(_s.getTile());

			if (d < bestDist)
			{
				best = f;
				bestDist = d;
			}
		}
	}

	return best;
}

::Conquest.getSiegeStrength <- function( _s )
{
	local d = 1.0 + ::Math.minf(2.0, ::World.getTime().Days * 0.0115);
	return _s.getResources() * 1.3 * d * ::Const.Difficulty.EnemyMult[::World.Assets.getCombatDifficulty()];
}

::Conquest.startSiege <- function( _s, _f )
{
	if (_f == null || !::Conquest.isOwnedByPlayer(_s) || ::Conquest.isBesieged(_s)) return false;
	local flags = _s.getFlags();
	flags.set("ConquestSiegeFaction", _f.getID());
	flags.set("ConquestSiegeDeadline", ::World.getTime().Days + ::Conquest.SiegeDeadlineDays);
	_s.addSituation(::new("scripts/entity/world/settlements/situations/besieged_situation"), ::Conquest.SiegeDeadlineDays + 2);
	::Conquest.notify("SiegeStarted", _s, _f.getName());
	::logInfo("[Conquest] осада " + _s.getName() + " фракцией " + _f.getName());
}

::Conquest.endSiege <- function( _s )
{
	local flags = _s.getFlags();
	flags.set("ConquestSiegeFaction", -1);
	flags.set("ConquestSiegeDeadline", 0);
	_s.removeSituationByID("situation.besieged");
}

// Осада снята (игрок победил или гарнизон устоял).
::Conquest.onSiegeRepelled <- function( _s, _byPlayer )
{
	local f = ::Conquest.getSiegeFaction(_s);
	::Conquest.endSiege(_s);

	if (_byPlayer)
	{
		_s.getFlags().set("ConquestProsperity", ::Math.min(::Conquest.MaxProsperity, ::Conquest.getProsperity(_s) + 1));
	}

	_s.getFlags().set("ConquestCaptureDay", ::World.getTime().Days);
	_s.getFlags().set("ConquestLastResult", ::Conquest.T("siege_repelled") + (f != null ? " (" + f.getName() + ")" : "") + ".");
}

// Город пал: возвращается тому, кто осаждал.
::Conquest.onSiegeLost <- function( _s )
{
	local f = ::Conquest.getSiegeFaction(_s);
	if (f == null || !::Conquest.isOwnedByPlayer(_s))
	{
		::Conquest.endSiege(_s);
		return false;
	}
	local prosperity = ::Conquest.getProsperity(_s);
	::Conquest.transfer(_s, f);
	if (::Conquest.ownerID(_s) != f.getID()) return false;
	::Conquest.endSiege(_s);
	local flags = _s.getFlags();
	flags.set("ConquestGarrison", 0);
	flags.set("ConquestProsperity", prosperity / 2);
	flags.set("ConquestBuild", "");
	_s.addSituation(::new("scripts/entity/world/settlements/situations/conquered_situation"));
	return true;
}

::Conquest.updateSieges <- function()
{
	local stats = ::World.Statistics.getFlags();
	local today = ::World.getTime().Days;

	if (stats.get("ConquestLastSiegeDay") == today)
	{
		return;
	}

	stats.set("ConquestLastSiegeDay", today);
	local owned = ::Conquest.getOwnedSettlements();
	local anyBesieged = false;

	foreach( s in owned )
	{
		if (!::Conquest.isBesieged(s))
		{
			continue;
		}

		anyBesieged = true;

		if (today < s.getFlags().get("ConquestSiegeDeadline"))
		{
			continue;
		}

		// Игрок не пришёл: всё решает гарнизон.
		local f = ::Conquest.getSiegeFaction(s);
		local name = f != null ? f.getName() : ::Conquest.T("enemy");

		if (::Math.rand(1, 100) <= ::Conquest.Garrison[::Conquest.getGarrisonLevel(s)].HoldChance)
		{
			::Conquest.onSiegeRepelled(s, false);
			::Conquest.notify("SiegeHeld", s, name);
		}
		else
		{
			if (::Conquest.onSiegeLost(s)) ::Conquest.notify("SiegeLost", s, name);
		}
	}

	if (anyBesieged)
	{
		return;
	}

	// Новая осада: не больше одной одновременно.
	foreach( s in owned )
	{
		local captured = s.getFlags().get("ConquestCaptureDay");

		if (captured != false && today - captured < ::Conquest.SiegeGraceDays)
		{
			continue;
		}

		local chance = ::Math.max(1, ::Conquest.SiegeDailyChance - ::Conquest.getGarrisonLevel(s));

		if (::Math.rand(1, 100) > chance)
		{
			continue;
		}

		local f = ::Conquest.findAvenger(s);

		// С теми, кто с вами дружит, войны за город нет.
		if (f == null || f.isAlliedWithPlayer())
		{
			continue;
		}

		::Conquest.startSiege(s, f);
		return;
	}
}

// Бой за осаждённый город: враги снаружи, гарнизон на вашей стороне.
::Conquest.startSiegeBattle <- function( _s )
{
	local f = ::Conquest.getSiegeFaction(_s);
	local p = ::World.State.getLocalCombatProperties(::World.State.getPlayer().getPos(), true);
	p.CombatID = "ConquestSiege";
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
	// Как в ванильных боях с союзниками (decisive_battle): линия против линии.
	// Edge для врагов игра не поддерживает: никто не появлялся, и бой сразу засчитывался как поражение.
	p.PlayerDeploymentType = ::Const.Tactical.DeploymentType.Line;
	p.EnemyDeploymentType = ::Const.Tactical.DeploymentType.Line;
	p.IsAutoAssigningBases = false;
	local hasBoss = "FactionBossTracks" in ::Const.Music;
	if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive() && hasBoss && "NecropolisDefense" in ::Const.Music.FactionBossTracks)
		p.Music = ::Const.Music.FactionBossTracks.NecropolisDefense;
	else if (isSouth)
		p.Music = hasBoss && "SouthernCity" in ::Const.Music.FactionBossTracks ? ::Const.Music.FactionBossTracks.SouthernCity : ::Const.Music.OrientalCityStateTracks;
	else
		p.Music = hasBoss && "NobleCitadel" in ::Const.Music.FactionBossTracks ? ::Const.Music.FactionBossTracks.NobleCitadel : ::Const.Music.NobleTracks;
	p.EnemyBanners = [ f != null ? f.getBannerSmall() : "banner_noble_11" ];
	p.AllyBanners = [ ::World.Assets.getBanner() ];
	local template = ::isKindOf(_s, "city_state") ? ::Const.World.Spawn.Southern : ::Const.World.Spawn.Noble;
	local r = ::Conquest.Battle;
	if (r != null && "deploy" in ::Conquest.Adapter && ::Conquest.Adapter.deploy(_s, r, p))
	{
		if (p.Entities.len() == 0) return false;
		p.FH_Expedition <- true;
	}
	else ::Const.World.Common.addUnitsToCombat(p.Entities, template, ::Conquest.getSiegeStrength(_s), ::Const.Faction.Enemy);
	local res = ::Conquest.Garrison[::Conquest.getGarrisonLevel(_s)].Resources;

	if (res > 0)
	{
		local garrisonTemplate = _s.isMilitary() ? ::Const.World.Spawn.Noble : ::Const.World.Spawn.Militia;
		::Const.World.Common.addUnitsToCombat(p.Entities, garrisonTemplate, res, _s.getFaction());
	}
	if ("PaleSovereign" in ::getroottable() && "FH" in ::PaleSovereign && "capitalGuard" in ::PaleSovereign.FH)
		::PaleSovereign.FH.capitalGuard(_s,p.Entities);

	return ::World.State.startScriptedCombat(p, false, false, true);
}

// --- Сообщения игроку (показываются, когда экран свободен) ---

::Conquest.notify <- function( _screen, _s, _enemyName )
{
	local stats = ::World.Statistics.getFlags();
	stats.set("ConquestNotice", _screen);
	stats.set("ConquestNoticeTown", _s.getID());
	stats.set("ConquestNoticeEnemy", _enemyName);
}

::Conquest.tryShowNotice <- function()
{
	local n = ::World.Statistics.getFlags().get("ConquestNotice");

	if (n == false || n == "" || !::Conquest.isWorldFree())
	{
		return false;
	}

	::World.Events.fire("event.conquest_siege", false);
	return true;
}

// Какое окно открыть у поселения: штурм чужого, оборона осаждённого своего, управление своим.
::Conquest.getEventFor <- function( _s )
{
	if (!::Conquest.isOwnedByPlayer(_s))
	{
		return "event.conquest_assault";
	}

	return ::Conquest.isBesieged(_s) ? "event.conquest_siege" : "event.conquest_manage";
}
