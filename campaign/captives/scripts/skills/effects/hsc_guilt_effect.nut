// 临时状态：内疚 / Guilt
// 由「良心的重量」事件（讲道理失败）给予，-10 决心，持续若干天。
this.hsc_guilt_effect <- this.inherit("scripts/skills/skill", {
	m = {
		DaysLeft = 10,
		BraveryPenalty = 10
	},

	function create()
	{
		this.m.ID = "effects.hsc_guilt";
		this.m.Name = "内疚";
		this.m.Description = "那些锁链的声音在夜里格外清楚。他说的话没人反驳，也没人附和。决心降低。";
		this.m.Icon = "ui/traits/trait_icon_87.png";
		this.m.Type = this.Const.SkillType.StatusEffect;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.IsActive = false;
		this.m.IsHidden = false;
		this.m.IsSerialized = true;
		this.m.IsRemovedAfterBattle = false;
	},

	function getName()
	{
		return ::HumanSlaveCapture.L("内疚", "Guilt");
	},

	function getDescription()
	{
		return ::HumanSlaveCapture.L("那些锁链的声音在夜里格外清楚。他说的话没人反驳，也没人附和。决心降低。", "The sound of those chains carries at night. No one argued with him. No one agreed, either. Resolve is lowered.");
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
				icon = "ui/icons/bravery.png",
				text = ::HumanSlaveCapture.L("[color=" + this.Const.UI.Color.NegativeValue + "]-" + this.m.BraveryPenalty + "[/color] 决心", "[color=" + this.Const.UI.Color.NegativeValue + "]-" + this.m.BraveryPenalty + "[/color] Resolve")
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
		_properties.Bravery -= this.m.BraveryPenalty;
	},

	function onNewDay()
	{
		this.m.DaysLeft = this.m.DaysLeft - 1;

		if (this.m.DaysLeft > 0) return;

		this.removeSelf();
	}
});
