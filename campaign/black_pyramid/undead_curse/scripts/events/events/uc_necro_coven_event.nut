// «Шабаш колдунов»: крестьянин увидел некросаванта, висящего вниз головой.
this.uc_necro_coven_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Talker = null, Town = null },
	function create()
	{
		this.m.ID = "event.uc_necro_coven";
		this.m.Title = ::UndeadCurse.L("The Coven", "Шабаш", "女巫集会");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Barking dogs and wild shouting wake you in the middle of the night. Superstitious peasants from %town% have come calling at your camp. A whole mob with pitchforks and torches. At its head — the old miller.\n\n“Warlocks! A coven!” he bellows, jabbing a finger at the nearest oak. “We saw everything! One of yours was hanging upside down from a branch!”\n\nThe peasants mean business. The village knows for certain: warlocks have camped at its edge and are holding their unholy sabbath.\n\n%necro% steps forward, coughing awkwardly. “That was me on watch,” he admits. “Stretching my back. My lower back went stiff, so I...”}", "[img]gfx/ui/events/event_26.png[/img]{Лай собак и дикие крики поднимают вас среди ночи. К вашему лагерю наведались суеверные крестьяне из %town%. Целая толпа с вилами и факелами. Впереди — старый мельник.\n\n— Колдуны! Шабаш! — орет он, тыча пальцем в сторону ближайшего дуба. — Мы всё видели! Один из ваших свисал с ветки вниз головой!\n\nКрестьяне настроены решительно. Деревня твёрдо знает: у околицы встали колдуны и справляют свой нечистый шабаш.\n\n%necro% выходит вперёд, неловко покашливая. «Это я в дозоре стоял, — признаётся он. — Спину разминал. Поясница затекла, ну вот я и...»}", "[img]gfx/ui/events/event_26.png[/img]{半夜里，犬吠声和狂乱的叫喊把你惊醒。来自%town%的迷信农民找上了你们的营地。一大群人手持干草叉和火把，为首的是老磨坊主。\n\n“巫师！他们在举行集会！”他大声嚷嚷，指着最近的一棵橡树。“我们全都看见了！你们有个人倒挂在树枝上！”\n\n农民们来势汹汹。村里人深信不疑：巫师就在村边扎营，正在举行邪恶的仪式。\n\n%necro%尴尬地咳了两声，走上前来。“当时是我在守夜，”他承认道，“我只是活动一下背。腰僵住了，所以我就……”}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“%talker%, go to the village and explain things to them.”", "«%talker%, сходи в деревню, объясни людям».", "“%talker%，你去村里跟他们解释清楚。”"), function getResult( _event ) { return ::Math.rand(1, 100) <= 50 ? "Explain" : "ExplainFail"; } },
				{ Text = ::UndeadCurse.L("“Strike camp. Let them think what they like.”", "«Сворачиваем лагерь. Пусть думают что хотят».", "“收拾营地。随他们怎么想吧。”"), function getResult( _event ) { return "Leave"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Necro.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Explain",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%talker% heads to the village and patiently explains to every curious soul: there's no coven, one of the men just has a bad back. The peasants seem to believe him. At least they're no longer hostile.\n\nAs they part, the miller advises “the one with the back” to see a wise woman.}", "[img]gfx/ui/events/event_26.png[/img]{%talker% отправляется в деревню и терпеливо объясняет каждому любопытствующему: никакого шабаша, просто у одного из братьев больная спина. Крестьяне, кажется, верят. По крайней мере, они уже не враждебны.\n\nНа прощание мельник советует «этому, со спиной» показаться знахарке.}", "[img]gfx/ui/events/event_26.png[/img]{%talker%前往村庄，耐心地向每个好奇的人解释：根本没有什么巫师集会，只是队伍里有人腰不好。农民似乎相信了他的话，至少不再抱有敌意。\n\n分别时，磨坊主建议“那个腰不好的家伙”去找女巫婆看看。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Disaster averted.", "Обошлось.", "虚惊一场。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Talker.improveMood(0.5, ::UndeadCurse.L("Smoothed things over with the village", "Уладил дело с деревней", "缓和了与村民的关系"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Talker));
			}
		});

		this.m.Screens.push({
			ID = "ExplainFail",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%talker% returns an hour later, plastered with rotten turnips. “They didn't buy it,” he reports curtly. From %town% comes the ringing of bells and someone suggesting they send for a witch hunter.}", "[img]gfx/ui/events/event_26.png[/img]{%talker% возвращается через час, облепленный гнилой репой. «Не поверили», — коротко сообщает он. Из %town% доносится колокольный звон и чьё-то предложение звать охотника на ведьм.}", "[img]gfx/ui/events/event_26.png[/img]{一个小时后，%talker%回来了，身上沾满了腐烂的萝卜。“他们不信，”他简短地报告道。%town%方向传来钟声，还有人提议派人去请猎巫人。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Time to go.", "Пора уходить.", "该走了。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, -6, ::UndeadCurse.L("Rumors of a warlocks' coven", "Слухи о шабаше колдунов", "关于巫师集会的流言"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have worsened greatly", " сильно ухудшились", "的关系大幅恶化") });
				_event.m.Talker.worsenMood(0.5, ::UndeadCurse.L("Pelted with rotten turnips", "Закидали гнилой репой", "被腐烂的萝卜砸中"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Talker));
			}
		});

		this.m.Screens.push({
			ID = "Leave",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The company breaks camp under hostile stares. The rumor of a warlocks' coven, of course, follows you — growing ever more colorful along the way. By tomorrow everyone knows there were a dozen warlocks, hanging from every oak.\n\n%necro% rubs his lower back in silence the whole way.}", "[img]gfx/ui/events/event_26.png[/img]{Отряд снимается с места под враждебными взглядами. Слух о шабаше колдунов, разумеется, идёт за вами следом — и обрастает новыми живописными подробностями. К завтрашнему дню все знают, что колдунов здесь была целая дюжина и висели они на каждом дубе.\n\n%necro% всю дорогу молча трёт поясницу.}", "[img]gfx/ui/events/event_26.png[/img]{队伍在敌视的目光中拔营离开。关于巫师集会的流言自然也跟着你们一路传播，而且越传越离谱。到了明天，所有人都知道这里曾有十几个巫师，倒挂在每一棵橡树上。\n\n%necro%一路沉默不语，只是不停地揉着自己的腰。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A back is serious business. But next time, stretch on the ground.", "Спина — дело серьёзное. Но в следующий раз делай разминку на земле.", "腰可不是小事。不过下次活动身体，记得在地上做。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, -3, ::UndeadCurse.L("Rumors of a warlocks' coven", "Слухи о шабаше колдунов", "关于巫师集会的流言"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have worsened", " ухудшились", "的关系恶化") });
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		if (::World.getTime().IsDaytime) return;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local town = ::UndeadCurse.getNearbySettlement(5, @(s) !s.isMilitary());
		local living = ::UndeadCurse.getLivingBros();
		if (necro.len() == 0 || town == null || living.len() == 0) return;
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
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("the village", "деревни", "村庄")]);
	}
	function onClear() { this.m.Necro = null; this.m.Talker = null; this.m.Town = null; }
});
