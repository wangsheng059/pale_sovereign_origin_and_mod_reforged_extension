this.perk_uc_decrepitude <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = { LastHitWasMelee = false },
	function create()
	{
		this.m.ID = "perk.uc_decrepitude";
		this.uc_perk_stub.create();
	}

	function getTooltip() { return this.skill.getTooltip(); }

	// Попавший по мертвецу в ближнем бою с шансом получает Одряхление — один раз за бой на цель.
	function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		this.m.LastHitWasMelee = _skill != null && _skill.isAttack() && !_skill.isRanged();
	}

	function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
	{
		local melee = this.m.LastHitWasMelee;
		this.m.LastHitWasMelee = false;
		local actor = this.getContainer().getActor();
		if (!melee || !::UndeadCurse.isDeathless(actor) || _attacker == null) return;
		if (!::UndeadCurse.isAffectedByUndead(actor, _attacker)) return;
		if (_attacker.getSkills().hasSkill("effects.uc_decrepitude")) return;   // один раз за бой
		if (::Math.rand(1, 100) > ::UndeadCurse.Const.Perks.DecrepitudeChance) return;
		_attacker.getSkills().add(::new("scripts/skills/effects/uc_decrepitude_effect"));
	}
});
