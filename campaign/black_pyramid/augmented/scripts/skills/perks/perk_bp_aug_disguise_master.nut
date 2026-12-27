// =============================================================================
//  Master of Disguise — perk.bp_aug.disguise_master   (Knave branch)
//
//  The single stealth perk. While owned, grants the active skill "伪装"
//  (actives.bp_aug.cloak), which the actor may use once per battle to cloak
//  himself. All the actual cloak behaviour lives in effects.bp_aug.cloak and
//  the isAlliedWith hook installed by the preload.
//
//  Reveal range while cloaked is 2 tiles by the perk alone. If the actor ALSO
//  owns The Shadow Reaper, the cloak tightens the reveal range to 1 (that
//  synergy is read inside effects.bp_aug.cloak.getRevealRange — there is no
//  gate in either direction).
//
//  Pattern mirrors Energy of Qi granting Laying on Hands (onAdded / onRemoved).
// =============================================================================

this.perk_bp_aug_disguise_master <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bp_aug.disguise_master";
		this.m.Name = "伪装大师";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_580.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_580_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	function onAdded()
	{
		this.getContainer().add(::new("scripts/skills/actives/bp_aug_cloak_skill"));
	}

	function onRemoved()
	{
		this.getContainer().removeByID("actives.bp_aug.cloak");
	}

	// Refresh the skill bar whenever the active fighter finishes moving, so the
	// Camouflage button's usable/greyed state updates immediately based on the
	// new distance to enemies — instead of only refreshing next turn.
	function onMovementFinished()
	{
		local actor = this.getContainer().getActor();
		if (actor != null && !actor.isNull() && ::Tactical.TurnSequenceBar.isActiveEntity(actor))
		{
			this.getContainer().update();
		}
	}

	// Reveal-on-attack. Lives on the PERK (not only the effect) because perks
	// are a proven dispatch point for onAnySkillExecutedFully (see Monastery
	// Training / Energy of Qi). Fires after the attack fully resolves, so the
	// cloak's +40% ambush bonus has already applied to that strike. Guarded by
	// hasSkill so double-removal with the effect's own handler is harmless.
	function onAnySkillExecutedFully( _skill, _targetTile, _targetEntity, _forFree )
	{
		if (_skill != null && _skill.isAttack())
		{
			local c = this.getContainer();
			if (c != null && c.hasSkill("effects.bp_aug.cloak"))
			{
				c.removeByID("effects.bp_aug.cloak");
			}
		}
	}
});
