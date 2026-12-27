// Жатва душ. Убийства копят заряды душ (до 3) — они НЕ тратятся. Когда накоплено 3, у всех форм включаются
// усиления: скелет держит на 2 приспешников больше, облака миазм мумии держатся на ход дольше,
// Укус Некросаванта на 10 тяжелее. Меньше 3 — усилений нет. После боя заряды сгорают.
this.perk_uc_soul_harvest <- this.inherit("scripts/skills/perks/uc_perk_stub", {
	m = { Charges = 0 },
	function create()
	{
		this.m.ID = "perk.uc_soul_harvest";
		this.uc_perk_stub.create();
	}

	function getCharges() { return this.m.Charges; }
	function isFull() { return this.m.Charges >= ::UndeadCurse.Const.Perks.SoulHarvestMax; }

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/perks/perk_602.png",
			text = ::UndeadCurse.L("Soul charges: ", "Заряды душ: ", "灵魂充能：") + this.m.Charges + ::UndeadCurse.L(" of ", " из ", " / ") + ::UndeadCurse.Const.Perks.SoulHarvestMax
				+ (this.isFull() ? " — [color=" + ::Const.UI.Color.PositiveValue + ::UndeadCurse.L("]bonuses are active[/color]", "]усиления работают[/color]", "]强化效果已激活[/color]") : "") });
		return ret;
	}

	function onTargetKilled( _targetEntity, _skill )
	{
		local actor = this.getContainer().getActor();
		if (!::UndeadCurse.isDeathless(actor)) return;
		local wasFull = this.isFull();
		this.m.Charges = ::Math.min(::UndeadCurse.Const.Perks.SoulHarvestMax, this.m.Charges + 1);
		if (!wasFull && this.isFull() && !actor.isHiddenToPlayer())
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" has gathered three souls — Soul Harvest is at full strength", " собрал три души — Жатва душ в полной силе", "已收集三枚灵魂——“灵魂收割”已达到最大强度"));
	}

	function onCombatStarted() { this.m.Charges = 0; }
	function onCombatFinished() { this.m.Charges = 0; }
});
