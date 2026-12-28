// 事件战斗探针：战斗真正开始时通知主脚本给敌方冠军补强化
this.hsc_event_combat_effect <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID = "effects.hsc_event_combat";
		this.m.Name = "事件战斗";
		this.m.Description = "内部使用。";
		this.m.Icon = "ui/icons/special.png";
		this.m.Type = this.Const.SkillType.Special;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.IsActive = false;
		this.m.IsHidden = true;
		this.m.IsSerialized = false;
		this.m.IsRemovedAfterBattle = true;
	},

	function onCombatStarted()
	{
		if (::HumanSlaveCapture != null) ::HumanSlaveCapture.onEventCombatStarted();
	}
});
