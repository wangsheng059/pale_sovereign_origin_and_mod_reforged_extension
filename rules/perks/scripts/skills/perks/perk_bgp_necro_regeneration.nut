// 不死再生：复活的单位每回合开始时回复 10 生命（在死灵仆从效果里处理）
this.perk_bgp_necro_regeneration <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bgp_necro_regeneration";
		this.m.Name = ::BGP.PerkNames.NecroRegeneration;
		this.m.Description = ::BGP.PerkDescriptions.NecroRegeneration;
		this.m.Icon = "ui/perks/perk_bgp_necro_regeneration.png";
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
			local w = ::Math.max(0, brav - 20);
			local heal = 5 + ::Math.floor(w / 5.0);
			ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "当前使复活亡灵与亡灵宠物每回合回复 " + ::MSU.Text.colorPositive("+" + heal) + " 点生命（当前决心 " + brav + "）" });
			if (this.getContainer().hasSkill("perk.bgp_necro_flesh_of_iron"))
				ret.push({ id = 11, type = "text", icon = "ui/icons/armor_body.png", text = "联动【钢铁之躯】：每回合额外回复头甲 / 身甲各 " + ::MSU.Text.colorPositive("+14") + " 点" });
		}
		return ret;
	}
});
