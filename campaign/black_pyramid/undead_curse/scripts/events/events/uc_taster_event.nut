// «Дегустатор»: мясник обижен, что мертвец не ест его стряпню.
this.uc_taster_event <- this.inherit("scripts/events/event", {
	m = { Undead = null, Cook = null },

	function create()
	{
		this.m.ID = "event.uc_taster";
		this.m.Title = ::UndeadCurse.L("The Taster", "Дегустатор", "试毒人");
		this.m.Cooldown = 40.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%cook% slams a bowl of stew down in front of %undead%.\n\n“I stood over that pot all day. The whole company eats and praises it. And you? Not a single spoonful. Too good for my cooking, are you?”\n\n%undead% slowly lowers his gaze to the bowl. Steam rises from the stew. %undead% doesn't breathe, so he can't smell it. The company falls silent and waits.}", "[img]gfx/ui/events/event_26.png[/img]{%cook% с грохотом ставит перед %undead% миску похлёбки.\n\n«Я весь день стоял у котла. Весь отряд ест и нахваливает. А ты? Ни ложки не взял. Брезгуешь, значит?»\n\n%undead% медленно опускает взгляд на миску. Над похлёбкой поднимается пар. %undead% не дышит, поэтому запаха не чувствует. Отряд затихает и ждёт.}", "[img]gfx/ui/events/event_26.png[/img]{厨子把一碗炖汤重重地放到%undead%面前。\n\n“我守着这口锅忙了一整天。全队都吃得赞不绝口。你呢？一勺都不肯尝。是嫌我的手艺配不上你吗？”\n\n%undead%慢慢低头看向碗里的汤。热气袅袅升起。%undead%已经不需要呼吸，自然也闻不到香味。佣兵团顿时安静下来，全都等着看他如何回应。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Eat. Don't insult the cook.”", "«Ешь. Не обижай повара».", "“吃吧，别不给厨子面子。”"), function getResult( _event ) { return "Eat"; } },
				{ Text = ::UndeadCurse.L("“A dead man has no use for food. But he makes a fine taster — poison won't kill him.”", "«Мертвецу еда ни к чему. Зато он отличный дегустатор — от яда не помрёт».", "“死人用不着吃饭，不过倒是个好试毒人——毒药也毒不死他。”"), function getResult( _event ) { return "Taster"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Cook.getImagePath());
				this.Characters.push(_event.m.Undead.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "Eat",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%undead% takes a spoon, leans over the pot, scoops, and sends the spoon to where a mouth used to be. The stew passes straight through and splashes back into the pot — along with something small and wriggling.\n\n%cook% stares at %undead%, dumbfounded. Then, without a word, he tips the whole pot into the bushes.}", "[img]gfx/ui/events/event_26.png[/img]{%undead% берет ложку, наклоняется над котлом, черпает и отправляет ложку туда, где когда-то был рот. Похлёбка проходит насквозь и с плеском возвращается в котёл — вместе с чем-то мелким и шевелящимся.\n\n%cook% ошарашенно смотрит на %undead%. Потом молча выливает весь котёл в кусты.}", "[img]gfx/ui/events/event_26.png[/img]{%undead%拿起勺子，俯身探向锅里，舀起一勺汤，送到那张早已不复存在的嘴边。汤汁直接穿过身体，啪地一声落回锅里，还带回了某种小小的、正在蠕动的东西。\n\n%cook%目瞪口呆地看着%undead%。随后他一言不发，把整锅汤倒进了灌木丛。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Hardtack for supper tonight.", "Сегодня ужинаем сухарями.", "今晚晚饭吃硬面包。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				this.Characters.push(_event.m.Cook.getImagePath());
				_event.m.Cook.worsenMood(1.0, ::UndeadCurse.L("A dead man ruined his cooking", "Его стряпню испортил мертвец", "死人毁了他的手艺"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Cook));
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(_event.m.Cook), this, -0.25, ::UndeadCurse.L("Supper went into the bushes", "Ужин вылили в кусты", "晚饭全倒进了灌木丛"), 3);
			}
		});

		this.m.Screens.push({
			ID = "Taster",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The company roars with laughter. %cook% frowns at first, but he warms to the idea: from now on, every suspicious cask of wine and every looted ham gets tasted by %undead% first.\n\n“If he doesn't get sick, it isn't poisoned,” %cook% explains to the recruits. Someone reasonably points out that %undead% has been dead for quite a while. %cook% waves him off: “Don't distract me from my work!”}", "[img]gfx/ui/events/event_26.png[/img]{Отряд хохочет. %cook% поначалу хмурится, но идея ему нравится: теперь каждую подозрительную бочку вина и каждый трофейный окорок сперва пробует %undead%.\n\n«Если ему не плохеет — значит, не отравлено», — объясняет %cook% новобранцам. Кто-то резонно замечает, что %undead% уже давно мёртв. %cook% отмахивается: «Не отвлекайте меня от работы!»}", "[img]gfx/ui/events/event_26.png[/img]{佣兵团顿时哄堂大笑。%cook%起初皱着眉头，但很快也觉得这主意不错：从今往后，每一桶可疑的葡萄酒、每一条缴获的火腿，都先让%undead%尝一口。\n\n“他没事，就说明没毒。”%cook%向新兵解释。有人合理地提醒他，%undead%早就死了。%cook%挥手打断他：“别妨碍我干活！”}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Finally he's of some use around camp.", "Наконец-то от него польза на привале.", "他总算在营地里派上用场了。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				this.Characters.push(_event.m.Undead.getImagePath());
				_event.m.Cook.improveMood(1.0, ::UndeadCurse.L("Found a job for the dead man", "Нашёл мертвецу дело", "给死人找了份差事"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Cook));
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(_event.m.Cook), this, 0.25, ::UndeadCurse.L("Had a laugh by the fire", "Посмеялся у костра", "围着篝火笑了一场"), 3);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local undead = ::UndeadCurse.getFormBros();
		local cooks = ::UndeadCurse.getBrosWithBackground(["background.butcher"]);
		if (undead.len() == 0 || cooks.len() == 0) return;
		this.m.Undead = ::MSU.Array.rand(undead);
		this.m.Cook = ::MSU.Array.rand(cooks);
		this.m.Score = 6;
	}

	function onPrepare() { if (this.m.Undead == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["undead", this.m.Undead.getName()]);
		_vars.push(["cook", this.m.Cook.getName()]);
	}
	function onClear() { this.m.Undead = null; this.m.Cook = null; }
});
