// 事件 6：旧主的复仇 / The Old Master's Revenge
// 冷却 40 天；队内存在冠军俘虏，或由冠军俘虏招募来的兄弟。
this.hsc_event_06_old_master_revenge <- this.inherit("scripts/events/event", {
	m = {
		Bro = null,
		ChampionCaptives = 0
	},

	function create()
	{
		this.m.ID = "event.hsc_old_master_revenge";
		this.m.Title = "旧主的复仇";
		this.m.Cooldown = 40.0 * this.World.getTime().SecondsPerDay;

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
				local L = ::HumanSlaveCapture.L;

				if (bro != null)
				{
					try { this.Characters.push(bro.getImagePath()); } catch (e) {}
				}

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{信使穿着整齐的号衣，在营地外下马，把一封封了火漆的信交到你手上，然后站着等你回话。\n\n信上写着一个人的名字——" + (bro == null ? "你们仓库里的东西" : bro.getName()) + "。写信的人说他花了二十年把这个人练成一把刀，现在刀在你们手里，这件事不能就这么算了。他要人。\n\n信末附了一笔：若不还人，他将带自己的骑士亲自来取。字写得很稳，不像在威胁，像在安排一件已经决定的事。}",
					"[img]gfx/ui/events/event_63.png[/img]{The courier wears a clean livery. He dismounts outside the camp, puts a wax-sealed letter into your hand, and stands there waiting for an answer.\n\nThe letter names a man — " + (bro == null ? "the thing in your storehouse" : bro.getName()) + ". The writer says he spent twenty years turning that man into a blade, that the blade is now in your hands, and that this cannot be allowed to stand. He wants him back.\n\nAt the end there is a line: if the man is not returned, he will come and take him with his own knights. The hand is steady. It doesn't read like a threat. It reads like a man arranging something already decided.}");

				this.Options.push({
					Text = L("把人交出去。", "Hand him over."),
					function getResult( _event )
					{
						return "HandOver";
					}
				});

				this.Options.push({
					Text = L("迎战。", "Meet him in the field."),
					function getResult( _event )
					{
						return "Fight";
					}
				});

				if (::HumanSlaveCapture.canAfford(3000))
				{
					this.Options.push({
						Text = L("花钱消灾（3000 克朗）。", "Pay him off (3000 crowns)."),
						function getResult( _event )
						{
							return "Pay";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]花钱消灾（3000 克朗，金币不足）。[/color]", "[color=#8a8a8a]Pay him off (3000 crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				this.Options.push({
					Text = L("让他自己解决。", "Let him settle it himself."),
					function getResult( _event )
					{
						return "Himself";
					}
				});
			}
		});

		// 交人
		this.m.Screens.push({
			ID = "HandOver",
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

				if (bro != null)
				{
					try { this.Characters.push(bro.getImagePath()); } catch (e) {}

					this.Text = L("[img]gfx/ui/events/event_63.png[/img]{" + bro.getName() + "被解开锁链的时候没有问一句话。他只是把手伸出来让你握了一下，很用力，然后跟着信使走了。\n\n第二天中午，信使又来了，带来一只沉甸甸的钱袋和一句话：旧主很满意，希望以后不要再有这样的事。\n\n营地里没有人分那笔钱，也没有人愿意先开口说话。}",
						"[img]gfx/ui/events/event_63.png[/img]{" + bro.getName() + " doesn't ask a single question when the irons come off. He just holds out his hand for you to shake, grips it hard, and goes with the courier.\n\nAt noon the next day the courier returns with a heavy purse and a message: the old master is satisfied, and hopes there will be no further unpleasantness.\n\nNo one in the camp touches that money. No one wants to speak first.}");

					try
					{
						::World.getPlayerRoster().remove(bro);
					}
					catch (e)
					{
					}

					::HumanSlaveCapture.gainMoney(3000);

					this.List.push({
						id = 10,
						icon = "ui/icons/warning.png",
						text = L(bro.getName() + " 被交还给了旧主", bro.getName() + " was returned to the old master")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_63.png[/img]{你让人从仓库里挑出那名冠军，锁链连人一起交到信使手里。他被拖走的时候一直在看你们，直到城门挡住视线。\n\n钱袋很沉。旧主很守信用。}",
						"[img]gfx/ui/events/event_63.png[/img]{You have the champion brought out of the storehouse and handed over, chains and all. He watches you the whole way to the gate, until the wall takes him out of sight.\n\nThe purse is heavy. The old master keeps his word.}");

					::HumanSlaveCapture.removeCaptives(1, true, false);
					::HumanSlaveCapture.gainMoney(3000);
				}

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("得到了 [color=" + this.Const.UI.Color.PositiveEventValue + "]3000[/color] 克朗", "Received [color=" + this.Const.UI.Color.PositiveEventValue + "]3000[/color] crowns")
				});

				::HumanSlaveCapture.changeCompanyMood(-10, L("战团把自己人交了出去", "the company handed over one of its own"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.NegativeEventValue + "]-10[/color]", "Company morale [color=" + this.Const.UI.Color.NegativeEventValue + "]-10[/color]")
				});
			}
		});

		// 迎战
		this.m.Screens.push({
			ID = "Fight",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "让他来。",
					function getResult( _event )
					{
						_event.startBattle();
						return 0;
					}
				},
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

				this.Options[0].Text = L("让他来。", "Let him come.");
				this.Options[1].Text = L("再想想。", "Think better of it.");

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{你让信使回去传话：人在这里，想要就自己来拿。\n\n信使走了三天。第四天清晨，路上的尘土先到，然后是旗子，然后是铁。他们来得很整齐，像一场早就排练过的葬礼。}",
					"[img]gfx/ui/events/event_63.png[/img]{You send the courier back with an answer: the man is here. Come and get him.\n\nThe courier is gone three days. On the fourth morning the dust comes first, then the banners, then the iron. They come in good order, like a funeral that's been rehearsed.}");
			}
		});

		// 胜利
		this.m.Screens.push({
			ID = "Victory",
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

				if (bro == null) bro = ::HumanSlaveCapture.EventCombat.TargetBro;

				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{旧主的旗子倒在泥里，被人踩成了抹布。\n\n战斗结束后，那个人一直站在尸体旁边，没有去捡任何东西。你走过去，他抬头看你，说了一句：「以后我在。」\n\n这句话很短，但他说得很慢，像是第一次把什么东西正式交出来。}",
					"[img]gfx/ui/events/event_63.png[/img]{The old master's banner comes down in the mud and gets trampled into a rag.\n\nAfter the fighting, the man stands by the bodies and picks nothing up. You walk over. He looks at you and says: \"I stay.\"\n\nIt's a short sentence, and he says it slowly, like he's handing something over properly for the first time.}");

				if (bro != null)
				{
					try { this.Characters.push(bro.getImagePath()); } catch (e) {}

					::HumanSlaveCapture.addLoyal(bro);

					this.List.push({
						id = 10,
						icon = "ui/traits/trait_icon_31.png",
						text = L(bro.getName() + " 获得了特质「忠诚」（决心 +10）", bro.getName() + " gains the \"Loyal\" trait (Resolve +10)")
					});
				}

				this.List.push({
					id = 10,
					icon = "ui/icons/special.png",
					text = L("战利品可以正常收取", "The spoils can be collected as usual")
				});

				::HumanSlaveCapture.EventCombat.TargetBro = null;
			}
		});

		// 失败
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

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{你们没守住。骑士们冲破了防线，把能带走的人都带走了，包括那个写信要的人。\n\n撤退的路上没人说话。有人丢了武器，有人丢了马，还有几个人再也没跟上来。旧主的旗子在身后的坡上立着，一直到看不见为止。}",
					"[img]gfx/ui/events/event_63.png[/img]{You don't hold. The knights break the line and take everyone they can carry — including the man the letter was about.\n\nNo one talks on the retreat. Men have lost weapons, lost horses, and a few never caught up. The old master's banner stands on the rise behind you until it's out of sight.}");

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

		// 花钱消灾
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
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{你把三千克朗装进箱子，让人抬到信使的马前。他打开看了一眼，合上，说旧主会记住这个数目。\n\n人留下来了。那天晚上他一个人在营地外坐到很晚，谁也没去打扰。钱能买的东西里，有些比人贵得多。}",
					"[img]gfx/ui/events/event_63.png[/img]{You put three thousand crowns in a chest and have it carried to the courier's horse. He opens it, looks, closes it, and says the old master will remember the amount.\n\nThe man stays. That night he sits outside the camp until late, and no one goes to him. Some of the things money buys are dearer than the man himself.}");

				::HumanSlaveCapture.payMoney(3000);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]3000[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]3000[/color] crowns")
				});
			}
		});

		// 让他自己解决
		this.m.Screens.push({
			ID = "Himself",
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

				if (bro == null)
				{
					this.Text = L("[img]gfx/ui/events/event_63.png[/img]{你把信交给仓库里那名冠军，让他自己决定。\n\n三天后信使带回了话：旧主接受了条件，人留在这里，但从此与旧主再无瓜葛。}",
						"[img]gfx/ui/events/event_63.png[/img]{You hand the letter to the champion in the storehouse and let him decide.\n\nThree days later the courier brings back word: the old master accepts the terms. The man stays, and is done with his old master for good.}");

					return;
				}

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				if (::Math.rand(1, 100) <= 50)
				{
					this.Text = L("[img]gfx/ui/events/event_63.png[/img]{" + bro.getName() + "自己写了回信。他没有告诉任何人信上写了什么，只把信交给信使，然后回到营火边继续磨刀。\n\n旧主没有再派人来。他也没有再提这件事。有些账只能自己算。}",
						"[img]gfx/ui/events/event_63.png[/img]{" + bro.getName() + " writes the answer himself. He tells no one what's in it. He gives it to the courier and goes back to the fire to sharpen his knife.\n\nThe old master never sends anyone again. He never mentions it either. Some accounts can only be settled by the man who owes them.}");

					try
					{
						local props = bro.getBaseProperties();
						props.Bravery = props.Bravery + 5;
						bro.getSkills().update();
					}
					catch (e)
					{
					}

					this.List.push({
						id = 10,
						icon = "ui/icons/bravery.png",
						text = L(bro.getName() + " 下定决心，决心 [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]", bro.getName() + " steels himself: Resolve [color=" + this.Const.UI.Color.PositiveEventValue + "]+5[/color]")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_63.png[/img]{" + bro.getName() + "自己去了。他没有说要怎么解决，也没有要求带人。\n\n第七天，信使送来一件东西：他的刀，断成两截，擦得很干净。旧主没有留话。}",
						"[img]gfx/ui/events/event_63.png[/img]{" + bro.getName() + " goes himself. He doesn't say how he means to settle it, and he doesn't ask anyone to come along.\n\nOn the seventh day the courier brings a thing back: his knife, broken in two, wiped clean. The old master sends no message.}");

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
						text = L(bro.getName() + " 再也没有回来", bro.getName() + " never came back")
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

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{你数了两遍钱袋，还是不够三千。信使安静地等着，脸上没有任何表情。\n\n三百年的规矩：钱不够，就用人抵。}",
					"[img]gfx/ui/events/event_63.png[/img]{You count the purse twice. Still not three thousand. The courier waits, expressionless.\n\nThree hundred years of custom: when the money isn't there, men are taken instead.}");
			}
		});
	},

	function prepare()
	{
		this.m.Bro = null;
		this.m.ChampionCaptives = ::HumanSlaveCapture.getChampionCaptives().len();

		local champions = ::HumanSlaveCapture.getBrothersWithSkill("racial.champion");

		if (champions.len() > 0)
		{
			this.m.Bro = champions[::Math.rand(0, champions.len() - 1)];
		}
	},

	function startBattle()
	{
		try
		{
			local strength = ::HumanSlaveCapture.getCompanyStrength();
			local baseCount = ::Math.round(strength / 200.0);

			if (baseCount < 2) baseCount = 2;
			if (baseCount > 12) baseCount = 12;

			local elites = ::Math.rand(6, 12);
			local championIndex = ::Math.rand(0, elites - 1);

			local entities = [];
			local defs = [];
			local index = 0;

			local baseKeys = ["Mercenary", "BanditRaider", "MilitiaVeteran", "NobleFootman"];

			for (local i = 0; i < baseCount; i++)
			{
				local unit = ::HumanSlaveCapture.createEliteEnemy(baseKeys, index, false, "sellsword_background", ::HumanSlaveCapture.L("旧主的走狗", "Old Master's Hound"), defs);

				if (unit != null) entities.push(unit);

				index++;
			}

			local eliteKeys = ["HedgeKnight", "Swordmaster", "Knight", "NobleSergeant", "NobleManAtArms"];

			for (local i = 0; i < elites; i++)
			{
				local champion = (i == championIndex);
				local unit = ::HumanSlaveCapture.createEliteEnemy(eliteKeys, index, champion, "hedge_knight_background", ::HumanSlaveCapture.L("旧主的骑士", "Old Master's Knight"), defs);

				if (unit != null) entities.push(unit);

				index++;
			}

			if (entities.len() == 0) return false;

			::HumanSlaveCapture.EventCombat.TargetBro = this.m.Bro;

			this.registerToShowAfterCombat("Victory", "Defeat");

			return ::HumanSlaveCapture.startEventCombat({
				CombatID = "hsc_old_master_revenge",
				Entities = entities,
				Defs = defs,
				ProhibitLoot = false,
				ProhibitFlee = false,
				NoCapture = false
			});
		}
		catch (e)
		{
			::HumanSlaveCapture.logError("old master combat failed: " + e);
			return false;
		}
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("旧主的复仇", "The Old Master's Revenge");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		local hasChampionBro = ::HumanSlaveCapture.getBrothersWithSkill("racial.champion").len() > 0;
		local hasChampionCaptive = ::HumanSlaveCapture.getChampionCaptives().len() > 0;

		if (!hasChampionBro && !hasChampionCaptive) return;

		this.m.Score = 30;
	},

	function onClear()
	{
		this.m.Bro = null;
		this.m.ChampionCaptives = 0;
	}
});
