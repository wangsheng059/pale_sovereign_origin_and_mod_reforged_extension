// =============================================================================
//  pg_hr_northern_berserker — "北方狂战士" SpecialPerkGroup
//
//  A single-perk group that unlocks Woe of Iron at tier 7.
//  Backgrounds that can receive this group:
//    background.barbarian   → 20% chance
//    background.wildman     → 20% chance
//    background.hedge_knight → 25% chance
//    everyone else          →  0% (impossible)
//
//  Pattern: same as pg_bp_aug_two_weapon (Chance=100, getSelfMultiplier returns
//  the actual probability as a 0..1 fraction because Chance * multiplier = result).
// =============================================================================

this.pg_hr_northern_berserker <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
	m = {},

	function create()
	{
		this.special_perk_group.create();
		this.m.ID     = "pg.hr.northern_berserker";
		this.m.Name   = "北方狂战士";
		this.m.Icon   = "ui/perks/BP_Augmenteds/perk_568.png";
		this.m.Chance = 100;  // Actual chance controlled by getSelfMultiplier below
		this.m.Tree = [
			[],                         // tier 1
			[],                         // tier 2
			[],                         // tier 3
			[],                         // tier 4
			[],                         // tier 5
			[],                         // tier 6
			["perk.hr.woe_of_iron"]     // tier 7
		];
	}

	// Returns a 0..1 multiplier applied against m.Chance (100), so the result
	// IS the percentage chance directly. 0.20 → 20% chance.
	function getSelfMultiplier( _perkTree )
	{
		local actor = _perkTree.getActor();
		if (actor == null) return 0;

		local bg = actor.getBackground();
		if (bg == null) return 0;

		switch (bg.getID())
		{
			case "background.barbarian":
			case "background.wildman":
				return 0.20;

			case "background.hedge_knight":
				return 0.25;       // 25% - wandering knights sometimes pick up brutal northern techniques
		}
		return 0;
	}
});
