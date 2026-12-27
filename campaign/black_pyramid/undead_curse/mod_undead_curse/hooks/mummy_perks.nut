// Бинты Мумии и защитные перки Reforged/Hardened.
// «В пеленах не увернёшься»: Ловкач не действует на удары по забинтованным частям тела.
// Боевая закалка считает текущую прочность бинтов бронёй.
::UndeadCurse.getMummyForm <- function( _actor )
{
	// По флагу формы, а не по наличию метода: проверка «метод in объект» на скриптовых классах ненадёжна.
	local flags = _actor.getFlags();
	if (!flags.has(::UndeadCurse.Const.FlagForm) || flags.get(::UndeadCurse.Const.FlagForm) != "uc_form_mummy_effect") return null;
	return _actor.getSkills().getSkillByID("effects.uc_form");
}

::UndeadCurse.MH.hook("scripts/skills/perks/perk_nimble", function(q) {
	q.onBeforeDamageReceived = @(__original) function( _attacker, _skill, _hitInfo, _properties )
	{
		local mummy = ::UndeadCurse.getMummyForm(this.getContainer().getActor());
		if (mummy != null && mummy.isPartCovered(_hitInfo.BodyPart)) return;
		return __original(_attacker, _skill, _hitInfo, _properties);
	}
});

// getArmorDamageReceivedMult есть только у Боевой закалки в Hardened. Hardened — необязательная зависимость,
// поэтому без него этот хук не ставим (иначе Modern Hooks падает: «there is no function to set»).
if (::Hooks.hasMod("mod_hardened"))
{
	::UndeadCurse.MH.hook("scripts/skills/perks/perk_battle_forged", function(q) {
		q.getArmorDamageReceivedMult = @(__original) function()
		{
			local mult = __original();
			local mummy = ::UndeadCurse.getMummyForm(this.getContainer().getActor());
			if (mummy == null) return mult;
			local pct = 0;
			try { pct = this.m.ArmorConditionToMitigationPct; } catch (err) { return mult; }
			local extra = ::Math.floor(mummy.getWrapsArmor() * pct) / 100.0;
			return ::Math.maxf(mult - extra, 0.0);
		}
	});
}
