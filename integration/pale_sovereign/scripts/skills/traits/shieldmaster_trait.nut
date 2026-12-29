this.shieldmaster_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		logInfo("creating shieldmaster trait");
		this.character_trait.create();
		this.m.ID = "trait.shieldmaster";
		this.m.Name = "盾牌宗师";
		this.m.Icon = "ui/traits/trait_icon_shieldmaster.png";
		this.m.Description = "这个角色是一位擅长使用盾牌进行进攻和防御的战斗大师。";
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
				id = 11,
				type = "text",
				icon = "ui/icons/regular_damage.png",
				text = "装备盾牌时，获得额外 [color=" + this.Const.UI.Color.PositiveValue + "]+10%[/color] 近战伤害"
			},
		];
	}

	function onUpdate( _properties )
	{
		local actor = this.getContainer().getActor();
		local items = actor.getItems();
		local offhand = items.getItemAtSlot(this.Const.ItemSlot.Offhand);
		if ( offhand != null && offhand.isItemType(this.Const.Items.ItemType.Shield))
		{
			_properties.MeleeDamageMult *= 1.1;
		}

	}

});
