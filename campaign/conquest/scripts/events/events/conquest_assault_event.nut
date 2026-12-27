// Не выпадает случайно (Score = 0); вызывается горячей клавишей через ::World.Events.fire.
this.conquest_assault_event <- this.inherit("scripts/events/event", {
	m = {
		Request = null,
		Town = null
	},
	function create()
	{
		this.m.ID = "event.conquest_assault";
		this.m.Title = "";
		this.m.Cooldown = 0.0;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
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
						// Сбрасываем ожидание итогов боя, иначе окно события возвращается снова.
						_event.registerToShowAfterCombat(null, null);
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("assault_A");
				this.Options[0].Text = ::Conquest.T("assault_go");
				this.Options[1].Text = ::Conquest.T("assault_no");
			}

		});
		this.m.Screens.push({
			ID = "Victory",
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
				this.Text = ::Conquest.T("assault_victory");
				this.Options[0].Text = ::Conquest.T("assault_victory_ok");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";

				if (_event.m.Town != null && !_event.m.Town.isNull())
				{
					local receipt = ::Conquest.resolveEvent(_event, true);
					if (receipt == null || !receipt.Captured) this.Text = "城镇归属已变，未提交占领。";
				}
			}

		});
		this.m.Screens.push({
			ID = "Defeat",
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
				::Conquest.resolveEvent(_event, false);
				this.Text = ::Conquest.T("assault_defeat");
				this.Options[0].Text = ::Conquest.T("assault_defeat_ok");
			}

		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
	}

	function onPrepare()
	{
		this.m.Title = ::Conquest.T("assault_title");
		if (::Conquest.Target != null && !::Conquest.Target.isNull())
		{
			this.m.Town = ::WeakTableRef(::Conquest.Target.get());
			this.m.Request = ::Conquest.makeRequest(this.m.Town.get(), "ConquestAssault");
		}
	}

	function onPrepareVariables( _vars )
	{
		local town = this.m.Town != null && !this.m.Town.isNull() ? this.m.Town.get() : null;
		local owner = town != null ? ::Conquest.getDefenderFaction(town) : null;
		_vars.push([
			"townname",
			town != null ? town.getName() : ::Conquest.T("settlement")
		]);
		_vars.push([
			"ownername",
			owner != null ? owner.getName() : ::Conquest.T("the_locals")
		]);
	}

	function onDetermineStartScreen()
	{
		return "A";
	}

	function onClear()
	{
		this.m.Town = null;
		this.m.Request = null;
	}

});
