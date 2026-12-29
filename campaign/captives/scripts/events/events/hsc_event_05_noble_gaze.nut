// 事件 5：贵族的目光 / The Noble's Gaze
// 冷却 30 天；仓库奴隶 ≥ 3；当前城镇为城堡 / 大城市。
this.hsc_event_05_noble_gaze <- this.inherit("scripts/events/event", {
	m = {
		Town = null,
		Captives = 0
	},

	function create()
	{
		this.m.ID = "event.hsc_noble_gaze";
		this.m.Title = "贵族的目光";
		this.m.Cooldown = 30.0 * this.World.getTime().SecondsPerDay;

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

				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{城门还没进去，一队骑士就横在路中央。领头的人没有下马，只是把缰绳压在鞍上，自上而下看着你们。\n\n「我数过了，」他说，「你们车上锁着的东西，比你们的人还多。」他抬了抬下巴，指向后面那辆盖着草席的货车，「这地方不欢迎把活人当货卖的人。要么你们掉头，要么我把这件事报到城堡里去。」\n\n他的手下有几个人把手放在剑柄上。城墙上有人在看。这不是一句气话，这是一个选择。}",
					"[img]gfx/ui/events/event_65.png[/img]{You don't reach the gate before a column of knights blocks the road. Their leader doesn't dismount. He rests the reins on the saddle and looks down at you.\n\n\"I counted,\" he says. \"You have more of them chained in that cart than you have men.\" He tips his chin at the wagon under the straw. \"This town doesn't welcome men who sell people. Either you turn around, or I take it to the castle.\"\n\nA few of his men put their hands on their sword hilts. Someone on the wall is watching. This isn't a threat. It's a choice.");

				if (::HumanSlaveCapture.canAfford(3000))
				{
					this.Options.push({
						Text = L("贿赂他（3000 克朗）。", "Bribe him (3000 crowns)."),
						function getResult( _event )
						{
							return "Bribe";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]贿赂他（3000 克朗，金币不足）。[/color]", "[color=#8a8a8a]Bribe him (3000 crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				this.Options.push({
					Text = L("据理力争（决心判定，难度 70）。", "Stand your ground (Resolve check, difficulty 70)."),
					function getResult( _event )
					{
						return "Argue";
					}
				});

				this.Options.push({
					Text = L("硬碰硬。", "Draw steel."),
					function getResult( _event )
					{
						return "Fight";
					}
				});

				this.Options.push({
					Text = L("承诺收手。", "Promise to stop."),
					function getResult( _event )
					{
						return "Promise";
					}
				});
                ::HumanSlaveCapture.oldOptions(5,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);
        this.m.Key <- "snow";this.m.Focus <- "";
        ::HumanSlaveCapture.provideFrontOutcome(this);

		// 贿赂
		this.m.Screens.push({
			ID = "Bribe",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "进城。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("进城。", "Enter the town.");

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{你把钱袋递上去。他掂了掂，没有打开看，只是把它交给身后的人，然后说：「你们的车可以进城。别让我再数一次。」\n\n骑士们让开半个身位。进城的时候，他一直在看那辆盖着草席的车。你说不清哪一样更贵：是那袋克朗，还是他那一眼。}",
					"[img]gfx/ui/events/event_65.png[/img]{You hand up the purse. He weighs it without opening it, passes it to the man behind him and says: \"Your cart can go in. Don't make me count again.\"\n\nThe knights open half a file. On the way through the gate he keeps looking at the wagon under the straw. You can't say which was more expensive — the crowns, or that look.}");

				::HumanSlaveCapture.payMoney(3000);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]3000[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]3000[/color] crowns")
				});

				if (::HumanSlaveCapture.changeTownRelation(3, L("打点了拦路的骑士", "bribed the knight who blocked the road")))
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]")
					});
				}
			}
		});

		// 据理力争
		this.m.Screens.push({
			ID = "Argue",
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

				local spokes = ::HumanSlaveCapture.getAliveBrothers();
				local bro = null;

				if (spokes.len() > 0) bro = spokes[::Math.rand(0, spokes.len() - 1)];

				if (bro != null)
				{
					try { this.Characters.push(bro.getImagePath()); } catch (e) {}
				}

				local success = bro == null ? false : ::HumanSlaveCapture.resolveCheck(bro, 70);

				if (success)
				{
					this.Text = L("[img]gfx/ui/events/event_65.png[/img]{" + bro.getName() + "往前走了半步，声音不大，但每一个字都落在石头上。他说这些人不是掳来的，是战场上捡回来的命；说这支战团替这座城清过兽巢，抬走过瘟病死的人；说骑士若要讲法，就先讲全。\n\n领头的人听完，把缰绳一收，让开了路。走的时候他低声说了一句：「你们最好真的是这样。」}",
						"[img]gfx/ui/events/event_65.png[/img]{" + bro.getName() + " steps forward half a pace. His voice isn't loud, but every word lands like a stone. These men weren't taken off the road — they were picked up off battlefields and left to die. This company has cleared beast nests for this town. It has carried out its plague dead. If the knight wants to talk about the law, let him talk about all of it.\n\nThe leader listens, gathers his reins and opens the road. As you pass he says quietly: \"You'd better be what you say you are.\"}");

					::HumanSlaveCapture.changeCompanyMood(5, L("兄弟在骑士面前据理力争", "a brother argued the company's case before the knight"));
					::HumanSlaveCapture.changeTownRelation(2, L("在骑士面前讲清了道理", "made the case before the knight"));

					this.List.push({
						id = 10,
						icon = "ui/icons/morale.png",
						text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]")
					});

					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+2[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+2[/color]")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_65.png[/img]{" + (bro == null ? "有人" : bro.getName()) + "说了很久，越说越快，越说越像在辩解。领头的骑士一句都没有打断，等她说完，才回头对手下说：「搜车。」\n\n他们掀开草席，一个一个数过去，然后把最年轻的两个带走了，说这是「这座城的规矩」。你站在原地，看着他们把人拖进城门。}",
						"[img]gfx/ui/events/event_65.png[/img]{" + (bro == null ? "Someone" : bro.getName()) + " talks for a long time — faster and faster, until it stops sounding like an argument and starts sounding like a defense. The knight doesn't interrupt once. When it's over he turns to his men and says: \"Search the cart.\"\n\nThey pull back the straw and count them one by one. Then they take the two youngest, saying it's \"the law of this town\". You stand there and watch them drag the men through the gate.}");

					::HumanSlaveCapture.changeTownRelation(-15, L("当着骑士的面为奴隶制辩解", "defended slavery to the knight's face"));

					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.NegativeEventValue + "]-15[/color]", "Local relations [color=" + this.Const.UI.Color.NegativeEventValue + "]-15[/color]")
					});

					local lost = ::HumanSlaveCapture.removeCaptives(::Math.rand(1, 3), false, false);

					this.List.push({
						id = 10,
						icon = "ui/icons/asset_money.png",
						text = L("被带走了 " + lost.len() + " 名奴隶：" + ::HumanSlaveCapture.getCaptiveSummary(lost), "They took " + lost.len() + " captives: " + ::HumanSlaveCapture.getCaptiveSummaryEN(lost))
					});
				}
			}
		});

		// 硬碰硬
		this.m.Screens.push({
			ID = "Fight",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "拔刀。",
					function getResult( _event )
					{
						_event.startBattle();
						return 0;
					}
				},
				{
					Text = "还是算了。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("拔刀。", "Draw steel.");
				this.Options[1].Text = L("还是算了。", "Think better of it.");

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{你把手放在刀柄上。领头的骑士看见了，也把手放在自己的剑柄上，笑了一下：「好。这样省事。」\n\n他的人开始散开，占住路口。城墙上有号角响了一声。这一刀砍下去，砍的不是这几个骑士，是这座城对你们的所有印象。}",
					"[img]gfx/ui/events/event_65.png[/img]{You put your hand on your sword. The knight sees it, puts his hand on his own, and smiles: \"Good. That saves time.\"\n\nHis men spread out and take the crossroads. A horn sounds once from the wall. This cut won't be against a few knights. It'll be against everything this town thinks of you.}");
			}
		});

		// 战斗胜利
		this.m.Screens.push({
			ID = "Victory",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "收拾战利品。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("收拾战利品。", "Collect the spoils.");

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{最后一个骑士倒在自己的马旁边。血把路面的尘土压成了泥。\n\n你们从尸体上取走了能带走的东西，把马也牵走了。城墙上的人一直没下来——他们看清了下面发生了什么，然后选择了看不清。\n\n消息会传得比你们走得快。从今往后，每一座城的门口都会多几个人，多几道目光。}",
					"[img]gfx/ui/events/event_65.png[/img]{The last knight falls beside his horse. Blood has turned the dust on the road to mud.\n\nYou strip the bodies of what's worth carrying and take the horses besides. No one comes down off the wall. They saw what happened below, and then chose not to.\n\nThe news will travel faster than you do. From now on there will be a few more men at every gate, and a few more eyes.}");

				::HumanSlaveCapture.changeAllTownRelations(-10, L("在城下杀了贵族的骑士", "killed a noble's knight beneath the walls"));

				this.List.push({
					id = 10,
					icon = "ui/icons/relations.png",
					text = L("所有城镇声望 [color=" + this.Const.UI.Color.NegativeEventValue + "]-10[/color]", "Relations with all towns [color=" + this.Const.UI.Color.NegativeEventValue + "]-10[/color]")
				});
			}
		});

		// 战斗失败
		this.m.Screens.push({
			ID = "Defeat",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "清点剩下的人。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("清点剩下的人。", "Count who's left.");

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{你们被打散了。骑士的马在人群里冲撞，兄弟们的阵型一散就再也收不回来。有人扔下武器往林子里跑，有人被按在地上，脸贴着泥。\n\n撤退的时候，那辆盖着草席的车翻在路边。骑士们没有追，只是站在城门口看着你们离开。钱袋也丢了一半，有人说是被抢的，有人说是自己掉的。}",
					"[img]gfx/ui/events/event_65.png[/img]{They break you apart. The knights' horses ride through the loose order, and once it's broken it doesn't close again. Men drop their weapons and run for the treeline; men get pressed face-down into the mud.\n\nOn the way out, the wagon under the straw goes over on its side at the roadside. The knights don't follow. They just stand in the gate and watch you leave. Half the purse is gone as well — taken, says one man. Dropped, says another.}");

				local lost = ::HumanSlaveCapture.applyDefeatPenalty();

				if (lost.Money > 0)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/asset_money.png",
						text = L("损失了 [color=" + this.Const.UI.Color.NegativeEventValue + "]" + lost.Money + "[/color] 克朗", "Lost [color=" + this.Const.UI.Color.NegativeEventValue + "]" + lost.Money + "[/color] crowns")
					});
				}

				if (lost.Brother != null)
				{
					try
					{
						this.List.push({
							id = 10,
							icon = "ui/icons/warning.png",
							text = L(lost.Brother.getName() + " 没能回来", lost.Brother.getName() + " didn't come back")
						});
					}
					catch (e)
					{
					}
				}
			}
		});

		// 承诺收手
		this.m.Screens.push({
			ID = "Promise",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "进城。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("进城。", "Enter the town.");

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{你说这支战团从今天起不再碰这门生意。领头的骑士看了你很久，问：「多久？」你说：一个月，或者更久。\n\n他点头，说他会记住这句话，也会让别人记住。骑士们让开路，你们进城的时候，城墙上的目光比刚才少了一些。\n\n你把这句话说出口的时候，仓库里还有人在咳嗽。}",
					"[img]gfx/ui/events/event_65.png[/img]{You tell him this company is done with that trade, starting today. The knight looks at you a long time and asks: \"How long?\" A month, you say. Or longer.\n\nHe nods, says he'll remember it, and that he'll make sure others do too. The knights open the road, and there are fewer eyes on the wall as you ride in.\n\nWhen you said it, someone in the storehouse was still coughing.}");

				local days = ::HumanSlaveCapture.Config.CaptureSuspendDays;

				try { days = ::HumanSlaveCapture.getCfg("CaptureSuspendDays", days); } catch (e) {}

				::HumanSlaveCapture.suspendCapture(days);

				this.List.push({
					id = 10,
					icon = "ui/icons/warning.png",
					text = L("接下来 " + days + " 天内无法再捕获奴隶", "No more captives can be taken for " + days + " days")
				});

				if (::HumanSlaveCapture.changeTownRelation(5, L("向骑士承诺收手", "promised the knight to stop")))
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]")
					});
				}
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

				this.Text = L("[img]gfx/ui/events/event_65.png[/img]{你伸手去摸钱袋，摸出来的东西不够让一个骑士移开眼睛。\n\n他等着，很有耐心地看着你把钱袋又收回去。}",
					"[img]gfx/ui/events/event_65.png[/img]{You reach for the purse and what comes out isn't enough to make a knight look away.\n\nHe waits, patiently, while you put it back.}");
			}
		});
	},

	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.countCaptives();
		this.m.Town = ::HumanSlaveCapture.inspectionSite();
	},

	function isBigTown( _town )
	{
		if (_town == null) return false;

		try
		{
			if (_town.isMilitary()) return true;
		}
		catch (e)
		{
		}

		try
		{
			if (_town.getSize() >= 3) return true;
		}
		catch (e)
		{
		}

		return false;
	},

	function startBattle()
	{
		try
		{
			local strength = ::HumanSlaveCapture.getCompanyStrength();
			local baseCount = ::Math.round(strength / 220.0);

			if (baseCount < 2) baseCount = 2;
			if (baseCount > 10) baseCount = 10;

			local elites = ::Math.rand(5, 8);
			local championIndex = ::Math.rand(0, elites - 1);

			local entities = [];
			local defs = [];
			local index = 0;

			local baseKeys = ["BanditRaider", "Mercenary", "MilitiaVeteran", "NobleFootman"];

			for (local i = 0; i < baseCount; i++)
			{
				local unit = ::HumanSlaveCapture.createEliteEnemy(baseKeys, index, false, "militia_background", ::HumanSlaveCapture.L("贵族随从", "Noble Retainer"), defs);

				if (unit != null) entities.push(unit);

				index++;
			}

			local eliteKeys = ["Knight", "HedgeKnight", "NobleSergeant", "Swordmaster"];

			for (local i = 0; i < elites; i++)
			{
				local champion = (i == championIndex);
				local unit = ::HumanSlaveCapture.createEliteEnemy(eliteKeys, index, champion, "hedge_knight_background", ::HumanSlaveCapture.L("贵族骑士", "Noble Knight"), defs);

				if (unit != null) entities.push(unit);

				index++;
			}

			if (entities.len() == 0) return false;

			this.registerToShowAfterCombat("Victory", "Defeat");

			return ::HumanSlaveCapture.startEventCombat({
				CombatID = "hsc_noble_gaze",
				Entities = entities,
				Defs = defs,
				ProhibitLoot = false,
				ProhibitFlee = false,
				NoCapture = false
			});
		}
		catch (e)
		{
			::HumanSlaveCapture.logError("noble gaze combat failed: " + e);
			return false;
		}
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("贵族的目光", "The Noble's Gaze");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		if (::HumanSlaveCapture.countCaptives() < 3) return;

		local s=::HumanSlaveCapture.inspectionSite(), kind=::HumanSlaveCapture.inspection(s);
        if (kind=="" || kind=="north" && !this.isBigTown(s)) return;

		this.m.Score = 30;
	},

	function onClear()
	{
		this.m.Town = null;
		this.m.Captives = 0;
	}
});
