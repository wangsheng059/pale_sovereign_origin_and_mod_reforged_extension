// «Кошачий культ»: кошки южного города следуют за мумией.
this.uc_mummy_cats_event <- this.inherit("scripts/events/event", {
	m = { Mummy = null, Slayer = null, Town = null },
	function create()
	{
		this.m.ID = "event.uc_mummy_cats";
		this.m.Title = ::UndeadCurse.L("Cat Cult", "Кошачий культ", "猫群崇拜");
		this.m.Cooldown = 80.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{As the company leaves %town%, a cat starts following %mummy%. Then another. By sunset a whole procession trails the mummy — tabbies, greys, gingers — all gazing at %mummy% with reverence.\n\nAn old local watches them go and shakes his head: in these parts, cats once guarded the tombs. It seems they know something.}", "[img]gfx/ui/events/event_26.png[/img]{Когда отряд выходит из %town%, за %mummy% увязывается кошка. Потом вторая. К закату за мумией следует уже целая процессия — полосатые, серые, рыжие, — все они смотрят на %mummy% с благоговением.\n\nМестный старик, глядя им вслед, качает головой: в этих краях кошки когда-то охраняли гробницы. Похоже, они что-то знают.}", "[img]gfx/ui/events/event_26.png[/img]{队伍离开%town%时，一只猫开始跟着木乃伊。接着又来了一只。到了日落时分，一大群猫已经跟在木乃伊身后——虎斑猫、灰猫、橘猫都有，它们全都满怀敬意地仰望着%mummy%。\n\n一位当地老人望着它们远去，摇了摇头：在这一带，猫曾经守护过墓穴。看来，它们知道些什么。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Fine. Let them come along.”", "«Ладно. Пусть идут с нами».", "“好吧，就让它们跟着吧。”"), function getResult( _event ) { return "Keep"; } },
				{ Text = ::UndeadCurse.L("“Chase them off. We don't need a menagerie.”", "«Прогнать их. Нам не нужен этот зверинец».", "“把它们赶走。我们可不需要一群动物跟着。”"), function getResult( _event ) { return "Shoo"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Mummy.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Keep",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The cats stay with the company. The mice vanish from the wagons overnight. In the evenings %mummy% sits by the fire surrounded by contented cats. %mummy% looks happy.%slayer_text%}", "[img]gfx/ui/events/event_26.png[/img]{Кошки остаются при отряде. Мыши из обоза исчезают за одну ночь. По вечерам %mummy% сидит у костра, вокруг него располагаются довольные кошки. %mummy% выглядит счастливым.%slayer_text%}", "[img]gfx/ui/events/event_26.png[/img]{这些猫留在了队伍里。一夜之间，货车里的老鼠便消失得无影无踪。每天傍晚，%mummy%坐在篝火旁，身边围着一群心满意足的猫。%mummy%看起来很开心。%slayer_text%}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Sacred beasts.", "Священные звери.", "神圣的野兽。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Mummy.improveMood(1.5, ::UndeadCurse.L("Revered by sacred cats", "Его чтут священные кошки", "受到神圣猫群的敬仰"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
				if (_event.m.Slayer != null)
				{
					_event.m.Slayer.worsenMood(0.75, ::UndeadCurse.L("Cats sleep on his trophies", "Кошки спят на его трофеях", "猫睡在他的战利品上"));
					this.List.push(::UndeadCurse.moodLine(_event.m.Slayer));
				}
			}
		});

		this.m.Screens.push({
			ID = "Shoo",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The cats are chased off. They leave reluctantly, looking back at %mummy%. %mummy% looks back at them.}", "[img]gfx/ui/events/event_26.png[/img]{Кошек разгоняют. Они уходят нехотя, оглядываясь на %mummy%. %mummy% оглядывается на них.}", "[img]gfx/ui/events/event_26.png[/img]{猫群被赶走了。它们恋恋不舍地离开，不时回头望向%mummy%。%mummy%也回头看着它们。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("No menagerie.", "Без зверинца.", "不需要动物群。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Mummy.worsenMood(0.5, ::UndeadCurse.L("The sacred cats were chased away", "Прогнали священных кошек", "神圣的猫群被赶走了"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local mummies = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		local town = ::UndeadCurse.getNearbySettlement(4, @(s) s.isSouthern());
		if (mummies.len() == 0 || town == null) return;
		this.m.Mummy = ::MSU.Array.rand(mummies);
		this.m.Town = town;
		this.m.Score = 5;
	}
	function onPrepare()
	{
		if (this.m.Mummy == null) this.onUpdateScore();
		this.m.Slayer = ::UndeadCurse.pickRandom(::UndeadCurse.getBrosWithBackground(["background.beast_slayer"]));
	}
	function onPrepareVariables( _vars )
	{
		_vars.push(["mummy", this.m.Mummy.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("town", "города", "城镇")]);
		_vars.push(["slayer_text", this.m.Slayer != null ? ::UndeadCurse.L("\n\nOnly ", "\n\nОдин ", "\n\n只有") + this.m.Slayer.getName() + ::UndeadCurse.L(" is unhappy: the cats have taken a liking to his trophy pelts and sleep on them all day long.", " недоволен: кошки облюбовали его трофейные шкуры и спят на них целыми днями.", "不高兴：猫群喜欢上了他的战利品毛皮，整天睡在上面。") : ""]);
	}
	function onClear() { this.m.Mummy = null; this.m.Slayer = null; this.m.Town = null; }
});
