// Black Pyramid: Smith — Apprentice (tier 1). +5% XP, cannot be refunded.
this.perk_bp_smith_apprentice <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bp_smith_apprentice";
		this.m.Name = "学徒";
		this.m.Description = "";
		this.m.Icon = "ui/perks/bp_smith_apprentice.png";
		this.m.IconDisabled = "ui/perks/bp_smith_apprentice_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
		try { this.m.IsRefundable = false; } catch (e) {}
	}

	function getName()
	{
		return ::BPSmith.T("ApprenticeName");
	}

	function getDescription()
	{
		return ::BPSmith.T("ApprenticeDesc");
	}

	function onUpdate( _properties )
	{
		_properties.XPGainMult *= ::BPSmith.Config.ApprenticeXPMult;
	}
});
