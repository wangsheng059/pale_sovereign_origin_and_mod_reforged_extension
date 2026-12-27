// «У могилы»: скелет с пустым АЭОН-диском записывает на него павшего брата.
// Воскрешение будет позже — в зиккурате, по этому диску.
// Контекст (могила) кладёт ::UndeadCurse.onGraveRaiseClick в ::UndeadCurse.RecordGrave.
this.uc_record_fallen_event <- this.inherit("scripts/events/event", {
	m = { Grave = null, FallenName = "", RaiserName = "" },

	function create()
	{
		this.m.ID = "event.uc_record_fallen";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("At the Grave", "У могилы", "墓前");

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L(
				"[img]gfx/ui/events/uc_aeon_disk_empty.png[/img]{%raiser% kneels at the grave of %fallen% and presses a blank AEON disc to the cold earth. The runes drink in the dark — everything the man was flows into the stone.\n\nThe disc will hold him until it reaches the Ziggurat, where he can be called back as bone. Lose the disc on the road, and he is lost with it. The grave itself will give nothing more.}",
				"[img]gfx/ui/events/uc_aeon_disk_empty.png[/img]{%raiser% опускается у могилы %fallen% и прижимает к холодной земле пустой АЭОН-диск. Руны впитывают тьму — всё, чем был этот человек, перетекает в камень.\n\nДиск сохранит его, пока не окажется в Зиккурате, где его можно вернуть костью. Потеряешь диск в пути — потеряешь и его. Сама могила больше ничего не даст.}",
				"[img]gfx/ui/events/uc_aeon_disk_empty.png[/img]{%raiser%跪在%fallen%的墓前，将一枚空白的AEON石盘按在冰冷的泥土上。符文吞噬着黑暗——这个人生前的一切都流入了石头里。\n\n石盘会替他保存意识，直到抵达神塔，在那里他可以以骸骨之身被召回。若是石盘在路上丢了，他也就随之消逝。这座坟墓本身再也给不出任何东西了。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("Record him onto the disc", "Записать его на диск", "把他录入石盘"),
					function getResult( _event )
					{
						::UndeadCurse.recordFromGrave(_event.m.Grave);
						return 0;
					}
				},
				{
					Text = ::UndeadCurse.L("Let him rest", "Пусть покоится", "让他安息"),
					function getResult( _event ) { return 0; }
				}
			],
			function start( _event )
			{
				if (_event.m.FallenName != "")
					this.List.push({ id = 10, icon = "ui/icons/special.png",
						text = ::UndeadCurse.L("Grave of ", "Могила ", "墓：") + _event.m.FallenName });
			}
		});
	}

	function isValid() { return ::UndeadCurse.RecordGrave != null; }

	function onPrepare()
	{
		this.m.Grave = ::UndeadCurse.RecordGrave;
		::UndeadCurse.RecordGrave = null;

		local e = (this.m.Grave != null && this.m.Grave.m.Entries != null && this.m.Grave.m.Entries.len() > 0)
			? this.m.Grave.m.Entries[0] : null;
		this.m.FallenName = e != null ? e.Name : "";

		local raiser = ::UndeadCurse.getRaiserInParty();
		this.m.RaiserName = raiser != null ? raiser.getName() : ::UndeadCurse.L("The skeleton", "Скелет", "骷髅");
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["fallen", this.m.FallenName]);
		_vars.push(["raiser", this.m.RaiserName]);
	}
});
