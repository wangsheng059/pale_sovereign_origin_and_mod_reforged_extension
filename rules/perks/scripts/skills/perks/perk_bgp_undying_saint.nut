// 不灭圣徒：决心转伤害减免；免死在 hooks.nut 的 MV_onBeforeDeathConfirmed 里调用 tryCheatDeath
this.perk_bgp_undying_saint <- ::inherit("scripts/skills/skill", {
	m = {
		BraveryToReduction = 0.0015,   // 每点决心减免 0.15%
		MaxReduction = 0.8,
		IsSpent = false
	},
	function create()
	{
		this.m.ID = "perk.bgp_undying_saint";
		this.m.Name = ::BGP.PerkNames.UndyingSaint;
		this.m.Description = ::BGP.PerkDescriptions.UndyingSaint;
		this.m.Icon = "ui/perks/perk_bgp_undying_saint.png";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
	}

	function isHidden()
	{
		return false;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (actor != null && !::MSU.isNull(actor) && !::MSU.isEqual(actor, ::MSU.getDummyPlayer()))
		{
			local brav = 0;
			try { brav = actor.getCurrentProperties().getBravery(); } catch (eB) { brav = 0; }
			local pct = ::Math.round(this.getReduction() * 1000.0) / 10.0;
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "受到的所有伤害降低 " + ::MSU.Text.colorPositive(pct + "%") + "（当前决心 " + brav + "）" });
			ret.push({ id = 11, type = "text", icon = this.m.IsSpent ? "ui/tooltips/warning.png" : "ui/icons/health.png", text = this.m.IsSpent ? ::MSU.Text.colorNegative("本场绝境免死已触发") : ::MSU.Text.colorPositive("绝境免死就绪") + "：致命伤保留 1 点生命并进入誓言狂怒" });
		}
		return ret;
	}

	function getReduction()
	{
		local bravery = 0;
		try { bravery = this.getContainer().getActor().getCurrentProperties().getBravery(); } catch (e) { bravery = 0; }
		return ::Math.minf(this.m.MaxReduction, ::Math.maxf(0.0, bravery * this.m.BraveryToReduction));
	}

	function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		_properties.DamageReceivedTotalMult *= 1.0 - this.getReduction();
	}

	function tryCheatDeath()
	{
		if (this.m.IsSpent)
			return false;
		local actor = this.getContainer().getActor();
		this.m.IsSpent = true;
		actor.setHitpoints(1);
		actor.getSkills().add(::new("scripts/skills/effects/bgp_undying_frenzy_effect"));
		::BGP.log(actor, "誓言未竟，拒绝倒下！");
		return true;
	}

	function onCombatStarted()
	{
		this.m.IsSpent = false;
	}

	function onCombatFinished()
	{
		this.skill.onCombatFinished();
		this.m.IsSpent = false;
	}
});
