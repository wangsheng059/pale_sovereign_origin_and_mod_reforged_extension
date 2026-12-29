this.big_direwolf_event <- this.inherit("scripts/events/event", {
	m = {
		DirewolfItem = null,
		Wolfmaster = null
	},
	function create()
	{
		this.m.ID = "event.big_direwolf";
		this.m.Title = "扎营期间……";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = "%terrainImage%{你注意到 %wolfmaster%的巨狼最近又长大了，身形愈发魁梧骇人。当你随口​​提起它的成长时，%wolfmaster% 只是咧嘴一笑。%SPEECH_ON%没错，他的胃口也跟着变大了。几乎是吃不饱的样子，刚才还吞下一大块肉。不过好消息是，我觉得 %direwolf% 在战场上变得更凶悍了。%SPEECH_OFF%你心头不免闪过一丝担忧，但这头野兽受过良好训练，似乎对 %wolfmaster% 的指令仍是服从无比。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "冰原狼就是越大只越好。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				_event.m.DirewolfItem.m.Level = 2;
				local strangeMeat = this.World.Assets.getStash().getItemByID("supplies.strange_meat");


				this.List.push({
					id = 10,
					icon = "ui/items/" + strangeMeat.getIcon(),
					text = "你失去了 " + strangeMeat.getName()
				});

				this.List.push({
					id = 10,
					icon = "ui/items/" + _event.m.DirewolfItem.getIcon(),
					text = _event.m.DirewolfItem.getName() + " 在战斗中更为得力了。"
				});

				this.World.Assets.getStash().remove(strangeMeat);
			}

		});

	}

	function onUpdateScore()
	{
		if (!this.Const.DLC.Wildmen)
		{
			return;
		}

		if (!this.World.Flags.get("NorthExpansionActive"))
		{
			return;
		}

		local strangeMeat = this.World.Assets.getStash().getItemByID("supplies.strange_meat");
		if (strangeMeat == null)
		{
			return;
		}

		local brothers = this.World.getPlayerRoster().getAll();

		foreach( bro in brothers )
		{

			if (bro ==null || !bro.getSkills().hasSkill("trait.wolfmaster") || bro.getLevel() < 5)
			{
				continue;
			}

			local accessory = bro.getItems().getItemAtSlot(this.Const.ItemSlot.Accessory);
			if(accessory != null && accessory.getID() == "accessory.direwolf" )
			{
				this.m.DirewolfItem = accessory;
				this.m.Wolfmaster = bro;
				this.m.Score = 20;
				return;
			}
		}




	}

	function onPrepare()
	{

		local brothers = this.World.getPlayerRoster().getAll();

		foreach( bro in brothers )
		{

			if (bro ==null || !bro.getSkills().hasSkill("trait.wolfmaster") || bro.getLevel() < 5)
			{
				continue;
			}

			local accessory = bro.getItems().getItemAtSlot(this.Const.ItemSlot.Accessory);
			if(accessory != null && accessory.getID() == "accessory.direwolf" )
			{
				this.m.DirewolfItem = accessory;
				this.m.Wolfmaster = bro;
				this.m.Score = 20;
				return;
			}
		}
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"wolfmaster",
			this.m.Wolfmaster.getName()
		]);

		_vars.push([
			"direwolf",
			this.m.DirewolfItem.getName()
		]);
	}

	function onClear()
	{
		this.m.DirewolfItem = null;
		this.m.Wolfmaster = null;
	}

	function onDeserialize( _in )
	{
		this.m.CooldownUntil = _in.readF32();
		this.logInfo("big direwolf: " + this.m.CooldownUntil);
	}

});
