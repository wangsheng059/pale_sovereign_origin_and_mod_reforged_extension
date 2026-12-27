this.event_location_black_pyramid_enter <- this.inherit("scripts/events/event", {
	m = {
		CardCount = 0,
		BroNames = [],
		ScoutName = ""
	},

	function create()
	{
		this.m.ID = "event.location.black_pyramid_enter";
		this.m.Title = "黑色金字塔";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.IsSpecial = true;

		// === Экран A: первый взгляд ===
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_400.png[/img]一座黑石砌成的阶梯金字塔矗立在你面前。巨大的石块在阳光下泛着暗淡的光泽。你的人里没有谁见过这样的建筑。也许是座陵墓，也许是座神庙，又或者是别的什么东西。",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "侦察一下金字塔。",
					function getResult( _event )
					{
						return "B";
					}
				},
				{
					Text = "我们走。现在就走。",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setVisited(false);
						}
						return 0;
					}
				}
			],
			function start( _event )
			{
			}
		});

		// === Экран B: у стены, углубления — только кнопка "Далее..." ===
		this.m.Screens.push({
			ID = "B",
			Text = "[img]gfx/ui/events/event_401.png[/img]你绕着金字塔外围走了一圈。石工无可挑剔——没有灰浆，没有缝隙，石块之间连一道裂纹都没有。没有门，没有窗，根本没有入口。这地方透着一股说不出的诡异。墙面光秃秃的，没有任何雕刻或标记。不过，在金字塔的一面上，你发现了五个小小的长方形凹槽，凿在石壁上，大约与头同高，边缘被磨得光滑。你完全不知道它们是做什么用的。",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续……",
					function getResult( _event )
					{
						return "B2";
					}
				}
			],
			function start( _event )
			{
			}
		});

		// === Экран B2: боец вспоминает про карты (если есть хоть одна) ===
		this.m.Screens.push({
			ID = "B2",
			Text = "[img]gfx/ui/events/event_401.png[/img]%scout_name%开口了。他提到你们一直带在身上的那些奇怪卡牌——上面画着野兽的那些。他说它们看起来大小正合适。",
			List = [],
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.Options.clear();
				this.List.clear();

				_event.m.CardCount = _event.countCards();
				_event.m.ScoutName = _event.getRandomBroNames(1)[0];

				if (_event.m.CardCount > 0)
				{
					this.Options.push({
						Text = "值得一试。你点了点头。",
						function getResult( _event )
						{
							return "B3";
						}
					});

					this.Options.push({
						Text = "荒唐。卡牌和这些能有什么关系？我们走。",
						function getResult( _event )
						{
							if (this.World.State.getLastLocation() != null)
							{
								this.World.State.getLastLocation().setVisited(false);
							}
							return 0;
						}
					});
				}
				else
				{
					// Карт нет вообще — боец не может ничего предложить
					this.Text = "[img]gfx/ui/events/event_401.png[/img]这些凹槽显然是为了某种东西而凿的。你不知道是什么。这里已经没有什么可做的了。";
					this.Options.push({
						Text = "在地图上标记下来。也许以后会有头绪。",
						function getResult( _event )
						{
							if (this.World.State.getLastLocation() != null)
							{
								this.World.State.getLastLocation().setVisited(false);
							}
							return 0;
						}
					});
				}
			}
		});

		// === Экран B3: боец принёс карты ===
		this.m.Screens.push({
			ID = "B3",
			Text = "[img]gfx/ui/events/event_401.png[/img]%scout_name%已经手忙脚乱地跑回了马车。几分钟后他回来了，像捧着什么宝贝一样，双手小心地捧着%card_count%张那种奇特的画牌。你仔细查看起来。",
			List = [],
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.Options.clear();
				this.List.clear();

				if (_event.m.CardCount >= 5)
				{
					this.List.push({
						id = 10,
						type = "text",
						text = "五张卡牌，五个凹槽。每一张都嵌得恰到好处，就像是为它量身定做的。"
					});

					this.Options.push({
						Text = "好吧。看看会发生什么。",
						function getResult( _event )
						{
							return "D";
						}
					});

					this.Options.push({
						Text = "还不是时候。我们还没做好面对里面东西的准备。",
						function getResult( _event )
						{
							if (this.World.State.getLastLocation() != null)
							{
								this.World.State.getLastLocation().setVisited(false);
							}
							return 0;
						}
					});
				}
				else
				{
					this.List.push({
						id = 10,
						type = "text",
						text = "卡牌：" + _event.m.CardCount + " / 5。还需要 " + (5 - _event.m.CardCount) + " 张。"
					});

					this.Options.push({
						Text = "那些凹槽多半就是为它们准备的。我们有%card_count%张，需要五张。等凑齐了再回来。",
						function getResult( _event )
						{
							if (this.World.State.getLastLocation() != null)
							{
								this.World.State.getLastLocation().setVisited(false);
							}
							return 0;
						}
					});
				}
			}
		});

		// === Экран D: карты вставлены, открылся проход ===
		this.m.Screens.push({
			ID = "D",
			Text = "[img]gfx/ui/events/event_402.png[/img]你把卡牌一张张按进凹槽。人们站在后面看着，一言不发。最后一张卡牌咔嗒一声落进位置——随即大地发出呻吟。你脚下的深处，某种庞大而机械的东西开始转动。沙子移动起来。沿墙走十步远，一处墙面在沙砾的嘶嘶声中滑开，露出一个狭窄的长方形开口，刚好够两个人并肩通过。那不是通往金字塔内部的门——而是一条远离金字塔、通向黑暗深处的通道。走近时，金字塔在头顶投下巨大的阴影。石阶向下延伸，没入黑暗。\n\n%bro_0%和%bro_1%朝洞里张望，脸上是人们意识到情况不对时的那种神情。%bro_2%转向你。\"你确定要这么做吗，队长？我们这辈子什么烂泥没蹚过，可这地方给我的感觉比大多数地方都糟。\"",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "该死的金字塔。我们还没准备好面对下面的东西。走。",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setVisited(false);
						}
						return 0;
					}
				},
				{
					Text = "前进。不管下面有什么在等着——就让它再多等一会儿。",
					function getResult( _event )
					{
						return "E";
					}
				}
			],
			function start( _event )
			{
				this.List.clear();

				local names = _event.getRandomBroNames(3);
				_event.m.BroNames = names;
			}
		});

		// === Экран E: в разработке ===
		this.m.Screens.push({
			ID = "E",
			Text = "[img]gfx/ui/events/event_402.png[/img]黑色金字塔模组仍在开发中。未来的更新将加入金字塔的三层空间，以及其中的独特敌人。欢迎访问模组页面 http://www.nexusmods.com/battlebrothers/mods/986 参与讨论——你的想法很可能会影响后续的内容。\n\n如需联系开发者，请发邮件至 chat_gpt@meta.ua，或在 Telegram 上联系 @chat_gpt_14",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "离开金字塔。",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setVisited(false);
						}
						return 0;
					}
				}
			],
			function start( _event )
			{
				_event.removeCards();
			}
		});
	},

	// Считает сколько нужных карточек есть у отряда (только стэш)
	function countCards()
	{
		// Каждая запись — один "слот". Слот считается заполненным, если в стэше
		// есть ЛЮБАЯ из перечисленных карточек. У нахцерера две карточки-варианта
		// (обычная и Старого Нахцерера), но это один ключ — подходит любая.
		local cardSlots = [
			["misc.lindwurm_card"],
			["misc.serpent_card"],
			["misc.nachzehrer_card", "misc.nachzehrer_old_card"],
			["misc.spider_card"],
			["misc.wolf_card"]
		];

		local present = {};
		local stash = this.World.Assets.getStash().getItems();
		foreach (item in stash)
		{
			if (item == null) continue;
			present[item.getID()] <- true;
		}

		local count = 0;
		foreach (slot in cardSlots)
		{
			foreach (id in slot)
			{
				if (id in present) { count++; break; }
			}
		}
		return count;
	},

	// Удаляет карточки из стэша отряда
	function removeCards()
	{
		local cardIDs = [
			"misc.lindwurm_card",
			"misc.serpent_card",
			"misc.nachzehrer_card",
			"misc.nachzehrer_old_card",
			"misc.spider_card",
			"misc.wolf_card"
		];

		local stash = this.World.Assets.getStash();
		local stashItems = stash.getItems();

		local itemsToRemove = [];
		foreach (item in stashItems)
		{
			if (item == null) continue;
			foreach (id in cardIDs)
			{
				if (item.getID() == id)
				{
					itemsToRemove.push(item);
					break;
				}
			}
		}

		foreach (item in itemsToRemove)
		{
			stash.remove(item);
			this.logInfo("black_pyramid | Card removed from stash: " + item.getID());
		}

		foreach (id in cardIDs)
		{
			::black_pyramid_owned_cards[id] <- false;
		}
	},

	// Возвращает массив из N случайных имён бойцов отряда
	function getRandomBroNames( _count )
	{
		local bros = this.World.getPlayerRoster().getAll();
		local names = [];
		foreach (bro in bros) names.push(bro.getName());

		for (local i = names.len() - 1; i > 0; i--)
		{
			local j = this.Math.rand(0, i);
			local tmp = names[i];
			names[i] = names[j];
			names[j] = tmp;
		}

		local result = [];
		for (local i = 0; i < _count && i < names.len(); i++)
			result.push(names[i]);

		while (result.len() < _count) result.push("man");

		return result;
	},

	function onDetermineStartScreen()
	{
		return "A";
	},

	function onPrepareVariables( _vars )
	{
		_vars.push(["card_count", this.m.CardCount]);
		_vars.push(["scout_name", this.m.ScoutName.len() > 0 ? this.m.ScoutName : "man"]);
		local names = this.m.BroNames;
		_vars.push(["bro_0", names.len() > 0 ? names[0] : "man"]);
		_vars.push(["bro_1", names.len() > 1 ? names[1] : "man"]);
		_vars.push(["bro_2", names.len() > 2 ? names[2] : "man"]);
	},

	function onUpdateScore()
	{
	},

	function onPrepare()
	{
	},

	function onClear()
	{
		this.m.CardCount = 0;
		this.m.BroNames = [];
		this.m.ScoutName = "";
	}

});
