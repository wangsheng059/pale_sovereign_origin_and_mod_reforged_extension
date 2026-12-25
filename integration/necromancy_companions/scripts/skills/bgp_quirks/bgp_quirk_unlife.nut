// 1.5.2 亡灵特质（荒坟守卫/尸妖王保留可抽取；普通死灵宠物自 1.6.6 起移出升级池，旧档已有宠物按 15% 触发且不与「不灭勇士」复活叠加）
// 免死在 hooks.nut 的 MV_onBeforeDeathConfirmed 里调用 tryCheatDeath（同不灭圣徒）
this.bgp_quirk_unlife <- ::inherit("scripts/skills/skill", {
	m = {
		Pct = 0.3,
		LegacyOrdinaryPct = 0.15,
		IsSpent = false
	},
	function create()
	{
		this.m.ID = "quirk.bgp_unlife";
		this.m.Name = "死而复生";
		this.m.Description = "已经死过一次的东西，很难再死第二次。";
		this.m.Icon = "ui/perks/bgp_quirk_unlife.png";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.VeryLast;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	function getRevivePct()
	{
		try
		{
			local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
			if (actor != null && ("Item" in actor.m) && actor.m.Item != null && !::BGP.NecroPet.isExcludedRestraintPet(actor.m.Item))
				return this.m.LegacyOrdinaryPct;
		}
		catch (e) {}
		return this.m.Pct;
	}

	function getTooltip()
	{
		local pctText = ::Math.round(this.getRevivePct() * 100) + "%";
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() },
			{ id = 10, type = "text", icon = "ui/icons/health.png", text = "每场战斗一次：受到致命伤害时不死，生命回到上限的 " + ::MSU.Text.colorPositive(pctText) + "，并清除所有持续伤害效果（如流血、中毒；与「不灭勇士」下回合复活不叠加）" }
		];
		if (this.m.IsSpent)
			ret.push({ id = 11, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("本场已经用过") });
		return ret;
	}

	function tryCheatDeath()
	{
		if (this.m.IsSpent)
			return false;
		local actor = this.getContainer().getActor();
		// Never double-stack with Undying Champion's automatic next-turn revival.
		try
		{
			if (("Champion" in ::BGP) && ::BGP.Champion != null && ::BGP.Champion.shouldKeepPet(actor))
				return false;
		}
		catch (e) {}
		this.m.IsSpent = true;
		actor.setHitpoints(::Math.max(1, ::Math.floor(actor.getHitpointsMax() * this.getRevivePct())));
		try { actor.getSkills().removeByType(::Const.SkillType.DamageOverTime); } catch (e) {}
		::BGP.log(actor, "从死亡中又爬了起来（死而复生）");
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
