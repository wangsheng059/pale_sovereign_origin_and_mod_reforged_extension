this.perk_bp_aug_quick <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bp_aug.quick";
		this.m.Name = "迅捷";
		this.m.Description = "天生敏捷。主动值上限提高 [color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color]（在疲劳惩罚生效前计算）。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_560.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_560_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	function onUpdate( _properties )
	{
		_properties.InitiativeMult *= 1.1;
	}
});
