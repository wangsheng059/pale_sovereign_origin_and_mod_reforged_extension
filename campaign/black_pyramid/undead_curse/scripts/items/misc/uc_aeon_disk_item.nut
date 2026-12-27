// АЭОН-диск — мистический носитель. Два состояния:
//   пустой  — выдаётся зиккуратом;
//   полный  — у могилы брата на него ЗАПИСАН его лист (Sheet). Такой диск носят
//             в инвентаре (можно и потерять), а воскрешение идёт уже в зиккурате.
// Сериализацию листа диск делает САМ (не зовёт Legacy) — чтобы полный диск переживал
// сейв и не рассинхронил поток, если Legacy снят. Legacy нужен лишь при самом
// воскрешении (restoreSheet) у зиккурата.

// — self-contained ser/deser листа (формат совпадает с Legacy brother_record v10) —
// Глобально: тот же блоб используют и диск, и предмет-носитель строителя.
::UndeadCurse.writeSheetBlob <- function( _out, _sheet )
{
	if (_sheet == null) { _out.writeBool(false); return; }
	_out.writeBool(true);
	_out.writeU8(2);   // версия блоба (2 = + PerkGroups)
	_out.writeString(_sheet.Background);
	_out.writeString(_sheet.Name);
	_out.writeString(_sheet.Title);
	_out.writeU8(_sheet.Base.len());        foreach (v in _sheet.Base) _out.writeU16(v);
	_out.writeU8(_sheet.Talents.len());     foreach (v in _sheet.Talents) _out.writeU8(v);
	_out.writeU16(_sheet.Level);
	_out.writeU32(_sheet.XP);
	_out.writeU8(_sheet.PerkPoints);
	_out.writeU8(_sheet.PerkPointsSpent);
	_out.writeU8(_sheet.LevelUps);
	_out.writeU16(_sheet.Perks.len());      foreach (p in _sheet.Perks) _out.writeString(p);
	_out.writeU16(_sheet.Traits.len());     foreach (t in _sheet.Traits) _out.writeString(t);
	_out.writeU8(_sheet.Injuries.len());    foreach (i in _sheet.Injuries) _out.writeString(i);
	local app = _sheet.Appearance != null ? _sheet.Appearance : {};
	_out.writeU8(app.len());                foreach (k, v in app) { _out.writeString(k); _out.writeString(v); }
	_out.writeU8(_sheet.Body);
	_out.writeU8(_sheet.Ethnicity);
	_out.writeU8(_sheet.Gender);
	_out.writeU8(_sheet.VoiceSet);
	_out.writeU8(_sheet.Surcoat);
	local sat = ("Sat" in _sheet) && _sheet.Sat != null ? _sheet.Sat : {};
	_out.writeU8(sat.len());                foreach (k, v in sat) { _out.writeString(k); _out.writeF32(v); }
	local pg = ("PerkGroups" in _sheet) && _sheet.PerkGroups != null ? _sheet.PerkGroups : [];
	_out.writeU16(pg.len());                foreach (g in pg) _out.writeString(g);
};

::UndeadCurse.readSheetBlob <- function( _in )
{
	if (!_in.readBool()) return null;
	local ver = _in.readU8();
	local s = {};
	s.Background <- _in.readString();
	s.Name <- _in.readString();
	s.Title <- _in.readString();
	local nb = _in.readU8();  s.Base <- [];     for (local i = 0; i < nb; i++)  s.Base.push(_in.readU16());
	local nt = _in.readU8();  s.Talents <- [];  for (local i = 0; i < nt; i++)  s.Talents.push(_in.readU8());
	s.Level <- _in.readU16();
	s.XP <- _in.readU32();
	s.PerkPoints <- _in.readU8();
	s.PerkPointsSpent <- _in.readU8();
	s.LevelUps <- _in.readU8();
	local np = _in.readU16();  s.Perks <- [];    for (local i = 0; i < np; i++)  s.Perks.push(_in.readString());
	local ntr = _in.readU16(); s.Traits <- [];   for (local i = 0; i < ntr; i++) s.Traits.push(_in.readString());
	local ni = _in.readU8();   s.Injuries <- []; for (local i = 0; i < ni; i++)  s.Injuries.push(_in.readString());
	local na = _in.readU8();   s.Appearance <- {}; for (local i = 0; i < na; i++) { local k = _in.readString(); s.Appearance[k] <- _in.readString(); }
	s.Body <- _in.readU8();
	s.Ethnicity <- _in.readU8();
	s.Gender <- _in.readU8();
	s.VoiceSet <- _in.readU8();
	s.Surcoat <- _in.readU8();
	local ns = _in.readU8(); s.Sat <- {}; for (local i = 0; i < ns; i++) { local k = _in.readString(); s.Sat[k] <- _in.readF32(); }
	s.PerkGroups <- [];
	if (ver >= 2) { local npg = _in.readU16(); for (local i = 0; i < npg; i++) s.PerkGroups.push(_in.readString()); }
	return s;
};

this.uc_aeon_disk_item <- this.inherit("scripts/items/item", {
	m = {
		Sheet = null,      // null = пустой; таблица листа = полный
		FallenName = ""
	},
	function create()
	{
		this.item.create();
		this.m.ID = "misc.uc_aeon_disk";
		this.m.Name = ::UndeadCurse.L("AEON Disc", "АЭОН-диск", "AEON石盘");
		this.m.SlotType = ::Const.ItemSlot.None;
		this.m.ItemType = ::Const.Items.ItemType.Misc;
		this.m.IsDroppedAsLoot = false;
		this.m.IsSellable = false;
		this.m.Value = 0;
		this.updateIcon();
	}

	function isRecorded() { return this.m.Sheet != null; }
	function getSheet() { return this.m.Sheet; }
	function getFallenName() { return this.m.FallenName; }

	// Пустой — гладкий диск, полный — рунический.
	function updateIcon()
	{
		this.m.Icon = this.isRecorded() ? "misc/inventory_uc_aeon_disk.png" : "misc/inventory_uc_aeon_disk_empty.png";
	}

	// Записать лист павшего на пустой диск.
	function record( _name, _sheet )
	{
		this.m.FallenName = _name;
		this.m.Sheet = _sheet;
		this.updateIcon();
	}

	function getName()
	{
		if (!this.isRecorded()) return ::UndeadCurse.L("AEON Disc", "АЭОН-диск", "AEON石盘");
		return ::UndeadCurse.L("AEON Disc: ", "АЭОН-диск: ", "AEON石盘：") + this.m.FallenName;
	}

	function getDescription()
	{
		if (!this.isRecorded())
			return ::UndeadCurse.L(
				"A strange disc of cold dark stone. It is lighter than it looks.",
				"Странный диск из холодного тёмного камня. Он легче, чем кажется.",
				"一枚奇怪的冷黑色石盘，比看起来要轻。");
		local name = this.m.FallenName;
		return ::UndeadCurse.L(
			"Runes have surfaced on the disc. It seems to have drunk in all that " + name + " was. Probably. Or perhaps not all of it. You do not know how this works. Best to carry it to the ziggurat and see what comes of it.",
			"На диске проявились руны. Кажется, он впитал всё, чем был " + name + ". Вероятно. А может, и не всё. Вы не знаете, как это работает. Стоит отнести его в зиккурат и посмотреть, что из этого выйдет.",
			"石盘上浮现出符文。它似乎吸收了" + name + "的一切。大概吧。也许并非全部。你不清楚它是如何运作的。最好把它带到神塔去，看看会发生什么。");
	}

	function getTooltip()
	{
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];
		if (!this.isRecorded())
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("Empty — record a fallen brother at his grave", "Пустой — запиши павшего брата у его могилы", "空白——在阵亡弟兄的墓前录入他") });
		else
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("Holds ", "Хранит ", "存有") + this.m.FallenName + ::UndeadCurse.L(" — bring it to the Ziggurat to raise him", " — отнеси в Зиккурат, чтобы поднять его", " ——带到神塔即可使他复活") });
		return ret;
	}

	function onSerialize( _out )
	{
		this.item.onSerialize(_out);
		_out.writeString(this.m.FallenName);
		::UndeadCurse.writeSheetBlob(_out, this.m.Sheet);
	}

	function onDeserialize( _in )
	{
		this.item.onDeserialize(_in);
		this.m.FallenName = _in.readString();
		this.m.Sheet = ::UndeadCurse.readSheetBlob(_in);
		this.updateIcon();
	}
});
