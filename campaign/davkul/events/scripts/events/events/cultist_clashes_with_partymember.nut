this.cultist_clashes_with_partymember <- this.inherit("scripts/events/event", {
	m = {
		Image = "",
		CultistBro = null,
		OtherBro = null,
		FearOrHate = null,
	},
	function create()
	{
		this.m.ID = "event.cultist_clashes_with_partymember";
		this.m.Title = "旅途中……";
		this.m.Cooldown = 25.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "%image%{%OtherBro%盯着%CultistBro%已经有一阵子了。他啐了一口，用手背抹了抹鼻子。他脸色阴沉，在众人注视下似乎在自言自语。%SPEECH_ON%要是我们放任死人再次行走，古神会扒了我们的皮！你们这帮家伙可以带着自己在这世上做得对的念头去往来世，但我可不走那条懒散的路，照我算，那条路直通地狱。我一定要死得其所，为此我要砍倒见到的每一个该死的亡灵杂碎！%SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "这才对嘛！",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Casualty.getImagePath());
				local trait = this.new("scripts/skills/traits/hate_cultists_trait");
				_event.m.Casualty.getSkills().add(trait);
				this.List.push({
					id = 10,
					icon = trait.getIcon(),
					text = _event.m.Casualty.getName() + "现在仇恨邪教徒"
				});
			}

		});
	}

	function onUpdateScore()
	{
		//disabled
		return
		if (!this.Const.DLC.Unhold)
		{
			return;
		}
		if (this.World.Assets.getOrigin().getID() == "scenario.cultists") return

		local brothers = this.World.getPlayerRoster().getAll();
		local cultistBros = [];
		local otherBros = [];

		foreach( bro in brothers )
		{
			if (bro.getSkills().hasSkill("background.cultist")) cultistBros.push(bro)
			if (bro.getSkills().hasSkill("trait.hate_cultists") || bro.getSkills().hasSkill("trait.fear_cultists")) otherBros.push(bro)
		}

		if (cultistBros.len() == 0 || otherBros.len() == 0)
		{
			return;
		}

		this.m.CultistBro = this.Math.randArray(cultistBros);
		this.m.OtherBro = this.Math.randArray(otherBros);
		this.m.FearOrHate = this.m.OtherBro.getSkills().hasSkill("trait.hate_cultists") ? "fears" : "hates"
		this.m.Score = 20;
	}

	function onPrepare()
	{
		this.m.Image = "[img]gfx/ui/events/event_46.png[/img]";
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"CultistBro",
			this.m.CultistBro.getName()
		]);
		_vars.push([
			"OtherBro",
			this.m.OtherBro.getName()
		]);
		_vars.push([
			"FearsHates",
			this.m.FearOrHate
		]);
	}

	function onClear()
	{
		this.m.CultistBro = null;
		this.m.OtherBro = null;
		this.m.Image = "";
	}

});

