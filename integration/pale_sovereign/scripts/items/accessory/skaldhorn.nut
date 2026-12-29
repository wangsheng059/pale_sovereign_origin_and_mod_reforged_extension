this.skaldhorn <- this.inherit("scripts/items/accessory/accessory", {
	m = {},

	function create()
	{
		this.accessory.create();
		this.m.ID = "accessory.skaldhorn";
		this.m.Name = "战争号角";
		this.m.Description = "一支使用巨魔骨制成的战争号角，由你的副官在战场上佩戴。";
		this.m.SlotType = this.Const.ItemSlot.Accessory;
		this.m.IsDroppedAsLoot = true;
		this.m.ShowOnCharacter = true;
		this.m.IconLarge = "";
		this.m.Icon = "accessory/skald_horn.png";
		this.m.Sprite = "skald_horn_01";
		this.m.Value = 1000;
		this.m.IsPrecious = true;
	}

	function getTooltip()
	{
		local result = this.accessory.getTooltip();
		result.push({
			id = 10,
			type = "text",
			icon = "ui/icons/special.png",
			text = "在4格或更近的范围内的盟友会获得佩戴者 [color=" + this.Const.UI.Color.PositiveValue + "]10%[/color] 的决心加成，最高可达到佩戴者的决心。"
		});
		return result;
	}

	function getBuyPrice()
	{
		return 1000000;
	}

	function onMovementFinished()
	{
		local actor = this.getContainer().getActor();
		local allies = this.Tactical.Entities.getInstancesOfFaction(actor.getFaction());

		foreach( ally in allies )
		{
			if (ally.getID() != actor.getID())
			{
				ally.getSkills().update();
			}
		}
	}


	function onCombatStarted()
	{
		//todo add skald effect on all alliess
		local actor = this.getContainer().getActor();
		local allies = this.Tactical.Entities.getInstancesOfFaction(actor.getFaction());

		foreach( ally in allies )
		{
			if (!ally.getSkills().hasSkill("effects.skald_horn"))
			{
				ally.getSkills().add(this.new("scripts/skills/effects/skald_horn_effect"));
			}

		}

	}

	function onCombatFinished()
	{

		if(this.getContainer() == null || this.getContainer().getActor() == null)
		{
			return;
		}
		local actor = this.getContainer().getActor();
		local allies = this.Tactical.Entities.getInstancesOfFaction(actor.getFaction());

		foreach( ally in allies )
		{
			ally.getSkills().removeByID("effects.skald_horn");
		}
	}

});
