this.cultist_legendary_destroyed_event <- this.inherit("scripts/events/event", {
	m = {},
	function create()
	{
		this.m.ID = "event.location.cultist_legendary_destroyed";
		this.m.Title = "战斗之后";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_119.png[/img]你成功击败了大祭司和他的邪教徒。为保险起见，你命令手下摧毁他们的神器，亵渎这片土地。随着达库尔撤去他的存在，你能感到那股压迫感逐渐减弱。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "我们走吧。",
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
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{
	}

	function onDetermineStartScreen()
	{
		return "A"
	}

	function onClear()
	{
	}

});

