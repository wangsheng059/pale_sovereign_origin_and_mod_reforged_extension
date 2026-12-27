// «Серебро на шее»: охотник на ведьм не может спать рядом с проклятым.
this.uc_campfire_witchhunter_event <- this.inherit("scripts/events/event", {
	m = { Cursed = null, Hunter = null, Wine = null },

	function create()
	{
		this.m.ID = "event.uc_campfire_witchhunter";
		this.m.Title = ::UndeadCurse.L("Silver at the Throat", "Серебро на шее", "喉间的银饰");
		this.m.Cooldown = 20.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Steel rings out by the fire in the night. %hunter% stands over %cursed% with a bared dagger, the silver amulet at his throat glinting in the firelight.\n\n“You're an abomination,” %hunter% hisses. “I've put down at least a dozen of your kind.”\n\n%cursed% doesn't move and regards the man with indifference. The whole camp waits to hear what you'll say.}", "[img]gfx/ui/events/event_26.png[/img]{Ночью у костра звенит сталь. %hunter% стоит над %cursed% с обнажённым кинжалом, серебряный амулет на его шее поблёскивает в пламени костра.\n\n«Ты нечисть, — цедит %hunter% — Я исстребил не меньше десятка таких как ты».\n\n%cursed% не шевелится и равнодушно смотрит на человека. Весь лагерь ждёт, что ты скажешь.}", "夜里，营火旁响起金属碰撞声。%hunter%手持出鞘的匕首，站在%cursed%面前；他喉间的银质护符在火光下闪闪发亮。\n\n“你这怪物，”%hunter%嘶声说道，“我至少收拾过十几个你这样的东西。”\n\n%cursed%纹丝不动，冷漠地看着这个人。整个营地都在等你开口。"),
			Image = "", List = [], Characters = [], Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Hunter.getImagePath());
				this.Characters.push(_event.m.Cursed.getImagePath());
				this.Options = [
					{ Text = ::UndeadCurse.L("“Stand down. %cursed% is one of us. Put the knife away.”", "«Отставить. %cursed% один из нас. Убери нож».", "“住手。%cursed%是我们的人。把刀收起来。”"), function getResult( _event ) { return "Defend"; } },
					{ Text = ::UndeadCurse.L("“Test him. But nothing stupid.”", "«Проверь его. Но без глупостей».", "“可以考验他，但不许做蠢事。”"), function getResult( _event ) { return "Test"; } }
				];
				if (_event.m.Wine != null)
					this.Options.push({ Text = ::UndeadCurse.L("Send them to opposite corners and roll out a cask of wine.", "Развести их по разным углам и выкатить бочонок вина.", "把他们安排到营地两头，再搬出一桶酒。"), function getResult( _event ) { return "Wine"; } });
			}
		});

		this.m.Screens.push({
			ID = "Defend",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%hunter% slowly sheathes his dagger, never taking his eyes off %cursed%.\n\n“When he eats someone, captain, remember this night.”}", "[img]gfx/ui/events/event_26.png[/img]{%hunter% медленно убирает кинжал в ножны, не сводя глаз с %cursed%.\n\n«Когда он кого-нибудь сожрёт, капитан, вспомни этот вечер».}", "%hunter%慢慢将匕首收入鞘中，目光始终没有离开%cursed%。\n\n“等他哪天吃了人，队长，记住今晚发生的事。”"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("I'll remember.", "Я запомню.", "我会记住的。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local hunter = _event.m.Hunter;
				this.Characters.push(hunter.getImagePath());
				if (::Math.rand(1, 100) <= 5)
				{
					this.List.push({ id = 13, icon = "ui/icons/kills.png", text = hunter.getName() + ::UndeadCurse.L(" didn't wait around and left the company", " не стал ждать и покинул отряд", "没有再待下去，离开了队伍") });
					hunter.getItems().transferToStash(::World.Assets.getStash());
					::World.getPlayerRoster().remove(hunter);
					return;
				}
				hunter.worsenMood(1.5, ::UndeadCurse.L("The captain protects an abomination", "Капитан защищает нечисть", "队长竟然袒护怪物"));
				this.List.push(::UndeadCurse.moodLine(hunter));
			}
		});

		this.m.Screens.push({
			ID = "Test",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The hunter's test proves no small affair: silver, salt, fire and a great many unpleasant questions. %cursed% endures it all in silence.\n\nToward morning %hunter% steps back, wiping his hands. “I believe him. He's holding his bloodlust in check. For now.” For a while, the camp grows quieter.}", "[img]gfx/ui/events/event_26.png[/img]{Проверка охотника оказывается непростым делом: серебро, соль, огонь и много неприятных вопросов. %cursed% всё терпит молча.\n\nПод утро %hunter% отходит, вытирая руки. «Я ему верю. Он сдерживает свою жажду крови. Пока что». В лагере на время становится тише.}", "猎人的考验可一点也不轻松：银器、盐、火焰，还有一大堆令人不快的问题。%cursed%默默忍受了这一切。\n\n天快亮时，%hunter%擦着手退到一旁。“我相信他。他正在克制嗜血的冲动——至少目前如此。”营地暂时安静了下来。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Some peace, at least.", "Хоть какое-то спокойствие.", "至少暂时清静了。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local cursed = _event.m.Cursed;
				this.Characters.push(cursed.getImagePath());
				local injury = cursed.addInjury(::Const.Injury.Brawl);
				if (injury != null) this.List.push({ id = 10, icon = injury.getIcon(), text = cursed.getName() + ::UndeadCurse.L(" gains ", " получает ", "获得了") + injury.getNameOnly() });
				cursed.getFlags().set(::UndeadCurse.Const.FlagCampfireCalm, ::World.getTime().Days + 30);
			}
		});

		this.m.Screens.push({
			ID = "Wine",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{You seat them at opposite ends of the camp and roll out a cask. By midnight %hunter% is loudly telling the story of how he once burned the wrong warlock, and %cursed% politely pretends to drink.}", "[img]gfx/ui/events/event_26.png[/img]{Ты рассаживаешь их по разным концам лагеря и выкатываешь бочонок. К полуночи %hunter% уже громко рассказывает, как однажды сжёг не того колдуна, а %cursed% вежливо делает вид, что пьёт.}", "你让两人坐在营地两端，并搬来一桶酒。到了午夜，%hunter%已经大声讲起自己曾经烧错巫师的故事，而%cursed%则礼貌地假装喝酒。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Until next time.", "До следующего раза.", "下次再说吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				this.List.push({ id = 10, icon = "ui/items/" + _event.m.Wine.getIcon(), text = ::UndeadCurse.L("Drunk: ", "Выпито: ", "喝掉：") + _event.m.Wine.getName() });
				::World.Assets.getStash().remove(_event.m.Wine);
				_event.m.Hunter.improveMood(0.5, ::UndeadCurse.L("Had a good drink", "Хорошо выпил", "痛快地喝了一场"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Hunter));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local today = ::World.getTime().Days;
		local cursed = ::UndeadCurse.getCursedBros().filter(@(_, _b) !_b.getFlags().has(::UndeadCurse.Const.FlagCampfireCalm)
			|| _b.getFlags().getAsInt(::UndeadCurse.Const.FlagCampfireCalm) < today);
		local hunters = ::UndeadCurse.getBrosWithBackground(["background.witchhunter"]);
		if (cursed.len() == 0 || hunters.len() == 0) return;
		this.m.Cursed = ::MSU.Array.rand(cursed);
		this.m.Hunter = ::MSU.Array.rand(hunters);
		this.m.Score = 10;
	}

	function onPrepare()
	{
		if (this.m.Cursed == null) this.onUpdateScore();   // для отладочного запуска
		this.m.Wine = ::UndeadCurse.findStashItem(["supplies.wine", "supplies.beer", "supplies.mead", "supplies.preserved_mead"]);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["cursed", this.m.Cursed.getName()]);
		_vars.push(["hunter", this.m.Hunter.getName()]);
	}

	function onClear() { this.m.Cursed = null; this.m.Hunter = null; this.m.Wine = null; }
});
