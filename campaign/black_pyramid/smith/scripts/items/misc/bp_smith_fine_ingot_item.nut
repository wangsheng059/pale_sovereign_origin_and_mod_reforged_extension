// Black Pyramid: Smith — Superior Metal Ingot (smelted from a famed weapon)
this.bp_smith_fine_ingot_item <- this.inherit("scripts/items/item", {
	m = {},
	function create()
	{
		this.item.create();
		this.m.ID = "misc.bp_smith_fine_ingot";
		this.m.Name = "高级金属锭";
		this.m.Description = "";
		this.m.Icon = "misc/bp_smith_fine_ingot.png";
		this.m.SlotType = this.Const.ItemSlot.None;
		this.m.ItemType = this.Const.Items.ItemType.Misc;
		this.m.IsDroppedAsLoot = true;
		this.m.Value = ::BPSmith.Config.FineIngotValue;
	}

	function getName()
	{
		return ::BPSmith.T("FineIngotName");
	}

	function getDescription()
	{
		return ::BPSmith.T("FineIngotDesc");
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
