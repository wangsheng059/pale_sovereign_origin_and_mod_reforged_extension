// Beast Champion Rate & Per-Battle Cap Guard (Plan 1)
// 1. Exclude wild beasts from MsuChoiceChampion's global Variant multiplier (keep beasts at 1x base Variant).
// 2. Strip MsuChoiceChampion's global ChampionChanceAdditional bonus when rolling beasts in addTroop / addUnitsToCombat.
// 3. Enforce hard cap of 2 beast champions per world party / combat spawn call (non-beast factions stay untouched).

::AC_PH_Compat.MaxBeastChampionsPerBattle <- 2;

::AC_PH_Compat.BeastTroopKeys <- {
	Direwolf = true,
	DirewolfHIGH = true,
	Hyena = true,
	HyenaHIGH = true,
	Spider = true,
	Serpent = true,
	Ghoul = true,
	GhoulHIGH = true,
	Alp = true,
	Unhold = true,
	UnholdBog = true,
	UnholdFrost = true,
	BarbarianUnhold = true,
	BarbarianUnholdFrost = true,
	Schrat = true,
	Lindwurm = true,
	Hexe = true,
	Kraken = true,
	TricksterGod = true,
	RF_Hollenhund = true
};

::AC_PH_Compat.BeastScriptNames <- {
	direwolf = true,
	direwolf_high = true,
	black_pyramid_direwolf_champion = true,
	hyena = true,
	hyena_high = true,
	spider = true,
	serpent = true,
	ghoul = true,
	ghoul_high = true,
	alp = true,
	unhold = true,
	unhold_bog = true,
	unhold_frost = true,
	schrat = true,
	lindwurm = true,
	hexe = true,
	kraken = true,
	trickster_god = true,
	rf_hollenhund = true
};

::AC_PH_Compat.BeastBaseVariants <- {};

::AC_PH_Compat.scriptBaseName <- function( _script )
{
	if (_script == null || typeof _script != "string" || _script.len() == 0)
		return "";
	local cut = 0;
	local at = _script.find("/");
	while (at != null)
	{
		cut = at + 1;
		at = _script.find("/", cut);
	}
	return _script.slice(cut);
};

::AC_PH_Compat.isBeastScript <- function( _script )
{
	local baseName = ::AC_PH_Compat.scriptBaseName(_script);
	return baseName.len() > 0 && (baseName in ::AC_PH_Compat.BeastScriptNames);
};

::AC_PH_Compat.isBeastTroopDef <- function( _def )
{
	if (_def == null || typeof _def != "table")
		return false;
	if ("Script" in _def && ::AC_PH_Compat.isBeastScript(_def.Script))
		return true;
	return false;
};

::AC_PH_Compat.getMsuChampionAdditional <- function()
{
	try
	{
		if (("MsuChoiceChampion" in ::getroottable()) && ::MsuChoiceChampion != null
			&& ("Mod" in ::MsuChoiceChampion) && ::MsuChoiceChampion.Mod != null
			&& ::MsuChoiceChampion.Mod.ModSettings != null)
		{
			local s = ::MsuChoiceChampion.Mod.ModSettings.getSetting("ChampionChanceAdditional");
			if (s != null)
				return s.getValue().tointeger();
		}
	}
	catch (e) {}
	return 0;
};

// The extra champion chance the spawn code adds right now, or null outside a campaign.
// Read it directly: World.Assets is a reference object, and "m" in it is always false.
::AC_PH_Compat.getWorldChampionAdditional <- function()
{
	try { return ::World.Assets.m.ChampionChanceAdditional; }
	catch (e) {}
	return null;
};

// Capture unmultiplied 1x base Variants for all beast troop definitions and clamp them back to 1x.
::AC_PH_Compat.snapshotAndResetBeastVariants <- function()
{
	if (!("World" in ::Const) || !("Spawn" in ::Const.World) || !("Troops" in ::Const.World.Spawn))
		return;
	local troops = ::Const.World.Spawn.Troops;
	local msuApplied = 1;
	local msuBases = null;
	try
	{
		if (("MsuChoiceChampion" in ::getroottable()) && ::MsuChoiceChampion != null)
		{
			if ("AppliedMult" in ::MsuChoiceChampion && ::MsuChoiceChampion.AppliedMult > 1)
				msuApplied = ::MsuChoiceChampion.AppliedMult;
			if ("BaseVariants" in ::MsuChoiceChampion)
				msuBases = ::MsuChoiceChampion.BaseVariants;
		}
	}
	catch (e) {}

	foreach (key, def in troops)
	{
		if (typeof def != "table" || !("Variant" in def))
			continue;
		if (!(key in ::AC_PH_Compat.BeastTroopKeys) && !::AC_PH_Compat.isBeastTroopDef(def))
			continue;
		if (!(key in ::AC_PH_Compat.BeastBaseVariants))
		{
			local origVar = def.Variant;
			if (msuBases != null && (key in msuBases))
				origVar = msuBases[key];
			else if (msuApplied > 1 && origVar >= msuApplied && (origVar % msuApplied) == 0)
				origVar = (origVar / msuApplied).tointeger();
			::AC_PH_Compat.BeastBaseVariants[key] <- origVar;
		}
		def.Variant = ::AC_PH_Compat.BeastBaseVariants[key];
	}
};

// Keep beasts pinned at 1x whenever MsuChoiceChampion reapplies its global ChampionVariant multiplier.
::AC_PH_Compat.wrapMsuChampionMult <- function()
{
	::AC_PH_Compat.snapshotAndResetBeastVariants();
	if (!("MsuChoiceChampion" in ::getroottable()) || ::MsuChoiceChampion == null || !("applyChampionMult" in ::MsuChoiceChampion))
		return;
	if ("BeastMultWrapped" in ::AC_PH_Compat)
		return;
	::AC_PH_Compat.BeastMultWrapped <- true;
	local origApply = ::MsuChoiceChampion.applyChampionMult;
	::MsuChoiceChampion.applyChampionMult = function( _value )
	{
		local ret = origApply.call(this, _value);
		::AC_PH_Compat.snapshotAndResetBeastVariants();
		return ret;
	};
};

::AC_PH_Compat.countPartyBeastChampions <- function( _party )
{
	local count = 0;
	if (_party == null)
		return 0;
	local list = null;
	try { list = _party.getTroops(); } catch (e) { list = null; }
	if (list == null)
		return 0;
	foreach (tr in list)
	{
		if (tr != null && ("Variant" in tr) && tr.Variant > 0 && ("Script" in tr) && ::AC_PH_Compat.isBeastScript(tr.Script))
			++count;
	}
	return count;
};

::AC_PH_Compat.isBeastsFactionID <- function( _factionID )
{
	try
	{
		if (_factionID != null && ("FactionManager" in ::World) && ::World.FactionManager != null)
		{
			local bf = ::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
			if (bf != null && bf.getID() == _factionID)
				return true;
		}
	}
	catch (e) {}
	return false;
};

::AC_PH_Compat.isBeastPartyList <- function( _partyList )
{
	if (_partyList == null || typeof _partyList != "array")
		return false;
	try
	{
		foreach (entry in _partyList)
		{
			if (entry == null || typeof entry != "table" || !("Troops" in entry) || entry.Troops == null)
				continue;
			foreach (tr in entry.Troops)
			{
				if (tr != null && ("Type" in tr) && ::AC_PH_Compat.isBeastTroopDef(tr.Type))
					return true;
			}
			break;
		}
	}
	catch (e) {}
	return false;
};

// Wrap Const.World.Common.addTroop and addUnitsToCombat to block MSU ChampionChanceAdditional on beasts
// and cap beast champions at MaxBeastChampionsPerBattle (2) at spawn time.
::AC_PH_Compat.wrapWorldSpawnChampions <- function()
{
	if (!("World" in ::Const) || !("Common" in ::Const.World))
		return;
	if ("BeastSpawnWrapped" in ::AC_PH_Compat)
		return;
	::AC_PH_Compat.BeastSpawnWrapped <- true;

	local origAddTroop = ::Const.World.Common.addTroop;
	::Const.World.Common.addTroop = function( ... )
	{
		local party = vargv.len() > 0 ? vargv[0] : null;
		local troop = vargv.len() > 1 ? vargv[1] : null;
		local tdef = (troop != null && typeof troop == "table" && ("Type" in troop)) ? troop.Type : null;
		if (!::AC_PH_Compat.isBeastTroopDef(tdef))
		{
			local fwd = [this];
			fwd.extend(vargv);
			return origAddTroop.acall(fwd);
		}

		local capReached = ::AC_PH_Compat.countPartyBeastChampions(party) >= ::AC_PH_Compat.MaxBeastChampionsPerBattle;
		local savedVariant = ("Variant" in tdef) ? tdef.Variant : 0;
		local savedAdd = ::AC_PH_Compat.getWorldChampionAdditional();
		local hasAssets = savedAdd != null;
		local msuAdd = ::AC_PH_Compat.getMsuChampionAdditional();
		local callArgs = [this];
		callArgs.extend(vargv);

		if (capReached)
		{
			tdef.Variant = 0;
			if (callArgs.len() > 4)
				callArgs[4] = 0;
		}
		else if (hasAssets && msuAdd > 0)
		{
			::World.Assets.m.ChampionChanceAdditional = ::Math.max(0, savedAdd - msuAdd);
		}

		local ret = null;
		local caught = null;
		try
		{
			ret = origAddTroop.acall(callArgs);
		}
		catch (e)
		{
			caught = e;
		}

		if (capReached)
			tdef.Variant = savedVariant;
		if (hasAssets)
			::World.Assets.m.ChampionChanceAdditional = savedAdd;

		if (caught != null)
			throw caught;

		// Final belt-and-braces guard in case upstream forced Variant > 0 past cap.
		if (capReached && ret != null && typeof ret == "table" && ("Variant" in ret) && ret.Variant > 0)
		{
			ret.Variant = 0;
			if ("Name" in ret)
				ret.Name = "";
		}
		return ret;
	};

	local origAddUnits = ::Const.World.Common.addUnitsToCombat;
	::Const.World.Common.addUnitsToCombat = function( ... )
	{
		local into = vargv.len() > 0 ? vargv[0] : null;
		local partyList = vargv.len() > 1 ? vargv[1] : null;
		local faction = vargv.len() > 3 ? vargv[3] : null;
		local isBeastCall = ::AC_PH_Compat.isBeastsFactionID(faction) || ::AC_PH_Compat.isBeastPartyList(partyList);
		local startIdx = (into != null && typeof into == "array") ? into.len() : 0;

		local savedAdd = ::AC_PH_Compat.getWorldChampionAdditional();
		local hasAssets = savedAdd != null;
		local msuAdd = ::AC_PH_Compat.getMsuChampionAdditional();

		if (isBeastCall && hasAssets && msuAdd > 0)
			::World.Assets.m.ChampionChanceAdditional = ::Math.max(0, savedAdd - msuAdd);

		local callArgs = [this];
		callArgs.extend(vargv);
		local ret = null;
		local caught = null;
		try
		{
			ret = origAddUnits.acall(callArgs);
		}
		catch (e)
		{
			caught = e;
		}

		if (isBeastCall && hasAssets)
			::World.Assets.m.ChampionChanceAdditional = savedAdd;

		if (caught != null)
			throw caught;

		// Enforce per-combat hard cap of MaxBeastChampionsPerBattle across all beast units in _into.
		if (into != null && typeof into == "array")
		{
			local beastChamps = 0;
			for (local i = 0; i < startIdx && i < into.len(); ++i)
			{
				local u = into[i];
				if (u != null && typeof u == "table" && ("Variant" in u) && u.Variant > 0 && ("Script" in u) && ::AC_PH_Compat.isBeastScript(u.Script))
					++beastChamps;
			}
			for (local i = startIdx; i < into.len(); ++i)
			{
				local u = into[i];
				if (u != null && typeof u == "table" && ("Variant" in u) && u.Variant > 0 && ("Script" in u) && ::AC_PH_Compat.isBeastScript(u.Script))
				{
					if (beastChamps >= ::AC_PH_Compat.MaxBeastChampionsPerBattle)
					{
						u.Variant = 0;
						if ("Name" in u)
							u.Name = "";
					}
					else
					{
						++beastChamps;
					}
				}
			}
		}

		return ret;
	};
};

::AC_PH_Compat.wrapMsuChampionMult();
::AC_PH_Compat.wrapWorldSpawnChampions();
