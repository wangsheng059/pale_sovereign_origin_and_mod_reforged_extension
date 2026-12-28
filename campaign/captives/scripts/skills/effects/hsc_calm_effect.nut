// 临时状态：心安 / At Peace
// 由「良心的重量」事件给予，+10 决心，持续若干天。
this.hsc_calm_effect <- this.inherit("scripts/skills/skill", {
	m = {
		DaysLeft = 10,
		BraveryBonus = 10
	},

	function create()
	{
		this.m.ID = "effects.hsc_calm";
		this.m.Name = "心安";
		this.m.Description = "有人替他们把这笔账算清了，心里终于踏实下来。决心提高。";
		this.m.Icon = "ui/traits/trait_icon_39.png";
		this.m.Type = this.Const.SkillType.StatusEffect;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.IsActive = false;
		this.m.IsHidden = false;
		this.m.IsSerialized = true;
		this.m.IsRemovedAfterBattle = false;
	},

	function getName()
	{
		return ::HumanSlaveCapture.L("心安", "At Peace");
	},

	function getDescription()
	{
		return ::HumanSlaveCapture.L("有人替他们把这笔账算清了，心里终于踏实下来。决心提高。", "Someone settled the account for them, and for once the weight lifts. Resolve is increased.");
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
				text = ::HumanSlaveCapture.L("[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.BraveryBonus + "[/color] 决心", "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.BraveryBonus + "[/color] Resolve")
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
		_properties.Bravery += this.m.BraveryBonus;
	},

	function onNewDay()
	{
		this.m.DaysLeft = this.m.DaysLeft - 1;

		if (this.m.DaysLeft > 0) return;

		if (::HumanSlaveCapture != null)
		{
			try
			{
				local actor = this.getContainer().getActor();
				::HumanSlaveCapture.log("心安 expired: " + (actor == null ? "?" : actor.getName()));
			}
			catch (e)
			{
			}
		}

		this.removeSelf();
	}
});
