this.destined_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.destined";
		this.m.Name = "天命";
		this.m.Icon = "ui/traits/trait_icon_destined.png";
		this.m.Description = "这名角色知晓自己的死亡时机与方式 ── 既不是此时，也不是此地。";
		this.m.Type = this.m.Type;
		this.m.Titles = [];
		this.m.Excluded = [];

		foreach (t in this.Const.CharacterTraits)
		{
			this.m.Excluded.push(t[0]);
		}
		this.m.Excluded.push("trait.champion");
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
				icon = "ui/icons/morale.png",
				text = "若士气状态允许，将以自信士气进入战斗"
			},
			{
				id = 11,
				type = "text",
				icon = "ui/icons/bravery.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+5[/color] 决心"
			},
			{
				id = 12,
				type = "text",
				icon = "ui/icons/special.png",
				text = "每次士气检定失败后可重掷，获得第二次机会"
			}
		];
	}

	function onUpdate( _properties )
	{
		_properties.RerollMoraleChance = 100;
		_properties.Bravery += 5;
	}

	function onCombatStarted()
	{
		local actor = this.getContainer().getActor();

		if (actor.getMoodState() >= this.Const.MoodState.Neutral && actor.getMoraleState() < this.Const.MoraleState.Confident)
		{
			actor.setMoraleState(this.Const.MoraleState.Confident);
		}
	}

});
