// ============================================================
// Black Pyramid: Smith — DEBUG keys (world map only).
// Turn off by commenting out the ::include("mod_bp_smith/debug") line in load.nut.
//
//   Ctrl+Shift+1 — give the Smith perk group to a random brother who doesn't
//                  have it (brothers of level 11+ are picked first).
//   Ctrl+Shift+2 — every brother with the Smith group learns Apprentice and
//                  Smith for free (no perk points spent).
//   Ctrl+Shift+3 — test materials into the stash: 4 Metal Ingots,
//                  4 Superior Metal Ingots and a schematic of a random type.
//   Ctrl+Shift+4 — pouch test, all in one: a random brother without the Smith
//                  group gets it, is raised to level 11 (if lower), learns
//                  Apprentice and Smith for free and gets a filled pouch:
//                  2 schematics, 4 ingots, 2 superior ingots, 2 lindwurm blood,
//                  1 gold ingot (11 of 12 slots).
//
// Every action is written to log.html with the prefix "[BP Smith debug]".
// ============================================================

local log = function( _text )
{
	::logInfo("[BP Smith debug] " + _text);
};

::BPSmith.Mod.Keybinds.addSQKeybind("bpsDebugGroup", "ctrl+shift+1", ::MSU.Key.State.World, function() {
	local all = ::World.getPlayerRoster().getAll().filter(@(_, _b) !_b.getPerkTree().hasPerkGroup("pg.bp_smith"));
	if (all.len() == 0) { log("everyone already has the Smith group"); return true; }
	local veterans = all.filter(@(_, _b) _b.getLevel() >= ::BPSmith.Config.SmithMinLevel);
	local bro = ::MSU.Array.rand(veterans.len() > 0 ? veterans : all);
	bro.getPerkTree().addPerkGroup("pg.bp_smith");
	bro.getSkills().update();
	log("Smith group given to " + bro.getName() + " (level " + bro.getLevel() + ")");
	return true;
}, "BP Smith debug: give the Smith group to a random brother");


::BPSmith.Mod.Keybinds.addSQKeybind("bpsDebugPerks", "ctrl+shift+2", ::MSU.Key.State.World, function() {
	local n = 0;
	foreach (bro in ::World.getPlayerRoster().getAll())
	{
		if (!bro.getPerkTree().hasPerkGroup("pg.bp_smith")) continue;
		local skills = bro.getSkills();
		if (!skills.hasSkill(::BPSmith.PerkApprentice)) skills.add(::new("scripts/skills/perks/perk_bp_smith_apprentice"));
		if (!skills.hasSkill(::BPSmith.PerkSmith)) skills.add(::new("scripts/skills/perks/perk_bp_smith"));
		skills.update();
		log("Apprentice + Smith learned by " + bro.getName() + " (level " + bro.getLevel() + ", can forge: " + ::BPSmith.canForge(bro) + ")");
		n++;
	}
	if (n == 0) log("nobody has the Smith group — press Ctrl+Shift+1 first");
	return true;
}, "BP Smith debug: learn Apprentice and Smith for free");

::BPSmith.Mod.Keybinds.addSQKeybind("bpsDebugItems", "ctrl+shift+3", ::MSU.Key.State.World, function() {
	local stash = ::World.Assets.getStash();
	for (local i = 0; i < 4; i++)
	{
		stash.add(::BPSmith.makeIngot(::BPSmith.IngotID));
		stash.add(::BPSmith.makeIngot(::BPSmith.FineIngotID));
	}
	if (::BPSmith.NamedByBase == null) ::BPSmith.buildNamedMap();
	local bases = [];
	foreach (b, n in ::BPSmith.NamedByBase) if (::BPSmith.isForgeable(b)) bases.push(b);
	if (bases.len() > 0)
	{
		local script = ::MSU.Array.rand(bases);
		stash.add(::BPSmith.makeSchematic(script, "debug"));
		log("stash: 4 ingots, 4 superior ingots, schematic for " + script);
	}
	else log("stash: 4 ingots, 4 superior ingots; no weapon types with a famed version found!");
	return true;
}, "BP Smith debug: test materials into the stash");

::BPSmith.Mod.Keybinds.addSQKeybind("bpsDebugPouch", "ctrl+shift+4", ::MSU.Key.State.World, function() {
	local all = ::World.getPlayerRoster().getAll().filter(@(_, _b) !_b.getPerkTree().hasPerkGroup("pg.bp_smith"));
	if (all.len() == 0) all = ::World.getPlayerRoster().getAll();
	if (all.len() == 0) { log("no brothers"); return true; }
	local bro = ::MSU.Array.rand(all);

	if (!bro.getPerkTree().hasPerkGroup("pg.bp_smith")) bro.getPerkTree().addPerkGroup("pg.bp_smith");

	// level 11: real level-ups (perk points and attribute rolls as usual)
	local guard = 0;
	while (bro.getLevel() < ::BPSmith.Config.SmithMinLevel && guard < 20)
	{
		local need = ::Const.LevelXP[bro.getLevel()] - bro.getXP();
		try { bro.addXP(need > 0 ? need : 1, false); bro.updateLevel(); } catch (e) { log("level-up failed: " + e); break; }
		guard++;
	}

	local skills = bro.getSkills();
	if (!skills.hasSkill(::BPSmith.PerkApprentice)) skills.add(::new("scripts/skills/perks/perk_bp_smith_apprentice"));
	if (!skills.hasSkill(::BPSmith.PerkSmith)) skills.add(::new("scripts/skills/perks/perk_bp_smith"));
	skills.update();

	local items = [];
	if (::BPSmith.NamedByBase == null) ::BPSmith.buildNamedMap();
	local bases = [];
	foreach (b, n in ::BPSmith.NamedByBase) if (::BPSmith.isForgeable(b)) bases.push(b);
	for (local i = 0; i < 2 && bases.len() > 0; i++) items.push(::BPSmith.makeSchematic(::MSU.Array.rand(bases), "debug"));
	for (local i = 0; i < 4; i++) items.push(::BPSmith.makeIngot(::BPSmith.IngotID));
	for (local i = 0; i < 2; i++) items.push(::BPSmith.makeIngot(::BPSmith.FineIngotID));
	for (local i = 0; i < 2; i++) items.push(::new(::BPSmith.Config.TemperBloodScript));
	items.push(::new(::BPSmith.Config.TemperGoldScript));

	local inPouch = 0, inStash = 0;
	foreach (it in items)
	{
		if (::BPSmith.Pouch.put(bro, it) != null) inPouch++;
		else { ::BPSmith.Pouch.toStash(it); inStash++; }
	}
	log(bro.getName() + ": Smith group, level " + bro.getLevel() + ", Apprentice + Smith, pouch "
		+ ::BPSmith.Pouch.getCapacity(bro) + " slots; " + inPouch + " items in the pouch, " + inStash + " in the stash");
	return true;
}, "BP Smith debug: random brother -> smith with a filled pouch");

log("debug keys active: Ctrl+Shift+1 / 2 / 3 / 4 on the world map");
