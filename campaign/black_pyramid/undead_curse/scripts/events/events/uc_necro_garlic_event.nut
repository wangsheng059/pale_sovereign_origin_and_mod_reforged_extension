// «Чесночная неделя»: шутник проверяет слухи и добавляет чеснок во всю еду.
this.uc_necro_garlic_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Joker = null },
	function create()
	{
		this.m.ID = "event.uc_necro_garlic";
		this.m.Title = ::UndeadCurse.L("Garlic Week", "Чесночная неделя", "大蒜周");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%joker% has decided to test the old tales about vampires. For a whole week there's garlic floating in every stew, every flatbread, even the beer. A lot of garlic.\n\n%necro% doesn't eat, so he couldn't care less. But the whole company reeks of garlic now: it wafts out of every tent. %necro% no longer comes near the fire and, it seems, doesn't even go into the tents. Can he actually smell it?\n\n“It works!” %joker% crows.}", "[img]gfx/ui/events/event_26.png[/img]{%joker% решил проверить старые байки про вампиров. Неделю подряд в каждой похлёбке, каждой лепёшке и даже в пиве плавает чеснок. Много чеснока.\n\n%necro% не ест, поэтому ему всё равно. Зато чесноком пахнет весь отряд: им теперь несёт из каждой палатки. %necro% больше не подходит к костру и кажется, даже не заходит в палатки. Интересно, он слышит запах?\n\n«Работает!» — торжествует %joker%.}", "[img]gfx/ui/events/event_26.png[/img]{%joker%决定验证那些关于吸血鬼的古老传闻。整整一周，每锅炖菜、每张烤饼，甚至啤酒里都漂着大蒜——而且放得相当多。\n\n%necro%不吃东西，所以本来可以毫不在意。但现在整支队伍都臭气熏天，每顶帐篷里都弥漫着蒜味。%necro%不再靠近篝火，似乎连帐篷也不进了。他居然真的闻得到吗？\n\n“有效！”%joker%得意地欢呼。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“%joker%, you're scrubbing pots for a week.”", "«%joker%, неделю чистишь котлы»", "“%joker%，接下来一周的锅都归你刷。”"), function getResult( _event ) { return "Punish"; } },
				{ Text = ::UndeadCurse.L("“Now we know the truth...”", "«Теперь мы знаем правду...»", "“现在我们知道真相了……”"), function getResult( _event ) { return "Accept"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Joker.getImagePath());
				this.Characters.push(_event.m.Necro.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "Punish",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{For a week %joker% scrubs garlic out of the pots. The smell fades. %necro% takes his seat by the common fire again.}", "[img]gfx/ui/events/event_26.png[/img]{%joker% неделю отскребает котлы от чеснока. Запах выветривается. %necro% снова садится у общего костра.}", "[img]gfx/ui/events/event_26.png[/img]{接下来一周，%joker%都在卖力地把锅里的蒜味刷掉。气味终于渐渐散去，%necro%也重新坐回公共篝火旁。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("The joke's over.", "Шутки кончились.", "玩笑到此为止。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Joker.worsenMood(0.75, ::UndeadCurse.L("Scrubbed pots for a prank", "Чистил котлы за шутку", "恶作剧的代价是刷锅"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Joker));
				_event.m.Necro.improveMood(0.5, ::UndeadCurse.L("The captain stood up for him", "Капитан заступился", "队长替他出头"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});

		this.m.Screens.push({
			ID = "Accept",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The week passes in a thick cloud of garlic. The company is amused; %necro% suffers in silence.}", "[img]gfx/ui/events/event_26.png[/img]{Неделя проходит в густом чесночном облаке. Отряд потешается, %necro% страдает молча.}", "[img]gfx/ui/events/event_26.png[/img]{整整一周，队伍都笼罩在浓烈的蒜味之中。大家觉得十分有趣，只有%necro%默默忍受着这一切。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Science demands sacrifice.", "Наука требует жертв.", "科学总要付出代价。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Necro.worsenMood(0.75, ::UndeadCurse.L("A week in a cloud of garlic", "Неделя в чесночном облаке", "在大蒜气味中熬过一周"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, 0.25, ::UndeadCurse.L("A strange garlic experiment", "Странный чесночный опыт", "奇怪的大蒜实验"), 3);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local living = ::UndeadCurse.getLivingBros();
		if (necro.len() == 0 || living.len() == 0) return;
		this.m.Necro = ::MSU.Array.rand(necro);
		this.m.Joker = ::MSU.Array.rand(living);
		this.m.Score = 5;
	}
	function onPrepare() { if (this.m.Necro == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.Necro.getName()]);
		_vars.push(["joker", this.m.Joker.getName()]);
	}
	function onClear() { this.m.Necro = null; this.m.Joker = null; }
});
