// 临时状态：精疲力竭 / Exhausted
// 由「八重之道的召唤 / 强行压制」与「撕裂的枷锁 / 宗教净化」给予。
// 图标沿用原版疲劳图标。
this.hsc_fatigued_effect <- this.inherit("scripts/skills/skill", {
	m = {
		DaysLeft = 3,
		SkillPenalty = 10
	},

	function create()
	{
		this.m.ID = "effects.hsc_fatigued";
		this.m.Name = "精疲力竭";
		this.m.Description = "几天没合过眼。手在抖，眼睛也在抖，连握稳武器都要花力气。";
		this.m.Icon = "ui/icons/fatigue.png";
		this.m.Type = this.Const.SkillType.StatusEffect;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.IsActive = false;
		this.m.IsHidden = false;
		this.m.IsSerialized = true;
		this.m.IsRemovedAfterBattle = false;
	},

	function getName()
	{
		return ::HumanSlaveCapture.L("精疲力竭", "Exhausted");
	},

	function getDescription()
	{
		return ::HumanSlaveCapture.L("几天没合过眼。手在抖，眼睛也在抖，连握稳武器都要花力气。", "Days without sleep. His hands shake, his eyes shake, and holding a weapon steady takes real effort.");
	},

	function setDays( _days )
	{
		local days = _days;

		if (days == null || days < 1) days = 1;

		this.m.DaysLeft = days;
	},

	function getTooltip()
	{
		local ret = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 10,
				type = "text",
				icon = "ui/icons/melee_skill.png",
				text = ::HumanSlaveCapture.L("[color=" + this.Const.UI.Color.NegativeValue + "]-" + this.m.SkillPenalty + "[/color] 近战技能、远程技能、近战防御与远程防御", "[color=" + this.Const.UI.Color.NegativeValue + "]-" + this.m.SkillPenalty + "[/color] Melee Skill, Ranged Skill, Melee Defense and Ranged Defense")
			}
		];

		if (this.m.DaysLeft > 0)
		{
			ret.push({
				id = 11,
				type = "text",
				icon = "ui/icons/days_wounded.png",
				text = ::HumanSlaveCapture.L("还剩 " + this.m.DaysLeft + " 天", this.m.DaysLeft + " days left")
			});
		}

		return ret;
	},

	function onUpdate( _properties )
	{
		_properties.MeleeSkill -= this.m.SkillPenalty;
		_properties.RangedSkill -= this.m.SkillPenalty;
		_properties.MeleeDefense -= this.m.SkillPenalty;
		_properties.RangedDefense -= this.m.SkillPenalty;
	},

	function onNewDay()
	{
		this.m.DaysLeft = this.m.DaysLeft - 1;

		if (this.m.DaysLeft > 0) return;

		this.removeSelf();
	}
});
