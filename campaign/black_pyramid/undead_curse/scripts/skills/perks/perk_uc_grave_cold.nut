this.perk_uc_grave_cold <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_grave_cold";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }

	// Раздаёт менеджер аур всем на поле (он и считает эффект).
	function onCombatStarted() { ::UndeadCurse.ensureAuraManagers(); }
	function onTurnStart() { ::UndeadCurse.ensureAuraManagers(); }
});
