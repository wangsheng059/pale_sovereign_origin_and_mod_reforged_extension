// Юмористическое событие: скелет с травмой глаза носит повязку. Один раз на брата.
this.uc_skeleton_pirate_event <- this.inherit("scripts/events/event", {
	m = {
		Skeleton = null,
		Joker = null,   // живой брат, который подкалывает
	},

	function create()
	{
		this.m.ID = "event.uc_skeleton_pirate";
		this.m.Title = ::UndeadCurse.L("Pirate Chic", "Пиратский шик", "海盗范儿");
		this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{By the fire, %joker% studies %skeleton% for a long time, then can't hold it in any longer:\n\n“Listen, what do you need the eyepatch for? Your sockets are empty...”\n\nThe company snorts with laughter. %skeleton% slowly turns his skull toward him — the side with the patch.\n\n“It's stylish,” he replies with dignity. “And it makes me look more like a pirate.”}", "[img]gfx/ui/events/event_26.png[/img]{У костра %joker% долго разглядывает %skeleton%, а потом не выдерживает:\n\n«Слушай, а повязка тебе зачем? У тебя же пустые глазницы...»\n\nОтряд прыскает. %skeleton% медленно поворачивает к нему череп — той стороной, где повязка.\n\n«Это стильно, — с достоинством отвечает он. — И так я больше похож на пирата».}", "[img]gfx/ui/events/event_26.png[/img]{篝火旁，%joker%盯着%skeleton%看了半天，终于忍不住开口：\n\n“我说，你戴眼罩干什么？你的眼窝里又没有眼珠……”\n\n众人哄堂大笑。%skeleton%慢慢把头骨转向他，露出戴着眼罩的那一侧。\n\n“这叫时尚，”他一本正经地回答，“而且这样看起来更像海盗。”}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("“We've never had a pirate before.”", "«Пирата у нас ещё не было».", "“咱们队里还从来没有过海盗。”"),
					function getResult( _event ) { return "B"; }
				},
				{
					Text = ::UndeadCurse.L("“Then you need a parrot.”", "«Тогда тебе нужен попугай».", "“那你还需要一只鹦鹉。”"),
					function getResult( _event ) { return "C"; }
				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Skeleton.getImagePath());
				this.Characters.push(_event.m.Joker.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "B",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{From that evening on, %skeleton% answers only to “One-Eye” and demands the loot be split “fair and square, pirate-style”. Nobody really knows what that means, including him.}", "[img]gfx/ui/events/event_26.png[/img]{С того вечера %skeleton% откликается только на «Одноглазого» и требует делить добычу «по-честному, по-пиратски». Что это значит, никто толком не знает, включая и его самого.}", "[img]gfx/ui/events/event_26.png[/img]{从那天晚上起，%skeleton%只肯回应“独眼龙”这个绰号，还要求大家“公平公正地按海盗规矩”分赃。没人知道这到底是什么意思——连他自己也不知道。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("Yo-ho-ho!", "Йо-хо-хо!", "哟嗬嗬！"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event ) { _event.applyMood(this); }
		});

		this.m.Screens.push({
			ID = "C",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{A week later %skeleton% has tamed a crow. It sits on his shoulder and now and then pecks him on the crown of his skull.}", "[img]gfx/ui/events/event_26.png[/img]{Спустя неделю %skeleton% приручил ворону. Ворона сидит у него на плече, и иногда клюёт его в темечко.}", "[img]gfx/ui/events/event_26.png[/img]{一周后，%skeleton%驯服了一只乌鸦。乌鸦停在他的肩头，时不时啄一下他的头骨顶端。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("A crow will do.", "Сойдёт и ворона.", "乌鸦也凑合。"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event ) { _event.applyMood(this); }
		});
	}

	function applyMood( _screen )
	{
		foreach (bro in [this.m.Skeleton, this.m.Joker])
		{
			_screen.Characters.push(bro.getImagePath());
			bro.improveMood(0.5, ::UndeadCurse.L("Pirate jokes by the fire", "Пиратские шутки у костра", "篝火旁的海盗笑话"));
			_screen.List.push({ id = 10, icon = ::Const.MoodStateIcon[bro.getMoodState()],
				text = bro.getName() + ::Const.MoodStateEvent[bro.getMoodState()] });
		}
		this.m.Skeleton.getFlags().set("uc.PirateEventDone", true);
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local skeletons = [];
		local living = [];
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			local skills = bro.getSkills();
			if (!skills.hasSkill("effects.uc_form"))
			{
				living.push(bro);
				continue;
			}
			local flags = bro.getFlags();
			if (flags.get(::UndeadCurse.Const.FlagForm) != "uc_form_skeleton_effect") continue;
			if (flags.has("uc.PirateEventDone")) continue;
			if (skills.hasSkill("injury.missing_eye") || skills.hasSkill("injury.grazed_eye_socket"))
				skeletons.push(bro);
		}
		if (skeletons.len() == 0 || living.len() == 0) return;

		this.m.Skeleton = ::MSU.Array.rand(skeletons);
		this.m.Joker = ::MSU.Array.rand(living);
		this.m.Score = 15;
	}

	function onPrepare()
	{
		if (this.m.Skeleton == null) this.onUpdateScore();   // для отладочного запуска
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["joker", this.m.Joker.getName()]);
	}

	function onClear()
	{
		this.m.Skeleton = null;
		this.m.Joker = null;
	}
});
