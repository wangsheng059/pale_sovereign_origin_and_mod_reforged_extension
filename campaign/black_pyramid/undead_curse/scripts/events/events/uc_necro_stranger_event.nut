// «Бледный незнакомец»: дочь старосты влюбилась в загадочного бледного бойца.
this.uc_necro_stranger_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Town = null },
	function create()
	{
		this.m.ID = "event.uc_necro_stranger";
		this.m.Title = ::UndeadCurse.L("The Pale Stranger", "Бледный незнакомец", "苍白的陌生人");
		this.m.Cooldown = 80.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Toward evening the headman of %town% storms into the camp, red with rage. For three days his daughter hasn't eaten, hasn't slept, and sighs by the window. The reason, in her words, is “that pale, sorrowful one who never eats and only goes walking at night”. She has already written two songs about him.\n\nThe headman demands an explanation. %necro% stands nearby, pretending he isn't there. It isn't working: he really is very pale and very sorrowful.}", "[img]gfx/ui/events/event_26.png[/img]{Под вечер в лагерь врывается староста %town%, красный от гнева. Его дочь третий день не ест, не спит и вздыхает у окна. Причина, по её словам, — «тот бледный, печальный, который никогда не ест и выходит гулять только по ночам». Она уже сочинила о нём две песни.\n\nСтароста требует объяснений. %necro% стоит рядом и делает вид, что его здесь нет. Получается нехорошо: он и вправду очень бледный и очень печальный.}", "[img]gfx/ui/events/event_26.png[/img]{傍晚时分，%town%的村长怒气冲冲地闯进营地，满脸通红。他的女儿已经三天没吃没睡，只会倚窗叹息。按她的话说，原因就是“那个苍白又忧郁、从不吃东西、只在夜里出门散步的人”。她甚至已经为他写了两首歌。\n\n村长要求你给个解释。%necro%就站在旁边，假装自己不在场。可惜毫无作用：他确实苍白又忧郁。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“He's a dead man. Cursed. Your daughter has no future with him.”", "«Он мертвец. Проклятый. Вашей дочери с ним ничего не светит».", "“他已经死了，还中了诅咒。你女儿跟他不会有未来。”"), function getResult( _event ) { return "Truth"; } },
				{ Text = ::UndeadCurse.L("“He's a poet. They're all like that.”", "«Он поэт. Они все такие».", "“他是个诗人。诗人都这副德行。”"), function getResult( _event ) { return "Poet"; } },
				{ Text = ::UndeadCurse.L("“%necro%, go and apologize to the girl.”", "«%necro%, пойди извинись перед девушкой».", "“%necro%，去向那姑娘道歉。”"), function getResult( _event ) { return "Apology"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Necro.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Truth",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The headman turns nearly as pale as %necro%, backs away and runs to the village shouting about abominations. By morning there are men with pitchforks at the village edge. The company moves on.}", "[img]gfx/ui/events/event_26.png[/img]{Староста бледнеет почти до цвета %necro%, пятится и бежит в деревню, крича о нечисти. К утру у околицы стоят мужики с вилами. Отряд уходит отсюда.}", "[img]gfx/ui/events/event_26.png[/img]{村长的脸变得和%necro%一样苍白。他连连后退，跑回村里一路高喊着有怪物。到了早晨，村口已经聚集了一群拿着草叉的男人。佣兵团只得继续上路。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Honesty is the best policy. Probably.", "Честность — лучшая политика. Наверное.", "诚实总是上策——大概吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, -10, ::UndeadCurse.L("There's an abomination in the company", "В отряде нечисть", "队伍里有个怪物"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have worsened greatly", " сильно ухудшились", "的关系大幅恶化") });
			}
		});

		this.m.Screens.push({
			ID = "Poet",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The headman narrows his eyes suspiciously, but the word “poet” calms him: poets are a known quantity — strange folk. He leaves, muttering that the girl will get over it. As a parting gesture he sends a basket of apples to the camp — “for the poet”.}", "[img]gfx/ui/events/event_26.png[/img]{Староста подозрительно щурится, но слово «поэт» действует на него успокаивающе: с поэтами всё ясно, они люди странные. Он уходит, бормоча, что дочь перебесится. На прощание присылает в лагерь корзину яблок — «для поэта».}", "[img]gfx/ui/events/event_26.png[/img]{村长狐疑地眯起眼睛，但“诗人”这个说法让他稍稍安心：诗人嘛，大家都知道，就是一群古怪的人。他嘟囔着女儿迟早会想开，随后离开了。临走时，他还送来一篮苹果，说是“给诗人的”。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A poet it is.", "Поэт так поэт.", "那就当个诗人吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, 3, ::UndeadCurse.L("Made friends with the headman", "Подружились со старостой", "与村长交好"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have improved", " улучшились", "的关系改善了") });
			}
		});

		this.m.Screens.push({
			ID = "Apology",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% goes to apologize. He tells the girl that he is unworthy of her, that his heart stopped beating long ago, that he belongs to the night and the road.\n\nIt's the worst thing he could have said. The girl falls in love utterly and irrevocably and writes a third song. The headman is furious.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% идёт извиняться. Он говорит девушке, что недостоин её, что сердце его давно не бьётся, что он принадлежит ночи и дороге.\n\nЭто худшее, что он мог сказать. Девушка влюбляется окончательно и бесповоротно и сочиняет третью песню. Староста в бешенстве.}", "[img]gfx/ui/events/event_26.png[/img]{%necro%前去道歉。他告诉姑娘，自己配不上她，自己的心脏早已停止跳动，自己属于黑夜与漫长旅途。\n\n这偏偏是他能说出的最糟糕的话。姑娘彻底且无可挽回地爱上了他，还为他写下第三首歌。村长勃然大怒。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("We meant well.", "Хотели как лучше.", "我们本意是好的。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, -5, ::UndeadCurse.L("Broke the headman's daughter's heart", "Разбили сердце дочери старосты", "伤透了村长女儿的心"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have worsened", " ухудшились", "的关系恶化了") });
				_event.m.Necro.improveMood(1.0, ::UndeadCurse.L("Three songs were written about him", "О нём сочинили три песни", "有人为他写了三首歌"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local town = ::UndeadCurse.getNearbySettlement(5, @(s) !s.isMilitary());
		if (necro.len() == 0 || town == null) return;
		this.m.Necro = ::MSU.Array.rand(necro);
		this.m.Town = town;
		this.m.Score = 4;
	}
	function onPrepare() { if (this.m.Necro == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.Necro.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("the village", "деревни", "村庄")]);
	}
	function onClear() { this.m.Necro = null; this.m.Town = null; }
});
