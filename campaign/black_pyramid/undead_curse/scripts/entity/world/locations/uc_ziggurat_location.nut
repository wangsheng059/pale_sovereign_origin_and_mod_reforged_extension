// Зиккурат — вечная пассивная локация на карте мира (один на отряд).
// Спрайт по биому тайла (трава/снег/пустыня), как у могил Legacy.
// Взаимодействие (клик): воскрешение из полного АЭОН-диска + выдача пустого
// диска раз в N дней (счётчик стартует от постройки/последнего забора).
// По образцу legacy_grave_location (пассивная, несокрушимая, без гарнизона).
this.uc_ziggurat_location <- this.inherit("scripts/entity/world/location", {
	m = {
		LastDiskDay = -1,       // день последней выдачи диска (-1 — ещё ни разу)
		FinderName = "",        // имя скелета, что отыскал зиккурат (для текстов)
		PendingFirstDisk = false // первый диск готов сразу по нахождении (до первого забора)
	},

	function getFinderName() { return this.m.FinderName; }

	function create()
	{
		this.location.create();
		this.m.TypeID = "location.uc_ziggurat";
		this.m.LocationType = ("Passive" in this.Const.World.LocationType) ? this.Const.World.LocationType.Passive : this.Const.World.LocationType.Unique;
		this.m.IsAttackable = false;
		this.m.IsDestructible = false;
		this.m.IsShowingDefenders = false;
		this.m.IsShowingBanner = false;
		this.m.IsSpawningDefenders = false;
		this.m.IsDroppingLoot = false;
		this.m.VisibilityMult = 0.6;
		this.m.Resources = 0;
		this.m.Name = ::UndeadCurse.L("Ziggurat", "Зиккурат", "神塔");
	}

	function diskIntervalDays()
	{
		return ("ZIG_DISK_DAYS" in ::UndeadCurse) ? ::UndeadCurse.ZIG_DISK_DAYS : 200;
	}

	// world_ziggurat_1 — трава/лето, _2 — снег, _3 — пустыня.
	function getZoneBrush()
	{
		local zone = ("LegacyGraves" in ::getroottable()) && ("getZone" in ::LegacyGraves) ? ::LegacyGraves.getZone(this.getTile()) : "";
		if (zone == "snow") return "world_ziggurat_2";
		if (zone == "desert") return "world_ziggurat_3";
		return "world_ziggurat_1";
	}

	function updateSprite()
	{
		if (!this.hasSprite("body")) this.addSprite("body");
		this.getSprite("body").setBrush(this.getZoneBrush());
	}

	// Вызывается при постройке/дебаг-спавне.
	function setup( _lastDiskDay = null, _finderName = "" )
	{
		this.m.LastDiskDay = _lastDiskDay != null ? _lastDiskDay : ::World.getTime().Days;
		this.m.FinderName = _finderName != null ? _finderName : "";
		this.m.Name = this.getName();
		this.updateSprite();
		try { this.setDiscovered(true); } catch (e) {}
	}

	// Первый диск готов немедленно (до первого забора), не завязываясь на счётчик дней.
	function markFirstDiscReady() { this.m.PendingFirstDisk = true; }

	function isDiskReady()
	{
		if (this.m.PendingFirstDisk) return true;
		if (this.m.LastDiskDay < 0) return false;
		return (::World.getTime().Days - this.m.LastDiskDay) >= this.diskIntervalDays();
	}

	function daysToDisk()
	{
		if (this.m.PendingFirstDisk) return 0;
		if (this.m.LastDiskDay < 0) return this.diskIntervalDays();
		return ::Math.max(0, this.diskIntervalDays() - (::World.getTime().Days - this.m.LastDiskDay));
	}

	function collectDisk()
	{
		::UndeadCurse.toStash(::new(::UndeadCurse.AeonDiskScript));	// сверх лимита, не теряется
		this.m.PendingFirstDisk = false;
		this.m.LastDiskDay = ::World.getTime().Days;
	}

	function onInit()
	{
		this.location.onInit();
		this.setOnEnterCallback(function( _location )
		{
			try { ::UndeadCurse.onZigguratEntered(_location); }
			catch (e) { ::logError("UC ziggurat: interaction failed: " + e); }
		});
		this.addSprite("body");
		this.updateSprite();
	}

	function onDiscovered()
	{
		this.world_entity.onDiscovered();
		this.getTile().clearAllBut(this.Const.World.DetailType.Road | this.Const.World.DetailType.Shore);
		this.getLabel("name").Visible = false;
	}

	function getName() { return ::UndeadCurse.L("Ziggurat", "Зиккурат", "神塔"); }

	function getDescription()
	{
		return ::UndeadCurse.L(
			"A squat ziggurat of carved stone. Two elegant stone cats guard its door.",
			"Приземистый зиккурат из резного камня. Его дверь стерегут две изящные каменные кошки.",
			"一座用雕刻石块砌成的矮壮神塔。两尊精致的石猫守卫着它的大门。");
	}

	function getTooltip()
	{
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];
		if (this.isDiskReady())
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("An empty AEON disc is ready to be taken", "Пустой АЭОН-диск готов к выдаче", "一枚空白的AEON石盘可供领取") });
		else
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("Next empty disc in ", "Следующий пустой диск через ", "下一枚空白石盘还需 ") + this.daysToDisk() + ::UndeadCurse.L(" days", " дн.", " 天") });
		return ret;
	}

	function onSerialize( _out )
	{
		this.location.onSerialize(_out);
		_out.writeU8(3);   // версия формата
		_out.writeU32(this.m.LastDiskDay + 1);   // 0 — неизвестно
		_out.writeString(this.m.FinderName);
		_out.writeU8(this.m.PendingFirstDisk ? 1 : 0);
	}

	function onDeserialize( _in )
	{
		this.location.onDeserialize(_in);
		local version = _in.readU8();
		this.m.LastDiskDay = _in.readU32() - 1;
		this.m.FinderName = version >= 2 ? _in.readString() : "";
		this.m.PendingFirstDisk = version >= 3 ? (_in.readU8() != 0) : false;
		this.m.Name = this.getName();
		this.updateSprite();
	}
});
