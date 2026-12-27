this.perk_uc_horrifying_presence <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_horrifying_presence";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }

	// Раздаёт менеджер аур всем на поле (он и считает эффект).
	function onCombatStarted() { ::UndeadCurse.ensureAuraManagers(); }
	function onTurnStart() { ::UndeadCurse.ensureAuraManagers(); }

	// Враги: +10 к угрозе (Threat), как у перка «Угрожающий» Reforged — движок сам снижает решимость соседей
	// при проверках морали, без задержек. Только без шлема или в шлеме с обзором не хуже −1.
	function onUpdate( _properties )
	{
		local actor = this.getContainer().getActor();
		if (!::UndeadCurse.isDeathless(actor)) return;
		if (::UndeadCurse.getHelmetVision(actor) < ::UndeadCurse.Const.Perks.DreadMinVision) return;
		_properties.Threat += ::UndeadCurse.Const.Perks.DreadResolve;
	}
});
