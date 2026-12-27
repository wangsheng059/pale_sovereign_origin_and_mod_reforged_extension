// ============================================================
// Save compatibility for perks that were removed from the mod
// (Blood Rage, Open Vein, Rupture — early prototype perks).
//
// The game saves a brother's skills by their script; if the script no longer
// exists, an old save cannot be loaded at all. So the scripts stay, as empty
// hidden perks that remove themselves after loading and give the perk point
// back to the brother.
// ============================================================
this.uc_removed_perk <- this.inherit("scripts/skills/skill", {
	m = {
		UC_Refunded = false
	},
	function create()
	{
		this.m.Name = "";
		this.m.Description = "";
		this.m.Icon = "";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = true;
	}

	function isHidden()
	{
		return true;
	}

	function onUpdate( _properties )
	{
		if (this.m.UC_Refunded) return;
		this.m.UC_Refunded = true;
		try {
			local actor = this.getContainer().getActor();
			if (::MSU.isKindOf(actor, "player"))
			{
				actor.m.PerkPoints += 1;
				if (actor.m.PerkPointsSpent > 0) actor.m.PerkPointsSpent -= 1;
				::logInfo("Undead Curse: removed obsolete perk " + this.m.ID + " from " + actor.getName() + ", perk point refunded.");
			}
		} catch (e) {}
		this.removeSelf();
	}
});
