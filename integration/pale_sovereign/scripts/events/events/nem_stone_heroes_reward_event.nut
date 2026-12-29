
this.nem_stone_heroes_reward_event <- this.inherit("scripts/events/event", {
	m = {
		ItemName = "",
		ItemIcon = "",
		Items = [],
		Names = [],
		OptionNames = [],
		Taken = []
	},

	function create()
	{
		this.m.ID = "event.nem_stone_heroes_reward";
		this.m.Title = "石之英雄";
		this.m.IsSpecial = true;

		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_139.png[/img]{蛮王跪在雪里，用一柄断斧撑着身体。他没有求饶，只是咧嘴笑了一下，齿缝里全是血。%SPEECH_ON%按我们的规矩，胜者可以取走王身上的东西。%SPEECH_OFF%他把装备一件一件摆在那块最大的石头上，然后闭上了眼睛。\n\n石阵四周的野蛮人一个接一个跪了下去。斧、刀、盔甲，你要带走哪一份？}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						_event.takeItem(0);
						return "Done";
					}
				},
				{
					Text = "",
					function getResult( _event )
					{
						_event.takeItem(1);
						return "Done";
					}
				},
				{
					Text = "",
					function getResult( _event )
					{
						_event.takeItem(2);
						return "Done";
					}
				}
			],
			Banner = "",
			function start( _event )
			{
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				_event.prepareItems();

				for ( local i = 0; i < this.Options.len(); i = ++i )
				{
					if (i < _event.m.OptionNames.len())
					{
						this.Options[i].Text = _event.m.OptionNames[i];
					}
				}
			}
		});

		this.m.Screens.push({
			ID = "Done",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "北方之王，如今只剩这块石头。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],
			Banner = "",
			function start( _event )
			{
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				this.Text = "[img]gfx/ui/events/event_139.png[/img]{你把 " + _event.m.ItemName + " 从那块石头上拿了起来。北方的风掠过石阵，像是有什么很老的东西在低声认可。\n\n跪着的野蛮人抬起头，用生硬的通用语喊出了一个词——北方之王。从今天起，这是你的了。}";
				foreach ( t in _event.m.Taken )
				{
					this.List.push({
						id = 10,
						icon = "ui/items/" + t.icon,
						text = t.name
					});
				}
				this.List.push({
					id = 11,
					icon = "ui/icons/special.png",
					text = "你获得了「北方之王」的头衔与特性"
				});
			}
		});
	},

	function pickPath( _kind )
	{
		local list;

		if (_kind == "helmet")
		{
			list = this.Const.Items.NamedBarbarianHelmets;
		}
		else if (_kind == "armor")
		{
			list = this.Const.Items.NamedBarbarianArmors;
		}
		else
		{
			list = this.Const.Items.NamedBarbarianWeapons;
		}

		if (list == null || list.len() == 0)
		{
			return null;
		}

		local pool = [];

		foreach ( p in list )
		{
			if (_kind == "axe" && p.find("axe") == null)
			{
				continue;
			}

			if (_kind == "cleaver" && p.find("cleaver") == null && p.find("bardiche") == null && p.find("blade") == null)
			{
				continue;
			}

			pool.push(p);
		}

		if (pool.len() == 0)
		{
			return null;
		}

		return pool[this.Math.rand(0, pool.len() - 1)];
	},

	function prepareItems()
	{
		this.m.Items = [];
		this.m.Names = [];
		this.m.Taken = [];

		local kinds = [
			"axe",
			"cleaver",
			"helmet",
			"armor"
		];
		local fallbacks = [
			"weapons/named/named_greataxe",
			"weapons/named/named_bardiche",
			"helmets/named/named_nordic_helmet_with_closed_mail",
			"armor/named/named_skull_and_chain_armor"
		];

		for ( local i = 0; i < kinds.len(); i = ++i )
		{
			local path = this.pickPath(kinds[i]);

			if (path == null)
			{
				path = fallbacks[i];
			}

			local item = null;

			try
			{
				item = this.new("scripts/items/" + path);
			}
			catch (e)
			{
				this.logInfo("石之英雄：生成遗物失败 " + path + " : " + e);
			}

			if (item != null)
			{
				local hasRogue = false;

				try
				{
					if (::RogueGear != null)
					{
						hasRogue = true;
					}
				}
				catch (eRogue)
				{
				}

				if (hasRogue)
				{
					try
					{
						local named = null;

						if (("NameList" in item.m) && item.m.NameList != null && item.m.NameList.len() != 0)
						{
							named = item.m.NameList[this.Math.rand(0, item.m.NameList.len() - 1)];
						}

						if (named != null && named != "")
						{
							item.setName(named);
						}
						else
						{
							item.setName(item.createRandomName());
						}
					}
					catch (eBase)
					{
					}

					try
					{
						::RogueGear.ensure(item);
						::RogueGear.applySetTag(item, true, "northking");
						::RogueGear.fixSetName(item);
					}
					catch (eRogue2)
					{
						this.logInfo("石之英雄：套装词条处理失败 " + eRogue2);
						hasRogue = false;
					}

					try
					{
						if (item.m.RogueEvolution_RogueGear == null || item.m.RogueEvolution_RogueGear.Set != "northking")
						{
							hasRogue = false;
						}
					}
					catch (eRogue3)
					{
						hasRogue = false;
					}
				}

				if (!hasRogue)
				{
					try
					{
						item.setName(item.createRandomName());
					}
					catch (eName)
					{
						this.logInfo("石之英雄：生成随机名失败 " + eName);
					}

					try
					{
						item.setName("北方之王的" + item.getName());
					}
					catch (e2)
					{
					}
				}
			}

			local label = "北方之王的遗物";

			if (item != null)
			{
				try
				{
					label = item.getName();
				}
				catch (e3)
				{
				}
			}

			this.m.Items.push(item);
			this.m.Names.push(label);
		}

		this.m.OptionNames = [];

		if (this.m.Names.len() >= 4)
		{
			this.m.OptionNames.push(this.m.Names[0]);
			this.m.OptionNames.push(this.m.Names[1]);
			this.m.OptionNames.push(this.m.Names[2] + " ＋ " + this.m.Names[3]);
		}
	},

	function takeItem( _index )
	{
        if (this.World.Flags.get("NEM_StoneHeroesRewardPending")!=true) return;
        local bundle=[];
		local indexes = [ _index ];

		if (_index == 2)
		{
			indexes = [ 2, 3 ];
		}

		this.m.Taken = [];
		local names = [];

		foreach ( i in indexes )
		{
			local item = null;

			try
			{
				item = this.m.Items[i];
			}
			catch (e)
			{
			}

			if (item == null)
			{
				continue;
			}

			local label = "北方之王的遗物";

			try
			{
				label = this.m.Names[i];
			}
			catch (e0)
			{
			}

			names.push(label);

			local icon = "unknown";

			try
			{
				icon = item.getIcon();
			}
			catch (e1)
			{
			}

			this.m.Taken.push({
				name = label,
				icon = icon
			});

            bundle.push(item);
		}

		if (names.len() == 0)
		{
			return;
		}

        local S=::PaleSovereign;
        if (S.isActive()) bundle.push(this.new("scripts/items/misc/pale_jade_item"));
        if (!S.FH.holdItem("FirstLoot.StoneHeroes",bundle)) return;
		this.m.ItemName = names[0];

		for ( local k = 1; k < names.len(); k = ++k )
		{
			this.m.ItemName = this.m.ItemName + " 与 " + names[k];
		}

		try
		{
			this.m.ItemIcon = this.m.Taken[0].icon;
		}
		catch (eIcon)
		{
		}

		local bro = ::NorthMod.Fixes.DuelBro;

		if (bro == null)
		{
			try
			{
				foreach ( b in this.World.getPlayerRoster().getAll() )
				{
					if (b.getSkills().hasSkill("trait.player"))
					{
						bro = b;
						break;
					}
				}

				if (bro == null)
				{
					local all = this.World.getPlayerRoster().getAll();

					if (all.len() != 0)
					{
						bro = all[0];
					}
				}
			}
			catch (ePick)
			{
			}
		}

		if (bro != null)
		{
			try
			{
				if (bro.getTitle() != "北方之王")
				{
					bro.setTitle("北方之王");
				}
			}
			catch (e4)
			{
				this.logInfo("石之英雄：设置头衔失败 " + e4);
			}

			try
			{
				if (!bro.getSkills().hasSkill("trait.nem_king"))
				{
					bro.getSkills().add(this.new("scripts/skills/traits/nem_king_trait"));
				}
			}
			catch (e5)
			{
				this.logInfo("石之英雄：添加特性失败 " + e5);
			}
		}

		this.World.Flags.set("NEM_StoneHeroesCleared", true);
		this.World.Flags.set("NEM_StoneHeroesRewardPending", false);
		::NorthMod.Fixes.PendingStoneHeroesReward = false;

		try
		{
			local amb = this.World.Ambitions.getAmbition("ambition.king");

			if (amb != null)
			{
				amb.m.heroesSpawned = true;
				amb.m.heroesConquered = true;
			}
		}
		catch (e6)
		{
			this.logInfo("石之英雄：标记野心失败 " + e6);
		}

		this.logInfo("石之英雄：玩家获得了 " + this.m.ItemName + "，并加冕为北方之王");
	},

	function onDetermineStartScreen()
	{
		return "A";
	}
});
