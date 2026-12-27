// ============================================================
// Black Pyramid: Smith — pouch DIAGNOSTICS (log only, changes nothing).
//
// Writes a report to log.html, every line prefixed "[BP Smith pouch]":
//   * automatically right after a save is loaded ("after load");
//   * automatically right before every save ("before save");
//   * on Ctrl+Shift+5 on the world map ("key").
// The sweep (pouch -> stash) also logs every item it moves and every record it drops.
//
// Per brother who has anything to do with the Smith (group, perks, pouch uid, note):
//   level, perk group, Apprentice / Smith perks (and garbage copies), crippled,
//   blocking injuries, all injuries, can forge, capacity, pouch uid, note flag,
//   the raw record, whether it is in the index, and the decoded slots.
// Plus: the index, the uid counter, the anvil's smith and orphan records.
//
// To silence the automatic reports: ::BPSmith.Pouch.DebugAuto = false.
// ============================================================

::BPSmith.Pouch.DebugAuto <- true;

::BPSmith.Pouch.dlog <- function( _text )
{
	::logInfo("[BP Smith pouch] " + _text);
};

// Short readable name of a record ("script|weapon|source" -> last path piece).
::BPSmith.Pouch.recName <- function( _rec )
{
	if (_rec == null || _rec.len() == 0) return "-";
	local parts = ::BPSmith.Pouch.splitKeep(_rec, "|");
	local s = parts[0];
	local p = s.len() - 1;
	while (p >= 0 && s[p] != '/') p--;
	local ret = s.slice(p + 1);
	if (parts.len() > 1 && parts[1].len() > 0)
	{
		local w = parts[1], q = w.len() - 1;
		while (q >= 0 && w[q] != '/') q--;
		ret += "(" + w.slice(q + 1) + ")";
	}
	return ret;
};

::BPSmith.Pouch.debugBro <- function( _bro, _idx )
{
	local L = ::BPSmith.Pouch.dlog;
	local name = "?";
	try { name = _bro.getName(); } catch (e) {}
	local sk = _bro.getSkills();
	local f = _bro.getFlags();

	local hasGroup = "?";
	try { hasGroup = "" + _bro.getPerkTree().hasPerkGroup("pg.bp_smith"); } catch (e) {}

	// perks as the container sees them, and every smith skill incl. garbage ones
	local smithSkills = [];
	try {
		foreach (s in sk.m.Skills)
		{
			local id = s.getID();
			if (id.find("bp_smith") != null) smithSkills.push(id + (s.isGarbage() ? "[garbage]" : ""));
		}
		if ("SkillsToAdd" in sk.m)
			foreach (s in sk.m.SkillsToAdd)
				if (s.getID().find("bp_smith") != null) smithSkills.push(s.getID() + "[to add]");
	} catch (e) { smithSkills.push("error: " + e); }

	local blocking = [];
	foreach (id in ::BPSmith.Config.BlockingInjuries) if (sk.hasSkill(id)) blocking.push(id);

	local injuries = [];
	try {
		foreach (s in sk.m.Skills)
		{
			if (s.isGarbage()) continue;
			local t = "";
			if (s.isType(::Const.SkillType.PermanentInjury)) t = "perm";
			else if (s.isType(::Const.SkillType.TemporaryInjury)) t = "temp";
			else if (s.getID().find("injury") == null) continue;
			injuries.push(s.getID() + (t.len() > 0 ? "(" + t + ")" : ""));
		}
	} catch (e) { injuries.push("error: " + e); }

	local uid = ::BPSmith.Pouch.getUID(_bro);
	local note = f.has(::BPSmith.NoteFlag);

	if (hasGroup != "true" && smithSkills.len() == 0 && uid == null && !note) return false;   // nothing to do with the Smith

	L("— " + name + " (lvl " + _bro.getLevel() + ", id " + _bro.getID() + ")");
	L("    group pg.bp_smith=" + hasGroup
		+ "  Apprentice=" + sk.hasSkill(::BPSmith.PerkApprentice)
		+ "  Smith=" + sk.hasSkill(::BPSmith.PerkSmith)
		+ "  smith skills: [" + ::BPSmith.Pouch.join(smithSkills) + "]");
	L("    crippled=" + ::BPSmith.isCrippled(_bro) + " blocking: [" + ::BPSmith.Pouch.join(blocking) + "]"
		+ "  canForge=" + ::BPSmith.canForge(_bro) + " (needs Smith + lvl " + ::BPSmith.Config.SmithMinLevel + "+ + not crippled)");
	L("    injuries: [" + ::BPSmith.Pouch.join(injuries) + "]");
	L("    CAPACITY=" + ::BPSmith.Pouch.getCapacity(_bro)
		+ "  pouch uid=" + (uid == null ? "NONE" : uid) + "  note given=" + note);

	if (uid != null)
	{
		local sf = ::BPSmith.Pouch.flags();
		local key = ::BPSmith.Pouch.KeyPrefix + uid;
		local raw = sf.has(key) ? "" + sf.get(key) : null;
		L("    record " + key + ": " + (raw == null ? "MISSING" : "present") + "  in index=" + (_idx.find(uid) != null));
		if (raw != null)
		{
			local recs = ::BPSmith.Pouch.splitKeep(raw, ";");
			local s = "", n = 0;
			foreach (i, r in recs) { s += (i > 0 ? " | " : "") + i + ":" + ::BPSmith.Pouch.recName(r); if (r.len() > 0) n++; }
			L("    slots (" + n + " items): " + s);
			// can every record still be rebuilt?
			foreach (i, r in recs)
			{
				if (r.len() == 0) continue;
				local script = ::BPSmith.Pouch.splitKeep(r, "|")[0];
				local ok = false;
				try { ok = ::new(script) != null; } catch (e) {}
				if (!ok) L("    !! slot " + i + ": " + script + " cannot be created");
			}
		}
	}
	return true;
};

::BPSmith.Pouch.join <- function( _arr )
{
	local s = "";
	foreach (i, v in _arr) s += (i > 0 ? ", " : "") + v;
	return s;
};

::BPSmith.Pouch.debugReport <- function( _reason )
{
	local L = ::BPSmith.Pouch.dlog;
	try {
		L("===== report: " + _reason + " =====");
		local sf = ::BPSmith.Pouch.flags();
		local idx = ::BPSmith.Pouch.getIndex();
		local next = sf.has(::BPSmith.Pouch.KeyNextUID) ? sf.getAsInt(::BPSmith.Pouch.KeyNextUID) : 1;
		L("index BPS_PIdx=[" + ::BPSmith.Pouch.join(idx) + "]  next uid=" + next + "  tactical=" + ::Tactical.isActive());

		local roster = ::World.getPlayerRoster().getAll();
		local byUID = {}, shown = 0;
		foreach (bro in roster)
		{
			local u = ::BPSmith.Pouch.getUID(bro);
			if (u != null)
			{
				if (u in byUID) L("!! uid " + u + " is shared by " + byUID[u].getName() + " and " + bro.getName());
				byUID[u] <- bro;
			}
			if (::BPSmith.Pouch.debugBro(bro, idx)) shown++;
		}
		if (shown == 0) L("nobody in the company (" + roster.len() + " men) has the Smith group, its perks, a pouch or the note");

		// records nobody owns (index and every uid ever given out)
		for (local i = 1; i < next; i++)
		{
			local u = "" + i;
			local key = ::BPSmith.Pouch.KeyPrefix + u;
			local has = sf.has(key), inIdx = idx.find(u) != null;
			if (!has && !inIdx) continue;
			if (u in byUID) { if (has && !inIdx) L("!! " + key + " is not in the index (owner " + byUID[u].getName() + ")"); continue; }
			L("orphan " + key + ": record " + (has ? "present (" + ("" + sf.get(key)).len() + " chars)" : "missing") + ", in index=" + inIdx + " — owner not in the company (the sweep moves it to the stash)");
		}
		foreach (u in idx) if (u.tointeger() >= next) L("!! index has uid " + u + " >= next uid " + next);

		local smith = ::BPSmith.getSmith();
		L("anvil smith: " + (smith == null ? "none (nobody can forge)" : smith.getName() + " (lvl " + smith.getLevel() + ", pouch " + ::BPSmith.Pouch.getCapacity(smith) + " slots)"));
		L("===== end of report =====");
	} catch (e) { ::logError("[BP Smith pouch] report failed: " + e); }
};

// Automatic reports: after loading and before saving.
::BPSmith.MH.hook("scripts/states/world_state", function(q) {
	q.onDeserialize = @(__original) function( _in )
	{
		__original(_in);
		if (::BPSmith.Pouch.DebugAuto) ::BPSmith.Pouch.debugReport("after load");
	};

	q.onSerialize = @(__original) function( _out )
	{
		if (::BPSmith.Pouch.DebugAuto) ::BPSmith.Pouch.debugReport("before save");
		__original(_out);
	};
});

// Ctrl+Shift+5 on the world map: the report on demand.
::BPSmith.Mod.Keybinds.addSQKeybind("bpsDebugPouchReport", "ctrl+shift+5", ::MSU.Key.State.World, function() {
	::BPSmith.Pouch.debugReport("key Ctrl+Shift+5");
	return true;
}, "BP Smith: pouch report into log.html");
