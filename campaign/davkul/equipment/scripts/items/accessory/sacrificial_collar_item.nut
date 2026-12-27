this.sacrificial_collar_item <- this.inherit("scripts/items/accessory/accessory", {
	m = {},
	function create()
	{
		this.accessory.create();
		this.m.ID = "accessory.sacrificial_collar";
		this.m.Name = "献祭项圈";
		this.m.Description = "邪教徒的祭品曾经佩戴的项圈。据说能保护佩戴者免受达库尔魔法的伤害。";
		this.m.SlotType = this.Const.ItemSlot.Accessory;
		this.m.ItemType = this.m.ItemType | this.Const.Items.ItemType.Cultist
		this.m.IsDroppedAsLoot = true;
		this.m.ShowOnCharacter = true;
		this.m.IconLarge = "";
		this.m.Icon = "accessory/icon_cult_trophy.png";
		this.m.Sprite = "cult_trophy";
		this.m.Value = 0;
	}

	function getTooltip()
	{
		local result = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			}
		];
		result.push({
			id = 66,
			type = "text",
			text = this.getValueString()
		});
		result.push({
			id = 10,
			type = "text",
			icon = "ui/icons/bravery.png",
			text = "[color=" + this.Const.UI.Color.PositiveValue + "]+6[/color]决心"
		});
		local cultists = ::LocalDavkul.faction();
		if (cultists == null || !cultists.m.Flags.get("CultistLegendaryLocationBeat"))
		{
			result.push({
			id = 10,
			type = "text",
			icon = "ui/icons/bravery.png",
			text = "或许能抵御邪教大祭司的魔法"
			});
		}

		if (this.getIconLarge() != null)
		{
			result.push({
				id = 3,
				type = "image",
				image = this.getIconLarge(),
				isLarge = true
			});
		}
		else
		{
			result.push({
				id = 3,
				type = "image",
				image = this.getIcon()
			});
		}

		return result;
	}
	function onUpdateProperties( _properties )
	{
		this.accessory.onUpdateProperties(_properties);
		_properties.Bravery += 6;
	}


});
