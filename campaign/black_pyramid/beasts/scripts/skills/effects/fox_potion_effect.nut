this.fox_potion_effect <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "effects.fox_potion";
		this.m.Name = "狐狸药剂";
		this.m.Icon = "skills/status_effect_158.png";
		this.m.IconMini = "";
		this.m.Overlay = "status_effect_158";
		this.m.Type = this.Const.SkillType.StatusEffect;
		this.m.Order = this.Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsStacking = false;
	}

	function getDescription()
	{
		return "这名角色服用了一种药效格外强烈的兴奋剂。";
	}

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
				id = 11,
				type = "text",
				icon = "ui/icons/fatigue.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+10[/color] 疲劳值"
			}
		];
		return ret;
	}

	function onUpdate( _properties )
	{
		_properties.Stamina += 10;
	}

});

