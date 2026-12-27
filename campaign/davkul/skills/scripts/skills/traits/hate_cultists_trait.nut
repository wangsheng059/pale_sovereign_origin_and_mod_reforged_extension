this.hate_cultists_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.hate_cultists";
		this.m.Name = "仇恨邪教徒";
		this.m.Icon = "ui/traits/hate_cultists.png";
		this.m.Description = "此人过去的某段经历点燃了对达库尔邪教徒的熊熊仇恨。";
		this.m.Excluded = [
			"trait.weasel",
			"trait.craven",
			"trait.dastard",
			"trait.fainthearted",
			"trait.fear_cultists",
			"background.cultist",
			"background.converted_cultist"
		];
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
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+10[/color]决心（与邪教徒敌人作战时）"
			}
		];
	}

	function onUpdate( _properties )
	{
		if (!this.getContainer().getActor().isPlacedOnMap())
		{
			return;
		}

		if (this.Tactical.Entities.getInstancesNum(this.World.FactionManager.getFactionOfType(this.Const.FactionType.Cultists).getID()) != 0)
		{
			_properties.Bravery += 10;
		}
	}

});

