// ============================================================
// Black Pyramid: Smith — Weapon Schematic
//
// Remembers one weapon type (script path of the regular weapon) and the
// enemy it was taken from. Its own class, so the extra fields are written
// after the base item data in its own onSerialize/onDeserialize.
// ============================================================
this.bp_smith_schematic_item <- this.inherit("scripts/items/item", {
	m = {
		WeaponScript = "",
		Source = ""
	},
	function create()
	{
		this.item.create();
		this.m.ID = "misc.bp_smith_schematic";
		this.m.Name = "设计图";
		this.m.Description = "";
		this.m.Icon = "misc/bp_smith_schematic.png";
		this.m.SlotType = this.Const.ItemSlot.None;
		this.m.ItemType = this.Const.Items.ItemType.Misc;
		this.m.IsDroppedAsLoot = true;
		this.m.Value = 300;
	}

	function setWeapon( _script )
	{
		this.m.WeaponScript = _script == null ? "" : _script;
	}

	function getWeaponScript()
	{
		return this.m.WeaponScript.len() > 0 ? this.m.WeaponScript : null;
	}

	function setSource( _name )
	{
		this.m.Source = _name == null ? "" : _name;
	}

	function getSource()
	{
		return this.m.Source;
	}

	function getName()
	{
		return ::BPSmith.Tf("SchematicName", ::BPSmith.getBaseName(this.getWeaponScript()));
	}

	function getDescription()
	{
		return ::BPSmith.T("SchematicDesc");
	}

	function getTooltip()
	{
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];
		if (this.m.Source.len() > 0)
			ret.push({ id = 3, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("SchematicSource", this.m.Source) });
		ret.push({ id = 66, type = "text", text = this.getValueString() });
		return ret;
	}

	function playInventorySound( _eventType )
	{
		this.Sound.play("sounds/items/scroll.wav", this.Const.Sound.Volume.Inventory);   // same as the BP appraisal scroll
	}

	function onSerialize( _out )
	{
		this.item.onSerialize(_out);
		_out.writeString(this.m.WeaponScript);
		_out.writeString(this.m.Source);
	}

	function onDeserialize( _in )
	{
		this.item.onDeserialize(_in);
		this.m.WeaponScript = _in.readString();
		this.m.Source = _in.readString();
	}
});
