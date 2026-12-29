// 事件 3：暴动之夜 / Night of Riot
// 冷却 20 天；夜间、野外；仓库奴隶 ≥ 2 且至少 1 名冠军俘虏；权重 = 奴隶数。
// 斩首行动（v5.4）：从等级最高的 6 名兄弟里挑 3 人，迎战全部冠军俘虏。
this.hsc_event_03_night_of_riot <- this.inherit("scripts/events/event", {
	m = {
		Captives = 0,
		Champions = [],
		Top = [],
		Picked = [],
		Need = 3,
		Fought = [],
		Cost = 0
	},

	function create()
	{
		this.m.ID = "event.hsc_night_of_riot";
		this.m.Title = "暴动之夜";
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

				local cost = _event.m.Cost;
				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{值夜的兄弟把你摇醒的时候，仓库方向已经烧起了一团火。\n\n锁链断在外面，两截，断口很整齐——有人攒了很久的力气。奴隶们抢了木棍和柴刀，把那个最壮的冠军推到最前面。他手上还带着镣铐的印子，站在火里，像一只要重新学会怎么杀人的动物。\n\n营地里所有人都醒了。这不是一场骚乱，这是一次摊牌。}",
					"[img]gfx/ui/events/event_84.png[/img]{The watch shakes you awake. The storehouse is already burning.\n\nThe chains lie outside — two lengths of them, the breaks clean. Someone worked at those a long time. The captives have taken up sticks and hatchets, and they've pushed the biggest champion to the front. He still wears the marks of the irons, and he stands in the firelight like an animal remembering how to kill.\n\nThe whole camp is awake. This isn't a disturbance. This is a settling of accounts.");

				if (_event.m.Top.len() > 0)
				{
					this.Options.push({
						Text = L("斩首行动：派 " + _event.m.Need + " 个人，杀掉带头的。", "Cut off the head: send " + _event.m.Need + " men to kill their leader."),
						function getResult( _event )
						{
							return "Select1";
						}
					});
				}

				local hasNonChampion = ::HumanSlaveCapture.getNonChampionCaptives().len() > 0;

				if (!hasNonChampion)
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]跟他们谈（没有非冠军奴隶可以交出去）。[/color]", "[color=#8a8a8a]Talk them down (no common captives left to hand over).[/color]"),
						function getResult( _event )
						{
							return "NoTerms";
						}
					});
				}
				else if (::HumanSlaveCapture.canAfford(cost))
				{
					this.Options.push({
						Text = L("跟他们谈（" + cost + " 克朗，交出 1~2 名非冠军奴隶）。", "Talk them down (" + cost + " crowns and one or two common captives)."),
						function getResult( _event )
						{
							return "Negotiate";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]跟他们谈（" + cost + " 克朗，金币不足）。[/color]", "[color=#8a8a8a]Talk them down (" + cost + " crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				this.Options.push({
					Text = L("让他们跑。", "Let them run."),
					function getResult( _event )
					{
						return "LetGo";
					}
				});

				if (_event.m.Champions.len() > 0)
				{
					this.Options.push({
						Text = L("当场处决一名冠军奴隶，杀鸡儆猴。", "Execute a champion on the spot, as an example."),
						function getResult( _event )
						{
							return "Execute";
						}
					});
				}
                ::HumanSlaveCapture.oldOptions(3,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);

		// 选择出战的兄弟：分三步（Select1 → Select2 → Select3），凑满 3 人自动开战
		for (local step = 1; step <= 3; step++)
		{
			this.m.Screens.push(this.makeSelectScreen("Select" + step.tostring(), step));
		}

		// 胜利
		this.m.Screens.push({
			ID = "Victory",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "把尸体拖走。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("把尸体拖走。", "Drag the bodies away.");

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{火灭了。带头的那个跪在灰里，刀脱了手，人还活着——他抬头看你，等你决定。\n\n你把参战的兄弟从火光里拉出来，他们的刀都卷了口，手在抖，但没有一个人说话。你朝跪着的人抬了抬下巴：「锁回去。」\n\n奴隶们自己把断掉的锁链一节一节接上，动作比任何鞭子都利落。天亮时，营地里少了一场叛乱，人一个也没少。}",
					"[img]gfx/ui/events/event_84.png[/img]{The fire is out. Their leader kneels in the ash, his blade gone, still breathing — and he looks up at you, waiting to be told.\n\nYou pull the brothers out of the firelight. Their blades are turned at the edge, their hands are shaking, and not one of them says a word. You tip your chin at the kneeling man. \"Chain him.\"\n\nThe captives hook their broken chains back together themselves — more neatly than any whip ever taught them. By dawn the camp is short a riot, and not a single man short.");

				local fought = _event.m.Fought;

				if (fought == null || fought.len() == 0) fought = ::HumanSlaveCapture.EventCombat.Fought;

				if (fought != null && fought.len() > 0)
				{
					local names = ::HumanSlaveCapture.getCaptiveSummary(fought);
					local namesEN = ::HumanSlaveCapture.getCaptiveSummaryEN(fought);

					this.List.push({
						id = 10,
						icon = "ui/icons/special.png",
						text = L("参战的冠军奴隶被打服，重新上锁：" + names, "The champion captives are beaten down and chained again: " + namesEN)
					});
				}

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("仓库里的奴隶一个也没少", "Not a single captive is lost from the stash")
				});

				::HumanSlaveCapture.EventCombat.Fought = [];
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
					Text = "清点损失。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("清点损失。", "Count what's left.");

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{你派出去的人没有把带头的杀掉。奴隶们冲破了围栏，铁链被拖进灌木，声音一路远去。\n\n天亮时仓库空了。兄弟们互相扶着回来，有人捂着肋骨，有人一句话都说不出来。你听见有人说：值夜的兄弟应该早点发现。但没有人在意这句。}",
					"[img]gfx/ui/events/event_84.png[/img]{The man you sent didn't kill their leader. They went through the fence with their chains trailing into the brush, the sound of them fading down the road.\n\nBy dawn the storehouse is empty. The brothers come back leaning on each other — one holding his ribs, one unable to get a word out. Someone mutters that the watch should have seen it sooner. Nobody cares what the watch has to say.");

				local lost = ::HumanSlaveCapture.removeAllCaptives();
				::HumanSlaveCapture.EventCombat.Fought = [];

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("全部 " + lost.len() + " 名奴隶逃散", "All " + lost.len() + " captives are gone")
				});

				foreach (bro in ::HumanSlaveCapture.getAliveBrothers())
				{
					if (::Math.rand(1, 100) > 30) continue;
					if (::HumanSlaveCapture.addTempInjuries(bro, 1) <= 0) continue;

					this.List.push({
						id = 10,
						icon = "ui/icons/health.png",
						text = L(bro.getName() + " 在混战中受伤", bro.getName() + " was hurt in the fighting")
					});
				}
			}
		});

		// 谈判
		this.m.Screens.push({
			ID = "Negotiate",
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
				local cost = _event.m.Cost;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{你让所有人把武器放低，一个人走到火边，把一袋克朗扔在地上。\n\n带头的冠军看了一眼钱，又看了一眼你。他说了几个名字——都是最弱的那几个。你点头。他自己走过去把他们的锁链解开，推到火光照不到的地方。\n\n剩下的人重新坐回墙边，谁也没有再说话。这笔钱买不了忠诚，只买到了今晚。}",
					"[img]gfx/ui/events/event_84.png[/img]{You have everyone lower their weapons. You walk to the fire alone and drop a bag of crowns in the dirt.\n\nTheir leader looks at the money, then at you. He names a few names — the weakest of them. You nod. He walks over and unlocks their chains himself, shoving them out past the reach of the firelight.\n\nThe rest sit back down against the wall. No one says anything else. That money didn't buy loyalty. It bought tonight.");

				::HumanSlaveCapture.payMoney(cost);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]" + cost + "[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]" + cost + "[/color] crowns")
				});

				local released = [];
				local pool = ::HumanSlaveCapture.getNonChampionCaptives();
				local want = ::Math.rand(1, 2);

				while (released.len() < want && pool.len() > 0)
				{
					local idx = ::Math.rand(0, pool.len() - 1);
					local item = pool[idx];
					pool.remove(idx);

					if (::HumanSlaveCapture.removeCaptiveItem(item)) released.push(item);
				}

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("交出了 " + released.len() + " 名非冠军奴隶：" + ::HumanSlaveCapture.getCaptiveSummary(released), "Handed over " + released.len() + " non-champion captives: " + ::HumanSlaveCapture.getCaptiveSummaryEN(released))
				});
			}
		});

		// 放任逃跑
		this.m.Screens.push({
			ID = "LetGo",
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

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{你让兄弟们把武器放下，退到营地另一头。奴隶们等了很久，等一个陷阱，等一句命令。等到火自己烧完，他们才相信这是真的。\n\n他们一个一个从你面前走过，有人把最后的锁链扔在火堆里，铁在炭上发出很轻的一声响。第二天早上，营地门口那面破旗子被人重新挂了上去——不知道是谁干的。}",
					"[img]gfx/ui/events/event_84.png[/img]{You tell the brothers to put their weapons down and move to the far end of the camp. The captives wait a long time — for a trap, for an order. They only believe it when the fire burns itself out.\n\nThey file past you one by one. One of them throws his last length of chain into the coals, and the iron makes a small sound.\n\nIn the morning the torn banner at the gate has been hung back up. No one knows who did it.");

				local lost = ::HumanSlaveCapture.removeAllCaptives();

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("全部 " + lost.len() + " 名奴隶逃走", "All " + lost.len() + " captives escaped")
				});

				::HumanSlaveCapture.changeCompanyMood(-5, L("战团眼睁睁看着奴隶逃走", "the company watched the captives walk away"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.NegativeEventValue + "]-5[/color]", "Company morale [color=" + this.Const.UI.Color.NegativeEventValue + "]-5[/color]")
				});

				if (::HumanSlaveCapture.changeTownRelation(1, L("没有追杀逃走的奴隶", "did not hunt down the escaped captives")))
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+1[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+1[/color]")
					});
				}
			}
		});

		// 杀鸡儆猴
		this.m.Screens.push({
			ID = "Execute",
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

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{你让人把那个冠军从人群里拖出来，按在火堆边。他自己也明白要发生什么，只是抬头看了一眼夜空。\n\n刀落下之后，营地里安静得能听见火炸裂的声音。你把刀在土里插了插，说：「谁还想试试，就来。」\n\n没有人动。天亮后，剩下的人主动把锁链重新扣好，动作整齐得像受过训练。}",
					"[img]gfx/ui/events/event_84.png[/img]{You have the champion dragged out of the crowd and forced down by the fire. He understands what's coming. He only looks up at the sky once.\n\nThe blade falls, and the camp goes so quiet you can hear the fire crack. You wipe the sword in the dirt and say: \"Anyone else want to try?\"\n\nNo one moves. By dawn the rest have put their own chains back on, as neatly as if they'd been drilled.");

				local killed = ::HumanSlaveCapture.removeCaptives(1, true, false);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("处决了：" + ::HumanSlaveCapture.getCaptiveSummary(killed), "Executed: " + ::HumanSlaveCapture.getCaptiveSummaryEN(killed))
				});

				::HumanSlaveCapture.changeCompanyMood(10, L("战团当场处决了带头的奴隶", "the company executed the ringleader on the spot"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+10[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+10[/color]")
				});
			}
		});

		// 没有非冠军奴隶可以交出去
		this.m.Screens.push({
			ID = "NoTerms",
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

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{你提出用钱买今晚的太平。带头的那个朝仓库方向看了一眼，笑了：「钱？钱我们出去自己会抢。」\n\n他指了指身后的几个人：「拿人来换。」\n\n可你手上只剩能打的那些了。交出去一个，明天就少一个能卖的价。这笔账怎么算都不划算。火还在烧，你只能想别的办法。}",
					"[img]gfx/ui/events/event_84.png[/img]{You offer money for a quiet night. Their leader glances at the storehouse and laughs. \"Money? We can take money once we're out.\"\n\nHe points at the men behind him. \"Men. Give us men.\"\n\nBut all you have left are the ones worth something. Hand one over and tomorrow's price drops. There is no version of this that adds up. The fire is still burning, and you need another way.");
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

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{你伸手去摸钱袋，摸到的只有一把沙。火里那个带头的冠军笑了一声，那声音比刀还难听。\n\n没有钱，就没有别的路可谈。}",
					"[img]gfx/ui/events/event_84.png[/img]{You reach for the purse and come up with a handful of sand. The champion in the fire laughs — a sound worse than a blade.\n\nNo money, no other way to talk.");
			}
		});
	},

	// 生成“第 N 个出战人选”的选择屏
	function makeSelectScreen( _id, _step )
	{
		return {
			ID = _id,
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				local picked = _event.m.Picked;
				local need = _event.m.Need;
				local remain = need - picked.len();

				if (remain < 1) remain = 1;

				local pickedNames = "";

				foreach (bro in picked)
				{
					if (pickedNames != "") pickedNames += (::HumanSlaveCapture.isEnglish() ? ", " : "、");
					pickedNames += bro.getName();
				}

				local tail = (picked.len() == 0 ? "从他们中间点三个。" : "已经点过：" + pickedNames + "，再点 " + remain + " 个。");
				local tailEN = (picked.len() == 0 ? "Pick three of them." : "Picked: " + pickedNames + ". Choose " + remain + " more.");

				this.Text = L("[img]gfx/ui/events/event_84.png[/img]{火里不能只靠一个人，你从最硬的几个里点人。\n\n" + tail + "}",
					"[img]gfx/ui/events/event_84.png[/img]{One man won't be enough in that fire. You pick from the hardest men you have.\n\n" + tailEN + "}");

				this.Options = [];

				foreach (bro in _event.m.Top)
				{
					if (_event.hasPicked(bro)) continue;

					_event.addBroOption(this, bro);
				}

				if (picked.len() > 0)
				{
					this.Options.push({
						Text = L("重新挑。", "Start over."),
						function getResult( _event )
						{
							_event.m.Picked = [];
							return "Select1";
						}
					});
				}

				this.Options.push({
					Text = L("再想想别的办法。", "Find another way."),
					function getResult( _event )
					{
						_event.m.Picked = [];
						return "A";
					}
				});
			}
		};
	},

	function hasPicked( _bro )
	{
		foreach (b in this.m.Picked)
		{
			if (b == _bro) return true;
		}

		return false;
	},

	function addBroOption( _screen, _bro )
	{
		local bro = _bro;

		_screen.Options.push({
			Text = ::HumanSlaveCapture.L("派 " + bro.getName() + "（" + bro.getLevel() + " 级）去。", "Send " + bro.getName() + " (Level " + bro.getLevel() + ")."),
			function getResult( _event )
			{
				_event.m.Picked.push(bro);

				local n = _event.m.Picked.len();

				// 还没点满，进入下一步选择屏
				if (n < _event.m.Need) return "Select" + (n + 1).tostring();

				_event.startDecapitation(_event.m.Picked);

				return 0;
			}
		});
	},

	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.countCaptives();
		this.m.Champions = ::HumanSlaveCapture.getChampionCaptives();
		this.m.Fought = [];
		this.m.Picked = [];
		this.m.Cost = this.m.Captives * 100;
		this.m.Top = [];

		local all = ::HumanSlaveCapture.getAliveBrothers();

		all.sort(@(a, b) b.getLevel() <=> a.getLevel());

		// 候选：等级最高的 6 人
		for (local i = 0; i < all.len() && i < 6; i++)
		{
			this.m.Top.push(all[i]);
		}

		// 出战：最多 3 人（兄弟不足 3 人时有几个派几个）
		this.m.Need = ::Math.min(3, this.m.Top.len());
	},

	function startDecapitation( _bros )
	{
		try
		{
			local champions = ::HumanSlaveCapture.getChampionCaptives();

			if (champions.len() == 0) return false;

			local entities = [];
			local defs = [];
			local index = 0;

			foreach (item in champions)
			{
				local unit = ::HumanSlaveCapture.createTrialEnemy(item, index, defs, ::HumanSlaveCapture.L("叛乱奴隶·", "Rebel Slave "));

				if (unit != null) entities.push(unit);

				index++;
			}

			if (entities.len() == 0) return false;

			// 先把冠军数据在世界地图上算好
			foreach (item in champions)
			{
				local bg = "";

				try { bg = item.m.HSC_Background; } catch (e) { bg = ""; }

				::HumanSlaveCapture.prebuildChampionData(bg);
			}

			this.m.Fought = champions;
			::HumanSlaveCapture.EventCombat.Fought = champions;

			// 出战名单：最多 3 人
			local players = [];

			if (_bros != null)
			{
				foreach (bro in _bros)
				{
					if (bro == null) continue;
					if (players.len() >= 3) break;
					players.push(bro);
				}
			}

			if (players.len() == 0) return false;

			this.registerToShowAfterCombat("Victory", "Defeat");

			return ::HumanSlaveCapture.startEventCombat({
				CombatID = "hsc_night_of_riot",
				Entities = entities,
				Players = players,
				Defs = defs,
				ProhibitLoot = true,
				ProhibitFlee = false,
				NoCapture = true
			});
		}
		catch (e)
		{
			::HumanSlaveCapture.logError("night of riot combat failed: " + e);
			return false;
		}
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("暴动之夜", "Night of Riot");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		if (!::HumanSlaveCapture.isNight()) return;
		if (::HumanSlaveCapture.isInTown()) return;

		local captives = ::HumanSlaveCapture.countCaptives();

		if (captives < 2) return;

		local champions = ::HumanSlaveCapture.getChampionCaptives();

		if (champions.len() == 0) return;

		this.m.Score = captives;
	},

	function onClear()
	{
		this.m.Captives = 0;
		this.m.Champions = [];
		this.m.Top = [];
		this.m.Picked = [];
		this.m.Need = 3;
		this.m.Fought = [];
		this.m.Cost = 0;
	}
});
