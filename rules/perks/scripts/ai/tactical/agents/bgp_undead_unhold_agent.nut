// Dedicated allied-safe AI agent for resurrected and bound undead Unholds (bgp_undead_unhold* / bgp_pet_unhold*).
// Replaces vanilla unhold_slave_agent (removing Barbarian ai_roam berserk friendly-fire when no beastmaster is present)
// and enforces strict ally-avoidance across sweep, fling_back, and unstoppable_charge.
this.bgp_undead_unhold_agent <- this.inherit("scripts/ai/tactical/agent", {
	m = {},
	function create()
	{
		this.agent.create();
		this.m.ID = ::Const.AI.Agent.ID.Unhold;
		this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Retreat] = 0.25;
		this.m.Properties.TargetPriorityHitchanceMult = 0.5;
		this.m.Properties.TargetPriorityHitpointsMult = 0.25;
		this.m.Properties.TargetPriorityRandomMult = 0.0;
		this.m.Properties.TargetPriorityDamageMult = 0.25;
		this.m.Properties.TargetPriorityFleeingMult = 0.6;
		this.m.Properties.TargetPriorityHittingAlliesMult = 100.0;
		this.m.Properties.TargetPriorityFinishOpponentMult = 3.0;
		this.m.Properties.TargetPriorityCounterSkillsMult = 0.5;
		this.m.Properties.TargetPriorityArmorMult = 0.9;
		this.m.Properties.OverallDefensivenessMult = 0.0;
		this.m.Properties.OverallFormationMult = 0.1;
		this.m.Properties.OverallMagnetismMult = 0.0;
		this.m.Properties.EngageTargetMultipleOpponentsMult = 0.5;
		this.m.Properties.EngageTargetAlreadyBeingEngagedMult = 1.1;
		this.m.Properties.EngageTargetArmedWithRangedWeaponMult = 1.1;
		this.m.Properties.EngageAgainstSpearwallMult = 1.4;
		this.m.Properties.EngageRangeMin = 1;
		this.m.Properties.EngageRangeMax = 1;
		this.m.Properties.EngageRangeIdeal = 1;
	}

	function onAddBehaviors()
	{
		this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_flee"));
		this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_engage_melee"));
		this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_break_free"));
		this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_line_breaker"));
		this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_charge"));
		this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_attack_swing"));
		this.getBehavior(::Const.AI.Behavior.ID.Swing).m.MinTargets = 1;
	}

	function onUpdate()
	{
		this.getStrategy().compileKnownOpponents();
	}

	function addQuirkBehaviors()
	{
		if (this.m.Actor == null || ::MSU.isNull(this.m.Actor))
			return;
		local skills = this.m.Actor.getSkills();
		if (skills == null)
			return;

		if (skills.hasSkill("perk.adrenaline") && this.getBehavior(::Const.AI.Behavior.ID.Adrenaline) == null)
		{
			this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_adrenaline"));
			this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Adrenaline] = 0.25;
		}
		if (skills.hasSkill("perk.recover") && this.getBehavior(::Const.AI.Behavior.ID.Recover) == null)
		{
			local recBeh = null;
			try { recBeh = ::new("scripts/companions/behaviors/companions_recover"); } catch (e) { recBeh = null; }
			if (recBeh == null)
			{
				try { recBeh = ::new("scripts/ai/tactical/behaviors/ai_recover"); } catch (e2) { recBeh = null; }
			}
			if (recBeh != null)
			{
				this.addBehavior(recBeh);
				this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Recover] = 0.25;
			}
		}
		if (skills.hasSkill("perk.rotation") && this.getBehavior(::Const.AI.Behavior.ID.Rotation) == null)
		{
			this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_defend_rotation"));
			this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Rotation] = 0.25;
		}
		if (skills.hasSkill("perk.rally_the_troops") && this.getBehavior(::Const.AI.Behavior.ID.Rally) == null)
		{
			this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_rally"));
			this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Rally] = 0.25;
		}
		if (skills.hasSkill("perk.footwork") && this.getBehavior(::Const.AI.Behavior.ID.Disengage) == null)
		{
			this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_disengage"));
			this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Disengage] = 0.25;
		}
		if (skills.hasSkill("perk.indomitable") && this.getBehavior(::Const.AI.Behavior.ID.Indomitable) == null)
		{
			this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_indomitable"));
			this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Indomitable] = 0.25;
		}
		if (skills.hasSkill("actives.throw_dirt") && this.getBehavior(::Const.AI.Behavior.ID.Distract) == null)
		{
			this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_distract"));
			this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Distract] = 0.25;
		}
	}
});
