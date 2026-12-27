// ============================================================
// Black Pyramid: Smith — Tempering and gold casting
//
//   * Tempering: famed weapon + 2 lindwurm blood + 1 gold ingot on the anvil.
//     One random stat goes up, exactly like Black Pyramid's Weapon Enchant
//     Potion. Famed weapons save these stats themselves (named_weapon
//     onSerialize), so the change is permanent. What the tempering added is
//     summed up in item flags and shown in the tooltip.
//   * Casting: gold items of total weight 4 -> one gold ingot.
//   * The taxidermist's gold-ingot and enchant-potion recipes are switched off.
//     Potions already in the stash keep working (with a crash fix and the same
//     tooltip line).
// ============================================================

// ── Flags of a tempered weapon (sums of everything tempering added) ──
::BPSmith.TemperKeys <- {
	Count   = "BPS_TN",
	DmgMin  = "BPS_TDmgMin",
	DmgMax  = "BPS_TDmgMax",
	Armor   = "BPS_TArm",    // percent points of ArmorDamageMult
	Shield  = "BPS_TShd",
	Head    = "BPS_THead",
	Acc     = "BPS_TAcc",
	Stam    = "BPS_TStam"    // how much lighter (positive)
};
::Elemental.StoreKeysInt.extend([
	::BPSmith.TemperKeys.Count, ::BPSmith.TemperKeys.DmgMin, ::BPSmith.TemperKeys.DmgMax,
	::BPSmith.TemperKeys.Armor, ::BPSmith.TemperKeys.Shield, ::BPSmith.TemperKeys.Head,
	::BPSmith.TemperKeys.Acc, ::BPSmith.TemperKeys.Stam
]);

// ============================================================
//  Materials (IDs are read from the item scripts once — no guessing)
// ============================================================

::BPSmith.Mat <- null;

::BPSmith.getMaterials <- function()
{
	if (::BPSmith.Mat != null) return ::BPSmith.Mat;
	local c = ::BPSmith.Config;
	local m = { BloodID = null, GoldIngotID = null, GoldWeight = {} };
	m.BloodID = ::BPSmith.getBaseID(c.TemperBloodScript);
	m.GoldIngotID = ::BPSmith.getBaseID(c.TemperGoldScript);
	foreach (script, w in c.GoldWeights)
	{
		local id = ::BPSmith.getBaseID(script);
		if (id != null) m.GoldWeight[id] <- w;
		else ::logWarning("BP Smith: gold item script not found: " + script);
	}
	if (m.BloodID == null) ::logWarning("BP Smith: lindwurm blood script not found: " + c.TemperBloodScript);
	if (m.GoldIngotID == null) ::logWarning("BP Smith: gold ingot script not found: " + c.TemperGoldScript);
	::BPSmith.Mat = m;
	return m;
};

::BPSmith.isBlood <- function( _item )
{
	local m = ::BPSmith.getMaterials();
	return _item != null && m.BloodID != null && _item.getID() == m.BloodID;
};

::BPSmith.isGoldIngot <- function( _item )
{
	local m = ::BPSmith.getMaterials();
	return _item != null && m.GoldIngotID != null && _item.getID() == m.GoldIngotID;
};

// Weight of a gold item for casting, 0 if it is not one.
::BPSmith.getGoldWeight <- function( _item )
{
	if (_item == null) return 0;
	local m = ::BPSmith.getMaterials();
	local id = _item.getID();
	return (id in m.GoldWeight) ? m.GoldWeight[id] : 0;
};

::BPSmith.isFamedWeapon <- function( _item )
{
	if (_item == null) return false;
	try {
		return _item.isItemType(::Const.Items.ItemType.Weapon) && _item.isItemType(::Const.Items.ItemType.Named);
	} catch (e) {}
	return false;
};

// ============================================================
//  Tempering
// ============================================================

::BPSmith.snapshotStats <- function( _w )
{
	local s = { Min = 0, Max = 0, Arm = 0.0, Shd = 0, Head = 0, Acc = 0, Stam = 0 };
	try { s.Min  = _w.m.RegularDamage; } catch (e) {}
	try { s.Max  = _w.m.RegularDamageMax; } catch (e) {}
	try { s.Arm  = _w.m.ArmorDamageMult; } catch (e) {}
	try { s.Shd  = _w.m.ShieldDamage; } catch (e) {}
	try { s.Head = _w.m.ChanceToHitHead; } catch (e) {}
	try { s.Acc  = _w.m.AdditionalAccuracy; } catch (e) {}
	try { s.Stam = _w.m.StaminaModifier; } catch (e) {}
	return s;
};

// Adds the difference between _before and now to the weapon's flags.
// Returns what changed: { DmgMin, DmgMax, Armor, Shield, Head, Acc, Stam } (0 = nothing).
::BPSmith.recordTemper <- function( _w, _before )
{
	local now = ::BPSmith.snapshotStats(_w);
	local d = {
		DmgMin = now.Min - _before.Min,
		DmgMax = now.Max - _before.Max,
		Armor  = ::Math.round((now.Arm - _before.Arm) * 100.0),
		Shield = now.Shd - _before.Shd,
		Head   = now.Head - _before.Head,
		Acc    = now.Acc - _before.Acc,
		Stam   = now.Stam - _before.Stam
	};
	local any = false;
	foreach (k, v in d) if (v != 0) any = true;
	if (!any) return d;

	local f = ::Elemental.storeEnsureFlags(_w);
	if (f != null)
	{
		local K = ::BPSmith.TemperKeys;
		foreach (k, v in d)
		{
			if (v == 0) continue;
			local key = K[k];
			local old = 0;
			try { if (f.has(key)) old = f.getAsInt(key); } catch (e) {}
			f.set(key, old + v);
		}
		local n = 0;
		try { if (f.has(K.Count)) n = f.getAsInt(K.Count); } catch (e) {}
		f.set(K.Count, n + 1);
	}
	return d;
};

// One tempering, the Weapon Enchant Potion way: a random stat from those the
// weapon has, potion ranges. Returns the change (see recordTemper) or null.
::BPSmith.getTemperOptions <- function( _w )
{
	local potential = [];
	if (!::BPSmith.isFamedWeapon(_w)) return potential;
	try { if (_w.m.RegularDamage > 0) potential.push("dmg"); } catch (e) {}
	try { if (_w.m.StaminaModifier < -2) potential.push("stam"); } catch (e) {}
	try { if (_w.m.ArmorDamageMult > 0) potential.push("armor"); } catch (e) {}
	try { if (_w.m.ShieldDamage > 0) potential.push("shield"); } catch (e) {}
	try { if (_w.m.ChanceToHitHead > 0) potential.push("head"); } catch (e) {}
	try { if (_w.isItemType(::Const.Items.ItemType.RangedWeapon)) potential.push("accuracy"); } catch (e) {}
	return potential;
};

::BPSmith.temperWeapon <- function( _w )
{
	local potential = ::BPSmith.getTemperOptions(_w);
	if (potential.len() == 0) return null;

	local before = ::BPSmith.snapshotStats(_w);
	switch (potential[::Math.rand(0, potential.len() - 1)])
	{
		case "dmg":
			local pct = ::Math.rand(3, 15);
			_w.m.RegularDamage    = ::Math.floor(_w.m.RegularDamage * (1.0 + 0.01 * pct));
			_w.m.RegularDamageMax = ::Math.floor(_w.m.RegularDamageMax * (1.0 + 0.01 * pct));
			break;
		case "armor":
			_w.m.ArmorDamageMult += 0.01 * ::Math.rand(1, 15);
			break;
		case "shield":
			_w.m.ShieldDamage = ::Math.floor(_w.m.ShieldDamage * (1.0 + 0.1 * ::Math.rand(1, 4)));
			break;
		case "head":
			_w.m.ChanceToHitHead += ::Math.rand(1, 10);
			break;
		case "accuracy":
			_w.m.AdditionalAccuracy += ::Math.rand(1, 8);
			break;
		case "stam":
			_w.m.StaminaModifier += ::Math.rand(1, 2);
			break;
	}
	return ::BPSmith.recordTemper(_w, before);
};

// "+3-4 damage, +5% armor damage, ..." for a change or for the flag sums.
::BPSmith.describeTemper <- function( _d )
{
	local parts = [];
	local pos = function( _s ) { return "[color=" + ::Const.UI.Color.PositiveValue + "]" + _s + "[/color]"; };
	if (_d.DmgMin != 0 || _d.DmgMax != 0) parts.push(::BPSmith.Tf("TemperDmg", pos("+" + _d.DmgMin + "-" + _d.DmgMax)));
	if (_d.Armor != 0)  parts.push(::BPSmith.Tf("TemperArmor", pos("+" + _d.Armor + "%")));
	if (_d.Shield != 0) parts.push(::BPSmith.Tf("TemperShield", pos("+" + _d.Shield)));
	if (_d.Head != 0)   parts.push(::BPSmith.Tf("TemperHead", pos("+" + _d.Head + "%")));
	if (_d.Acc != 0)    parts.push(::BPSmith.Tf("TemperAcc", pos("+" + _d.Acc + "%")));
	if (_d.Stam != 0)   parts.push(::BPSmith.Tf("TemperStam", pos("-" + _d.Stam)));
	local s = "";
	foreach (i, p in parts) s += (i > 0 ? ", " : "") + p;
	return s;
};

// Sums from the flags, or null if never tempered.
::BPSmith.getTemperTotals <- function( _w )
{
	local K = ::BPSmith.TemperKeys;
	local n = ::BPSmith.getFlagInt(_w, K.Count);
	if (n <= 0) return null;
	return {
		Count  = n,
		DmgMin = ::BPSmith.getFlagInt(_w, K.DmgMin),
		DmgMax = ::BPSmith.getFlagInt(_w, K.DmgMax),
		Armor  = ::BPSmith.getFlagInt(_w, K.Armor),
		Shield = ::BPSmith.getFlagInt(_w, K.Shield),
		Head   = ::BPSmith.getFlagInt(_w, K.Head),
		Acc    = ::BPSmith.getFlagInt(_w, K.Acc),
		Stam   = ::BPSmith.getFlagInt(_w, K.Stam)
	};
};

// ============================================================
//  Taxidermist recipes off
// ============================================================
// crafting_manager.create() keeps only blueprints whose isValid() is true, and
// its onDeserialize skips saved recipe IDs it does not know.
{
	local existing = {};
	try { foreach (f in ::IO.enumerateFiles("scripts/crafting/blueprints/")) existing[f] <- true; } catch (e) {}
	foreach (script in ::BPSmith.Config.DisabledBlueprints)
	{
		if (!(script in existing))
		{
			::logInfo("BP Smith: recipe " + script + " not found, nothing to switch off.");
			continue;
		}
		::BPSmith.MH.hook(script, function(q) {
			q.isValid <- function() { return false; };
		});
	}
}

// ============================================================
//  Old Weapon Enchant Potions keep working
// ============================================================
// Crash fix (empty main hand / not a weapon) and the tempering line in the
// tooltip (the potion's own note in the description is lost on loading).
{
	local potion = "scripts/items/misc/enchant_potion_item";
	local exists = false;
	try { foreach (f in ::IO.enumerateFiles("scripts/items/misc/")) if (f == potion) exists = true; } catch (e) {}
	if (exists)
	{
		::BPSmith.MH.hook(potion, function(q) {
			q.onUse = @(__original) function( _actor, _item = null )
			{
				local w = null;
				try { w = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand); } catch (e) {}
				if (!::BPSmith.isFamedWeapon(w)) return false;
				local before = ::BPSmith.snapshotStats(w);
				local ret = __original(_actor, _item);
				if (ret) ::BPSmith.recordTemper(w, before);
				return ret;
			};
		});
	}
}
