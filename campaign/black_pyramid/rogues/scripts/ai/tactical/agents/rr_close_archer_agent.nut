// =============================================================================
//  rr_close_archer_agent — archers with Close Combat Archer (BP Augmenteds):
//  Nomad Desert Hawk, Skeleton Archer, Skeleton Ash.
//
//  With that perk a bow works in melee range, so switching to the melee weapon
//  in the bag the moment an enemy steps adjacent is a mistake. While the
//  archer holds a bow and has arrows, ai_switchto_melee is switched off; once
//  the quiver is empty (or without the perk) it works as usual.
//
//  Formation / engage settings follow Hardened's hd_nomad_ranged_agent (loose
//  formation to keep dodge high).
// =============================================================================
this.rr_close_archer_agent <- this.inherit("scripts/ai/tactical/agents/bandit_ranged_agent", {
	m = {},

	function create()
	{
		this.bandit_ranged_agent.create();
		this.m.Properties.OverallFormationMult = 0.75;
		this.m.Properties.EngageTargetMultipleOpponentsMult = 1.5;
		this.m.Properties.EngageFlankingMult = 1.5;
		this.m.Properties.EngageTargetAlreadyBeingEngagedMult = 1.25;
	}

	function onUpdate()
	{
		this.bandit_ranged_agent.onUpdate();

		local keepBow = false;
		try
		{
			local actor = this.getActor();
			if (actor != null && !actor.isNull() && actor.getSkills().hasSkill("perk.bp_aug.close_combat_archer"))
			{
				local weapon = actor.getMainhandItem();
				local ammo = actor.getItems().getItemAtSlot(this.Const.ItemSlot.Ammo);
				keepBow = weapon != null
					&& weapon.isWeaponType(this.Const.Items.WeaponType.Bow)
					&& ammo != null && ammo.getAmmo() > 0;
			}
		}
		catch (e) {}

		this.m.Properties.BehaviorMult[this.Const.AI.Behavior.ID.SwitchToMelee] = keepBow ? 0.0 : 1.0;
	}
});
