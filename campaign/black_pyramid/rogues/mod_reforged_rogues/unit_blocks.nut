// =============================================================================
//  Unit blocks that wrap the new brigands. Two blocks:
//    - UnitBlock.RR.ReforgedRoguesFront  — all melee-capable rogues (9 types)
//    - UnitBlock.RR.ReforgedRoguesBack   — crossbowman only
//  Thresholds inside blocks keep them gated behind resources
//  (late-game parties only).
//
//  Approximate first-spawn day at party base 200 (WorldScalingPerDay 0.013):
//    Skirmisher  (StartingResourceMin 580)
//    Duelist     (StartingResourceMin 600)
//    Blade Dancer(StartingResourceMin 600)
//    Berserker   (StartingResourceMin 650)
//    Veteran     (StartingResourceMin 700)
//    Stalker     (StartingResourceMin 700)
//    Deserter    (StartingResourceMin 700, HardMax 2)
//    Blademaster (StartingResourceMin 700, HardMax 1)
//    Captain     (StartingResourceMin 800, HardMax 1)
//  Tuned to be reachable even with reduced Hardened WorldScalingMax (e.g.
//  3.5 cap), while still keeping late-game ordering via party-tier gating.
// =============================================================================

if (!("Spawns" in ::Reforged) || !("UnitBlocks" in ::Reforged.Spawns)) return;

::Reforged.Spawns.UnitBlocks["UnitBlock.RR.ReforgedRoguesFront"] <- {
	ID = "UnitBlock.RR.ReforgedRoguesFront",
	TierWidth = 9,  // All 9 melee types treated as same tier
	DynamicDefs = {
		Units = ::MSU.Class.WeightedContainer([
			// Veteran — most common, the reliable brawler
			[3, { BaseID = "Unit.RR.BanditVeteran",     StartingResourceMin = 700, HardMax = 3 }],
			// Deserter — heavy shield tank, rare
			[2, { BaseID = "Unit.RR.BanditDeserter",    StartingResourceMin = 700, HardMax = 2 }],
			// Stalker — high-init knife killer
			[2, { BaseID = "Unit.RR.BanditStalker",     StartingResourceMin = 700, HardMax = 2 }],
			// Duelist — pit-fighter with twin weapons, appears from ~day 154
			[2, { BaseID = "Unit.RR.BanditDuelist",     StartingResourceMin = 600, HardMax = 2 }],
			// Blade Dancer — fastest twin-weapon fighter, appears from ~day 154
			[2, { BaseID = "Unit.RR.BanditBladeDancer", StartingResourceMin = 600, HardMax = 2 }],
			// Skirmisher — throws first then closes to melee, appears from ~day 146
			[2, { BaseID = "Unit.RR.BanditSkirmisher",  StartingResourceMin = 580, HardMax = 2 }],
			// Berserker — unstoppable, terrifying at night, appears from ~day 173
			[2, { BaseID = "Unit.RR.BanditBerserker",   StartingResourceMin = 650, HardMax = 2 }],
			// Captain — rare commander, rallies others
			[1, { BaseID = "Unit.RR.BanditCaptain",     StartingResourceMin = 800, HardMax = 1 }],
			// Blademaster — rarest, carries both twin-weapon perks, appears from ~day 212
			[1, { BaseID = "Unit.RR.BanditBlademaster", StartingResourceMin = 700, HardMax = 1 }],
		])
	}
};

::Reforged.Spawns.UnitBlocks["UnitBlock.RR.ReforgedRoguesBack"] <- {
	ID = "UnitBlock.RR.ReforgedRoguesBack",
	DynamicDefs = {
		Units = [
			{ BaseID = "Unit.RR.BanditCrossbowman", StartingResourceMin = 700, HardMax = 2 }
		]
	}
};

// =============================================================================
//  Nomad and Barbarian elite blocks
// =============================================================================
if ("Spawns" in ::Reforged && "UnitBlocks" in ::Reforged.Spawns)
{
	::Reforged.Spawns.UnitBlocks["UnitBlock.RR.NomadElite"] <- {
		ID = "UnitBlock.RR.NomadElite",
		DynamicDefs = {
			Units = ::MSU.Class.WeightedContainer([
				[2, { BaseID="Unit.RR.NomadDesertHawk",  StartingResourceMin=600, HardMax=2 }],
				[2, { BaseID="Unit.RR.NomadDervish",     StartingResourceMin=600, HardMax=2 }],
				[2, { BaseID="Unit.RR.NomadSandStalker", StartingResourceMin=650, HardMax=2 }],
			])
		}
	};
	::Reforged.Spawns.UnitBlocks["UnitBlock.RR.BarbarianElite"] <- {
		ID = "UnitBlock.RR.BarbarianElite",
		DynamicDefs = {
			Units = ::MSU.Class.WeightedContainer([
				[2, { BaseID="Unit.RR.BarbarianIronbreaker", StartingResourceMin=700, HardMax=2 }],
				[2, { BaseID="Unit.RR.BarbarianAxeHurler",   StartingResourceMin=650, HardMax=2 }],
			])
		}
	};
}


// =============================================================================
//  Cult of the Hollow Hand unit block — 5 archetypes
//  Graduated by tier and rarity (resource thresholds tuned for Hardened
//  default WorldScalingMax = 5.0; also work at lower caps like 3.5x):
//    Hollow Pilgrim  — resource 500, fodder, HardMax 4
//    Dark Acolyte    — resource 600, common filler, HardMax 4
//    Hand of Mercy   — resource 700, healer, HardMax 2
//    Hollow Penitent — resource 750, rarer and dangerous, HardMax 3
//    Dark Prior      — resource 850, late-game elite, HardMax 1 per party
//
//  Pilgrim weight 5 so the cult feels like a movement, not just three elites.
//  Hand of Mercy weight 2 — rarer but reshapes the whole fight when present.
// =============================================================================
if ("Spawns" in ::Reforged && "UnitBlocks" in ::Reforged.Spawns)
{
	::Reforged.Spawns.UnitBlocks["UnitBlock.RR.HollowHand"] <- {
		ID = "UnitBlock.RR.HollowHand",
		DynamicDefs = {
			// Pilgrim/Hand of Mercy/Penitent — обычный спавн (не считаются счётчиком).
			Units = ::MSU.Class.WeightedContainer([
				[5, { BaseID = "Unit.RR.HollowPilgrim",  StartingResourceMin = 500, HardMax = 4 }],
				[2, { BaseID = "Unit.RR.HandOfMercy",    StartingResourceMin = 700, HardMax = 2 }],
				[2, { BaseID = "Unit.RR.HollowPenitent", StartingResourceMin = 750, HardMax = 3 }],
			])
		}
	};

	// Счётчик элиты: РОВНО один из {Dark Acolyte, Dark Prior} на отряд.
	// Дочерние юниты БЕЗ HardMax — лимит даёт HardMax=1 на самом блоке при
	// инжекте (party_integration.nut). Вес 2:1 в пользу Acolyte; Prior реже
	// и требует крупной партии (StartingResourceMin 850).
	::Reforged.Spawns.UnitBlocks["UnitBlock.RR.HollowHandElite"] <- {
		ID = "UnitBlock.RR.HollowHandElite",
		DynamicDefs = {
			Units = ::MSU.Class.WeightedContainer([
				[2, { BaseID = "Unit.RR.DarkAcolyte", StartingResourceMin = 600 }],
				[1, { BaseID = "Unit.RR.DarkPrior",   StartingResourceMin = 850 }],
			])
		}
	};
}
