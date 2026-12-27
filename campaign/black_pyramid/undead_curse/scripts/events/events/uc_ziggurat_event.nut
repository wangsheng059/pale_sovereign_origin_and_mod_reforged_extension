// Взаимодействие с зиккуратом.
//   Нечего делать (диск не готов и нет полного диска) → экран A: «двери заперты», уйти.
//   Есть что делать → экран A (зиккурат) → «Войти» → экран B:
//     — готов пустой диск → он выдаётся сам (в onPrepare), на экране текст про диск;
//     — есть полный диск в обозе → воскресить записанного брата;
//     — всегда → уйти.
// Контекст (локацию) кладёт ::UndeadCurse.onZigguratEntered в ::UndeadCurse.ZigguratLoc.
this.uc_ziggurat_event <- this.inherit("scripts/events/event", {
	m = { Loc = null, FullName = "", DiskReady = false, Finder = "", Gave = false },

	function zigguratImage( _loc )
	{
		local zone = "";
		if (_loc != null && ("LegacyGraves" in ::getroottable()) && ("getZone" in ::LegacyGraves))
			zone = ::LegacyGraves.getZone(_loc.getTile());
		if (zone == "snow") return "gfx/ui/events/uc_ziggurat_2.png";
		if (zone == "desert") return "gfx/ui/events/uc_ziggurat_3.png";
		return "gfx/ui/events/uc_ziggurat_1.png";
	}

	function create()
	{
		this.m.ID = "event.uc_ziggurat";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("The Ziggurat", "Зиккурат", "神塔");

		// Экран A — зиккурат (текст и кнопки строятся в onPrepare).
		this.m.Screens.push({
			ID = "A",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],
			function start( _event ) {}
		});

		// Экран B — диск/воскрешение (текст и кнопки строятся в onPrepare).
		this.m.Screens.push({
			ID = "B",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.List = [];
				if (_event.m.Gave)
					this.List.push({ id = 11, icon = "ui/icons/special.png",
						text = ::UndeadCurse.L("An empty AEON disc is now yours", "Пустой АЭОН-диск теперь ваш", "一枚空白的AEON石盘现已归你所有") });
				if (_event.m.FullName != "")
					this.List.push({ id = 10, icon = "ui/icons/special.png",
						text = ::UndeadCurse.L("A full disc holds ", "Полный диск хранит ", "一枚已写入的石盘承载着") + _event.m.FullName });
			}
		});
	}

	function isValid() { return ::UndeadCurse.ZigguratLoc != null; }

	function onPrepare()
	{
		this.m.Loc = ::UndeadCurse.ZigguratLoc;
		::UndeadCurse.ZigguratLoc = null;
		this.m.Gave = false;

		local full = ::UndeadCurse.findFullAeonDisk();
		this.m.FullName = full != null ? full.getFallenName() : "";
		this.m.DiskReady = this.m.Loc != null && this.m.Loc.isDiskReady();
		local canDo = this.m.DiskReady || full != null;

		// Имя: сначала скелет, что сейчас в отряде (он и «входит в зиккурат»),
		// затем сохранённое имя нашедшего, затем общее «скелет».
		local r = ::UndeadCurse.getRaiserInParty();
		local finder = r != null ? r.getName() : "";
		if (finder == "" && this.m.Loc != null && this.m.Loc.getFinderName() != "") finder = this.m.Loc.getFinderName();
		if (finder == "") finder = ::UndeadCurse.L("the skeleton", "скелет", "骷髅");
		this.m.Finder = finder;

		// Пустой диск выдаём ЗАРАНЕЕ (до отрисовки экранов), а не во время start() —
		// изменение обоза в момент отрисовки рушит рендер тултипов/иконок.
		if (this.m.DiskReady && this.m.Loc != null)
		{
			this.m.Loc.collectDisk();
			this.m.Gave = true;
		}

		local zig = this.zigguratImage(this.m.Loc);

		// ── Экран A. Имя подставляем прямо в строку: на входном экране движок
		// не прогоняет %var%/{...}, поэтому без плейсхолдера и без фигурных скобок.
		if (canDo)
		{
			this.m.Screens[0].Text = ::UndeadCurse.L(
				"[img]" + zig + "[/img]The ziggurat that " + finder + " sought out stands dark against the sky. Stone cats keep steadfast watch over its door. An otherworldly calm breathes from the place.",
				"[img]" + zig + "[/img]Зиккурат, что отыскал " + finder + ", темнеет на фоне неба. Каменные кошки надёжно стерегут его вход. От зиккурата веет каким-то потусторонним спокойствием.",
				"[img]" + zig + "[/img]" + finder + "寻到的神塔矗立在天幕下，轮廓幽暗。石刻的猫像忠实地守着它的入口。这地方散发着一股超凡脱俗的宁静。");
			this.m.Screens[0].Options = [
				{
					Text = ::UndeadCurse.L("Step inside.", "Войти.", "走进去。"),
					function getResult( _event ) { return "B"; }
				}
			];
		}
		else
		{
			this.m.Screens[0].Text = ::UndeadCurse.L(
				"[img]" + zig + "[/img]The stone doors of the ziggurat are shut fast. It seems you must wait a while yet.",
				"[img]" + zig + "[/img]Каменные двери зиккурата плотно заперты. Похоже, придётся подождать некоторое время.",
				"[img]" + zig + "[/img]神塔的石门紧紧关闭着。看来还得再等上一阵子。");
			this.m.Screens[0].Options = [
				{
					Text = ::UndeadCurse.L("Leave the ziggurat", "Оставить зиккурат", "离开神塔"),
					function getResult( _event ) { return 0; }
				}
			];
		}

		// ── Экран B (достижим только когда canDo). Текст по ситуации.
		if (this.m.Gave)
			this.m.Screens[1].Text = ::UndeadCurse.L(
				"[img]gfx/ui/events/uc_aeon_disk_empty.png[/img]{%finder% steps into the ziggurat and comes back out with a disc of stone. You have seen one like it on him before. \"This disc is empty,\" %finder% says. \"But we can fill it with the mind of someone who has died, if we lay it upon his grave.\"}",
				"[img]gfx/ui/events/uc_aeon_disk_empty.png[/img]{%finder% входит в зиккурат и возвращается оттуда с каменным диском. Похожий вы уже недавно видели у него. «Этот диск пуст, — утверждает %finder%. — Но мы можем наполнить его сознанием кого-то умершего, если положим его на его могилу.»}",
				"[img]gfx/ui/events/uc_aeon_disk_empty.png[/img]{%finder%走进神塔，出来时手里多了一枚石盘。你之前在他身上见过类似的东西。“这枚石盘是空的，”%finder%说道，“但只要把它放在亡者的墓前，我们就能用逝者的意识填满它。”}");
		else
			this.m.Screens[1].Text = ::UndeadCurse.L(
				"[img]gfx/ui/events/uc_aeon_disk.png[/img]{%finder% steps into the ziggurat. The full disc you carry holds the mind of " + this.m.FullName + ". The ziggurat can raise him anew.}",
				"[img]gfx/ui/events/uc_aeon_disk.png[/img]{%finder% входит в зиккурат. Полный диск в вашем обозе хранит сознание " + this.m.FullName + ". Зиккурат способен поднять его вновь.}",
				"[img]gfx/ui/events/uc_aeon_disk.png[/img]{%finder%走进神塔。你随身带着的那枚已写入的石盘里，存着" + this.m.FullName + "的意识。神塔能让他重新站起来。}");

		// ── Действия на экране B: воскрешение (если есть полный диск) + уход.
		local options = [];
		if (full != null)
			options.push({
				Text = ::UndeadCurse.L("Raise ", "Поднять ", "唤醒") + this.m.FullName + ::UndeadCurse.L(" from his disc", " из его диска", "（用他的石盘）"),
				function getResult( _event )
				{
					local disk = ::UndeadCurse.findFullAeonDisk();
					if (disk != null) ::UndeadCurse.raiseFromDisk(disk);
					return 0;
				}
			});
		options.push({
			Text = ::UndeadCurse.L("Leave the ziggurat", "Оставить зиккурат", "离开神塔"),
			function getResult( _event ) { return 0; }
		});
		this.m.Screens[1].Options = options;
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["finder", this.m.Finder]);
	}
});
