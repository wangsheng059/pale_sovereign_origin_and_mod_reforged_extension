// «Летучие мыши»: стая мышей следует за отрядом.
this.uc_necro_bats_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Ratcatcher = null, Meat = null, Coins = 0 },
	function create()
	{
		this.m.ID = "event.uc_necro_bats";
		this.m.Title = ::UndeadCurse.L("Bats", "Летучие мыши", "蝙蝠");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{For a week now a flock of bats has been following the company. By day they hang in the nearest trees, by night they circle over the camp — and they always stay close to %necro%.\n\nFamily, apparently. Family that craps on the supply wagon.}", "[img]gfx/ui/events/event_26.png[/img]{Вот уже неделю за отрядом летит стая летучих мышей. Днём они висят на ближайших деревьях, ночью кружат над лагерем — и всегда держатся поближе к %necro%.\n\nРодня, видимо. Родня, которая гадит на обоз.}", "一群蝙蝠已经跟随佣兵团一周了。白天，它们倒挂在附近的树上；夜晚，它们盘旋在营地上空，而且总是待在%necro%附近。\n\n看来是亲戚。只不过这群亲戚总往补给车上拉屎。"),
			Image = "", List = [], Characters = [], Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Necro.getImagePath());
				this.Options = [];
				if (_event.m.Ratcatcher != null)
					this.Options.push({ Text = ::UndeadCurse.L("“%ratcatcher%, this is your department.”", "«%ratcatcher%, это по твоей части».", "“%ratcatcher%，这事归你管。”"), function getResult( _event ) { return "Ratcatcher"; } });
				this.Options.push({ Text = ::UndeadCurse.L("“%necro%, have a word with your relatives.”", "«%necro%, договорись со своими».", "“%necro%，去跟你的亲戚们谈谈。”"), function getResult( _event ) { return "Deal"; } });
				this.Options.push({ Text = ::UndeadCurse.L("“Let them fly.”", "«Пусть летают».", "“随它们飞吧。”"), function getResult( _event ) { return "Endure"; } });
			}
		});

		this.m.Screens.push({
			ID = "Ratcatcher",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%ratcatcher% smokes the bats out, chases them with nets and uses a few other trapper's tricks of his own. By morning the flock is gone. %ratcatcher% is pleased with himself; %necro% watches the bats go with a touch of sadness.}", "[img]gfx/ui/events/event_26.png[/img]{%ratcatcher% выкуривает мышей дымом, гоняет сетями и применяет ещё какие-то свои ловчие приёмы. К утру стая улетает. %ratcatcher% доволен собой, %necro% смотрит мышам вслед с лёгкой грустью.}", "%ratcatcher%用烟熏蝙蝠、用网驱赶，还使出了几招捕猎者的独门技巧。到了早晨，蝙蝠群终于飞走了。%ratcatcher%对自己的表现颇为得意；%necro%则略带伤感地目送它们离去。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A clean wagon.", "Чистый обоз.", "终于有辆干净的车了。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Ratcatcher.improveMood(1.0, ::UndeadCurse.L("Drove off a flock of bats", "Выгнал стаю летучих мышей", "赶走了一群蝙蝠"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Ratcatcher));
			}
		});

		this.m.Screens.push({
			ID = "Deal",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% goes off into the forest for the whole night. Nobody knows what he talked about with the flock. But the bats no longer foul the wagon — instead, shiny trinkets start turning up outside the captain's tent: coins, buttons, someone's earring.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% уходит в лес на всю ночь. О чём он говорил со стаей, никто не знает. Однако мыши больше не гадят на обоз — зато к палатке капитана начинают приносить блестящие безделушки: монетки, пуговицы, чью-то серьгу.}", "%necro%整晚都待在森林里。没人知道他和蝙蝠群说了些什么。但蝙蝠不再弄脏补给车了，取而代之的是，队长帐篷外开始出现闪闪发亮的小玩意：硬币、纽扣，还有不知谁的耳环。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Now that's diplomacy.", "Вот это дипломатия.", "这才叫外交。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::World.Assets.addMoney(_event.m.Coins);
				this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = ::UndeadCurse.L("You gain [color=", "Получено [color=", "获得[color=") + ::Const.UI.Color.PositiveValue + "]" + _event.m.Coins + ::UndeadCurse.L("[/color] crowns", "[/color] крон", "[/color]克朗") });
				_event.m.Necro.improveMood(0.5, ::UndeadCurse.L("Found common ground with his kin", "Нашёл общий язык с роднёй", "和自己的同类达成了共识"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});

		this.m.Screens.push({
			ID = "Endure",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The bats fly. And crap. Some of the supplies have to be thrown out.}", "[img]gfx/ui/events/event_26.png[/img]{Мыши летают. И гадят. Часть припасов приходится выбросить.}", "蝙蝠继续飞来飞去，也继续拉屎。部分补给不得不扔掉。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Let them fly.", "Пусть летают.", "随它们飞吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local item = _event.m.Meat;
				if (item == null) return;
				local name = item.getName();
				try { local a = item.getAmount(); if (a <= 5) ::World.Assets.getStash().remove(item); else item.setAmount(a - 5); }
				catch (err) { ::World.Assets.getStash().remove(item); }
				this.List.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = ::UndeadCurse.L("Spoiled: ", "Испорчено: ", "变质：") + name });
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		if (necro.len() == 0) return;
		this.m.Necro = ::MSU.Array.rand(necro);
		this.m.Score = 5;
	}
	function onPrepare()
	{
		if (this.m.Necro == null) this.onUpdateScore();
		this.m.Ratcatcher = ::UndeadCurse.pickRandom(::UndeadCurse.getBrosWithBackground(["background.ratcatcher"]));
		this.m.Meat = ::UndeadCurse.findStashFood();
		this.m.Coins = ::Math.rand(20, 60);
	}
	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.Necro.getName()]);
		_vars.push(["ratcatcher", this.m.Ratcatcher != null ? this.m.Ratcatcher.getName() : ""]);
	}
	function onClear() { this.m.Necro = null; this.m.Ratcatcher = null; this.m.Meat = null; }
});
