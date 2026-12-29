this.moonkissed_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.moonkissed";
		this.m.Name = "月之宠儿";
		this.m.Description = "这名角色在夜间作战时会展现出更卓越的战斗技巧。";
		this.m.Icon = "ui/traits/trait_icon_moonkissed.png";
		this.m.Type = this.m.Type;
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
				icon = "ui/icons/bravery.png",
				text = "在夜间时有额外 [color=" + this.Const.UI.Color.PositiveValue + "]+5[/color] 决心"
			},
			{
				id = 11,
				type = "text",
				icon = "ui/icons/melee_skill.png",
				text = "在夜间时有额外 [color=" + this.Const.UI.Color.PositiveValue + "]+5[/color] 近战技能"
			},
			{
				id = 12,
				type = "text",
				icon = "ui/icons/regular_damage.png",
				text = "在夜间时有额外 [color=" + this.Const.UI.Color.PositiveValue + "]+10%[/color] 近战伤害"
			}
		];
	}



	function onUpdate( _properties )
	{
		if (!this.World.getTime().IsDaytime)
		{
			_properties.MeleeSkill += 5;
			_properties.MeleeDamageMult *= 1.1;
			_properties.Bravery +=5;
		}
	}

});
