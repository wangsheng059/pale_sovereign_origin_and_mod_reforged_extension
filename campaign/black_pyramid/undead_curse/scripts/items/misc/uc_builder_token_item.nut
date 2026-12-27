// Носитель ушедшего строителя: пока скелет ищет зиккурат, он изъят из ростера,
// а его лист (brother record) и день возврата хранятся здесь, в обозе.
// Нельзя продать/выбросить. Сериализует лист тем же блобом, что и АЭОН-диск.
this.uc_builder_token_item <- this.inherit("scripts/items/item", {
	m = {
		Sheet = null,
		BuilderName = "",
		ReturnDay = 0
	},
	function create()
	{
		this.item.create();
		this.m.ID = "misc.uc_builder_token";
		this.m.Name = ::UndeadCurse.L("AEON Disc", "АЭОН-диск", "AEON石盘");
		this.m.Icon = "misc/inventory_uc_aeon_disk_empty.png";
		this.m.SlotType = ::Const.ItemSlot.None;
		this.m.ItemType = ::Const.Items.ItemType.Misc;
		this.m.IsDroppedAsLoot = false;
		this.m.IsSellable = false;
		this.m.Value = 0;
	}

	function setBuilder( _name, _sheet, _returnDay )
	{
		this.m.BuilderName = _name;
		this.m.Sheet = _sheet;
		this.m.ReturnDay = _returnDay;
	}
	function getSheet() { return this.m.Sheet; }
	function getBuilderName() { return this.m.BuilderName; }

	function getName() { return ::UndeadCurse.L("AEON Disc", "АЭОН-диск", "AEON石盘"); }

	function getTooltip()
	{
		return [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = ::UndeadCurse.L(
				this.m.BuilderName + " left it with you before he went away. Likely an important thing.",
				this.m.BuilderName + " оставил его вам перед тем, как уйти. Вероятно, это важная вещь.",
				this.m.BuilderName + "离开前把它留给了你。多半是件要紧的东西。") }
		];
	}

	function onSerialize( _out )
	{
		this.item.onSerialize(_out);
		_out.writeString(this.m.BuilderName);
		_out.writeU32(this.m.ReturnDay);
		::UndeadCurse.writeSheetBlob(_out, this.m.Sheet);
	}

	function onDeserialize( _in )
	{
		this.item.onDeserialize(_in);
		this.m.BuilderName = _in.readString();
		this.m.ReturnDay = _in.readU32();
		this.m.Sheet = ::UndeadCurse.readSheetBlob(_in);
	}
});
