// 事件 1：粮秣与锁链 / Fodder and Chains
// 冷却 20 天；仓库奴隶数 ≥ 3；金钱 < 2000 时权重 ×2。
this.hsc_event_01_fodder_and_chains <- this.inherit("scripts/events/event", {
	m = {
		Captives = 0,
		SupplyCost = 0
	},

	function create()
	{
		this.m.ID = "event.hsc_fodder_and_chains";
		this.m.Title = "粮秣与锁链";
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

				local captives = _event.m.Captives;
				local cost = _event.m.SupplyCost;
				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_01.png[/img]{军需官把账本摊在你面前，每一页都被翻得起了毛边。他指着一行小字念给你听：咸肉、麦粥、水，还有给最壮的那几个多添的一份。\n\n「加了，别的人就闹；不加，最壮的那几个就死。」他翻过一页，「上个月为了让他们安分，鞭子抽断了三根，医生又收了一笔。这笔账，比养一头牛贵。」\n\n营里的兄弟已经有话了——给货物吃白面包，自己啃硬饼子。军需官合上账本，等你决定：" + captives + " 张嘴，每天都要喂。}",
					"[img]gfx/ui/events/event_01.png[/img]{The quartermaster spreads the ledger in front of you. Every page is dog-eared from being turned too often. He reads a line aloud: salt meat, barley mash, water, and an extra portion for the strongest of them.\n\n\"Feed them and the rest start trouble. Don't, and the strong ones die.\" He turns a page. \"Last month I broke three lashes keeping them quiet, and the surgeon charged for his work besides. They cost more to keep than cattle.\"\n\nThe brothers have already noticed — white bread for cargo, hard biscuit for themselves. The quartermaster closes the ledger and waits. " + captives + " mouths, every single day.}");

				if (::HumanSlaveCapture.canAfford(cost))
				{
					this.Options.push({
						Text = L("按人头补给（" + cost + " 克朗）。", "Feed them properly (" + cost + " crowns)."),
						function getResult( _event )
						{
							return "Feed";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]按人头补给（" + cost + " 克朗，金币不足）。[/color]", "[color=#8a8a8a]Feed them properly (" + cost + " crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				this.Options.push({
					Text = L("削减口粮。", "Cut their rations."),
					function getResult( _event )
					{
						return "Cut";
					}
				});

				this.Options.push({
					Text = L("把最弱的两个放走。", "Turn the two weakest loose."),
					function getResult( _event )
					{
						return "ReleaseTwo";
					}
				});

				this.Options.push({
					Text = L("全部放走。", "Let them all go."),
					function getResult( _event )
					{
						return "ReleaseAll";
					}
				});
                ::HumanSlaveCapture.oldOptions(1,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);

		// 按人头补给
		this.m.Screens.push({
			ID = "Feed",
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
				local cost = _event.m.SupplyCost;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_61.png[/img]{你批了条子。当天傍晚，奴隶们的碗里第一次浮起油星，有人把面包掰成小块，一块一块地吃，吃得很慢。\n\n军需官把空袋子抖了抖，什么也没说。夜里没有人闹，锁链也没响。这笔钱花得冤枉，但花得安静。}",
					"[img]gfx/ui/events/event_61.png[/img]{You sign the order. That evening there is fat floating in their bowls for the first time. One of them breaks his bread into small pieces and eats them one at a time, very slowly.\n\nThe quartermaster shakes out the empty sack and says nothing. No one causes trouble that night, and the chains stay quiet. The money was wasted — but it bought silence.}");

				::HumanSlaveCapture.payMoney(cost);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]" + cost + "[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]" + cost + "[/color] crowns")
				});

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_supplies.png",
					text = L("仓库里的 " + _event.m.Captives + " 名奴隶得到了充足的补给", "The " + _event.m.Captives + " captives in the stash are fed properly")
				});
			}
		});

		// 削减口粮
		this.m.Screens.push({
			ID = "Cut",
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
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("把伤的处理一下。", "Have the wounds seen to.");

				this.Text = L("[img]gfx/ui/events/event_24.png[/img]{你让军需官把口粮减半。他说了声「是」，语气里没有半点意外。\n\n后半夜，仓库方向先传来铁链绷紧的声音，接着是喊叫，然后是木箱被撞翻的闷响。兄弟们提着武器冲出去，火把照出一地乱影——有人被打断了肋骨，有人纯粹是挤在人群里挨了拳头。天亮时清点，锁链空了两截。}",
					"[img]gfx/ui/events/event_24.png[/img]{You tell the quartermaster to halve their rations. \"Aye,\" he says, in a tone that suggests he expected nothing else.\n\nPast midnight the chains go taut in the storehouse, then comes shouting, then the dull crash of crates going over. The brothers grab their weapons and run out. Torchlight shows a mess of shadows — a man with broken ribs, a man who simply took a fist in the crowd. By dawn, two lengths of chain hang empty.}");

				local hurt = 0;

				foreach (bro in ::HumanSlaveCapture.getAliveBrothers())
				{
					if (::Math.rand(1, 100) > 30) continue;
					if (::HumanSlaveCapture.addTempInjuries(bro, 1) <= 0) continue;

					hurt++;

					this.List.push({
						id = 10,
						icon = "ui/icons/health.png",
						text = L(bro.getName() + " 在混乱中受伤", bro.getName() + " was hurt in the scuffle")
					});

					try { this.Characters.push(bro.getImagePath()); } catch (e) {}
				}

				if (hurt == 0)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/health.png",
						text = L("没有人受伤，只是没人睡好", "No one was hurt. No one slept either")
					});
				}

				local escaped = ::HumanSlaveCapture.removeCaptives(::Math.rand(1, 2), false, false);

				if (escaped.len() > 0)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/asset_money.png",
						text = L("逃走了 " + escaped.len() + " 名奴隶：" + ::HumanSlaveCapture.getCaptiveSummary(escaped), escaped.len() + " captives slipped away: " + ::HumanSlaveCapture.getCaptiveSummaryEN(escaped))
					});
				}
			}
		});

		// 释放最弱两个
		this.m.Screens.push({
			ID = "ReleaseTwo",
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
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_100.png[/img]{你走到仓库里，挑了两个最瘦的解开锁链，指了指大路的方向。他们不太相信，站着没动，直到你又指了一次。\n\n其中一个走了几步又回头，好像是怕你要把锁链重新扣上。然后两人就消失在雾里。剩下的奴隶看着那个方向，眼神变了些。\n\n消息传得比人快。城门口有人看见了，说这支战团还算有点人味。营地里，兄弟们看你的眼神也松了一分。}",
					"[img]gfx/ui/events/event_100.png[/img]{You walk into the storehouse, pick the two thinnest, and strike their chains. They don't believe it. They don't move, either — not until you point at the road a second time.\n\nOne of them takes a few steps and looks back, as if expecting the irons to close again. Then both are gone into the mist. The rest watch the spot where they vanished, and something in their eyes changes.\n\nWord travels faster than men. Someone at the gate saw it, and says this company still has a little humanity left in it. In camp the brothers look at you a shade easier.}");

				local released = ::HumanSlaveCapture.removeCaptives(2, false, true);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("释放了 " + released.len() + " 名奴隶：" + ::HumanSlaveCapture.getCaptiveSummary(released), "Released " + released.len() + " captives: " + ::HumanSlaveCapture.getCaptiveSummaryEN(released))
				});

				::HumanSlaveCapture.changeCompanyMood(5, L("战团放走了最弱的奴隶", "the company turned the weakest captives loose"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]")
				});

				if (::HumanSlaveCapture.changeTownRelation(2, L("释放了奴隶", "freed captives")))
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+2[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+2[/color]")
					});
				}
			}
		});

		// 全部释放
		this.m.Screens.push({
			ID = "ReleaseAll",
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
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_53.png[/img]{你让人把仓库门打开，把所有锁链一节一节砸断。奴隶们一开始不敢动，直到第一个走出去，剩下的人才跟着涌出去，像水从破口里流走。\n\n军需官站在门口，看着空掉的仓库，长长地吐了口气。他说：「这下账好算了。」\n\n有人在地上留下了几个铜板，说是这些年攒下的，也不知道算赎身钱还是谢礼。兄弟们围着那堆铜板看了很久，谁也没先伸手。}",
					"[img]gfx/ui/events/event_53.png[/img]{You have the storehouse opened and every chain struck apart, link by link. At first none of them dare move. Then the first steps out, and the rest pour after him like water through a breach.\n\nThe quartermaster stands in the doorway, looks at the empty storehouse and lets out a long breath. \"Easier to keep accounts now,\" he says.\n\nSomeone leaves a few coppers on the ground. Savings, maybe, or a ransom, or thanks. The brothers stand around the coins for a long while. No one reaches first.}");

				local released = ::HumanSlaveCapture.removeAllCaptives();
				local coins = released.len() * 20;

				::HumanSlaveCapture.gainMoney(coins);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("释放了 " + released.len() + " 名奴隶", "Released " + released.len() + " captives")
				});

				if (coins > 0)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/asset_money.png",
						text = L("得到了 [color=" + this.Const.UI.Color.PositiveEventValue + "]" + coins + "[/color] 克朗", "Received [color=" + this.Const.UI.Color.PositiveEventValue + "]" + coins + "[/color] crowns")
					});
				}

				::HumanSlaveCapture.changeCompanyMood(10, L("战团释放了所有奴隶", "the company freed every captive"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+10[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+10[/color]")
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

				this.Text = L("[img]gfx/ui/events/event_01.png[/img]{军需官看了看钱袋，又看了看账本，把账本合上了。「那就没法按人头算了，」他说。\n\n你把手按在钱袋上，里面的分量轻得让人难堪。这件事只能先搁着。}",
					"[img]gfx/ui/events/event_01.png[/img]{The quartermaster looks at the purse, then at the ledger, and closes it. \"Then we can't feed them by the head,\" he says.\n\nYou keep your hand on the purse. It feels embarrassingly light. This will have to wait.}");
			}
		});
	},

	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.countCaptives();
		this.m.SupplyCost = this.m.Captives * 60;
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("粮秣与锁链", "Fodder and Chains");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		local captives = ::HumanSlaveCapture.countCaptives();

		if (captives < 3) return;

		local score = 30;

		if (::HumanSlaveCapture.getMoney() < 2000) score = score * 2;

		this.m.Score = score;
	},

	function onClear()
	{
		this.m.Captives = 0;
		this.m.SupplyCost = 0;
	}
});
