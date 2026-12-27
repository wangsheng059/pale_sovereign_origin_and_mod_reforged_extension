// ============================================================
// Black Pyramid: Smith — the smith grows at the anvil.
//
// Forging (30%, famed 35%) and tempering (50%) may raise one of the smith's
// base attributes for good: Resolve +1..2, Max Fatigue +1..2 or Melee Skill +1
// (weights 40 / 40 / 20, see Config.Growth). No cap.
// The base properties are saved with the brother; the totals for the Smith
// perk's tooltip are kept in his flags (BPS_Grow_<Stat>).
// ============================================================

::BPSmith.GrowthFlag <- "BPS_Grow_";

// Rolls for the smith. Returns { Stat, Amount } if he gained something, else null.
::BPSmith.rollGrowth <- function( _smith, _chance )
{
	if (_smith == null || _chance <= 0) return null;
	if (::Math.rand(1, 100) > _chance) return null;

	local table = ::BPSmith.Config.Growth;
	local total = 0;
	foreach (g in table) total += g.Weight;
	if (total <= 0) return null;
	local r = ::Math.rand(1, total), pick = table[table.len() - 1];
	foreach (g in table)
	{
		if (r <= g.Weight) { pick = g; break; }
		r -= g.Weight;
	}
	local amount = ::Math.rand(pick.Min, pick.Max);

	try {
		local bp = _smith.getBaseProperties();
		bp[pick.Stat] += amount;
		_smith.getSkills().update();
		local key = ::BPSmith.GrowthFlag + pick.Stat;
		local f = _smith.getFlags();
		f.set(key, (f.has(key) ? f.getAsInt(key) : 0) + amount);
	} catch (e) { ::logError("BP Smith: growth failed: " + e); return null; }

	::logInfo("BP Smith: " + _smith.getName() + " grew at the anvil: " + pick.Stat + " +" + amount);
	return { Stat = pick.Stat, Amount = amount };
};

::BPSmith.growthStatName <- function( _stat )
{
	return ::BPSmith.T("Grow" + _stat);
};

// "Ivo grew hardier at the anvil: +2 Resolve."
::BPSmith.describeGrowth <- function( _smith, _g )
{
	return ::BPSmith.Tf("GrowthDone", _smith.getName(), "+" + _g.Amount + " " + ::BPSmith.growthStatName(_g.Stat));
};

// "Resolve +3, Max Fatigue +1" or null if nothing yet.
::BPSmith.growthTotals <- function( _bro )
{
	local f = _bro.getFlags();
	local s = "";
	foreach (g in ::BPSmith.Config.Growth)
	{
		local key = ::BPSmith.GrowthFlag + g.Stat;
		if (!f.has(key)) continue;
		local n = f.getAsInt(key);
		if (n <= 0) continue;
		s += (s.len() > 0 ? ", " : "") + ::BPSmith.growthStatName(g.Stat) + " [color=" + ::Const.UI.Color.PositiveValue + "]+" + n + "[/color]";
	}
	return s.len() > 0 ? s : null;
};

// ============================================================
//  Exhausted after forging (the vanilla "Exhausted": -40% Max Fatigue,
//  heals in 1-3 days). Does not stack: a smith who is already exhausted
//  is left as he is.
// ============================================================
::BPSmith.ExhaustedID <- "effects.exhausted";
::BPSmith.ExhaustedScripts <- [
	"scripts/skills/effects_world/exhausted_effect",
	"scripts/skills/effects/exhausted_effect"
];

// Returns true if the effect was added now.
::BPSmith.exhaustSmith <- function( _smith )
{
	if (_smith == null) return false;
	local sk = _smith.getSkills();
	if (sk.hasSkill(::BPSmith.ExhaustedID)) return false;
	foreach (script in ::BPSmith.ExhaustedScripts)
	{
		local e = null;
		try { e = ::new(script); } catch (err) { continue; }
		if (e == null) continue;
		sk.add(e);
		return true;
	}
	::logWarning("BP Smith: the Exhausted effect was not found, the smith is not exhausted.");
	return false;
};
