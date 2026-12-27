// Сообщение о сборе налогов. Деньги уже начислены в ::Conquest.updateTaxes.
this.conquest_taxes_event <- this.inherit("scripts/events/event", {
	m = {
		Text = "",
		Total = 0
	},
	function create()
	{
		this.m.ID = "event.conquest_taxes";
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
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Text = ::Conquest.T("taxes_text");
				this.Options[0].Text = ::Conquest.T("taxes_ok");
				this.Banner = "ui/banners/" + this.World.Assets.getBanner() + "s.png";
			}

		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
	}

	function onPrepare()
	{
		this.m.Title = ::Conquest.T("taxes_title");
		local flags = this.World.Statistics.getFlags();
		local text = flags.get("ConquestTaxText");
		this.m.Text = text == false ? "" : text;
		this.m.Total = flags.get("ConquestTaxPending");
		flags.set("ConquestTaxPending", 0);
		flags.set("ConquestTaxReady", false);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"taxlist",
			this.m.Text
		]);
		_vars.push([
			"taxtotal",
			this.m.Total
		]);
	}

	function onDetermineStartScreen()
	{
		return "A";
	}

});
