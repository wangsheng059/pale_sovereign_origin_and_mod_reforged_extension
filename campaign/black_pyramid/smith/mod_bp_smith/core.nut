// ============================================================
// Black Pyramid: Smith — core helpers
// ============================================================

::BPSmith.PerkApprentice <- "perk.bp_smith_apprentice";
::BPSmith.PerkSmith      <- "perk.bp_smith";
::BPSmith.IngotID        <- "misc.bp_smith_ingot";
::BPSmith.FineIngotID    <- "misc.bp_smith_fine_ingot";
::BPSmith.SchematicID    <- "misc.bp_smith_schematic";

// ── Item flags of a forged weapon ──
// Persisted through the Black Pyramid world-level item store (elem_store.nut):
// the keys are simply added to its key lists, nothing new in the item stream.
::BPSmith.Keys <- {
	Forged  = "BPS_Forged",   // int 1 = regular forged, 2 = famed forged
	BonMin  = "BPS_BonMin",
	BonMax  = "BPS_BonMax",
	PctMin  = "BPS_PctMin",
	PctMax  = "BPS_PctMax",
	Name    = "BPS_Name",     // custom name of a regular forged weapon
	Smith   = "BPS_Smith"     // name of the smith
};
::Elemental.StoreKeysInt.extend([::BPSmith.Keys.Forged, ::BPSmith.Keys.BonMin, ::BPSmith.Keys.BonMax, ::BPSmith.Keys.PctMin, ::BPSmith.Keys.PctMax]);
::Elemental.StoreKeysStr.extend([::BPSmith.Keys.Name, ::BPSmith.Keys.Smith]);

::BPSmith.getFlags <- function( _item )
{
	return ::Elemental.storeGetFlags(_item);
};

::BPSmith.getFlagInt <- function( _item, _key, _default = 0 )
{
	local f = ::Elemental.storeGetFlags(_item);
	if (f == null) return _default;
	try { if (f.has(_key)) return f.getAsInt(_key); } catch (e) {}
	return _default;
};

::BPSmith.getFlagStr <- function( _item, _key )
{
	local f = ::Elemental.storeGetFlags(_item);
	if (f == null) return null;
	try { if (f.has(_key)) { local s = "" + f.get(_key); return s.len() > 0 ? s : null; } } catch (e) {}
	return null;
};

// Read a field of item.m. NOTE: `"Key" in obj.m` is false for fields that a
// hook added to a PARENT class (e.g. Modular Vanilla's BaseItemScript on
// "item", Legacy's WK_* on "weapon"), so read directly and catch instead.
::BPSmith.readM <- function( _obj, _key )
{
	try { return _obj.m[_key]; } catch (e) {}
	return null;
};

// ============================================================
//  Smiths
// ============================================================

::BPSmith.isCrippled <- function( _bro )
{
	local skills = _bro.getSkills();
	foreach (id in ::BPSmith.Config.BlockingInjuries)
		if (skills.hasSkill(id)) return true;
	return false;
};

::BPSmith.hasGuaranteedBackground <- function( _bro )
{
	local bg = null;
	try { bg = _bro.getBackground(); } catch (e) {}
	if (bg == null) return false;
	local id = bg.getID();
	foreach (g in ::BPSmith.Config.GuaranteedBackgrounds)
		if (g == id) return true;
	return false;
};

// Apprentices hired before this mod (or before this rule) get the group on load.
::BPSmith.giveGroupToApprentices <- function()
{
	try {
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (!::BPSmith.hasGuaranteedBackground(bro)) continue;
			local tree = bro.getPerkTree();
			if (tree.hasPerkGroup("pg.bp_smith")) continue;
			tree.addPerkGroup("pg.bp_smith");
			::logInfo("BP Smith: Smith perk group given to apprentice " + bro.getName());
		}
	} catch (e) { ::logWarning("BP Smith: giving the Smith group to apprentices failed: " + e); }
};

// Can this brother work the anvil right now?
::BPSmith.canForge <- function( _bro )
{
	if (_bro == null) return false;
	try {
		if (!_bro.getSkills().hasSkill(::BPSmith.PerkSmith)) return false;
		if (_bro.getLevel() < ::BPSmith.Config.SmithMinLevel) return false;
		if (::BPSmith.isCrippled(_bro)) return false;
	} catch (e) { return false; }
	return true;
};

// The smith who forges: the highest-level able one, or null.
::BPSmith.getSmith <- function()
{
	local best = null;
	try {
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (!::BPSmith.canForge(bro)) continue;
			if (best == null || bro.getLevel() > best.getLevel()) best = bro;
		}
	} catch (e) {}
	return best;
};

::BPSmith.hasSmith <- function()
{
	return ::BPSmith.getSmith() != null;
};

// Cap of the damage-bonus roll (%) for a smith of the given level.
::BPSmith.getBonusCap <- function( _level )
{
	local c = ::BPSmith.Config;
	local above = ::Math.max(0, _level - c.SmithMinLevel);
	return c.BonusCapBase + above / c.BonusLevelStep;
};

// ============================================================
//  Weapons: base script, famed counterpart
// ============================================================

// Script path of the regular weapon this weapon is "a kind of".
// Named weapons point to their base through Modular Vanilla's m.BaseItemScript.
::BPSmith.getBaseScript <- function( _weapon )
{
	if (_weapon == null) return null;
	try {
		if (_weapon.isItemType(::Const.Items.ItemType.Named))
		{
			return ::BPSmith.readM(_weapon, "BaseItemScript");
		}
		return ::IO.scriptFilenameByHash(_weapon.ClassNameHash);
	} catch (e) {}
	return null;
};

// base script -> famed script. Built once, on first use, from every named
// weapon the game knows (::Const.Items.NamedWeapons, extended by Reforged
// and other mods).
::BPSmith.NamedByBase <- null;
::BPSmith.BaseNames   <- {};

::BPSmith.buildNamedMap <- function()
{
	::BPSmith.NamedByBase = {};
	local list = [];
	try { list = ::Const.Items.NamedWeapons; } catch (e) {}
	foreach (s in list)
	{
		local script = s;
		if (script.find("scripts/items/") != 0) script = "scripts/items/" + script;
		try {
			local it = ::new(script);
			local baseScript = ::BPSmith.readM(it, "BaseItemScript");
			if (baseScript != null && !(baseScript in ::BPSmith.NamedByBase))
				::BPSmith.NamedByBase[baseScript] <- script;
		} catch (e) { ::logWarning("BP Smith: cannot inspect named weapon " + script + ": " + e); }
	}
	local n = 0; foreach (k, v in ::BPSmith.NamedByBase) n++;
	::logInfo("BP Smith: famed counterparts known for " + n + " weapon types.");

	// Report for tuning ForgeableIDs: every weapon type that has a famed version,
	// with its REAL item ID, and the ForgeableIDs entries that match none of them.
	local found = {};
	foreach (baseScript, named in ::BPSmith.NamedByBase)
	{
		local id = ::BPSmith.getBaseID(baseScript);
		if (id == null) continue;
		found[id] <- true;
		::logInfo("BP Smith: famed version exists for " + id + " (" + ::BPSmith.getBaseName(baseScript) + ")"
			+ ((id in ::BPSmith.Config.ForgeableSet) ? "  [forgeable]" : ""));
	}
	foreach (id in ::BPSmith.Config.ForgeableIDs)
		if (!(id in found)) ::logWarning("BP Smith: ForgeableIDs entry " + id + " matches no weapon with a famed version — no schematics for it.");
};

::BPSmith.getNamedScript <- function( _baseScript )
{
	if (_baseScript == null) return null;
	if (::BPSmith.NamedByBase == null) ::BPSmith.buildNamedMap();
	return (_baseScript in ::BPSmith.NamedByBase) ? ::BPSmith.NamedByBase[_baseScript] : null;
};

// Display name of a weapon type (cached).
::BPSmith.getBaseName <- function( _baseScript )
{
	if (_baseScript == null) return ::BPSmith.T("SchematicUnknown");
	if (_baseScript in ::BPSmith.BaseNames) return ::BPSmith.BaseNames[_baseScript];
	local name = ::BPSmith.T("SchematicUnknown");
	try { name = ::new(_baseScript).getName(); } catch (e) {}
	::BPSmith.BaseNames[_baseScript] <- name;
	return name;
};

// ============================================================
//  Smelting
// ============================================================

// Returns ::BPSmith.IngotID, ::BPSmith.FineIngotID, or null (cannot smelt).
::BPSmith.getSmeltResult <- function( _item )
{
	if (_item == null) return null;
	try {
		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return null;
		if (_item.isItemType(::Const.Items.ItemType.Named)) return ::BPSmith.FineIngotID;
		if (!(_item.getID() in ::BPSmith.Config.SmeltExcludeSet)) return ::BPSmith.IngotID;
	} catch (e) {}
	return null;
};

// Legacy (weapon kills tracker): does the weapon have a story worth a warning?
::BPSmith.hasLegacyHistory <- function( _item )
{
	local t = ::BPSmith.readM(_item, "WK_LegendaryHireTime");
	if (t != null && t >= 0.0) return true;
	local kills = ::BPSmith.readM(_item, "WK_TotalStat");
	if (kills != null && kills > 0) return true;
	local owners = ::BPSmith.readM(_item, "WK_Owners");
	try { if (owners != null && owners.len() > 0) return true; } catch (e) {}
	return false;
};

::BPSmith.isForged <- function( _item )
{
	return ::BPSmith.getFlagInt(_item, ::BPSmith.Keys.Forged) != 0;
};

::BPSmith.makeIngot <- function( _id )
{
	return ::new(_id == ::BPSmith.FineIngotID ? "scripts/items/misc/bp_smith_fine_ingot_item" : "scripts/items/misc/bp_smith_ingot_item");
};

// ============================================================
//  Schematics
// ============================================================

// Item ID of a weapon type (cached).
::BPSmith.BaseIDs <- {};
::BPSmith.getBaseID <- function( _baseScript )
{
	if (_baseScript == null) return null;
	if (_baseScript in ::BPSmith.BaseIDs) return ::BPSmith.BaseIDs[_baseScript];
	local id = null;
	try { id = ::new(_baseScript).getID(); } catch (e) {}
	::BPSmith.BaseIDs[_baseScript] <- id;
	return id;
};

// Can this weapon type be forged? In ForgeableIDs and has a famed counterpart.
::BPSmith.isForgeable <- function( _baseScript )
{
	if (_baseScript == null) return false;
	local id = ::BPSmith.getBaseID(_baseScript);
	if (id == null || !(id in ::BPSmith.Config.ForgeableSet)) return false;
	return ::BPSmith.getNamedScript(_baseScript) != null;
};

// ── Schematic classes ──
// An enemy drops a schematic of a RANDOM forgeable weapon of the same class and
// grip as its own weapon. Class key = "<WeaponType name>|1H" or "|2H"; the class
// is the first entry of Config.SchematicClassOrder the weapon has.

::BPSmith.WeaponClassCache <- {};   // base script -> class key, "" = no class
::BPSmith.SchematicPools   <- null; // class key -> [forgeable base scripts]

::BPSmith.getWeaponClassKey <- function( _baseScript )
{
	if (_baseScript == null) return null;
	if (_baseScript in ::BPSmith.WeaponClassCache)
	{
		local cached = ::BPSmith.WeaponClassCache[_baseScript];
		return cached == "" ? null : cached;
	}
	local key = "";
	try {
		// A fresh weapon: no types added on the fly by perks (Versatile, Imitating ...).
		local w = ::new(_baseScript);
		if (w.isItemType(::Const.Items.ItemType.Weapon))
		{
			foreach (name in ::BPSmith.Config.SchematicClassOrder)
			{
				if (!(name in ::Const.Items.WeaponType)) continue;
				if (!w.isWeaponType(::Const.Items.WeaponType[name])) continue;
				key = name + (w.isItemType(::Const.Items.ItemType.TwoHanded) ? "|2H" : "|1H");
				break;
			}
		}
	} catch (e) { ::logWarning("BP Smith: cannot read the class of " + _baseScript + ": " + e); }
	::BPSmith.WeaponClassCache[_baseScript] <- key;
	return key == "" ? null : key;
};

// Sorts every forgeable weapon type into its class. Built once, on first use.
::BPSmith.buildSchematicPools <- function()
{
	::BPSmith.SchematicPools = {};
	if (::BPSmith.NamedByBase == null) ::BPSmith.buildNamedMap();
	foreach (baseScript, named in ::BPSmith.NamedByBase)
	{
		if (!::BPSmith.isForgeable(baseScript)) continue;
		local key = ::BPSmith.getWeaponClassKey(baseScript);
		if (key == null)
		{
			::logWarning("BP Smith: forgeable " + ::BPSmith.getBaseID(baseScript) + " fits no class of SchematicClassOrder — it never drops as a schematic.");
			continue;
		}
		if (!(key in ::BPSmith.SchematicPools)) ::BPSmith.SchematicPools[key] <- [];
		::BPSmith.SchematicPools[key].push(baseScript);
	}
	// Report for tuning: which schematics each class of enemy weapon can give.
	foreach (key, list in ::BPSmith.SchematicPools)
	{
		local names = "";
		foreach (i, s in list) names += (i > 0 ? ", " : "") + ::BPSmith.getBaseName(s);
		::logInfo("BP Smith: schematic class " + key + " -> " + names);
	}
};

::BPSmith.getSchematicPool <- function( _key )
{
	if (_key == null) return null;
	if (::BPSmith.SchematicPools == null) ::BPSmith.buildSchematicPools();
	return (_key in ::BPSmith.SchematicPools) ? ::BPSmith.SchematicPools[_key] : null;
};

// Greenskins and the dead never drop schematics.
::BPSmith.isSchematicExcludedActor <- function( _actor )
{
	try {
		local flags = _actor.getFlags();
		foreach (flag in ::BPSmith.Config.SchematicExcludeActorFlags)
			if (flags.has(flag)) return true;
	} catch (e) {}
	return false;
};

::BPSmith.isSchematicExcludedWeapon <- function( _baseScript )
{
	local id = ::BPSmith.getBaseID(_baseScript);
	if (id == null) return true;
	if (id in ::BPSmith.Config.SchematicExcludeWeaponSet) return true;
	foreach (prefix in ::BPSmith.Config.SchematicExcludeWeaponPrefixes)
		if (id.find(prefix) == 0) return true;
	return false;
};

// Class key of the schematic an enemy wielding _weapon can drop, or null
// (weapon excluded, no class, or no forgeable weapon of that class and grip).
::BPSmith.getSchematicClassFor <- function( _weapon )
{
	if (_weapon == null || !_weapon.isItemType(::Const.Items.ItemType.Weapon)) return null;
	local baseScript = ::BPSmith.getBaseScript(_weapon);
	if (baseScript == null || ::BPSmith.isSchematicExcludedWeapon(baseScript)) return null;
	local key = ::BPSmith.getWeaponClassKey(baseScript);
	local pool = ::BPSmith.getSchematicPool(key);
	return (pool != null && pool.len() > 0) ? key : null;
};

// A random forgeable weapon type of the class, or null.
::BPSmith.pickSchematicScript <- function( _key )
{
	local pool = ::BPSmith.getSchematicPool(_key);
	if (pool == null || pool.len() == 0) return null;
	return pool[::Math.rand(0, pool.len() - 1)];
};

::BPSmith.makeSchematic <- function( _baseScript, _source )
{
	local s = ::new("scripts/items/misc/bp_smith_schematic_item");
	s.setWeapon(_baseScript);
	s.setSource(_source);
	return s;
};

// ============================================================
//  Forging
// ============================================================

// Damage bonus for a regular forged weapon, the way Legacy rolls its
// trusted-weapon bonus: two independent % rolls in [1..cap], the smaller one
// for min damage and the larger one for max damage; at least +1 each.
::BPSmith.rollBonus <- function( _weapon, _cap )
{
	local pa = ::Math.rand(1, _cap);
	local pb = ::Math.rand(1, _cap);
	local pMin = ::Math.min(pa, pb);
	local pMax = ::Math.max(pa, pb);
	local bMin = 0, bMax = 0;
	try { bMin = (_weapon.m.RegularDamage * pMin + 50) / 100; } catch (e) {}
	try { bMax = (_weapon.m.RegularDamageMax * pMax + 50) / 100; } catch (e) {}
	if (bMin < 1) bMin = 1;
	if (bMax < bMin) bMax = bMin;
	return { BonMin = bMin, BonMax = bMax, PctMin = pMin, PctMax = pMax };
};

// Clean a player-typed name: trim, limit length. Returns null if empty.
::BPSmith.cleanName <- function( _name )
{
	if (_name == null) return null;
	local s = ::MSU.String.replace(("" + _name), "[", "(", true);
	s = ::MSU.String.replace(s, "]", ")", true);
	// trim spaces (no stdlib strip() in the game)
	local a = 0, b = s.len();
	// Only real whitespace: bytes of non-Latin letters (Cyrillic etc.) come out as
	// negative numbers here, so a simple "<= 32" test would eat the whole name.
	local isSpace = @(c) c == 32 || c == 9 || c == 10 || c == 13;
	while (a < b && isSpace(s[a])) a++;
	while (b > a && isSpace(s[b - 1])) b--;
	s = s.slice(a, b);
	if (s.len() == 0) return null;
	// Hard byte cap; the input field already limits the length in characters.
	if (s.len() > 160) return null;
	return s;
};

// Creates the weapon. _fine: superior ingots -> famed weapon.
::BPSmith.forgeWeapon <- function( _baseScript, _fine, _smith, _customName )
{
	local smithName = _smith != null ? _smith.getName() : null;
	local name = ::BPSmith.cleanName(_customName);
	local weapon = null;

	if (_fine)
	{
		local named = ::BPSmith.getNamedScript(_baseScript);
		if (named == null) return null;
		weapon = ::new(named);
		if (name != null) weapon.m.Name = name;   // named weapons save their own name
		local f = ::Elemental.storeEnsureFlags(weapon);
		if (f != null)
		{
			f.set(::BPSmith.Keys.Forged, 2);
			// also kept as a flag: some mods build the name of a famed weapon themselves
			if (name != null) f.set(::BPSmith.Keys.Name, name);
			if (smithName != null) f.set(::BPSmith.Keys.Smith, smithName);
		}
		return weapon;
	}

	weapon = ::new(_baseScript);
	local cap = ::BPSmith.getBonusCap(_smith != null ? _smith.getLevel() : ::BPSmith.Config.SmithMinLevel);
	local b = ::BPSmith.rollBonus(weapon, cap);
	local f = ::Elemental.storeEnsureFlags(weapon);
	if (f != null)
	{
		f.set(::BPSmith.Keys.Forged, 1);
		f.set(::BPSmith.Keys.BonMin, b.BonMin);
		f.set(::BPSmith.Keys.BonMax, b.BonMax);
		f.set(::BPSmith.Keys.PctMin, b.PctMin);
		f.set(::BPSmith.Keys.PctMax, b.PctMax);
		if (name != null) f.set(::BPSmith.Keys.Name, name);
		if (smithName != null) f.set(::BPSmith.Keys.Smith, smithName);
	}
	return weapon;
};
