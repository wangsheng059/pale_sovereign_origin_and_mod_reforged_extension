
this.nem_stone_heroes_challenge_event <- this.inherit("scripts/events/event", {
	m = {
		ChampBro = null,
		Speaker = null,
		CanChallenge = false,
		CanRetire = false
	},

	function create()
	{
		this.m.ID = "event.nem_stone_heroes_challenge";
		this.m.Title = "石之英雄";
		this.m.IsSpecial = true;

		this.m.Screens.push({
			ID = "A",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],
			Banner = "",
			function start( _event )
			{
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				_event.pickChampion();

				local name = _event.m.ChampBro != null ? _event.m.ChampBro.getName() : "你";
				local conquered = ::World.Flags.get("NEM_StoneHeroesCleared") == true;

				if (_event.m.CanRetire)
				{
					local speaker = _event.m.Speaker != null ? _event.m.Speaker.getName() : "有人在旁边";
					this.Text = "[img]gfx/ui/events/event_139.png[/img]{石阵的火还烧着，但已经没有人守着它了。蛮王的坟就在那块最大的石头下面，雪盖了一半。\n\n你在这里做过王，也在这里杀过王。北方的风从石缝里穿过去，声音像很多年前有人在低声说话。\n\n" + speaker + "把剑横在膝上，看着那堆火，忽然开口：%SPEECH_ON%头人，打完了。往后的仗，还打吗？%SPEECH_OFF%}";

					this.Options = [
						{
							Text = "不打了，把剑埋在这块石头下面吧。",
							function getResult( _event )
							{
								::NorthMod.Fixes.RetirePending = true;
								return 0;
							}
						},
						{
							Text = "再等等，北边还有事没做完。",
							function getResult( _event )
							{
								::NorthMod.Fixes.resetStoneHeroesVisit();
								return 0;
							}
						}
					];
				}
				else if (_event.m.CanChallenge && !conquered)
				{
					this.Text = "[img]gfx/ui/events/event_139.png[/img]{石堆前燃着一圈火。几十个野蛮人围坐在石阵四周，没有人起身迎战，只有一个披着熊皮的男人站在最大的那块石头上，手里提着一柄缺口累累的大斧。\n\n他低头打量你们，用北方土语开口：%SPEECH_ON%这里是第一位北方之王的坟。想从这儿带走什么，就先打赢我——一对一，按我们的规矩。%SPEECH_OFF%石阵四周的野蛮人开始用斧柄敲地，声音越来越响。\n\n" + (_event.m.Speaker != null ? _event.m.Speaker.getName() : "有人") + "把手按在剑柄上，回头看你。}";

					this.Options = [
						{
							Text = "我亲自上。",
							function getResult( _event )
							{
								_event.startDuel();
								return 0;
							}
						},
						{
							Text = "今天不打了。",
							function getResult( _event )
							{
								::NorthMod.Fixes.resetStoneHeroesVisit();
								return 0;
							}
						}
					];
				}
				else if (conquered)
				{
					this.Text = "[img]gfx/ui/events/event_139.png[/img]{蛮王的坟前已经没有人守着了。石阵空了一半，剩下的人看见你们就远远让开。\n\n这里的事已经了结了。但「北方之王」还不只是一个死人留下的名号——声望、战功、被烧掉的营地，这些还差着。}";

					this.Options = [
						{
							Text = "还没完，我会再回来。",
							function getResult( _event )
							{
								return 0;
							}
						}
					];
				}
				else
				{
					this.Text = "[img]gfx/ui/events/event_139.png[/img]{石堆前燃着一圈火。几十个野蛮人围坐在石阵四周，没有人起身迎战，只有一个披着熊皮的男人站在最大的那块石头上，手里提着一柄缺口累累的大斧。\n\n他扫了你们一眼，摇了摇头，用北方土语说了一句什么。旁边一个会说通用语的老者替他把话翻过来：%SPEECH_ON%这里的规矩是：想要王的名号，才配来取王的东西。你们还没走上那条路。%SPEECH_OFF%人群让开一条路。石阵的火还在烧，但他已经把身子转过去了。}";

					this.Options = [
						{
							Text = "那么，等我真想当王的时候再来。",
							function getResult( _event )
							{
								::NorthMod.Fixes.resetStoneHeroesVisit();
								return 0;
							}
						}
					];
				}
			}
		});
	},

	function pickChampion()
	{
		local brothers = this.World.getPlayerRoster().getAll();
		local best = null;
		local bestLevel = -1;

		foreach( bro in brothers )
		{
			if (bro.getSkills().hasSkill("trait.player"))
			{
				this.m.ChampBro = bro;
				break;
			}

			if (bro.getLevel() > bestLevel)
			{
				best = bro;
				bestLevel = bro.getLevel();
			}
		}

		if (this.m.ChampBro == null)
		{
			this.m.ChampBro = best;
		}

		this.m.Speaker = null;
		local bestOther = null;
		local bestOtherLevel = -1;

		foreach( bro in brothers )
		{
			if (bro.getSkills().hasSkill("trait.player"))
			{
				continue;
			}

			if (bro.getLevel() > bestOtherLevel)
			{
				bestOther = bro;
				bestOtherLevel = bro.getLevel();
			}
		}

		this.m.Speaker = bestOther;

		this.m.CanChallenge = false;
		this.m.CanRetire = false;

		try
		{
			local active = this.World.Ambitions.getActiveAmbition();

			if (active != null && active.getID() == "ambition.king")
			{
				this.m.CanChallenge = true;
			}
		}
		catch (e)
		{
			this.logInfo("石之英雄：读取当前野心失败 " + e);
		}

		try
		{
			if (this.World.Flags.get("NEM_KingAmbitionDone") == true)
			{
				this.m.CanRetire = true;
			}
			else
			{
				local amb = this.World.Ambitions.getAmbition("ambition.king");

				if (amb != null && amb.isDone())
				{
					this.m.CanRetire = true;
				}
			}
		}
		catch (e2)
		{
			this.logInfo("石之英雄：读取野心完成状态失败 " + e2);
		}
	},

	function stripKingBuffs()
	{
		try
		{
			foreach ( e in this.Tactical.Entities.getAllInstancesAsArray() )
			{
				if (e == null || !e.isAlive() || e.getFaction() == this.Const.Faction.Player)
				{
					continue;
				}

				try
				{
					e.getSkills().removeByID("racial.champion");
				}
				catch (eChamp)
				{
				}
			}
		}
		catch (eAll)
		{
			this.logInfo("石之英雄：部署后处理失败 " + eAll);
		}
	},

	function startDuel()
	{
		if (this.m.ChampBro == null)
		{
			return;
		}

		local faction = this.World.FactionManager.getFactionOfType(this.Const.FactionType.Barbarians);

		if (faction == null)
		{
			return;
		}

		try
		{
			this.m.ChampBro.getSkills().add(this.new("scripts/skills/special/duel_effect"));
		}
		catch (e0)
		{
		}

		local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
		properties.CombatID = "Duel";
		properties.Music = this.Const.Music.BarbarianTracks;
		properties.Entities = [];
		properties.IsLootingProhibited = true;

		local built = false;

		try
		{
			local tmp = [];
			this.Const.World.Common.addUnitsToCombat(tmp, this.Const.World.Spawn.BarbarianKing, 100, faction.getID());

			if (tmp.len() != 0)
			{
				local king = tmp[0];

				foreach ( e in tmp )
				{
					if (("Strength" in e) && ("Strength" in king) && e.Strength > king.Strength)
					{
						king = e;
					}
				}

				king.Row = 0;
				king.Name = "蛮王";
				king.Callback = function ( _entity, _tag )
				{
					_entity.setName("蛮王");

					try
					{
						_entity.getSkills().removeByID("racial.champion");
					}
					catch (eChamp)
					{
					}
				};
				properties.Entities.push(king);
				built = true;
				this.logInfo("石之英雄：蛮王兵种生成成功，ID=" + king.ID);
			}
		}
		catch (e1)
		{
			this.logInfo("石之英雄：用兵种表生成蛮王失败，改用神选者 " + e1);
		}

		if (!built)
		{
			properties.Entities.push({
				ID = this.Const.EntityType.BarbarianChosen,
				Name = "蛮王",
				Variant = 1,
				Row = 0,
				Script = "scripts/entity/tactical/humans/barbarian_chosen",
				Faction = faction.getID(),
				function Callback( _entity, _tag )
				{
					_entity.setName("蛮王");
				}
			});
		}

		properties.Players.push(this.m.ChampBro);
		properties.IsUsingSetPlayers = true;
		properties.IsFleeingProhibited = true;
		properties.PlayerDeploymentType = this.Const.Tactical.DeploymentType.Custom;
		properties.EnemyDeploymentType = this.Const.Tactical.DeploymentType.Line;
		properties.TemporaryEnemies = [
			faction.getID()
		];
		properties.PlayerDeploymentCallback = function ()
		{
			::NorthMod.Utils.duelDeployment(properties);
		};

		local placeActors = ::NorthMod.Utils.duelPlaceActors.bindenv(this);
		local stripKing = this.stripKingBuffs.bindenv(this);
		properties.AfterDeploymentCallback = function ()
		{
			placeActors();
			stripKing();
		};

		if (!::NorthMod.beginFoot(this.m.ChampBro,"stone")) return;
        foreach (t in properties.Entities) t.PaleMountDecided <- true;
        ::NorthMod.Fixes.DuelPending = true;
		::NorthMod.Fixes.DuelBro = this.m.ChampBro;

		::NorthMod.Fixes.resetStoneHeroesVisit();

		this.World.State.startScriptedCombat(properties, false, false, false);
	},

	function onDetermineStartScreen()
	{
		return "A";
	}
});
