
this.nem_king_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},

	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.nem_king";
		this.m.Name = "北方之王";
		this.m.Icon = "ui/traits/trait_icon_champion.png";
		this.m.Description = "此人在石之英雄前一对一击败了自封的北方之王，如今北方各部都认他为王。";
		this.m.Type = this.Const.SkillType.Trait;
		this.m.Titles = [];
		this.m.Excluded = [];
	}

	function getTooltip()
	{
		return [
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
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+10%[/color] 近战技能"
			},
			{
				id = 11,
				type = "text",
				icon = "ui/icons/ranged_skill.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+10%[/color] 远程技能"
			},
			{
				id = 12,
				type = "text",
				icon = "ui/icons/bravery.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+10%[/color] 决心"
			}
		];
	}

	function onUpdate( _properties )
	{
		_properties.MeleeSkillMult *= 1.1;
		_properties.RangedSkillMult *= 1.1;
		_properties.BraveryMult *= 1.1;
	}
});
