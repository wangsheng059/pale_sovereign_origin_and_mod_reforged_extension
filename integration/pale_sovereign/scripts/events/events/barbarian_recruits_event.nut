this.barbarian_recruits_event <- this.inherit("scripts/events/event", {
	m = {
		Dude = null,
		Town = null
	},

	function create()
	{
		this.m.ID = "event.barbarian_recruits";
		this.m.Title = "在%townname%";
		this.m.Cooldown = 99999.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_138.png[/img]一名男子在人群中横冲直撞，推开所有挡路的人。他直直朝你走来，却被两名守卫拦下。那人比了个手势，表示无意伤人，你示意让开。出乎意料的是，这么高大的一个人，开口却是轻声细语。%SPEECH_ON%听说你正在招人。你的名字在雪原上传得很响，我想加入。%SPEECH_OFF%你正要问他为何该让他加入部族，这时 %randombrother% 插话了。%SPEECH_ON%那是 %recruit%。我听过他的大名。他可是个好战士 ── 至少传闻如此。%SPEECH_OFF%你的守卫停顿了一下，又补充道：%SPEECH_ON%不过我自己没见过就是了。人言可畏，也许我听到的都是假的。%SPEECH_OFF%",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "我们需要新血。",
					function getResult( _event )
					{
						this.World.getPlayerRoster().add(_event.m.Dude);
						this.World.getTemporaryRoster().clear();
						_event.m.Dude.onHired();
						_event.m.Dude = null;
						return 0;
					}

				},
				{
					Text = "暂时不需要。",
					function getResult( _event )
					{
						this.World.getTemporaryRoster().clear();
						_event.m.Dude = null;
						return 0;
					}

				}
			],
			function start( _event )
			{
				local roster = this.World.getTemporaryRoster();
				_event.m.Dude = roster.create("scripts/entity/tactical/player");
				_event.m.Dude.setStartValuesEx([
					"barbarian_background"
				]);
				_event.m.Dude.getBackground().buildDescription(true);
				_event.m.Dude.getItems().equip(this.new("scripts/items/accessory/warhound_item"));
				this.Characters.push(_event.m.Dude.getImagePath());
			}

		});
	}

	function onUpdateScore()
	{
		logInfo("update score: " + this.m.ID);
		if (!this.Const.DLC.Wildmen)
		{
			return;
		}

		local currentTile = this.World.State.getPlayer().getTile();

		local multiplier = 1;
		if (!this.Const.DLC.Wildmen)
		{
			return;
		}

		if (!this.World.Flags.get("NorthExpansionActive") )
		{
			return;
		}
		if (this.World.getPlayerRoster().getSize() >= this.World.Assets.getBrothersMax())
		{
			return;
		}
		local faction = this.World.FactionManager.getFactionOfType(this.Const.FactionType.Barbarians);
		local settlements = faction.getSettlements();
		local inBarbarianVillage = false;
		local town;
		local playerTile = this.World.State.getPlayer().getTile();
		logInfo("findTown");
		foreach( s in settlements )
		{

			if(s.isLocationType(this.Const.World.LocationType.Unique))
			{
				continue;
			}

			if (s.getTile().getDistanceTo(playerTile) <=4 )
			{
				town = s;
				inBarbarianVillage = true;
			}
		}
		if(!inBarbarianVillage)
		{
			logInfo("town not found");
			return
		}

		if (this.World.Ambitions.hasActiveAmbition() && this.World.Ambitions.getActiveAmbition().getID() == "ambition.roster_of_12")
		{
			multiplier = 2;
		}

		if(this.World.Flags.get("NorthExpansionCivilLevel") == 1) {
			multiplier = multiplier * 5;
		}

		this.m.Town = town;
		this.m.Score = 1 * multiplier;
		logInfo("updated score: " + this.m.ID + " - " + this.m.Score);
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{

		_vars.push([
			"townname",
			this.m.Town.getName()
		]);
		_vars.push([
			"recruit",
			this.m.Dude.getName()
		]);
	}

	function onClear()
	{
		this.m.Dude = null;
		this.m.Town = null;
	}

});
