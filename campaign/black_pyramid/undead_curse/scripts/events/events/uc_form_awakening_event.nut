// Событие пробуждения: приходит сразу после выбора формы. Юмористическое, по экрану на форму.
this.uc_form_awakening_event <- this.inherit("scripts/events/event", {
	m = {
		Bro = null,
		Sentry = null,   // случайный живой брат (не нежить) — свидетель сцены
		Form = "",
	},

	function create()
	{
		this.m.ID = "event.uc_form_awakening";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("A New Body", "Новое тело", "新身体");

		this.m.Screens.push({
			ID = "Skeleton",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{In the morning %bro% stays in his tent for a long time. And when he finally comes out, the company falls silent. Nothing is left of him but bones. Clean and even, as if someone had polished them.\n\n%bro% raises a hand to his face, wiggles his fingers and looks at the sun through them. Then he pats his sides, searching for his belly.\n\n“I'm a skeleton?!” he asks. “Captain, where's... the rest of me?”}", "[img]gfx/ui/events/event_26.png[/img]{Утром %bro% долго не выходит из палатки. А когда выходит — отряд замолкает. От него остались одни кости. Ровные и чистые, будто их кто-то отполировал.\n\n%bro% подносит руку к лицу, шевелит пальцами и смотрит сквозь них на солнце. Потом хлопает себя по бокам в поисках живота.\n\n«Я скелет?? — спрашивает он. — Капитан, а где... всё остальное?»}", "[img]gfx/ui/events/event_26.png[/img]{早上，%bro%在帐篷里待了很久。等他终于走出来时，整个队伍都安静了。他只剩下一副骨架，干净整齐，仿佛有人专门把骨头打磨抛光过。\n\n%bro%抬手摸了摸自己的脸，活动手指，透过指骨望向太阳。随后他拍了拍身体两侧，试图找到自己的肚子。\n\n“我变成骷髅了？！”他问道，“队长，我……身体其他部分呢？”}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("“Looks like this is your new shape. On the bright side, you've finally lost some weight.”", "«Похоже, это твой новый облик. Зато ты, наконец, похудел».", "“看来这就是你的新模样了。往好处想，至少你终于减肥成功了。”"),
					function getResult( _event ) { return "Skeleton2"; }
				},
				{
					Text = ::UndeadCurse.L("“Remarkable. Well then... all we can do is accept reality.”", "«Удивительно. Ну что ж... Нам остаётся принять реальность.", "“真是不可思议。好吧……我们也只能接受现实了。”"),
					function getResult( _event ) { return "Skeleton2"; }
				}
			],
			function start( _event ) { this.Characters.push(_event.m.Bro.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Skeleton2",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%bro% mulls this over, as far as that's possible without a brain. Then he nods, and his jaw clacks loudly as he does.\n\nBy midday he is chasing a dog around the camp — it ran off with his little finger.}", "[img]gfx/ui/events/event_26.png[/img]{%bro% обдумывает услышанное, насколько это возможно без мозга. Потом кивает, и челюсть у него при этом громко клацает.\n\nК обеду он уже гоняется по лагерю за собакой, утащившей его мизинец.}", "[img]gfx/ui/events/event_26.png[/img]{%bro%仔细琢磨着这番话——当然，对于一个没有大脑的家伙来说，这已经是极限了。随后他点点头，下颌骨也随之咔哒一声响。\n\n到了中午，他已经在营地里追着一条狗跑了——那条狗叼走了他的小指骨。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("Somebody catch that dog.", "Кто-нибудь, поймайте собаку.", "谁去把那条狗抓回来。"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event )
			{
				this.Characters.push(_event.m.Bro.getImagePath());
				_event.m.Bro.improveMood(0.5, ::UndeadCurse.L("Came to terms with his new body", "Смирился с новым телом", "接受了自己的新身体"));
				this.List.push({ id = 10, icon = ::Const.MoodStateIcon[_event.m.Bro.getMoodState()],
					text = _event.m.Bro.getName() + ::Const.MoodStateEvent[_event.m.Bro.getMoodState()] });
			}
		});

		this.m.Screens.push({
			ID = "Mummy",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{At night %sentry% hears rustling by the fire. %bro% is sitting there, intently wrapping himself in bandages from the stores. His legs and arms are already wrapped, and half his face too.\n\n“What are you doing?” asks %sentry%.\n\n“I don't know,” %bro% answers, muffled by the cloth. “But I need it.”\n\nBy morning there are hardly any bandages left in the stores, and %bro% is wrapped from head to toe and looks surprisingly pleased.}", "[img]gfx/ui/events/event_26.png[/img]{Ночью %sentry% слышит у костра шуршание. %bro% сидит там и с сосредоточенным видом заматывает себя бинтами из обоза. Ноги и руки уже замотаны, половина лица тоже.\n\n«Ты что делаешь?» — спрашивает %sentry%.\n\n«Не знаю, — глухо отвечает %bro% сквозь тряпки. — Но мне это нужно».\n\nК утру в обозе почти не осталось бинтов, а %bro% замотан с головы до ноги и выглядит на удивление довольным.}", "[img]gfx/ui/events/event_26.png[/img]{夜里，%sentry%听见篝火旁传来窸窸窣窣的声音。%bro%正坐在那里，专心地用补给中的绷带缠裹自己。他的双腿和双臂已经包好了，连半张脸也缠上了绷带。\n\n“你在干什么？”%sentry%问。\n\n“我不知道，”%bro%隔着布条闷声回答，“但我就是需要这么做。”\n\n到了早晨，补给里的绷带几乎被用光了。%bro%从头到脚裹得严严实实，看起来竟然相当满意。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("“Those bandages were meant for the wounded!”", "«Бинты вообще-то были для раненых!»", "“那些绷带是给伤员用的！”"),
					function getResult( _event ) { return 0; }
				},
				{
					Text = ::UndeadCurse.L("“Here, take the old tent. Finish wrapping yourself.”", "«Держи старый шатёр. Доматывайся».", "“给你，把旧帐篷拿去。你可以接着把自己裹起来。”"),
					function getResult( _event ) { return 0; }
				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Bro.getImagePath());
				local lost = ::World.Assets.getMedicine();   // бинты — это все медикаменты отряда
				if (lost > 0)
				{
					::World.Assets.addMedicine(-lost);
					this.List.push({ id = 10, icon = "ui/icons/asset_medicine.png",
						text = ::UndeadCurse.L("You spend [color=", "Потрачено [color=", "你消耗了[color=") + ::Const.UI.Color.NegativeValue + "]" + lost + ::UndeadCurse.L("[/color] medicine", "[/color] медикаментов", "[/color]医疗用品") });
				}
			}
		});

		this.m.Screens.push({
			ID = "Necrosavant",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%bro%, whose face has lately taken on strange, predatory features, stands holding a little mirror made from a scrap of metal.\n\n“Captain,” he calls you over. “Please, take a look...”\n\nThere is no reflection of him in the mirror.}", "[img]gfx/ui/events/event_26.png[/img]{%bro%, чьё лицо в последнее время приобрело странные хищные черты, стоит с зеркальцем из куска металла.\n\n«Капитан, — подзывает он вас к себе. — Посмотрите, пожалуйста...»\n\nВ зеркальце нет его отражения.}", "[img]gfx/ui/events/event_26.png[/img]{最近，%bro%的脸逐渐显露出奇怪而凶狠的特征。此刻他拿着一面用金属碎片制成的小镜子站在那里。\n\n“队长，”他招呼你过去，“麻烦您看看……”\n\n镜子里没有他的倒影。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("“Well, I'll be! At least now you never have to worry about your looks.”", "«Ничего себе! Зато теперь не нужно беспокоиться о своём внешнем виде»", "“我的天！至少从今往后，你再也不用担心自己的长相了。”"),
					function getResult( _event ) { return "Necrosavant2"; }
				},
				{
					Text = ::UndeadCurse.L("“Well... I don't even know what to say to that.”", "«Однако... Я даже не знаю, как это комментировать»", "“这个嘛……我都不知道该说什么了。”"),
					function getResult( _event ) { return "Necrosavant2"; }
				}
			],
			function start( _event ) { this.Characters.push(_event.m.Bro.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Necrosavant2",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%bro% dignifiedly smooths hair he cannot see.\n\nFrom that day on, he asks his comrades to tell him whether anything is stuck in his teeth. Nobody wants to look at his teeth.}", "[img]gfx/ui/events/event_26.png[/img]{%bro% с достоинством поправляет волосы, которых не видит.\n\nС этого дня он просит товарищей говорить ему, не застряло ли что-нибудь у него в зубах. Никто не хочет смотреть ему в зубы.}", "[img]gfx/ui/events/event_26.png[/img]{%bro%一本正经地抚平自己根本看不见的头发。\n\n从那天起，他总是让同伴告诉他牙缝里有没有塞东西。可谁也不愿意去看他的牙。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("The company will get used to it. Probably.", "Отряд привыкнет. Наверное.", "队伍总会习惯的。大概吧。"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event ) { this.Characters.push(_event.m.Bro.getImagePath()); }
		});
	}

	function findBro()
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
			if (bro.getFlags().has(::UndeadCurse.Const.FlagFormAwakening)) return bro;
		return null;
	}

	function isValid()
	{
		return this.findBro() != null;
	}

	function onPrepare()
	{
		this.m.Bro = this.findBro();
		if (this.m.Bro == null) return;
		this.m.Bro.getFlags().remove(::UndeadCurse.Const.FlagFormAwakening);
		local living = [];
		foreach (b in ::World.getPlayerRoster().getAll())
			if (b.getID() != this.m.Bro.getID() && !b.getSkills().hasSkill("effects.uc_form")) living.push(b);
		this.m.Sentry = living.len() == 0 ? null : ::MSU.Array.rand(living);

		local flags = this.m.Bro.getFlags();
		this.m.Form = flags.has(::UndeadCurse.Const.FlagForm) ? flags.get(::UndeadCurse.Const.FlagForm) : "";
	}

	function onDetermineStartScreen()
	{
		switch (this.m.Form)
		{
			case "uc_form_mummy_effect": return "Mummy";
			case "uc_form_necrosavant_effect": return "Necrosavant";
		}
		return "Skeleton";
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["bro", this.m.Bro != null ? this.m.Bro.getName() : ""]);
		_vars.push(["sentry", this.m.Sentry != null ? this.m.Sentry.getName() : ::UndeadCurse.L("the sentry", "часовой", "哨兵")]);
	}

	function onClear()
	{
		this.m.Bro = null;
		this.m.Sentry = null;
		this.m.Form = "";
	}
});
