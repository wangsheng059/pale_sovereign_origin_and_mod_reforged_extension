::UndeadCurse.MH.hook("scripts/skills/skill", function(q) {
	// Нежить не может убить себя собственным навыком: навык недоступен,
	// если доведёт выносливость до максимума.
	q.isAffordable = @(__original) function()
	{
		if (!__original()) return false;
		if (this.getContainer() == null) return true;
		local actor = this.getContainer().getActor();
		if (!::UndeadCurse.isDeathless(actor)) return true;

		local cost = this.getFatigueCost();
		return cost <= 0 || actor.getFatigue() + cost < actor.getFatigueMax();
	}
});

// Передышка заблокирована для нежити (модель — rf_worn_down_effect в Hardened).
// Хукаем сам навык: он может переопределять isUsable без вызова базового.
::UndeadCurse.MH.hook("scripts/skills/actives/recover_skill", function(q) {
	q.isUsable = @(__original) function()
	{
		if (this.getContainer() != null && ::UndeadCurse.isDeathless(this.getContainer().getActor())) return false;
		return __original();
	}
});

// Зеркало ХП после каждого полного пересчёта свойств: пул мог измениться (буст при превращении,
// Тлен, вес брони), а ХП должны остаться «пул − выносливость». Превью-пересчёты пропускаем.
::UndeadCurse.MH.hook("scripts/skills/skill_container", function(q) {
	q.update = @(__original) function( ... )
	{
		vargv.insert(0, this);
		local ret = __original.acall(vargv);
		local actor = this.getActor();
		if (actor != null && ::UndeadCurse.isDeathless(actor) && !actor.isPreviewing()
			&& actor.getHitpoints() != ::Math.max(1, actor.getHitpointsMax() - actor.getFatigue()))
		{
			::UndeadCurse.syncHitpoints(actor);
		}
		return ret;
	}
});
