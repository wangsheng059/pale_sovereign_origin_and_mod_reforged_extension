// «Сквозняк»: ветер свистит сквозь рёбра скелета.
this.uc_skel_draft_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, Mummy = null },

	function create()
	{
		this.m.ID = "event.uc_skel_draft";
		this.m.Title = ::UndeadCurse.L("The Draft", "Сквозняк", "穿堂风");
		this.m.Cooldown = 50.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{A wind picks up in the night. It passes through %skeleton%'s ribs and draws out such a mournful, drawn-out note that the whole camp wakes and reaches for their weapons.\n\nA false alarm. But the vile howl sounds again and again, every time the wind blows.}", "[img]gfx/ui/events/event_26.png[/img]{Ночью поднимается ветер. Он проходит сквозь рёбра %skeleton% и выводит такую тоскливую, протяжную ноту, что весь лагерь просыпается и хватается за оружие.\n\nЛожная тревога. Но мерзкий вой звучит снова и снова, всякий раз, когда дует ветер.}", "[img]gfx/ui/events/event_26.png[/img]{夜里刮起一阵风。风穿过%skeleton%的肋骨，发出一声凄凉而悠长的哀鸣，整个营地都被惊醒，纷纷抓起武器。\n\n虚惊一场。但每当风吹过，那令人厌恶的嚎叫便会再次响起，一遍又一遍。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Wrap him up in rags.”", "«Обмотать его тряпками».", "“用破布把他裹起来。”"), function getResult( _event ) { return "Wrap"; } },
				{ Text = ::UndeadCurse.L("“Let him sleep away from the camp.”", "«Пусть спит подальше от лагеря».", "“让他去营地外睡。”"), function getResult( _event ) { return "Away"; } },
				{ Text = ::UndeadCurse.L("“We'll get used to it. It's almost pretty.”", "«Привыкнем. Это даже красиво».", "“我们会习惯的。这声音甚至有点悦耳。”"), function getResult( _event ) { return "Endure"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Skeleton.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Wrap",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%skeleton% is wrapped in rags from neck to pelvis. The whistling stops. By general agreement, he now looks like an unfinished mummy.%mummy_text%}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton% обматывают тряпками от шеи до таза. Свист стихает. Выглядит он теперь, по общему мнению, как недоделанная мумия.%mummy_text%}", "[img]gfx/ui/events/event_26.png[/img]{大家用破布把%skeleton%从脖子一直缠到骨盆。哨声终于停了。众人一致认为，他现在看起来就像一具没做完的木乃伊。%mummy_text%}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Silence is worth more than beauty.", "Тишина дороже красоты.", "安静比好看重要。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				if (_event.m.Mummy != null)
				{
					_event.m.Mummy.worsenMood(0.5, ::UndeadCurse.L("The skeleton is copying the mummy", "Скелет косит под мумию", "骷髅正在模仿木乃伊"));
					this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
				}
			}
		});

		this.m.Screens.push({
			ID = "Away",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%skeleton% goes off to pass the night under a tree at the very edge of the camp. The whistling now comes from far away and hardly bothers anyone. In the morning %skeleton% returns in a sour mood — solitude doesn't seem to suit him.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton% уходит коротать ночь под дерево на самом краю лагеря. Свист доносится издалека и уже почти не мешает. Утром %skeleton% возвращается недовольным — похоже, одиночество ему не по-душе.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton%走到营地最边缘的一棵树下过夜。现在哨声从远处传来，几乎不再打扰任何人。第二天早上，%skeleton%闷闷不乐地回来——看来他并不适应独处。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("At least the company got some sleep.", "Зато отряд выспался.", "至少大家终于睡了个好觉。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Skeleton.worsenMood(0.5, ::UndeadCurse.L("He was banished to the edge of camp", "Его отселили на край лагеря", "他被赶到了营地边缘"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Skeleton));
			}
		});

		this.m.Screens.push({
			ID = "Endure",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{They don't get used to it. For a couple of nights the company sleeps in fits and starts to the wind's dreary song.}", "[img]gfx/ui/events/event_26.png[/img]{Не привыкают. Пару ночей отряд спит урывками, под заунывную песню ветра.}", "[img]gfx/ui/events/event_26.png[/img]{他们并没有习惯这种声音。接下来的几个夜晚，整个队伍都在风的凄凉歌声中断断续续地睡着。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("They'll get used to it eventually.", "Когда-нибудь привыкнут.", "他们迟早会习惯的。"), function getResult( _event ) { return 0; } }],
			function start( _event ) { ::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, -0.25, ::UndeadCurse.L("The wind howled through a skeleton's ribs", "Ветер выл в рёбрах скелета", "风从骷髅的肋骨间呼啸而过"), 4); }
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local skels = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
		if (skels.len() == 0) return;
		this.m.Skeleton = ::MSU.Array.rand(skels);
		this.m.Score = 4;
	}

	function onPrepare()
	{
		if (this.m.Skeleton == null) this.onUpdateScore();
		local mummies = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		this.m.Mummy = mummies.len() == 0 ? null : ::MSU.Array.rand(mummies);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["mummy_text", this.m.Mummy != null ? "\n\n" + this.m.Mummy.getName() + ::UndeadCurse.L(" watches this with undisguised jealousy. Wraps are his style.", " смотрит на это с нескрываемой ревностью. Бинты — это его стиль.", "正毫不掩饰地投来嫉妒的目光。绷带可是它的风格。") : ""]);
	}

	function onClear() { this.m.Skeleton = null; this.m.Mummy = null; }
});
