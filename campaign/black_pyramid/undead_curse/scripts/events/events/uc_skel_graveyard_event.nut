// «Пляска на кладбище»: скелет пошёл плясать на деревенское кладбище и до смерти напугал мальчишек.
this.uc_skel_graveyard_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, Town = null },
	function create()
	{
		this.m.ID = "event.uc_skel_graveyard";
		this.m.Title = ::UndeadCurse.L("Graveyard Dance", "Пляска на кладбище", "墓地之舞");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Your camp is pitched near %town%. An ordinary, quiet night. What could possibly go wrong?\n\n%skeleton% stands at the edge of the camp, gazing at the graveyard beyond the village. He's clearly bored. After a while he wanders off there without a word.\n\nThat very night, three village boys sneak into the graveyard — on a dare, to see “who goes furthest”. They get more than they bargained for. In the very middle of the graveyard, among the leaning crosses, a bony figure is dancing: stamping, spinning, slapping its ribs in time to some imaginary music.\n\nThe screaming is so loud it wakes the dogs in %town%. Two of the boys go flying over the fence. The third gets his trousers caught on it and, staring in horror at the approaching skeleton, squeaks out in a breaking voice:\n\n“Don't eat me! Please! I won't do it again!”\n\nWhen you ask %skeleton% why he was dancing on the graves, he only spreads his hands.}", "[img]gfx/ui/events/event_26.png[/img]{Ваш лагерь расположился около %town%. Обычная, спокойная ночь. Что плохого может произойти?\n\n%skeleton% стоит на краю лагеря, глядя на погост за околицей. Он явно скучает. Через некоторое время он уходит туда, не говоря ни слова.\n\nВ эту ночь на кладбище как раз пробираются трое деревенских мальчишек — на спор, «кто зайдёт дальше». Впечатлений им хватает сполна. В самом центре кладбища, меж покосившихся крестов, танцует костлявая фигура: притопывает, крутится, хлопает себя по рёбрам в такт воображаемой музыке.\n\nКрик стоит такой, что в %town% проснулись собаки. Двое мальчишек улетают через ограду. Третий зацепился штанами и, в ужасе глядя на подошедшего скелета, выдавливает срывающимся голосом:\n\n«Не ешь меня! Пожалуйста! Я больше не буду!»\n\nНа ваш вопрос, зачем %skeleton% плясал на могилах, он лишь разводит руками.}", "你们的营地扎在%town%附近。一个平静寻常的夜晚。还能出什么岔子？\n\n%skeleton%站在营地边缘，望着村外的墓地，显然已经无聊透顶。过了一会儿，它一言不发地朝墓地走去。\n\n当晚，三个村里的男孩偷偷溜进墓地，打赌看谁敢走得更远。他们很快就后悔了。歪斜的十字架之间，一具瘦骨嶙峋的身影正在墓地中央跳舞：跺脚、旋转，还随着想象中的音乐拍打自己的肋骨。\n\n尖叫声惊醒了%town%的狗。两个男孩翻过围栏逃走，第三个男孩的裤子却挂在了围栏上。他惊恐地望着逐渐靠近的骷髅，用变了调的声音喊道：\n\n“别吃我！求求你！我再也不敢了！”\n\n你问%skeleton%为什么在坟墓间跳舞，它只是摊了摊手。"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Go dancing again and I'll tie you to the wagon.”", "«Ещё раз пойдёшь плясать — привяжу к повозке».", "“再敢去跳舞，我就把你绑在马车上。”"), function getResult( _event ) { return "Scold"; } },
				{ Text = ::UndeadCurse.L("Burst out laughing.", "Расхохотаться.", "忍不住哈哈大笑。"), function getResult( _event ) { return "Laugh"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Skeleton.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Scold",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%skeleton% lowers his skull guiltily. By morning the village is telling how Death himself danced in the graveyard — and soon the locals are giving your camp sidelong looks.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton% виновато опускает череп. Утром в деревне рассказывают, что на погосте плясала сама Смерть, — и уже скоро местные начинают коситься на ваш лагерь.}", "%skeleton%羞愧地低下了头。天亮时，村里已经传开了“死神亲自在墓地跳舞”的故事。没过多久，当地人便开始用怀疑的目光打量你们的营地。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Don't ever do that again. Somebody could've shat themselves.", "Больше так не делай. Это же обосраться можно.", "以后不许再这么干了，能把人吓得当场失禁。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, -3, ::UndeadCurse.L("An abomination danced in the graveyard", "Нечисть плясала на кладбище", "邪物在墓地跳舞"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have worsened", " ухудшились", "的关系恶化了") });
			}
		});

		this.m.Screens.push({
			ID = "Laugh",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The company laughs until morning. The story of the lad stuck on the fence is a particular favorite. %skeleton%, it seems, feels truly alive for the first time in ages — as far as that's possible in his case.\n\nThe village now whispers about a dancing abomination.}", "[img]gfx/ui/events/event_26.png[/img]{Отряд хохочет до самого утра. Особенно веселит всех рассказ о застрявшем в ограде пацане. %skeleton%, кажется, впервые за долгое время чувствует себя по-настоящему живым — насколько это вообще возможно в его случае.\n\nВ деревне теперь шепчутся о пляшущей нечисти.}", "佣兵们一直笑到天亮，尤其喜欢那个男孩被卡在围栏上的故事。%skeleton%似乎有生以来第一次感到自己真正活着——虽然对它来说，这也只是相对而言。\n\n如今，村里开始流传着一具会跳舞的邪物的传闻。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("It was worth it.", "Оно того стоило.", "这顿笑声值得。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Skeleton.improveMood(1.0, ::UndeadCurse.L("Danced in the graveyard", "Плясал на кладбище", "在墓地跳舞"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Skeleton));
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, 0.25, ::UndeadCurse.L("Laughed at the skeleton's dance", "Смеялся над пляской скелета", "嘲笑骷髅的舞姿"), 3);
				::UndeadCurse.addTownRelation(_event.m.Town, -3, ::UndeadCurse.L("An abomination danced in the graveyard", "Нечисть плясала на кладбище", "邪物在墓地跳舞"));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local skels = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
		local town = ::UndeadCurse.getNearbySettlement(5, @(s) !s.isMilitary());
		if (skels.len() == 0 || town == null) return;
		this.m.Skeleton = ::MSU.Array.rand(skels);
		this.m.Town = town;
		this.m.Score = 5;
	}
	function onPrepare() { if (this.m.Skeleton == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("the village", "деревни", "村庄")]);
	}
	function onClear() { this.m.Skeleton = null; this.m.Town = null; }
});
