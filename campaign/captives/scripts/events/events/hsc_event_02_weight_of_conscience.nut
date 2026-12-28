// 事件 2：良心的重量 / The Weight of a Conscience
// 冷却 25 天；仓库奴隶 ≥ 1，且队内有人在意的背景（僧侣、誓约者、十字军……）。
this.hsc_event_02_weight_of_conscience <- this.inherit("scripts/events/event", {
	m = {
		Bro = null,
		Captives = 0,
		Cost = 0
	},

	function create()
	{
		this.m.ID = "event.hsc_weight_of_conscience";
		this.m.Title = "良心的重量";
		this.m.Cooldown = 20.0 * this.World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				_event.prepare();

				local bro = _event.m.Bro;
				local cost = _event.m.Cost;
				local diff = 60 + _event.m.Captives * 5;
				local L = ::HumanSlaveCapture.L;

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				this.Text = L("[img]gfx/ui/events/event_26.png[/img]{" + bro.getName() + "一直等到火堆边只剩几个人，才开口。他没有提高声音，只是把手里的木片丢进火里，说：「我们把人锁在仓库里，然后卖他们。」\n\n有人应了一句：至少他们吃得饱，不用在矿里烂掉。" + bro.getName() + "点头，说这可能是真的，然后问：那我们和买他们的人，有什么不一样？\n\n火堆噼啪响了两声。没有人接话。你可以把这件事压下去，但压下去的东西不会消失。}",
					"[img]gfx/ui/events/event_26.png[/img]{" + bro.getName() + " waits until only a few are left by the fire before he speaks. He doesn't raise his voice. He drops his stick into the flames and says: \"We keep men chained in a storehouse. Then we sell them.\"\n\nSomeone answers that at least they eat, that they aren't rotting in a mine somewhere. " + bro.getName() + " nods, allows that it may be true, and asks: then what makes us different from the men who buy them?\n\nThe fire pops twice. Nobody answers. You can put a thing like that down, but what you put down doesn't go away.}");

				if (::HumanSlaveCapture.canAfford(cost))
				{
					this.Options.push({
						Text = L("发饷安抚（" + cost + " 克朗）。", "Pay him off (" + cost + " crowns)."),
						function getResult( _event )
						{
							return "Pay";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]发饷安抚（" + cost + " 克朗，金币不足）。[/color]", "[color=#8a8a8a]Pay him off (" + cost + " crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				this.Options.push({
					Text = L("跟他讲道理（决心判定，难度 " + diff + "）。", "Argue it through (Resolve check, difficulty " + diff + ")."),
					function getResult( _event )
					{
						return "Discuss";
					}
				});

				this.Options.push({
					Text = L("让他闭嘴。", "Tell him to shut up."),
					function getResult( _event )
					{
						return "ShutUp";
					}
				});

				this.Options.push({
					Text = L("放走一名奴隶。", "Free one of them."),
					function getResult( _event )
					{
						return "FreeOne";
					}
				});
			}
		});

		// 发饷安抚
		this.m.Screens.push({
			ID = "Pay",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local cost = _event.m.Cost;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你从钱袋里数出克朗，一枚一枚按在他手里。「这不是买你的沉默，」你说，「这是买你今晚睡得着。」\n\n他看着手里的钱，很久没有说话，最后把它收进怀里。第二天早上，他照常磨刀，也照常去仓库门口看了一眼——只是看了一眼，没有再说别的。}",
					"[img]gfx/ui/events/event_26.png[/img]{You count crowns out of the purse and press them into his hand, one at a time. \"This isn't buying your silence,\" you say. \"It's buying you a night's sleep.\"\n\nHe looks at the money for a long moment, then puts it away. In the morning he sharpens his knife as always, and glances at the storehouse door as always. Just a glance. Nothing more.}");

				::HumanSlaveCapture.payMoney(cost);
				::HumanSlaveCapture.addCalm(bro, 10);
				::HumanSlaveCapture.changeMood(bro, 5, L("战团给了他一笔安抚的饷", "the company paid him to keep his peace"));

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]" + cost + "[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]" + cost + "[/color] crowns")
				});

				this.List.push({
					id = 10,
					icon = "ui/traits/trait_icon_39.png",
					text = L(bro.getName() + " 获得了状态「心安」（决心 +10，10 天）", bro.getName() + " gains \"At Peace\" (Resolve +10, 10 days)")
				});
			}
		});

		// 讲道理
		this.m.Screens.push({
			ID = "Discuss",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				local success = ::HumanSlaveCapture.resolveCheck(bro, 60 + _event.m.Captives * 5);

				if (success)
				{
					this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你说了很久。说这支战团不靠劫掠村庄活着，说那些人有面包吃、有伤能治，说世道本来就是这样，能做的只有让人少死一点。\n\n" + bro.getName() + "听完，把火堆拨了拨，说：「也许你说得对。」他没有笑，但也没有再问下去。第二天他去了仓库，把水桶提到每个人手边。}",
						"[img]gfx/ui/events/event_26.png[/img]{You talk for a long time. You tell him this company doesn't live by burning villages. That these men get bread, and a surgeon when they're hurt. That the world is what it is, and the most anyone can do is let fewer of them die.\n\n" + bro.getName() + " listens, stirs the fire, and says: \"Maybe you're right.\" He doesn't smile, but he doesn't ask again either. The next day he goes to the storehouse and sets a water bucket down beside each of them.}");

					::HumanSlaveCapture.changeCompanyMood(3, L("战团把这件事说开了", "the company talked it through"));

					this.List.push({
						id = 10,
						icon = "ui/icons/morale.png",
						text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你说了很久，但每一句话都被他原样送回来。最后他站起来，说：「你说完了。」然后走了。\n\n第二天他没有再提这件事，也没有看你的眼睛。有些话一旦被说出口，就再也塞不回原来的地方。}",
						"[img]gfx/ui/events/event_26.png[/img]{You talk for a long time, and every sentence comes back to you unchanged. Finally he stands up and says: \"You're done.\" Then he walks away.\n\nThe next day he doesn't mention it, and he doesn't meet your eye. Some things, once said out loud, can't be put back where they were.}");

					::HumanSlaveCapture.changeMood(bro, -10, L("被战团驳回了良心上的质问", "his question of conscience was brushed aside"));

					this.List.push({
						id = 10,
						icon = "ui/icons/morale.png",
						text = L(bro.getName() + " 士气 [color=" + this.Const.UI.Color.NegativeEventValue + "]-10[/color]", bro.getName() + "'s morale [color=" + this.Const.UI.Color.NegativeEventValue + "]-10[/color]")
					});

					if (::Math.rand(1, 100) <= 25)
					{
						::HumanSlaveCapture.addGuilt(bro, 10);

						this.List.push({
							id = 10,
							icon = "ui/traits/trait_icon_87.png",
							text = L(bro.getName() + " 获得了状态「内疚」（决心 -10，10 天）", bro.getName() + " gains \"Guilt\" (Resolve -10, 10 days)")
						});
					}
				}
			}
		});

		// 警告闭嘴
		this.m.Screens.push({
			ID = "ShutUp",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				local left = false;
				local level = 1;

				try { level = bro.getLevel(); } catch (e) { level = 1; }

				if (level >= 8)
				{
					this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你说这个话题到此为止。" + bro.getName() + "看着你，看了很久，然后说他明白。\n\n他确实明白——明白自己在这支战团里的分量，也明白再说下去会失去什么。从那天起他照常出刀，只是话更少了。}",
						"[img]gfx/ui/events/event_26.png[/img]{You say the subject is closed. " + bro.getName() + " looks at you for a long moment, then says he understands.\n\nHe does understand — what he's worth to this company, and what saying more would cost him. From that day he swings his blade as always. He just talks less.}");

					::HumanSlaveCapture.changeMood(bro, -15, L("被战团强行压下了良心上的质问", "his question of conscience was forced down"));
				}
				else if (::Math.rand(1, 100) <= 20)
				{
					left = true;

					this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你说这个话题到此为止，语气不容商量。" + bro.getName() + "没有说话，回自己的铺位收拾东西。\n\n天亮时他的位置空了。值夜的人说他往北走了，走得很稳，没有回头。}",
						"[img]gfx/ui/events/event_26.png[/img]{You tell him the subject is closed, in a tone that doesn't invite argument. " + bro.getName() + " says nothing. He goes to his bedroll and packs.\n\nBy dawn his place is empty. The watch says he walked north, steady, without looking back.}");
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你让他闭嘴，语气不容商量。他闭了嘴。\n\n消息还是传开了，营地里没人再提这件事，也没人愿意在火堆边多坐一会儿。}",
						"[img]gfx/ui/events/event_26.png[/img]{You tell him to shut up, in a tone that doesn't invite argument. He shuts up.\n\nWord gets around anyway. No one brings it up again, and no one lingers by the fire.}");

					::HumanSlaveCapture.changeMood(bro, -15, L("被战团强行压下了良心上的质问", "his question of conscience was forced down"));
				}

				::HumanSlaveCapture.changeCompanyMood(-8, L("战团压下了关于奴隶的争论", "the company buried the argument about slaves"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.NegativeEventValue + "]-8[/color]", "Company morale [color=" + this.Const.UI.Color.NegativeEventValue + "]-8[/color]")
				});

				if (left)
				{
					try
					{
						::World.getPlayerRoster().remove(bro);
					}
					catch (e)
					{
					}

					this.List.push({
						id = 10,
						icon = "ui/icons/warning.png",
						text = L(bro.getName() + " 离开了战团", bro.getName() + " left the company")
					});
				}
			}
		});

		// 释放一名奴隶
		this.m.Screens.push({
			ID = "FreeOne",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你什么也没解释，只让人去仓库领一个出来。" + bro.getName() + "亲手解开的锁链，动作很笨，解了两次才解开。\n\n那个奴隶走的时候回头看了一眼，似乎不太明白发生了什么。他对火堆说：「至少今晚这一个。」}",
					"[img]gfx/ui/events/event_26.png[/img]{You don't explain. You send a man to bring one of them out of the storehouse. " + bro.getName() + " works the chain loose himself, clumsily — it takes him two tries.\n\nThe captive looks back once on his way out, as if he isn't sure what just happened. " + bro.getName() + " says to the fire: \"At least this one, tonight.\"");

				local released = ::HumanSlaveCapture.removeCaptives(1, false, true);

				if (released.len() > 0)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/asset_money.png",
						text = L("释放了：" + ::HumanSlaveCapture.getCaptiveSummary(released), "Released: " + ::HumanSlaveCapture.getCaptiveSummaryEN(released))
					});
				}

				::HumanSlaveCapture.changeCompanyMood(8, L("战团为良心放走了一名奴隶", "the company freed a captive for conscience's sake"));
				::HumanSlaveCapture.addCalm(bro, 10);
				::HumanSlaveCapture.changeMood(bro, 5, L("战团听了他的话", "the company listened to him"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color]")
				});

				this.List.push({
					id = 10,
					icon = "ui/traits/trait_icon_39.png",
					text = L(bro.getName() + " 获得了状态「心安」（决心 +10，10 天）", bro.getName() + " gains \"At Peace\" (Resolve +10, 10 days)")
				});
			}
		});

		// 金币不足
		this.m.Screens.push({
			ID = "NoMoney",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "再想想。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("再想想。", "Think about it.");

				this.Text = L("[img]gfx/ui/events/event_26.png[/img]{你伸手去摸钱袋，摸到的是空的。他看了看你的手，什么也没说。\n\n有些问题不能用钱回答，但没钱的时候，连别的回答都说不出口。}",
					"[img]gfx/ui/events/event_26.png[/img]{You reach for the purse and find it empty. He watches your hand and says nothing.\n\nSome questions can't be answered with money. But without money, you can't answer them any other way either.}");
			}
		});
	},

	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.countCaptives();

		local candidates = this.getCandidates();

		if (candidates.len() > 0)
		{
			this.m.Bro = candidates[::Math.rand(0, candidates.len() - 1)];
		}
		else
		{
			local all = ::HumanSlaveCapture.getAliveBrothers();

			if (all.len() > 0) this.m.Bro = all[::Math.rand(0, all.len() - 1)];
		}

		local size = ::HumanSlaveCapture.getAliveBrothers().len();

		this.m.Cost = size * 40;
	},

	function getCandidates()
	{
		return ::HumanSlaveCapture.getBrothersWithBackground([
			"monk",
			"priest",
			"oath",
			"crusader",
			"historian",
			"retired_soldier",
			"noble",
			"paladin"
		]);
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("良心的重量", "The Weight of a Conscience");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		if (::HumanSlaveCapture.countCaptives() < 1) return;

		if (this.getCandidates().len() == 0) return;

		this.m.Score = 30;
	},

	function onClear()
	{
		this.m.Bro = null;
		this.m.Captives = 0;
		this.m.Cost = 0;
	}
});
