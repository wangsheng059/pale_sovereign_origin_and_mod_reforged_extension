// Black Pyramid: Smith — Metal Ingot (smelted from a regular weapon)
this.bp_smith_ingot_item <- this.inherit("scripts/items/item", {
	m = {},
	function create()
	{
		this.item.create();
		this.m.ID = "misc.bp_smith_ingot";
		this.m.Name = "金属锭";
		this.m.Description = "";
		this.m.Icon = "misc/bp_smith_ingot.png";
		this.m.SlotType = this.Const.ItemSlot.None;
		this.m.ItemType = this.Const.Items.ItemType.Misc;
		this.m.IsDroppedAsLoot = true;
		this.m.Value = ::BPSmith.Config.IngotValue;
	}

	function getName()
	{
		return ::BPSmith.T("IngotName");
	}

	function getDescription()
	{
		return ::BPSmith.T("IngotDesc");
	}

	function getTooltip()
	{
		return [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() },
			{ id = 66, type = "text", text = this.getValueString() }
		];
	}

	function playInventorySound( _eventType )
	{
		this.Sound.play("sounds/combat/armor_leather_impact_03.wav", this.Const.Sound.Volume.Inventory);
	}
});
