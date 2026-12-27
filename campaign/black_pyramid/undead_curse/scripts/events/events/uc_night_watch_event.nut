// «Ночная смена»: мертвец не спит и сам встаёт в дозор каждую ночь.
this.uc_night_watch_event <- this.inherit("scripts/events/event", {
	m = { Undead = null, Witness = null },

	function create()
	{
		this.m.ID = "event.uc_night_watch";
		this.m.Title = ::UndeadCurse.L("Night Shift", "Ночная смена", "夜班守卫");
		this.m.Cooldown = 40.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The dead do not sleep. %undead% figured that out in his very first week after the change, and ever since he has taken the night watch himself — every night, without complaint and without relief.\n\nThe company has never slept better. Only %witness% grimly reports in the morning that he woke in the middle of the night and saw %undead% standing over the sleepers, watching them. Just watching. For a long time.\n\n“I was counting,” %undead% explains. “So nobody goes missing.”}", "[img]gfx/ui/events/event_26.png[/img]{Мертвецы не спят. %undead% понял это ещё в первую неделю после окончательного превращения и с тех пор сам встаёт в ночной дозор — каждую ночь, без жалоб и без смены.\n\nОтряд высыпается как никогда. Только %witness% утром мрачно сообщает, что проснулся среди ночи и увидел что %undead% стоит над спящими и смотрит на них. Просто смотрит. Долго.\n\n«Я считал, — оправдывается %undead%. — Чтобы никто не пропал».}", "[img]gfx/ui/events/event_26.png[/img]{死人不需要睡觉。%undead%在转变后的第一周就明白了这一点，从那以后，他每晚都会主动值夜，不抱怨，也从不要求换班。\n\n佣兵团从未睡得如此安稳。只有%witness%每天早晨都阴沉着脸报告：自己半夜醒来时，看见%undead%站在熟睡的众人旁边，盯着他们看。就只是盯着看，而且一看就是很久。\n\n“我在清点人数，”%undead%解释道，“免得有人失踪。”}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Let him keep watch. We're sleeping well, aren't we?”", "«Пусть сторожит. Высыпаемся же».", "“就让他守夜吧。我们不是睡得挺好吗？”"), function getResult( _event ) { return "Keep"; } },
				{ Text = ::UndeadCurse.L("“Pair him with someone living. And he watches the road, not us.”", "«Ставим ему в пару живого. И пусть он смотрит на дорогу, а не на нас».", "“给他配个活人搭档。而且让他盯着道路，不是盯着我们。”"), function getResult( _event ) { return "Pair"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Undead.getImagePath());
				this.Characters.push(_event.m.Witness.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "Keep",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The watch stays with the dead man. The men sleep well — though some now sleep with the blanket pulled over their heads.}", "[img]gfx/ui/events/event_26.png[/img]{Дозор остаётся за мертвецом. Братья высыпаются — хотя кое-кто теперь спит, натянув одеяло на голову.}", "[img]gfx/ui/events/event_26.png[/img]{夜间守卫仍由那个死人负责。弟兄们睡得很好——尽管现在有些人睡觉时会把毯子一直拉到头顶。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Sleep is sleep.", "Сон есть сон.", "能睡着就行。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(_event.m.Witness), this, 0.5, ::UndeadCurse.L("Slept like a baby", "Отлично выспался", "睡得像个婴儿一样香"), 3);
				_event.m.Witness.worsenMood(0.75, ::UndeadCurse.L("A dead man watched him sleep", "Мертвец смотрел, как он спит", "一个死人盯着他睡觉"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Witness));
			}
		});

		this.m.Screens.push({
			ID = "Pair",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Now %undead% stands watch with one of the living. His partners are uneasy — but the dead man watches the road, and the men sleep soundly.}", "[img]gfx/ui/events/event_26.png[/img]{Теперь %undead% стоит в дозоре вместе с кем-нибудь из живых. Его напарникам не по себе — зато мертвец смотрит на дорогу, а братья спят спокойно.}", "[img]gfx/ui/events/event_26.png[/img]{如今，%undead%会和一名活人一起站岗。他的搭档们仍然有些不自在，但死人确实只盯着道路，弟兄们也终于能安心睡觉了。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A compromise.", "Компромисс.", "折中办法。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Witness.improveMood(0.5, ::UndeadCurse.L("The dead man was put to proper use", "Мертвеца приставили к делу", "死人终于被安排了正经差事"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Witness));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local undead = ::UndeadCurse.getFormBros();
		if (undead.len() == 0) return;
		this.m.Undead = ::MSU.Array.rand(undead);
		local living = ::UndeadCurse.getLivingBros(this.m.Undead);
		if (living.len() == 0) return;
		this.m.Witness = ::MSU.Array.rand(living);
		this.m.Score = 5;
	}

	function onPrepare() { if (this.m.Undead == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["undead", this.m.Undead.getName()]);
		_vars.push(["witness", this.m.Witness.getName()]);
	}
	function onClear() { this.m.Undead = null; this.m.Witness = null; }
});
