// «Размоталась»: мумия зацепилась пеленами за повозку и размоталась на полдороги.
this.uc_mummy_unwound_event <- this.inherit("scripts/events/event", {
	m = { Mummy = null, Witness = null },
	function create()
	{
		this.m.ID = "event.uc_mummy_unwound";
		this.m.Title = ::UndeadCurse.L("Unravelled", "Размоталась", "绷带散开了");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{On the march, %witness% suddenly stops and silently points back. A long grey ribbon stretches across the whole road, all the way from the last bend. One end is caught on a wagon wheel, and the other — on %mummy%.\n\n%mummy% has come about half undone. He stands in the middle of the road, in the wind, looking, to put it mildly, indecent.}", "[img]gfx/ui/events/event_26.png[/img]{На марше %witness% вдруг останавливается и молча показывает назад. Через всю дорогу, от самого поворота, тянется длинная серая лента. Её конец зацепился за колесо повозки, а другой — за %mummy%.\n\n%mummy% успел размотаться примерно наполовину. Он стоит посреди дороги, на ветру, и выглядит, мягко говоря, неприлично.}", "行军途中，%witness%突然停下脚步，默默地指向身后。一条灰色长带横贯整条道路，一直延伸到上一个弯道。一端缠在马车车轮上，另一端则连着%mummy%。\n\n木乃伊身上的绷带已经散开了一大半。他站在路中央，任风吹着，模样实在称不上体面。"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Wind him back up — everyone pitch in.”", "«Сматываем обратно, всем отрядом».", "“把他重新缠好——大家一起帮忙。”"), function getResult( _event ) { return "Rewind"; } },
				{ Text = ::UndeadCurse.L("“Those are good bandages. We'll use them for dressings.”", "«Бинты хорошие. Пустим на перевязку».", "“这些绷带质量不错，拿来包扎伤口吧。”"), function getResult( _event ) { return "Bandages"; } },
				{ Text = ::UndeadCurse.L("“We need to hurry. He walks as he is.”", "«Нам нужно спешить. Пусть идёт так».", "“我们得抓紧赶路，就让他这样走吧。”"), function getResult( _event ) { return "AsIs"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Mummy.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Rewind",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{It takes an hour to wind %mummy% back up. %witness% holds the end while the others spin the mummy like a spindle. The whole time, %mummy% stands patiently with his arms raised, pretending this was the plan all along.}", "[img]gfx/ui/events/event_26.png[/img]{Час уходит на то, чтобы смотать %mummy% обратно. %witness% держит конец, остальные крутят мумию, как веретено. %mummy% всё это время терпеливо стоит с поднятыми руками и делает вид, что так и задумано.}", "大家花了整整一个小时才把%mummy%的绷带重新缠好。%witness%抓住绷带的一端，其他人则像纺锤一样转动木乃伊。整个过程中，%mummy%始终耐心地举着双臂，装作这一切本来就在他的计划之中。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Good as new.", "Как новенький.", "焕然一新。"), function getResult( _event ) { return 0; } }],
			function start( _event ) {}
		});

		this.m.Screens.push({
			ID = "Bandages",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%witness% gleefully rolls the ancient shrouds into neat bundles: the cloth is strong and soaked in resin — you couldn't ask for better dressings. %mummy% wraps himself in what's left and maintains a pointed silence for the rest of the march.}", "[img]gfx/ui/events/event_26.png[/img]{%witness% с восторгом сворачивает древние пелены в аккуратные рулоны: ткань прочная, пропитанная смолой — для перевязки лучше не найти. %mummy% доматывается тем, что осталось, и всю дорогу демонстративно молчит.}", "%witness%兴高采烈地把古老的裹尸布卷成整齐的布卷：这些布料十分结实，还浸透了树脂，简直是再好不过的包扎材料。%mummy%用剩下的布条裹住自己，在接下来的行程中始终一言不发，显然是在表达不满。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("It'll come in handy.", "В хозяйстве пригодится.", "总有用得上的时候。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::World.Assets.addMedicine(10);
				this.List.push({ id = 10, icon = "ui/icons/asset_medicine.png", text = ::UndeadCurse.L("You gain [color=", "Получено [color=", "获得[color=") + ::Const.UI.Color.PositiveValue + ::UndeadCurse.L("]10[/color] medicine", "]10[/color] медикаментов", "]10[/color]份医疗物资") });
				_event.m.Mummy.worsenMood(1.0, ::UndeadCurse.L("His shrouds were turned into bandages", "Его пелены пустили на бинты", "他的裹尸布被拿去当绷带了"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
			}
		});

		this.m.Screens.push({
			ID = "AsIs",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%mummy% walks on half naked, trailing his wrappings behind him. His bones and dry, cracked skin are on full display. Passing peasants step off the road. %witness% looks the other way the entire time.}", "[img]gfx/ui/events/event_26.png[/img]{%mummy% идёт дальше наполовину голый, волоча за собой бинты. Видно его кости и сухую потресканную кожу. Встречные крестьяне сворачивают с дороги. %witness% всю дорогу смотрит в другую сторону.}", "%mummy%半裸着继续前行，身后的裹布拖了一路。他的骨骼和干燥开裂的皮肤暴露无遗。路过的农民纷纷躲到路边。%witness%则一路都把脸转向别处。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Time is worth more than decency.", "Время дороже приличий.", "赶路比体面重要。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Witness.worsenMood(0.5, ::UndeadCurse.L("A mummy walked down the road half naked", "Мумия шла по дороге полуголой", "一具半裸的木乃伊走在路上"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Witness));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local mummies = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		if (mummies.len() == 0) return;
		this.m.Mummy = ::MSU.Array.rand(mummies);
		local living = ::UndeadCurse.getLivingBros(this.m.Mummy);
		if (living.len() == 0) return;
		this.m.Witness = ::MSU.Array.rand(living);
		this.m.Score = 5;
	}
	function onPrepare() { if (this.m.Mummy == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["mummy", this.m.Mummy.getName()]);
		_vars.push(["witness", this.m.Witness.getName()]);
	}
	function onClear() { this.m.Mummy = null; this.m.Witness = null; }
});
