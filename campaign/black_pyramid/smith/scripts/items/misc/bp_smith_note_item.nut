// ============================================================
// Black Pyramid: Smith — Apprentice's Note (Записка Подмастерья)
//
// Given once for every brother who learns the Apprentice perk, into the company
// stash. The tooltip lists every recipe of the anvil and where the pouch is.
// A reference only: gives nothing, can be sold or thrown away. Fits into the pouch.
// ============================================================
this.bp_smith_note_item <- this.inherit("scripts/items/item", {
	m = {},
	function create()
	{
		this.item.create();
		this.m.ID = "misc.bp_smith_note";
		this.m.Name = "学徒笔记";
		this.m.Description = "";
		this.m.Icon = "misc/bp_smith_note.png";
		this.m.SlotType = this.Const.ItemSlot.None;
		this.m.ItemType = this.Const.Items.ItemType.Misc;
		this.m.IsDroppedAsLoot = false;
		this.m.Value = 0;
	}

	function getName()
	{
		return ::BPSmith.T("NoteName");
	}

	function getDescription()
	{
		return ::BPSmith.T("NoteDesc");
	}

	function getTooltip()
	{
		local c = ::BPSmith.Config;
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("NoteAnvil", "" + c.SmithMinLevel) });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.T("NoteSmelt") });
		ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("NoteForge", "" + c.IngotsPerForge) });
		ret.push({ id = 13, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("NoteTemper", "" + c.TemperBloodCount, "" + c.TemperGoldCount) });
		ret.push({ id = 14, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("NoteCast", "" + c.CastWeightNeeded) });
		ret.push({ id = 15, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.T("NoteSchematics") });
		ret.push({ id = 16, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("NotePouch", "" + ::BPSmith.Pouch.ApprenticeSlots, "" + ::BPSmith.Pouch.SmithSlots) });
		ret.push({ id = 17, type = "text", icon = "ui/tooltips/warning.png", text = ::BPSmith.T("NoteInfo") });
		return ret;
	}

	function playInventorySound( _eventType )
	{
		this.Sound.play("sounds/items/scroll.wav", this.Const.Sound.Volume.Inventory);
	}
});
