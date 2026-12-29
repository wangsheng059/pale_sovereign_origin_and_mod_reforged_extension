this.barbarian_raiders_intro_event <- this.inherit("scripts/events/event", {
	m = {
		Nearest = null,
		Avatar = null
	},
	function create()
	{
		this.m.ID = "event.barbarian_raiders_scenario_intro";
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_87.png[/img]{劫掠总有失手的时候，但这次的发展却出乎意料。有个僧侣开始胡说八道，什么要去南方当佣兵 ── 一群不讲规矩的蠢货，结果他还真把 %southerner% 和其他人给说动了。大多数人拿了他们那份战利品就往南跑了，连那僧侣也被一块带走。也罢，至少有个好消息：那种弱鸡，永远成不了好战士。你也听说过南方。那是一片炎热的土地，脚下尽是沙尘，从未见过雪。在那里，没有恐狼，只有大蛇成群结队地游荡；没有巨魔，反倒是石头会自己走路。那里的男人不用刀剑，而是扛着会轰鸣的铁棍。你听过南方的事，但决定不去。\n\n你 ── %avatarname%，[color=#bcad8c]%fathersname%[/color] 之子 ── 望了望身边仅存的同伴：%friend%，你最忠实的伙伴，还有 %other%。人不多，但总比什么都没有强。现在你只需要让他们动起来，找支商队，或者哪个不设防的村子，好好地劫上一票。父亲留下的那口箱子还搁在火堆边，你走过去，掀开了被烟熏黑的木盖。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "看看父亲留下了什么。",
					function getResult( _event )
					{
						return "B";
					}

				}
			],
			function start( _event )
			{
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				local brothers = this.World.getPlayerRoster().getAll();
                if (brothers.len()>0) _event.m.Avatar=brothers[0];
				foreach( bro in brothers )
				{
					if (bro.getFlags().get("IsPlayerCharacter"))
					{
						_event.m.Avatar = bro;
						break;
					}
				}
			}

		});
		this.m.Screens.push({
			ID = "B",
			Text = "[img]gfx/ui/events/event_12.png[/img]{油布一件件裹着的兵器在火光下泛出冷意：一柄宽刃的战斧、一根缀满铁刺的钉头锤、一柄狭长的长刀、一柄双手大剑，还有一柄沉得像墓碑的战锤。父亲从前说过，男人挑兵器，就像挑自己要走的路。%SPEECH_ON%头人，你挑哪个？%SPEECH_OFF%%friend% 在一旁问。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "握住那柄战斧。",
					function getResult( _event )
					{
						return "Ax";
					}

				},
				{
					Text = "拎起钉头锤。",
					function getResult( _event )
					{
						return "Mc";
					}

				},
				{
					Text = "抽出长刀。",
					function getResult( _event )
					{
						return "Bl";
					}

				},
				{
					Text = "双手端起长剑。",
					function getResult( _event )
					{
						return "Sw";
					}

				},
				{
					Text = "把战锤扛上肩。",
					function getResult( _event )
					{
						return "Hm";
					}

				}
			],
			function start( _event )
			{
			}

		});
		this.m.Screens.push({
			ID = "Ax",
			Text = "[img]gfx/ui/events/event_12.png[/img]{斧刃宽厚，斧背沉实。父亲用它劈开过盾阵，也劈开过冬天。你把它扛在肩上，觉得分量正好。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "去找营地。等我们赢得敬重，再进荣耀决斗圈。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local weapon = this.new("scripts/items/weapons/named/fathers_axe");
				if (_event.m.Avatar != null)
				{
					if (!_event.m.Avatar.getItems().equip(weapon)) ::PaleSovereign.FH.holdItem("NEM.Father", [weapon]);
				}
				this.List.push({ id = 10, icon = "ui/items/" + weapon.getIcon(), text = "你拿起了" + weapon.getName() });
			}

		});
		this.m.Screens.push({
			ID = "Mc",
			Text = "[img]gfx/ui/events/event_12.png[/img]{铁刺森然，棒身被血浸得发黑。这东西不讲什么技巧，只讲谁先倒下。你把它往地上一顿，冻土裂开一道口子。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "去找营地。等我们赢得敬重，再进荣耀决斗圈。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local weapon = this.new("scripts/items/weapons/named/fathers_mace");
				if (_event.m.Avatar != null)
				{
					if (!_event.m.Avatar.getItems().equip(weapon)) ::PaleSovereign.FH.holdItem("NEM.Father", [weapon]);
				}
				this.List.push({ id = 10, icon = "ui/items/" + weapon.getIcon(), text = "你拿起了" + weapon.getName() });
			}

		});
		this.m.Screens.push({
			ID = "Bl",
			Text = "[img]gfx/ui/events/event_12.png[/img]{刀身狭长，刃口薄得能映出火光。它不是用来格挡的，是用来在对手举刀之前先切进去的。你随手一挥，空气里响起一声极轻的哨音。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "去找营地。等我们赢得敬重，再进荣耀决斗圈。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local weapon = this.new("scripts/items/weapons/named/fathers_blade");
				if (_event.m.Avatar != null)
				{
					if (!_event.m.Avatar.getItems().equip(weapon)) ::PaleSovereign.FH.holdItem("NEM.Father", [weapon]);
				}
				this.List.push({ id = 10, icon = "ui/items/" + weapon.getIcon(), text = "你拿起了" + weapon.getName() });
			}

		});
		this.m.Screens.push({
			ID = "Sw",
			Text = "[img]gfx/ui/events/event_12.png[/img]{剑身笔直，剑格上还留着父亲刻下的一道浅痕。双手握住它的时候，你想起父亲说过：剑是留给懂得退让的人的。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "去找营地。等我们赢得敬重，再进荣耀决斗圈。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local weapon = this.new("scripts/items/weapons/named/fathers_sword");
				if (_event.m.Avatar != null)
				{
					if (!_event.m.Avatar.getItems().equip(weapon)) ::PaleSovereign.FH.holdItem("NEM.Father", [weapon]);
				}
				this.List.push({ id = 10, icon = "ui/items/" + weapon.getIcon(), text = "你拿起了" + weapon.getName() });
			}

		});
		this.m.Screens.push({
			ID = "Hm",
			Text = "[img]gfx/ui/events/event_12.png[/img]{锤头沉得像一块墓碑。挥起来慢，但砸下去的时候，甲片和骨头是一起碎的。你把柄上的旧绳又缠紧了一圈。}",
			Image = "",
			Banner = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "去找营地。等我们赢得敬重，再进荣耀决斗圈。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local weapon = this.new("scripts/items/weapons/named/fathers_hammer");
				if (_event.m.Avatar != null)
				{
					if (!_event.m.Avatar.getItems().equip(weapon)) ::PaleSovereign.FH.holdItem("NEM.Father", [weapon]);
				}
				this.List.push({ id = 10, icon = "ui/items/" + weapon.getIcon(), text = "你拿起了" + weapon.getName() });
			}

		});
	}

	function onUpdateScore()
	{
		return;
	}

	function onPrepare()
	{
        this.World.Flags.set("NorthExpansionActive",true);
        this.World.Flags.set("NorthExpansionCivilLevel",1);
        if (!::PaleSovereign.FH.on("BarbarianHub")) return;
		this.m.Title = "北境蛮族";

		local startingCamps = ::NorthMod.Mod.ModSettings.getSetting("StartingCamps").getValue()
		local revealAllCamps = false;

		try
		{
			revealAllCamps = ::NorthMod.Mod.ModSettings.getSetting("RevealAllCamps").getValue();
		}
		catch (eReveal)
		{
			revealAllCamps = false;
		}

		local barbarians = this.World.FactionManager.getFactionOfType(this.Const.FactionType.Barbarians);
		local playerTile = this.World.State.getPlayer().getTile()
		local camps = barbarians.getSettlements();
		local campDistances = [];

		foreach( c in camps )
		{
			if (c.getTypeID() != "location.barbarian_camp" &&
				c.getTypeID() != "location.barbarian_shelter" &&
				c.getTypeID() != "location.barbarian_sanctuary") {
				continue;
			}

			local d = playerTile.getDistanceTo(c.getTile());
			campDistances.push({
				Camp = c,
				Dist = d
			})

		}

		campDistances.sort(function ( _a, _b )
		{
			if (_a.Dist > _b.Dist)
			{
				return 1;
			}
			else if (_a.Dist < _b.Dist)
			{
				return -1;
			}

			return 0;
		});

		if (campDistances.len() == 0)
		{
			return;
		}

		this.m.Nearest = campDistances[0].Camp;

		if (revealAllCamps)
		{
			startingCamps = campDistances.len();
		}

		local revealed = 0;

		for(local i = 0; i < startingCamps && i < campDistances.len(); i++)
		{
			local c = campDistances[i].Camp;

			try
			{
				c.setDiscovered(true);
				c.setActive(true);
				this.World.uncoverFogOfWar(c.getTile().Pos, 500.0);
				revealed = revealed + 1;
			}
			catch (eCamp)
			{
			}
		}

		::logInfo("北境蛮族：开局揭示野蛮人营地 " + revealed + " / " + campDistances.len() + " 个（全部=" + revealAllCamps + "）");

	}

	function onPrepareVariables( _vars )
	{
		local brothers = this.World.getPlayerRoster().getAll();
		foreach (bro in brothers)
		{
			if (bro.getFlags().get("IsPlayerCharacter"))
			{
				_vars.push(["avatarname", bro.getNameOnly()]);
				break;
			}
		}
		_vars.push([
			"fathersname",
			this.World.Statistics.getFlags().get("BarbarianRaiderFathersName")!=null?this.World.Statistics.getFlags().get("BarbarianRaiderFathersName"):"老狼"
		]);

		_vars.push([
			"friend",
			brothers.len()>1?brothers[1].getName():"火塘边的老兵"
		]);
		_vars.push([
			"other",
			brothers.len()>2?brothers[2].getName():"同行的猎人"
		]);

		_vars.push([
			"southerner",
			this.Const.Strings.BarbarianNames[this.Math.rand(0, this.Const.Strings.BarbarianNames.len() - 1)]
		]);

		_vars.push([
			"camp",
			this.m.Nearest != null ? this.m.Nearest.getName() : "北方的营地"
		]);

		_vars.push([
			"chieftain",
			"部众长老"
		]);

	}

	function onClear()
	{
	}

});
