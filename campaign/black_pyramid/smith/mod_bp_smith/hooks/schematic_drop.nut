// ============================================================
// Black Pyramid: Smith — schematic drops
//
// Same scheme as BP rings: a slain enemy (killed by the company) may drop a
// schematic onto its loot pile. Bosses / champions (m.IsMiniboss) roll with
// SchematicBossP10K, everyone else with SchematicMobP10K.
//
// v2: ANY enemy killed by the company can drop a schematic — armed or not,
// beasts, greenskins and the dead included. The schematic is for a RANDOM
// forgeable weapon (any class). The chance equals a YELLOW (Rare) BP ring:
// regular enemy SchematicMobP10K, boss / champion SchematicBossP10K.
// The old rule (schematic of the enemy's own weapon class, with exclusions)
// is kept below, commented out.
//
// The weapon is noted in actor.kill() BEFORE the original call (inside it the
// items are already dropped to the tile), and the drop itself happens in
// getLootForTile(), where the loot pile is built.
// ============================================================

::BPSmith.PendingDrops <- {};   // actor ID -> { ClassKey, Name, Boss }

::BPSmith.isPlayerKill <- function( _dead, _killer )
{
	local pf = ::Const.Faction.Player, paf = ::Const.Faction.PlayerAnimals;
	try {
		local df = _dead.getFaction();
		if (df == pf || df == paf) return false;
		if (::MSU.isKindOf(_dead, "player")) return false;
		if (_killer != null)
		{
			local kf = _killer.getFaction();
			if (kf != pf && kf != paf) return false;
		}
	} catch (e) { return false; }
	return true;
};

::BPSmith.actorName <- function( _actor )
{
	local n = null;
	try { n = _actor.getName(); } catch (e) {}
	if (n == null) return ::BPSmith.T("UnknownEnemy");
	n = "" + n;
	return n.len() > 0 ? n : ::BPSmith.T("UnknownEnemy");
};

// ── v2: any enemy, any forgeable weapon ─────────────────────

// Every forgeable weapon type (built once, on first use).
::BPSmith.AllSchematicScripts <- null;
::BPSmith.pickAnySchematicScript <- function()
{
	if (::BPSmith.AllSchematicScripts == null)
	{
		::BPSmith.AllSchematicScripts = [];
		if (::BPSmith.NamedByBase == null) ::BPSmith.buildNamedMap();
		foreach (baseScript, named in ::BPSmith.NamedByBase)
			if (::BPSmith.isForgeable(baseScript)) ::BPSmith.AllSchematicScripts.push(baseScript);
		::logInfo("BP Smith: " + ::BPSmith.AllSchematicScripts.len() + " forgeable weapons can drop as schematics.");
	}
	local all = ::BPSmith.AllSchematicScripts;
	return all.len() == 0 ? null : all[::Math.rand(0, all.len() - 1)];
};

::BPSmith.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.kill = @(__original) function( _killer = null, _skill = null, _fatalityType = ::Const.FatalityType.None, _silent = false )
	{
		local id = null;
		try {
			if (this.isAlive() && ::BPSmith.isPlayerKill(this, _killer))
			{
				local boss = false;
				try { boss = this.m.IsMiniboss == true; } catch (eb) {}
				id = this.getID();
				::BPSmith.PendingDrops[id] <- { Name = ::BPSmith.actorName(this), Boss = boss };
			}
		} catch (e) { ::logWarning("BP Smith: schematic check on kill failed: " + e); }

		local ret = __original(_killer, _skill, _fatalityType, _silent);
		if (id != null && (id in ::BPSmith.PendingDrops)) delete ::BPSmith.PendingDrops[id];
		return ret;
	};
});

::BPSmith.MH.hookTree("scripts/entity/tactical/actor", function(q) {
	q.getLootForTile = @(__original) function( _killer, _loot )
	{
		try {
			local id = this.getID();
			if (id in ::BPSmith.PendingDrops)
			{
				local p = ::BPSmith.PendingDrops[id];
				delete ::BPSmith.PendingDrops[id];   // once per kill, even if several classes in the chain are hooked
				local chance = p.Boss ? ::BPSmith.Config.SchematicBossP10K : ::BPSmith.Config.SchematicMobP10K;
				if (::Math.rand(1, 10000) <= chance)
				{
					local script = ::BPSmith.pickAnySchematicScript();
					if (script != null)
					{
						local s = ::BPSmith.makeSchematic(script, p.Name);
						s.m.IsDroppedAsLoot = true;
						_loot.push(s);
					}
				}
			}
		} catch (e) { ::logWarning("BP Smith: schematic drop failed: " + e); }
		return __original(_killer, _loot);
	};
});

// ── OLD (v1): schematic of the enemy's own weapon class — disabled ──
// ::BPSmith.MH.hook("scripts/entity/tactical/actor", function(q) {
// 	q.kill = @(__original) function( _killer = null, _skill = null, _fatalityType = ::Const.FatalityType.None, _silent = false )
// 	{
// 		local id = null;
// 		try {
// 			if (this.isAlive() && ::BPSmith.isPlayerKill(this, _killer) && !::BPSmith.isSchematicExcludedActor(this))
// 			{
// 				local items = this.getItems();
// 				local key = ::BPSmith.getSchematicClassFor(items.getItemAtSlot(::Const.ItemSlot.Mainhand));
// 				if (key == null) key = ::BPSmith.getSchematicClassFor(items.getItemAtSlot(::Const.ItemSlot.Offhand));
// 				if (key != null)
// 				{
// 					local boss = false;
// 					try { boss = this.m.IsMiniboss == true; } catch (eb) {}
// 					id = this.getID();
// 					::BPSmith.PendingDrops[id] <- {
// 						ClassKey = key,
// 						Name = ::BPSmith.actorName(this),
// 						Boss = boss
// 					};
// 				}
// 			}
// 		} catch (e) { ::logWarning("BP Smith: schematic check on kill failed: " + e); }
//
// 		local ret = __original(_killer, _skill, _fatalityType, _silent);
// 		if (id != null && (id in ::BPSmith.PendingDrops)) delete ::BPSmith.PendingDrops[id];
// 		return ret;
// 	};
// });
//
// ::BPSmith.MH.hookTree("scripts/entity/tactical/actor", function(q) {
// 	q.getLootForTile = @(__original) function( _killer, _loot )
// 	{
// 		try {
// 			local id = this.getID();
// 			if (id in ::BPSmith.PendingDrops)
// 			{
// 				local p = ::BPSmith.PendingDrops[id];
// 				delete ::BPSmith.PendingDrops[id];   // once per kill, even if several classes in the chain are hooked
// 				local chance = p.Boss ? ::BPSmith.Config.SchematicBossP10K : ::BPSmith.Config.SchematicMobP10K;
// 				if (::Math.rand(1, 10000) <= chance)
// 				{
// 					local script = ::BPSmith.pickSchematicScript(p.ClassKey);   // a random forgeable weapon of that class and grip
// 					if (script != null)
// 					{
// 						local s = ::BPSmith.makeSchematic(script, p.Name);
// 						s.m.IsDroppedAsLoot = true;
// 						_loot.push(s);
// 					}
// 				}
// 			}
// 		} catch (e) { ::logWarning("BP Smith: schematic drop failed: " + e); }
// 		return __original(_killer, _loot);
// 	};
// });
