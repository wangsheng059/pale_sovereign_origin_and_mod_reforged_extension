// Осады: оповещения (начало, гарнизон устоял, город пал) и сам бой за город.
this.conquest_siege_event <- this.inherit("scripts/events/event", {
	m = {
		Request = null,
		Town = null,
		Enemy = "",
		Start = "Defend"
	},
	function create()
	{
		this.m.ID = "event.conquest_siege";
		this.m.Title = "";
		this.m.Cooldown = 0.0;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "SiegeStarted",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("siege_started");
				this.Options[0].Text = ::Conquest.T("siege_started_ok");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
			}

		});
		this.m.Screens.push({
			ID = "SiegeHeld",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("siege_held");
				this.Options[0].Text = ::Conquest.T("siege_held_ok");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
			}

		});
		this.m.Screens.push({
			ID = "SiegeLost",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("siege_lost");
				this.Options[0].Text = ::Conquest.T("siege_lost_ok");
			}

		});
		this.m.Screens.push({
			ID = "Defend",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						::Conquest.launchBattle(_event);
						return 0;
					}

				},
				{
					Text = "",
					function getResult( _event )
					{
						_event.registerToShowAfterCombat(null, null);
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("siege_defend");
				this.Options[0].Text = ::Conquest.T("siege_defend_go");
				this.Options[1].Text = ::Conquest.T("assault_no");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
			}

		});
		this.m.Screens.push({
			ID = "Won",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("siege_won");
				this.Options[0].Text = ::Conquest.T("siege_won_ok");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";

				if (_event.m.Town != null && !_event.m.Town.isNull())
				{
					::Conquest.resolveEvent(_event, true);
				}
			}

		});
		this.m.Screens.push({
			ID = "Lost",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("siege_fell");
				this.Options[0].Text = ::Conquest.T("siege_lost_ok");
				if (_event.m.Town != null && !_event.m.Town.isNull())
				{
					local receipt = ::Conquest.resolveEvent(_event, false);
					if (receipt != null && receipt.Outcome == "retreat") this.Text = "你撤出了战场，围攻仍在继续。";
				}
			}

		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
	}

	function onPrepare()
	{
		this.m.Title = ::Conquest.T("siege_title");
		local stats = this.World.Statistics.getFlags();
		local notice = stats.get("ConquestNotice");

		if (notice != false && notice != "")
		{
			// Оповещение из ::Conquest.notify
			local town = this.World.getEntityByID(stats.get("ConquestNoticeTown"));
			this.m.Town = town != null ? ::WeakTableRef(town) : null;
			this.m.Enemy = stats.get("ConquestNoticeEnemy");
			this.m.Start = notice;
			stats.set("ConquestNotice", "");
		}
		else if (::Conquest.Target != null && !::Conquest.Target.isNull())
		{
			// Игрок пришёл защищать город
			local town = ::Conquest.Target.get();
			this.m.Town = ::WeakTableRef(town);
			this.m.Request = ::Conquest.makeRequest(town, "ConquestSiege");
			local f = ::Conquest.getSiegeFaction(town);
			this.m.Enemy = f != null ? f.getName() : ::Conquest.T("the_enemy");
			this.m.Start = "Defend";
		}
	}

	function onPrepareVariables( _vars )
	{
		local town = this.m.Town != null && !this.m.Town.isNull() ? this.m.Town.get() : null;
		_vars.push([
			"townname",
			town != null ? town.getName() : ::Conquest.T("town")
		]);
		_vars.push([
			"enemy",
			this.m.Enemy
		]);
		_vars.push([
			"garrison",
			town != null ? ::Conquest.N(::Conquest.Garrison[::Conquest.getGarrisonLevel(town)]) : ::Conquest.T("none")
		]);
	}

	function onDetermineStartScreen()
	{
		return this.m.Start;
	}

	function onClear()
	{
		this.m.Town = null;
		this.m.Request = null;
		this.m.Enemy = "";
		this.m.Start = "Defend";
	}

});
