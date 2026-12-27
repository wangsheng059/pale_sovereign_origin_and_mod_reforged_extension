// Martial Arts Master perk group - SpecialPerkGroup pattern.
// Same approach as pg.bp_aug.two_weapon: Chance=100, getSelfMultiplier returns
// the per-background probability so the group is guaranteed for whitelisted
// origins and impossible for others.
//
// The branch revolves around fighting unarmored. All four perks are gated on
// "no body armor and no helmet"; the three advanced perks (T5/6/7) additionally
// require Monastery Training (T3) - that requirement is enforced through
// verifyPrerequisites at perk-pick time, see scripts/!mods_preload/...

this.pg_bp_aug_martial_arts_master <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
	m = {},
	function create()
	{
		this.special_perk_group.create();
		this.m.ID = "pg.bp_aug.martial_arts_master";
		this.m.Name = "武术大师";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_569.png";
		this.m.Chance = 100;
		this.m.Tree = [
			[],                                          // tier 1
			[],                                          // tier 2
			["perk.bp_aug.monk_training"],               // tier 3 (gate, no lock)
			[],                                          // tier 4
			["perk.bp_aug.ghost_step"],                  // tier 5 (locked: monk_training)
			["perk.bp_aug.spiritual_armor"],             // tier 6 (locked: monk_training)
			["perk.bp_aug.qi_energy"]                    // tier 7 (locked: monk_training)
		];
	}

	// Returns a multiplier 0..1 against m.Chance (which we keep at 100), so the
	// returned value directly equals the resulting percent chance.
	function getSelfMultiplier( _perkTree )
	{
		local actor = _perkTree.getActor();
		if (actor == null) return 0;

		local bg = actor.getBackground();
		if (bg == null) return 0;

		local bgID = bg.getID();
		switch (bgID)
		{
			case "background.monk":
				return 0.75;       // 75% - the archetype, by far the most thematic origin

			case "background.brawler":
				return 0.35;       // 35% - bare-handed combat experience

			case "background.gladiator":
			case "background.old_gladiator":
			case "background.gladiator_origin":
				return 0.25;       // 25% - arena fighters know every style, including unarmored

			case "background.vagabond":
				return 0.20;       // 20% - wandering preacher archetype

			case "background.flagellant":
				return 0.15;       // 15% - faith and pain over armor

			case "background.barbarian":
				return 0.08;       // 8% - some barbarians love to fight naked.

			case "background.wildman":
				return 0.08;       // 8% - a wildmans despises weapons and armor
		}
		return 0;
	}
});
