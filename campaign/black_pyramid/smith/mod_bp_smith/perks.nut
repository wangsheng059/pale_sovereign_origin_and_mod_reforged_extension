// ============================================================
// Black Pyramid: Smith — perk definitions and the perk group.
// Runs in ::Reforged.QueueBucket.AfterHooks (after DPF's VeryLate),
// exactly like Black Pyramid's elemental perks.
// ============================================================

local function smithPrereqs( _player, _tooltip )
{
	if (_player.getSkills().hasSkill(::BPSmith.PerkApprentice)) return true;
	_tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png", text = ::BPSmith.T("SmithRequiresApprentice") });
	return false;
}

// Apprentice: only as the very first perk (same rule as Hackflows' Potential).
local function apprenticePrereqs( _player, _tooltip )
{
	local spent = 0;
	try { spent = _player.getPerkPointsSpent(); } catch (e) {}
	if (spent == 0) return true;
	_tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png", text = ::BPSmith.T("ApprenticeTooLate") });
	return false;
}

::DynamicPerks.Perks.addPerks([
	{
		ID = ::BPSmith.PerkApprentice,
		Script = "scripts/skills/perks/perk_bp_smith_apprentice",
		Name = ::BPSmith.T("ApprenticeName"),
		Tooltip = ::BPSmith.T("ApprenticeDesc"),
		Icon = "ui/perks/bp_smith_apprentice.png",
		IconDisabled = "ui/perks/bp_smith_apprentice_sw.png",
		verifyPrerequisites = apprenticePrereqs
	},
	{
		ID = ::BPSmith.PerkSmith,
		Script = "scripts/skills/perks/perk_bp_smith",
		Name = ::BPSmith.T("SmithName"),
		Tooltip = ::BPSmith.Tf("SmithDesc", "" + ::BPSmith.Config.SmithMinLevel),
		Icon = "ui/perks/bp_smith.png",
		IconDisabled = "ui/perks/bp_smith_sw.png",
		verifyPrerequisites = smithPrereqs
	}
]);

// DPF fills PerkGroupIDs in VeryLate; our perks come later.
foreach (perkID in [::BPSmith.PerkApprentice, ::BPSmith.PerkSmith])
{
	local def = ::Const.Perks.findById(perkID);
	if (def != null && !("PerkGroupIDs" in def)) def.PerkGroupIDs <- [];
}

::DynamicPerks.PerkGroups.add(::new("mod_bp_smith/perk_groups/pg_bp_smith"));
::logInfo("BP Smith: perks and perk group registered.");
