// 钢铁之躯：复活单位与亡灵宠物获得 20 + W/4 点头/身临时护甲；同时有不死再生时每回合再各恢复 14 点护甲（在死灵仆从效果里处理）
this.perk_bgp_necro_flesh_of_iron <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bgp_necro_flesh_of_iron";
		this.m.Name = ::BGP.PerkNames.NecroFleshOfIron;
		this.m.Description = ::BGP.PerkDescriptions.NecroFleshOfIron;
		this.m.Icon = "ui/perks/perk_bgp_necro_flesh_of_iron.png";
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
			local arm = 20 + ::Math.floor(w / 4.0);
			ret.push({ id = 10, type = "text", icon = "ui/icons/armor_body.png", text = "当前为复活亡灵与亡灵宠物提供头甲 / 身甲临时护甲各 " + ::MSU.Text.colorPositive("+" + arm) + " 点（当前决心 " + brav + "）" });
		}
		return ret;
	}
});
