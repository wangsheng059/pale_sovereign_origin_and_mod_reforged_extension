// 事件 9：审讯俘虏 / The Interrogation
// 冷却 12 天；仓库有俘虏即可触发。
// 权重：普通俘虏每个 +2（极低），冠军俘虏每个 +50（很高）。
// 结果：在地图上随机揭示一处原版敌人高级据点（强盗/哥布林/兽人/亡灵/野蛮人/游牧民营地），
//       规模为战团战力的 1.5 倍，自动揭示、驱散迷雾并把镜头拉过去；
//       战利品里必定有一件知名物品，另有 25% 概率附带一件原版特殊物品。
this.hsc_event_09_interrogation <- this.inherit("scripts/events/event", {
	m = {
		Captives = 0,
		Champions = 0,
		VictimName = "",
		VictimChampion = false,
		CampName = "",
		Direction = "",
		SpecialName = "",
		Failed = false
	},

	function create()
	{
		this.m.ID = "event.hsc_interrogation";
		this.m.Title = "审讯俘虏";
		this.m.Cooldown = 12.0 * this.World.getTime().SecondsPerDay;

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
				local normal = ::HumanSlaveCapture.getNonChampionCaptives().len();
				local champion = ::HumanSlaveCapture.getChampionCaptives().len();

				this.Text = L("[img]gfx/ui/events/event_100.png[/img]{第三个晚上，你让人把那个俘虏从仓库里提出来。镣铐没解，绳子从房梁垂下来，另一头系在他腕子上，拉得他只能踮着脚站着。\n\n军需官把一支烧红的铁片递过来，又停住：「头儿，问出来也没用。这种人不会写字，路是记在脑子里的。」\n\n「那就把脑子里的东西问出来。」\n\n他想了想，把铁片重新埋进炭盆：「那得慢慢来。」}",
					"[img]gfx/ui/events/event_100.png[/img]{On the third night you have the captive brought up from the storehouse. The irons stay on. A rope comes down from a beam and takes his wrists, hauling him up until only his toes touch the floor.\n\nThe quartermaster hands you an iron bar, glowing at one end, then hesitates. \"Won't do any good, chief. His kind don't write. The roads are up here.\" He taps his temple.\n\n\"Then we take them out of there.\"\n\nHe thinks about it, then buries the iron back in the coals. \"Slow work, then.\"}");

				if (normal > 0)
				{
					this.Options.push({
						Text = L("动刑。（会弄死 1 名普通俘虏）", "Put him to the question. (One common captive dies.)"),
						function getResult( _event )
						{
							return "Question";
						}
					});
				}
				else if (champion > 0)
				{
					this.Options.push({
						Text = L("[color=#a33a2a]动刑。（没有普通俘虏了，只能拿冠军开刀）[/color]", "[color=#a33a2a]Put him to the question. (No common captives left — it will cost you a champion.)[/color]"),
						function getResult( _event )
						{
							return "Question";
						}
					});
				}

				this.Options.push({
					Text = L("把人放下来。", "Cut him down."),
					function getResult( _event )
					{
						return "Spare";
					}
				});
                ::HumanSlaveCapture.oldOptions(9,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);

		// 拷问出结果
		this.m.Screens.push({
			ID = "Question",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "出发。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("出发。", "We ride.");

				local victim = _event.consumeVictim();

				if (victim != null)
				{
					_event.m.VictimName = victim.Name;
					_event.m.VictimChampion = victim.Champion;

					this.List.push({
						id = 10,
						icon = "ui/icons/asset_money.png",
						text = L("失去了一名俘虏：" + victim.Name + (victim.Champion ? "（冠军）" : ""), "Lost a captive: " + victim.NameEN)
					});
				}

				local camp = ::HumanSlaveCapture.spawnTreasureCamp();

				if (camp == null || camp.Location == null)
				{
					_event.m.Failed = true;

					this.Text = L("[img]gfx/ui/events/event_100.png[/img]{他撑到第三根蜡烛，说了一个地名，然后又说了第二个，与前一个对不上。\n\n你让人拿来木炭，在地图上按他说的比划。军需官看了半天，把炭条丢进火里：「他在胡扯。这地方我们上个月刚路过，是片烂泥塘。」\n\n天亮时，你什么也没得到。除了一个被打坏的人。}",
						"[img]gfx/ui/events/event_100.png[/img]{He lasts until the third candle, gives you one place name, then a second that doesn't match the first.\n\nYou have charcoal brought and trace what he says onto the map. The quartermaster studies it, then tosses the stick into the fire. \"He's selling us nothing. We rode through there last month. It's a mud wallow.\"\n\nBy dawn you have gained nothing. Except a broken man.");

					return;
				}

				local name = "";

				try { name = camp.Location.getName(); } catch (e) { name = ""; }

				_event.m.CampName = name;

				local dir = "";

				try
				{
					local playerTile = ::World.State.getPlayer().getTile();
					dir = ::Const.Strings.Direction8[playerTile.getDirection8To(camp.Location.getTile())];
				}
				catch (e)
				{
					dir = "";
				}

				_event.m.Direction = dir;

				if (camp.Special != null) _event.m.SpecialName = camp.Special;

				this.Text = L("[img]gfx/ui/events/event_63.png[/img]{他撑到第三根蜡烛，第四根没点完就全说了。\n\n地名、山坳、哪条溪要涉两次、哪块石头后面有哨。他一边说一边发抖，不是怕你，是怕那个还活着的人——他说那里有十几号人，头目睡觉都抱着钱箱。\n\n军需官把炭条递给你。你在地图上划出一条线，终点画了个圈。\n\n" + (dir == "" ? "" : "那地方在战团的" + dir + "方向，") + "名字叫" + name + "。天亮之前，你让人给它备好了马。}",
					"[img]gfx/ui/events/event_63.png[/img]{He lasts until the third candle. The fourth is still burning when he tells you everything.\n\nPlace names. A gully. Which stream to ford twice. Which rock has a sentry behind it. He shakes while he talks — not from fear of you, but of the man still alive out there. A dozen of them, he says, and their chief sleeps with the strongbox.\n\nThe quartermaster hands you the charcoal. You draw a line across the map and circle where it ends.\n\n" + (dir == "" ? "The place lies " : "It lies to the " + dir + " of the company, ") + "and it is called " + name + ". Before dawn you have horses saddled for it.}");

				local typeName = L(camp.TypeZH, camp.TypeEN);

				this.List.push({
					id = 10,
					icon = "ui/icons/special.png",
					text = L("在地图上揭示了一处据点：" + name + "（" + typeName + (dir == "" ? "" : "，" + dir) + "）", "Revealed a location on the map: " + name + " (" + typeName + (dir == "" ? "" : ", " + dir) + ")")
				});

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("据点的战利品中必定有一件知名物品（武器 / 盾牌 / 护甲 / 头盔）", "Its loot holds at least one named item — weapon, shield, armor or helmet")
				});

				if (camp.Special != null)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/special.png",
						text = L("他还提到一件压在箱底的东西：" + camp.Special, "He also mentions something at the bottom of the strongbox: " + camp.Special)
					});
				}

			}
		});

		// 放人
		this.m.Screens.push({
			ID = "Spare",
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

				this.Text = L("[img]gfx/ui/events/event_100.png[/img]{你让人把绳子解开。他落在地上，膝盖先着地，半天没站起来。\n\n军需官在旁边看着，什么也没说，只把炭盆端走了。\n\n这件事没有结果。但那天夜里，仓库里的锁链没有再响过。}",
					"[img]gfx/ui/events/event_100.png[/img]{You have the rope cut. He hits the floor knees first, and doesn't get up for a long while.\n\nThe quartermaster watches, says nothing, and carries the brazier away.\n\nNothing comes of it. But that night, the chains in the storehouse stay quiet.}");

				::HumanSlaveCapture.changeCompanyMood(2, L("战团没有对一个被绑住的人动刑", "the company did not torture a bound man"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + ::Const.UI.Color.PositiveEventValue + "]+2[/color]", "Company morale [color=" + ::Const.UI.Color.PositiveEventValue + "]+2[/color]")
				});
			}
		});
	},

	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.countCaptives();
		this.m.Champions = ::HumanSlaveCapture.getChampionCaptives().len();
	},

	// 拷问的代价：优先拿普通俘虏开刀，没有了才动冠军
	function consumeVictim()
	{
		local pool = ::HumanSlaveCapture.getNonChampionCaptives();

		if (pool.len() == 0) pool = ::HumanSlaveCapture.getChampionCaptives();
		if (pool.len() == 0) return null;

		local item = pool[::Math.rand(0, pool.len() - 1)];
		local ret = {
			Name = "",
			NameEN = "",
			Champion = false
		};

		try { ret.Name = item.getName(); } catch (e) { ret.Name = ""; }
		try { ret.NameEN = ::HumanSlaveCapture.getCaptiveNameEN(item); } catch (e) { ret.NameEN = ret.Name; }
		try { ret.Champion = item.m.HSC_Champion == true; } catch (e) { ret.Champion = false; }

		::HumanSlaveCapture.removeCaptiveItem(item);

		return ret;
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;

		this.m.Title = ::HumanSlaveCapture.L("审讯俘虏", "The Interrogation");

		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		local normal = ::HumanSlaveCapture.getNonChampionCaptives().len();
		local champion = ::HumanSlaveCapture.getChampionCaptives().len();

		if (normal + champion <= 0) return;

		// 普通俘虏几乎没有分量；冠军俘虏一件就够把人从梦里拽起来
		local score = normal * 2 + champion * 50;

		this.m.Score = score;
	},

	function onClear()
	{
		this.m.Captives = 0;
		this.m.Champions = 0;
		this.m.VictimName = "";
		this.m.VictimChampion = false;
		this.m.CampName = "";
		this.m.Direction = "";
		this.m.SpecialName = "";
		this.m.Failed = false;
	}
});
