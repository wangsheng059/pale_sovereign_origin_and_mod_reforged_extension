this.player_is_sent_for_cultist_event <- this.inherit("scripts/events/event", {
	m = {
		Town = null
	},
	function create()
	{
		this.m.ID = "event.player_is_sent_for_cultist";
		this.m.Title = "在路上……";
		this.m.Cooldown = 9999.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_92.png[/img]{你的佣兵团似乎引起了路上一个信使的注意。%SPEECH_ON%{诸位大人，%direction%方的%settlement%急需援助，而且……}%SPEECH_OFF%那信使的眼睛突然向上翻起，嘴巴张开，从他一动不动的双唇间，从他大张的下巴里，传出一个诡异的声音。%SPEECH_ON%{只有最强者才配侍奉达库尔，所以我要用我自己的刀，把你耻辱地送到他面前。来找我，接受你的命运吧，否则我会出兵找到你，让你追悔莫及。}%SPEECH_OFF%信使猛地回过神来，含糊地嘟囔了几句，便踉踉跄跄地走开了。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "看来有人要和我们争夺达库尔的恩宠了。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
			}

		});
	}

	function onUpdateScore()
	{
		if (this.World.Assets.getOrigin().getID() != "scenario.cultists")
		{
			return;
		}

		local currentTile = this.World.State.getPlayer().getTile();

		if (!currentTile.HasRoad)
		{
			return;
		}

		if (this.World.Contracts.getActiveContract() != null)
		{
			return;
		}

		local towns = this.World.EntityManager.getSettlements();
		local nearestTown;
		local nearestDist = 9000;

		foreach( t in towns )
		{
			if (t.isSouthern())
			{
				continue;
			}
			if (!t.hasSituation("situation.cultist_incursion")) continue
			local d = t.getTile().getDistanceTo(currentTile) + this.Math.rand(0, 10);

			if (d < nearestDist && t.isAlliedWithPlayer() && this.World.FactionManager.getFaction(t.getFaction()).getContracts().len() != 0)
			{
				nearestTown = t;
				nearestDist = d;
			}
		}

		if (nearestTown == null)
		{
			return;
		}

		this.m.Town = nearestTown;
		this.m.Score = 5
		
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"settlement",
			this.m.Town.getName()
		]);
		_vars.push([
			"direction",
			this.Const.Strings.Direction8[this.World.State.getPlayer().getTile().getDirection8To(this.m.Town.getTile())]
		]);
	}

	function onClear()
	{
		this.m.Town = null;
	}

});

