// =============================================================================
//  Inject the two Reforged Rogues unit blocks into the existing brigand parties.
//
//  Gating strategy:
//    - StartingResourceMin = 500-850 inside the unit_blocks file already filters
//      out low-level parties.
//    - Here we add the blocks to ONLY the larger, late-game-relevant parties:
//      BanditRaiders, BanditDefenders, BanditBoss.
//    - BanditScouts/BanditRoamers (roaming patrols) are left alone — they
//      should stay feeling "early/mid-game bandit roaming" even in late game.
//    - Patch by inserting blocks; don't touch other params so existing
//      balance logic (onBeforeSpawnStart) keeps working.
//
//  Spawn timing (depends on WorldScalingPerDay & WorldScalingMax):
//    - Hardened defaults (0.013/day, cap 5.0x): rogue blocks activate from
//      ~day 195; cult shortly after; all archetypes reachable past day ~250.
//    - Lower cap (e.g. 3.5x at 0.012/day, cap reached day ~209): all blocks
//      still activate by ~day 210. Every archetype is reachable, but the
//      rarer ones (Captain, Prior) come from BanditBoss / large variants only.
// =============================================================================

if (!("Spawns" in ::Reforged) || !("Parties" in ::Reforged.Spawns)) return;

local injectBlocks = function(_partyID, _frontCfg, _backCfg) {
	if (!(_partyID in ::Reforged.Spawns.Parties)) return;
	local party = ::Reforged.Spawns.Parties[_partyID];
	if (!("DynamicDefs" in party) || !("UnitBlocks" in party.DynamicDefs)) return;

	// De-duplicate: if we already injected (e.g. Late-bucket ran twice), skip.
	foreach (block in party.DynamicDefs.UnitBlocks) {
		if (("BaseID" in block) && block.BaseID == "UnitBlock.RR.ReforgedRoguesFront") return;
	}

	party.DynamicDefs.UnitBlocks.push(_frontCfg);
	if (_backCfg != null) party.DynamicDefs.UnitBlocks.push(_backCfg);
};

// --- BanditRaiders (roaming heavy stacks, contracts, ambushes) ----------------
injectBlocks("BanditRaiders",
	{
		BaseID = "UnitBlock.RR.ReforgedRoguesFront",
		RatioMin = 0.00, RatioMax = 0.20,
		ExclusionChance = 45,  // less than half the time, so they feel special
		PartySizeMin = 10,
		StartingResourceMin = 650,
	},
	{
		BaseID = "UnitBlock.RR.ReforgedRoguesBack",
		RatioMin = 0.00, RatioMax = 0.10,
		ExclusionChance = 60,
		PartySizeMin = 10,
		StartingResourceMin = 650,
	}
);

// --- BanditDefenders (location defenders — camps/hideouts/ruins) --------------
injectBlocks("BanditDefenders",
	{
		BaseID = "UnitBlock.RR.ReforgedRoguesFront",
		RatioMin = 0.00, RatioMax = 0.25,
		ExclusionChance = 35,  // slightly more common on locations
		PartySizeMin = 12,
		StartingResourceMin = 650,
	},
	{
		BaseID = "UnitBlock.RR.ReforgedRoguesBack",
		RatioMin = 0.00, RatioMax = 0.15,
		ExclusionChance = 50,
		PartySizeMin = 12,
		StartingResourceMin = 650,
	}
);

// --- BanditBoss (boss parties — rare but always elite) ------------------------
injectBlocks("BanditBoss",
	{
		BaseID = "UnitBlock.RR.ReforgedRoguesFront",
		RatioMin = 0.00, RatioMax = 0.30,
		ExclusionChance = 25,
		PartySizeMin = 10,
		StartingResourceMin = 650,
	},
	{
		BaseID = "UnitBlock.RR.ReforgedRoguesBack",
		RatioMin = 0.00, RatioMax = 0.20,
		ExclusionChance = 40,
		PartySizeMin = 10,
		StartingResourceMin = 650,
	}
);

// =============================================================================
//  Nomad party injections
// =============================================================================
local injectNomad = function(_partyID, _cfg) {
	if (!(_partyID in ::Reforged.Spawns.Parties)) return;
	local party = ::Reforged.Spawns.Parties[_partyID];
	if (!("DynamicDefs" in party) || !("UnitBlocks" in party.DynamicDefs)) return;
	foreach (b in party.DynamicDefs.UnitBlocks)
		if (("BaseID" in b) && b.BaseID == "UnitBlock.RR.NomadElite") return;
	party.DynamicDefs.UnitBlocks.push(_cfg);
};
injectNomad("NomadRoamers",
	{ BaseID="UnitBlock.RR.NomadElite", RatioMin=0.00, RatioMax=0.15,
	  ExclusionChance=55, PartySizeMin=8, StartingResourceMin=600 });
injectNomad("NomadRaiders",
	{ BaseID="UnitBlock.RR.NomadElite", RatioMin=0.00, RatioMax=0.22,
	  ExclusionChance=40, PartySizeMin=10, StartingResourceMin=600 });
injectNomad("NomadDefenders",
	{ BaseID="UnitBlock.RR.NomadElite", RatioMin=0.00, RatioMax=0.25,
	  ExclusionChance=35, PartySizeMin=10, StartingResourceMin=600 });

// =============================================================================
//  Barbarian party injections
// =============================================================================
local injectBarb = function(_partyID, _cfg) {
	if (!(_partyID in ::Reforged.Spawns.Parties)) return;
	local party = ::Reforged.Spawns.Parties[_partyID];
	if (!("DynamicDefs" in party) || !("UnitBlocks" in party.DynamicDefs)) return;
	foreach (b in party.DynamicDefs.UnitBlocks)
		if (("BaseID" in b) && b.BaseID == "UnitBlock.RR.BarbarianElite") return;
	party.DynamicDefs.UnitBlocks.push(_cfg);
};
injectBarb("Barbarians",
	{ BaseID="UnitBlock.RR.BarbarianElite", RatioMin=0.00, RatioMax=0.20,
	  ExclusionChance=40, PartySizeMin=10, StartingResourceMin=650 });
injectBarb("BarbarianHunters",
	{ BaseID="UnitBlock.RR.BarbarianElite", RatioMin=0.00, RatioMax=0.15,
	  ExclusionChance=50, PartySizeMin=8, StartingResourceMin=650 });


// =============================================================================
//  Cult of the Hollow Hand — party injections.
//
//  The cult travels with criminal groups as enforcers and haunts remote
//  locations (ruins, abandoned shrines) as defenders.
//  BanditBoss parties may contain a Dark Prior as a hidden leader.
// =============================================================================
local injectCult = function(_partyID, _cfg, _eliteCfg = null) {
	if (!(_partyID in ::Reforged.Spawns.Parties)) return;
	local party = ::Reforged.Spawns.Parties[_partyID];
	if (!("DynamicDefs" in party) || !("UnitBlocks" in party.DynamicDefs)) return;
	foreach (b in party.DynamicDefs.UnitBlocks)
		if (("BaseID" in b) && b.BaseID == "UnitBlock.RR.HollowHand") return;
	party.DynamicDefs.UnitBlocks.push(_cfg);
	// Элитный блок: HardMax=1 => не больше одного {Acolyte|Prior} на отряд.
	if (_eliteCfg != null) party.DynamicDefs.UnitBlocks.push(_eliteCfg);
};

// Roaming raiders — rare sighting, 0–12% of party composition
injectCult("BanditRaiders",
	{ BaseID = "UnitBlock.RR.HollowHand", RatioMin = 0.00, RatioMax = 0.12,
	  ExclusionChance = 65, PartySizeMin = 12, StartingResourceMin = 650 },
	{ BaseID = "UnitBlock.RR.HollowHandElite", RatioMin = 0.00, RatioMax = 1.0,
	  HardMax = 1, ExclusionChance = 55, PartySizeMin = 10, StartingResourceMin = 650 });

// Location defenders — the cult haunts ruins and shrines more frequently
injectCult("BanditDefenders",
	{ BaseID = "UnitBlock.RR.HollowHand", RatioMin = 0.00, RatioMax = 0.22,
	  ExclusionChance = 50, PartySizeMin = 10, StartingResourceMin = 650 },
	{ BaseID = "UnitBlock.RR.HollowHandElite", RatioMin = 0.00, RatioMax = 1.0,
	  HardMax = 1, ExclusionChance = 40, PartySizeMin = 10, StartingResourceMin = 650 });

// Boss parties — the Prior may command from the shadows
injectCult("BanditBoss",
	{ BaseID = "UnitBlock.RR.HollowHand", RatioMin = 0.00, RatioMax = 0.20,
	  ExclusionChance = 45, PartySizeMin = 10, StartingResourceMin = 700 },
	{ BaseID = "UnitBlock.RR.HollowHandElite", RatioMin = 0.00, RatioMax = 1.0,
	  HardMax = 1, ExclusionChance = 20, PartySizeMin = 10, StartingResourceMin = 650 });
