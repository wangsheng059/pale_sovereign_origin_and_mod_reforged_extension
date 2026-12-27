// «Избранный»: культисты (и историк) видят в проклятом избранника Древних.
this.uc_campfire_cultist_event <- this.inherit("scripts/events/event", {
	m = { Cursed = null, Cultist = null, Dog = null },

	function create()
	{
		this.m.ID = "event.uc_campfire_cultist";
		this.m.Title = ::UndeadCurse.L("The Chosen One", "Избранный", "被选中者");
		this.m.Cooldown = 25.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{You notice that %cultist% has been acting strangely. For several evenings now he has sat at the feet of %cursed%, whispering something in an unknown tongue. Today %cultist% comes to you with burning eyes.\n\n“The Old Ones have touched him, captain. He is chosen. We must honor him with a sacrifice.”\n\n%cursed% has no idea what they want from him.}", "[img]gfx/ui/events/event_26.png[/img]{Вы замечаете, что %cultist% ведёт себя странно. Уже не первый вечер он садится у ног %cursed% и шепчет что-то на непонятном языке. Сегодня %cultist% пришёл к вам с горящими глазами.\n\n«Древние коснулись его, капитан. Он избран. Мы должны почтить его жертвой».\n\n%cursed% не понимает, чего от него хотят.}", "你注意到%cultist%的举止有些古怪。连续几个晚上，他都坐在%cursed%脚边，用一种听不懂的语言低声念叨。今天，%cultist%眼中燃着狂热的光，来到你面前。\n\n“古老者已经触碰了他，队长。他是被选中的人。我们必须献上祭品以示敬意。”\n\n%cursed%完全不知道他们究竟想对自己做什么。"),
			Image = "", List = [], Characters = [], Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Cultist.getImagePath());
				this.Characters.push(_event.m.Cursed.getImagePath());
				this.Options = [];
				if (_event.m.Dog != null)
					this.Options.push({ Text = ::UndeadCurse.L("“Fine. Take the dog.” (Sacrifice a war dog)", "«Ладно. Берите пса». (Принести в жертву боевого пса)", "“好吧，把狗带走。”（献祭一只战犬）"), function getResult( _event ) { return "Sacrifice"; } });
				this.Options.push({ Text = ::UndeadCurse.L("“No sacrifices. Pray quietly.”", "«Никаких жертв. Молитесь молча».", "“不许献祭。要祈祷就安静地祈祷。”"), function getResult( _event ) { return "Refuse"; } });
			}
		});

		this.m.Screens.push({
			ID = "Sacrifice",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The rite lasts until dawn. The men try not to look. In the morning %cultist% smiles with the air of a duty fulfilled, %cursed% is grimly silent, and the camp no longer rings with a dog's cheerful barking.}", "[img]gfx/ui/events/event_26.png[/img]{Обряд длится до рассвета. Братья стараются не смотреть. Под утро %cultist% улыбается с чувством выполненного долга, %cursed% хмуро молчит, а лагерь больше не оглашает звонкий собачий лай.}", "仪式一直持续到黎明。弟兄们尽量不去看。清晨，%cultist%露出完成使命般的满足笑容，%cursed%则阴沉地一言不发，营地里也再听不到战犬欢快的吠叫声。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("We're not doing that again.", "Больше так не делаем.", "这种事绝不能再有下次。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				this.List.push({ id = 10, icon = "ui/items/" + _event.m.Dog.getIcon(), text = ::UndeadCurse.L("Sacrificed: ", "Принесён в жертву: ", "已献祭：") + _event.m.Dog.getName() });
				::World.Assets.getStash().remove(_event.m.Dog);
				foreach (bro in ::World.getPlayerRoster().getAll())
				{
					if (bro.getID() == _event.m.Cursed.getID()) continue;
					local bg = bro.getBackground().getID();
					if (bg == "background.cultist") bro.improveMood(1.5, ::UndeadCurse.L("Made a sacrifice to the Chosen One", "Принесли жертву Избранному", "为被选中者献上了祭品"));
					else bro.worsenMood(0.5, ::UndeadCurse.L("The company slaughters dogs for rituals", "Отряд режет собак ради обряда", "队伍竟为了仪式屠杀狗"));
					if (bg == "background.cultist" || ::Math.rand(1, 100) <= 30) this.List.push(::UndeadCurse.moodLine(bro));
				}
			}
		});

		this.m.Screens.push({
			ID = "Refuse",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%cultist% bows his head. “As you say. The Old Ones are patient.” He keeps sitting at the feet of %cursed% every evening.}", "[img]gfx/ui/events/event_26.png[/img]{%cultist% склоняет голову. «Как скажешь. Древние терпеливы». Он продолжает сидеть у ног %cursed% каждый вечер.}", "%cultist%低下头。“听您的。古老者很有耐心。”此后每个晚上，他依然坐在%cursed%脚边。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Let him sit.", "Пусть сидит.", "就让他坐着吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Cultist.improveMood(0.5, ::UndeadCurse.L("Serves the Chosen One", "Служит Избранному", "侍奉被选中者"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Cultist));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local cursed = ::UndeadCurse.getCursedBros();
		local cultists = ::UndeadCurse.getBrosWithBackground(["background.cultist", "background.historian"]);
		if (cursed.len() == 0 || cultists.len() == 0) return;
		this.m.Cursed = ::MSU.Array.rand(cursed);
		this.m.Cultist = ::MSU.Array.rand(cultists);
		this.m.Score = 8;
	}

	function onPrepare()
	{
		if (this.m.Cursed == null) this.onUpdateScore();   // для отладочного запуска
		this.m.Dog = ::UndeadCurse.findStashItem(["accessory.wardog", "accessory.armored_wardog", "accessory.warhound", "accessory.armored_warhound"]);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["cursed", this.m.Cursed.getName()]);
		_vars.push(["cultist", this.m.Cultist.getName()]);
	}

	function onClear() { this.m.Cursed = null; this.m.Cultist = null; this.m.Dog = null; }
});
