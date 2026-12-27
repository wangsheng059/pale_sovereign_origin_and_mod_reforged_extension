// Two-Weapon Fighter perk group - SpecialPerkGroup pattern.
// Reforged uses createPerkTreeBlueprint() with explicit slot/category lists for
// each background; ordinary PerkGroups must be wired into a blueprint to appear.
// SpecialPerkGroups bypass that: every PerkTree calls addSpecialPerkGroups()
// which rolls each one against the actor. We use Chance=100 + SelfMultiplier=1
// for whitelisted backgrounds and 0 for everyone else, so the group is
// guaranteed to attach for the right origins and impossible for others.

this.pg_bp_aug_two_weapon <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
	m = {},
	function create()
	{
		this.special_perk_group.create();
		this.m.ID = "pg.bp_aug.two_weapon";
		this.m.Name = "双武器战斗";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_566.png";
		this.m.Chance = 100;
		this.m.Tree = [
			[],                                          // tier 1
			[],                                          // tier 2
			[],                                          // tier 3
			[],                                          // tier 4
			["perk.bp_aug.two_weapon_fighter"],          // tier 5 (index 4)
			[],                                          // tier 6
			["perk.bp_aug.florentine_stance"]            // tier 7 (index 6)
		];
	}

	// Returns a multiplier 0..1 against m.Chance (which we keep at 100, so the
	// multiplier directly equals the resulting percent chance). Different origins
	// have different probabilities of getting the Two-Weapon Fighting tree.
	function getSelfMultiplier( _perkTree )
	{
		local actor = _perkTree.getActor();
		if (actor == null) return 0;

		local bg = actor.getBackground();
		if (bg == null) return 0;

		local bgID = bg.getID();
		switch (bgID)
		{
			case "background.gladiator":
			case "background.old_gladiator":
			case "background.gladiator_origin":
				return 0.35;       // 35% - gladiators are professional dual-wielders

			case "background.hedge_knight":
				return 0.30;       // 30% - wandering knight, classic two-blade fighter

			case "background.adventurous_noble":
			case "background.disowned_noble":
				return 0.20;       // 20% - noble training, possible but not guaranteed

			case "background.retired_soldier":
				return 0.15;       // 15% - retired soldiers are versatile but specialized

			case "background.sellsword":
				return 0.15;       // 15% - mercenaries are versatile but specialized

			case "background.assassin":
				return 0.10;       // 10% - assassins trained to fight with paired blades

			case "background.nomad":
			case "background.raider":
				return 0.10;       // 10% - rare among nomads and raiders

			case "background.brawler":
				return 0.10;       // 10% - tavern brawlers occasionally pick up two-weapon tricks

			case "background.barbarian":
			case "background.wildman":
				return 0.08;       // 8% - some berserkers learn to fight with two blades

			case "background.swordmaster":
			case "background.rf_old_swordmaster":
			case "background.rf_renowned_swordmaster":
				return 0.05;       // 5% - swordmasters (vanilla + Reforged variants)

			case "background.thief":
				return 0.05;       // 5% - rare thiefs learn to fight with two blades

		}
		return 0;
	}
});
