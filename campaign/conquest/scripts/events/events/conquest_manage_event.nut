// Управление своим поселением: пристройки, здания в городе, процветание. Открывается Ctrl+K.
// Интерфейс событий показывает максимум 6 кнопок, при 7+ он ломается, поэтому все списки постраничные.
this.conquest_manage_event <- this.inherit("scripts/events/event", {
	m = {
		Town = null,
		Page = 0
	},
	function create()
	{
		this.m.ID = "event.conquest_manage";
		this.m.Title = "";
		this.m.Cooldown = 0.0;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				local town = _event.m.Town.get();
				::Conquest.updateConstruction(town);
				_event.m.Page = 0;
				local text = ::Conquest.T("manage_intro");
				local last = town.getFlags().get("ConquestLastResult");

				if (last != false && last != "")
				{
					text = text + "\n\n[color=" + this.Const.UI.Color.PositiveEventValue + "]" + last + "[/color]";
				}

				local c = ::Conquest.getConstruction(town);

				if (c != null && c.Building != null)
				{
					local left = this.Math.max(0, c.Day - this.World.getTime().Days);
					text = text + "\n\n" + ::Conquest.T("manage_building") + ::Conquest.N(c.Building) + ::Conquest.T("manage_days_left") + left + ::Conquest.T("manage_busy");
				}

				local locs = [];

				foreach( a in town.getAttachedLocations() )
				{
					locs.push(a.getName() + (a.isActive() ? "" : ::Conquest.T("manage_ruined")));
				}

				text = text + "\n\n" + ::Conquest.T("manage_locations") + town.getAttachedLocations().len() + ::Conquest.T("of") + ::Conquest.getLocationLimit(town) + "): " + (locs.len() == 0 ? ::Conquest.T("none") : ::Conquest.join(locs)) + ".";
				local blds = [];

				foreach( b in town.m.Buildings )
				{
					if (b != null && b.getID() != "building.crowd")
					{
						blds.push(b.getName());
					}
				}

				text = text + "\n" + ::Conquest.T("manage_buildings") + ::Conquest.join(blds) + ::Conquest.T("manage_free_slots") + ::Conquest.getFreeTownSlots(town) + ").";
				local p = ::Conquest.getProsperity(town);
				text = text + "\n\n" + ::Conquest.T("manage_prosperity") + p + "/" + ::Conquest.MaxProsperity + ::Conquest.T("manage_prosperity_hint");
				text = text + "\n" + ::Conquest.T("manage_prices") + ::Conquest.pct(::Conquest.getBuyMult(town)) + ::Conquest.T("manage_sell") + ::Conquest.pct(::Conquest.getSellMult(town)) + ::Conquest.T("manage_hire") + ::Conquest.pct(::Conquest.getHiringMult(town)) + ::Conquest.T("manage_prices_end");
				local glvl = ::Conquest.getGarrisonLevel(town);
				text = text + "\n" + ::Conquest.T("manage_garrison") + ::Conquest.N(::Conquest.Garrison[glvl]) + (glvl > 0 ? ::Conquest.T("manage_upkeep") + ::Conquest.Garrison[glvl].Upkeep + ::Conquest.T("manage_upkeep2") + ::Conquest.Garrison[glvl].HoldChance + "%)" : "") + ".";

				if (::Conquest.isBesieged(town))
				{
					local f = ::Conquest.getSiegeFaction(town);
					local days = this.Math.max(0, town.getFlags().get("ConquestSiegeDeadline") - this.World.getTime().Days);
					text = text + "\n\n[color=" + this.Const.UI.Color.NegativeEventValue + "]" + ::Conquest.T("manage_besieged") + (f != null ? " (" + f.getName() + ")" : "") + ::Conquest.T("manage_siege_days") + days + ".[/color]";
				}

				this.Text = text;
				this.Options = [];

				if (::Conquest.isBesieged(town))
				{
					this.Options.push({
						Text = ::Conquest.T("opt_lift_siege"),
						function getResult( _event )
						{
							::Conquest.Target = ::WeakTableRef(_event.m.Town.get());
							::Conquest.PendingEvent = "event.conquest_siege";
							return 0;
						}

					});
				}
				else if (c == null)
				{
					this.Options.push({
						Text = ::Conquest.T("opt_locations"),
						function getResult( _event )
						{
							return "L";
						}

					});
					this.Options.push({
						Text = ::Conquest.T("opt_buildings"),
						function getResult( _event )
						{
							return "T";
						}

					});
				}

				if (glvl < ::Conquest.Garrison.len() - 1)
				{
					local g = ::Conquest.Garrison[glvl + 1];
					local canPay = this.World.Assets.getMoney() >= g.HireCost;
					this.Options.push({
						Text = ::Conquest.T("opt_garrison") + ::Conquest.N(g) + ::Conquest.T("opt_garrison2") + g.HireCost + " " + ::Conquest.T("crowns") + ", " + g.Upkeep + ::Conquest.T("opt_per_week") + (canPay ? "" : ::Conquest.T("not_enough_money")),
						CanPay = canPay,
						function getResult( _event )
						{
							if (this.CanPay)
							{
								::Conquest.hireGarrison(_event.m.Town.get());
							}

							return "A";
						}

					});
				}

				local repair = ::Conquest.getRepairCost(town);

				if (repair > 0)
				{
					local canPay = this.World.Assets.getMoney() >= repair;
					this.Options.push({
						Text = ::Conquest.T("opt_repair") + repair + " " + ::Conquest.T("crowns") + (canPay ? "" : ::Conquest.T("not_enough_money")),
						CanPay = canPay,
						function getResult( _event )
						{
							if (this.CanPay)
							{
								::Conquest.repairAll(_event.m.Town.get());
							}

							return "A";
						}

					});
				}

				this.Options.push({
					Text = ::Conquest.T("leave"),
					function getResult( _event )
					{
						return 0;
					}

				});
			}

		});
		this.m.Screens.push({
			ID = "L",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.Text = ::Conquest.T("locations_intro");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				local list = ::Conquest.getBuildable(_event.m.Town.get());

				if (list.len() == 0)
				{
					this.Text = this.Text + ::Conquest.T("locations_none");
				}

				_event.addPagedOptions(this, list, false);
			}

		});
		this.m.Screens.push({
			ID = "T",
			Text = "",
			Banner = "",
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.Text = ::Conquest.T("buildings_intro");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
				local list = ::Conquest.getBuildableTown(_event.m.Town.get());

				if (list.len() == 0)
				{
					this.Text = this.Text + ::Conquest.T("buildings_none");
				}

				_event.addPagedOptions(this, list, true);
			}

		});
	}

	// Кнопки «Построить…» по страницам + «Другие…» + «Назад», всего не больше 6.
	function addPagedOptions( _screen, _list, _isTown )
	{
		local perPage = _list.len() <= 5 ? 5 : 4;
		local pages = this.Math.max(1, (_list.len() + perPage - 1) / perPage);
		this.m.Page = this.m.Page % pages;
		local screenID = _isTown ? "T" : "L";
		_screen.Options = [];

		for( local i = this.m.Page * perPage; i < _list.len() && i < (this.m.Page + 1) * perPage; i = ++i )
		{
			local b = _list[i];
			local cost = ::Conquest.getCost(b);
			local canPay = this.World.Assets.getMoney() >= cost;
			_screen.Options.push({
				Text = ::Conquest.N(b) + " - " + cost + " " + ::Conquest.T("crowns") + ", " + b.Days + " " + ::Conquest.T("days_short") + (canPay ? "" : ::Conquest.T("not_enough_money")),
				Building = b,
				CanPay = canPay,
				IsTown = _isTown,
				ScreenID = screenID,
				function getResult( _event )
				{
					if (!this.CanPay)
					{
						return this.ScreenID;
					}

					::Conquest.orderBuilding(_event.m.Town.get(), this.Building, this.IsTown);
					return "A";
				}

			});
		}

		if (pages > 1)
		{
			_screen.Options.push({
				Text = ::Conquest.T("more_pages") + (this.m.Page + 1) + ::Conquest.T("of") + pages + ")",
				ScreenID = screenID,
				function getResult( _event )
				{
					_event.m.Page++;
					return this.ScreenID;
				}

			});
		}

		_screen.Options.push({
			Text = ::Conquest.T("back"),
			function getResult( _event )
			{
				return "A";
			}

		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
	}

	function onPrepare()
	{
		this.m.Title = ::Conquest.T("manage_title");
		this.m.Page = 0;

		if (::Conquest.Target != null && !::Conquest.Target.isNull())
		{
			this.m.Town = ::WeakTableRef(::Conquest.Target.get());
		}
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"townname",
			this.m.Town != null && !this.m.Town.isNull() ? this.m.Town.getName() : ::Conquest.T("settlement")
		]);
	}

	function onDetermineStartScreen()
	{
		return "A";
	}

	function onClear()
	{
		this.m.Town = null;
		this.m.Page = 0;
	}

});
