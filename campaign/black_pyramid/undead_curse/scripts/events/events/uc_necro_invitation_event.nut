// «Без приглашения»: трактирщик не приглашает некросаванта, и тот не может переступить порог.
this.uc_necro_invitation_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Talker = null, Town = null },
	function create()
	{
		this.m.ID = "event.uc_necro_invitation";
		this.m.Title = ::UndeadCurse.L("Uninvited", "Без приглашения", "不速之客");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Rain. The company piles into the tavern in %town%, shaking off water and cursing. All except %necro%.\n\n%necro% stands on the threshold in the downpour and cannot take a single step. It's as if an invisible wall were stretched across the doorway.\n\n“Well, come on in!” they shout from inside. “I can't,” %necro% answers with soggy dignity. “I haven't been invited. The master of the house has to invite me.”\n\nThe innkeeper, polishing a tankard, looks at the pale guest in the rain and is in no hurry to extend a personal invitation.}", "[img]gfx/ui/events/event_26.png[/img]{Дождь. Отряд вваливается в таверну %town%, отряхиваясь и ругаясь. Все, кроме %necro%.\n\n%necro% стоит на пороге, под ливнем, и не может сделать ни шагу. Будто в дверном проёме натянута невидимая стена.\n\n«Ну, заходи уже!» — кричат ему изнутри. «Не могу, — отвечает %necro% с мокрым достоинством. — Меня не пригласили. Хозяин должен пригласить».\n\nТрактирщик, протирающий кружку, смотрит на бледного гостя под дождём и не торопится с отдельным приглашением для него.}", "[img]gfx/ui/events/event_26.png[/img]{下起了大雨。队伍冲进%town%的酒馆，抖落身上的雨水，嘴里骂骂咧咧。只有%necro%留在外面。\n\n%necro%站在门槛上，任由暴雨淋湿，却一步也迈不进去。门口仿佛横着一道看不见的墙。\n\n“快进来啊！”屋里的人喊道。“我进不去，”%necro%带着一身湿气，仍努力维持着尊严，“没人邀请我。必须由这家的主人邀请我才行。”\n\n酒馆老板一边擦着酒杯，一边看着雨中那位脸色苍白的客人，却迟迟不肯亲自开口邀请。"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“%talker%, talk the innkeeper round.”", "«%talker%, уговори хозяина».", "“%talker%，去劝劝酒馆老板。”"), function getResult( _event ) { return ::Math.rand(1, 100) <= 60 ? "Talk" : "TalkFail"; } },
				{ Text = ::UndeadCurse.L("“You'll spend the night on the porch. It's not like you'll catch cold.”", "«Переночуешь на крыльце. Ты же не простудишься».", "“你就在门廊上过夜吧，反正你又不会着凉。”"), function getResult( _event ) { return "Porch"; } },
				{ Text = ::UndeadCurse.L("“If he's outside, we're all outside.” The whole company walks out into the rain.", "«Раз он снаружи — снаружи и все остальные». Весь отряд выходит под дождь.", "“既然他进不去，那我们就都不进去。”整支队伍走进了雨中。"), function getResult( _event ) { return "Solidarity"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Necro.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Talk",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%talker% leans on the counter and earnestly explains something to the innkeeper at great length. The innkeeper sighs and flaps his rag toward the door: “Oh, come in, come in, damn you.”\n\nThe invisible wall vanishes. %necro% steps inside, shakes the water from his cloak and sits by the fire with the air of a creature that has at last been shown proper respect.}", "[img]gfx/ui/events/event_26.png[/img]{%talker% облокачивается на стойку и что-то долго и проникновенно втолковывает трактирщику. Тот вздыхает, машет тряпкой в сторону двери: «Да заходи ты, заходи, чтоб тебя».\n\nНевидимая стена исчезает. %necro% входит, стряхивает воду с плаща и садится у огня с видом существа, которому наконец оказали должное уважение.}", "[img]gfx/ui/events/event_26.png[/img]{%talker%倚着柜台，诚恳而又滔滔不绝地向酒馆老板解释了半天。老板叹了口气，朝门口挥了挥抹布：“行了行了，进来吧，真是拿你们没办法。”\n\n那道看不见的墙消失了。%necro%走进酒馆，抖掉斗篷上的雨水，坐到火炉旁，神情仿佛终于得到了应有的尊重。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A round of ale for everyone!", "Всем по кружке эля!", "每人来一杯麦酒！"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Necro.improveMood(1.0, ::UndeadCurse.L("He was invited in", "Его пригласили войти", "他终于获准进门"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});

		this.m.Screens.push({
			ID = "TalkFail",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%talker% coaxes, pleads and finally threatens — the innkeeper only shakes his head: “I don't know who he is to you. But he's not coming into my house.” %necro% spends the night on the porch.}", "[img]gfx/ui/events/event_26.png[/img]{%talker% уговаривает, просит, наконец грозит — трактирщик только качает головой: «Не знаю, кто он вам. Но в мой дом он не войдёт». %necro% ночует на крыльце.}", "[img]gfx/ui/events/event_26.png[/img]{%talker%先是好言相劝、苦苦哀求，最后甚至出言威胁，酒馆老板却只是摇头：“我不知道他和你们是什么关系，但他休想进我的屋子。”%necro%只得在门廊上过夜。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A stubborn innkeeper.", "Упрямый хозяин.", "真是个顽固的老板。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Necro.worsenMood(0.75, ::UndeadCurse.L("Spent the night on a porch in the rain", "Ночевал на крыльце под дождём", "在雨中的门廊上过了一夜"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});

		this.m.Screens.push({
			ID = "Porch",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% sits on the porch in the rain all night, staring at the lit windows. He can't catch cold, of course. But he can certainly take offense.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% всю ночь сидит на крыльце под дождём и смотрит на освещённые окна. Простудиться он, конечно, не может. А вот обидеться — вполне.}", "[img]gfx/ui/events/event_26.png[/img]{%necro%整夜坐在雨中的门廊上，望着屋内亮着灯的窗户。当然，他不会着凉。但他绝对会因此感到受辱。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Things will look better in the morning.", "Утро вечера мудренее.", "睡一觉，明天就会好起来。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Necro.worsenMood(1.0, ::UndeadCurse.L("He was left out on the doorstep", "Его оставили за порогом", "被留在门外"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});

		this.m.Screens.push({
			ID = "Solidarity",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Grumbling, the company goes back out into the rain and makes camp by the hitching post. Wet, cold and very silly. But %necro% looks at his brothers the way he perhaps never has — not even in life.}", "[img]gfx/ui/events/event_26.png[/img]{Отряд, ворча, выходит обратно под дождь и ставит лагерь у коновязи. Мокро, холодно и очень глупо. Но %necro% смотрит на братьев так, как не смотрел, пожалуй, никогда, — даже при жизни.}", "[img]gfx/ui/events/event_26.png[/img]{队伍嘟嘟囔囔地重新走进雨中，在拴马桩旁扎营。又湿又冷，还显得十分愚蠢。但%necro%看着自己的同伴，眼神中流露出的情感，或许连他生前都未曾有过。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("We don't leave our own behind.", "Своих не бросаем.", "我们绝不会抛下自己人。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Necro.improveMood(1.5, ::UndeadCurse.L("The company spent the night in the rain with him", "Отряд ночевал с ним под дождём", "队伍陪他在雨中度过了一夜"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, -0.25, ::UndeadCurse.L("Slept in the rain out of solidarity", "Ночевал под дождём из солидарности", "出于情义而在雨中露宿"), 3);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local town = ::UndeadCurse.getNearbySettlement(3);
		if (necro.len() == 0 || town == null) return;
		local living = ::UndeadCurse.getLivingBros();
		if (living.len() == 0) return;
		this.m.Necro = ::MSU.Array.rand(necro);
		this.m.Talker = ::MSU.Array.rand(living);
		this.m.Town = town;
		this.m.Score = 5;
	}
	function onPrepare() { if (this.m.Necro == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.Necro.getName()]);
		_vars.push(["talker", this.m.Talker.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("town", "города", "城镇")]);
	}
	function onClear() { this.m.Necro = null; this.m.Talker = null; this.m.Town = null; }
});
