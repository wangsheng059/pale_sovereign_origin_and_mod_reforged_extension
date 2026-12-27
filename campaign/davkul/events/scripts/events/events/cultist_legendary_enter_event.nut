this.cultist_legendary_enter_event <- this.inherit("scripts/events/event", {
	m = {},
	function create()
	{
		this.m.ID = "event.location.cultist_legendary_enter";
		this.m.Title = "当你接近时……";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_119.png[/img]{你悄然接近大祭祀场时，感到一股压抑而黑暗的存在弥漫在空气中。你能看到许多身影，身穿用破烂人皮拼凑而成的护甲。在他们中间，有一个身着华丽护甲的人影。%randombrother%凑到你身边，报告道：%SPEECH_ON%我听说过这个人。据说他是邪教的大祭司，是他们精神与世俗上的领袖。传说他亲自受到他们的黑暗之主达库尔的赐福，能用黑暗魔法增强他的献祭仪式。在这片场地的%direction0%和%direction1%方，还有两处较小的同类场所，那里存放着能在一定程度上保护持有者免受这种魔法影响的古老神器。此外，如果大祭司召唤，那里的人还可能前来增援。%SPEECH_OFF%也许我们应该先去那些地方看看。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "现在进攻！",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setAttackable(true);
							this.World.State.getLastLocation().setFaction(::LocalDavkul.faction().getID());
						}

						this.World.Events.showCombatDialog(true, false, true);
						return 0;
					}

				},
				{
					Text = "撤退。",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setVisited(false);
						}

						return 0;
					}

				}
			],
			function start( _event )
			{
			}
		});
		this.m.Screens.push({
			ID = "one_visited",
			Text = "[img]gfx/ui/events/event_119.png[/img]{你悄然接近大祭祀场时，感到一股压抑而黑暗的存在弥漫在空气中。你能看到许多身影，身穿用破烂人皮拼凑而成的护甲。%randombrother%凑到你身边，报告道：%SPEECH_ON%我听说过这个人。据说他是邪教的大祭司，是他们精神与世俗上的领袖。传说他亲自受到他们的黑暗之主达库尔的赐福，能用黑暗魔法增强他的献祭仪式。这片场地还有两处较小的同类场所，其中一处我们已经去过了。另一处还在%direction0%方。%SPEECH_OFF%也许我们应该先去那里，确保他们无法增援他们的首领。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "现在进攻！",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setAttackable(true);
							this.World.State.getLastLocation().setFaction(::LocalDavkul.faction().getID());
						}

						this.World.Events.showCombatDialog(true, false, true);
						return 0;
					}

				},
				{
					Text = "撤退。",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setVisited(false);
						}

						return 0;
					}

				}
			],
			function start( _event )
			{
			}
		});
		this.m.Screens.push({
			ID = "two_visited",
			Text = "[img]gfx/ui/events/event_119.png[/img]{你悄然接近大祭祀场时，感到一股压抑而黑暗的存在弥漫在空气中。你能看到许多身影，身穿用破烂人皮拼凑而成的护甲。%randombrother%凑到你身边，报告道：%SPEECH_ON%我听说过这个人。据说他是邪教的大祭司，是他们精神与世俗上的领袖。传说他亲自受到他们的黑暗之主达库尔的赐福，能用黑暗魔法增强他的献祭仪式。我们从那两处较小的场所得到的古老神器，应该能帮我们抵御这种影响。%SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "现在进攻！",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setAttackable(true);
							this.World.State.getLastLocation().setFaction(::LocalDavkul.faction().getID());
						}

						this.World.Events.showCombatDialog(true, false, true);
						return 0;
					}

				},
				{
					Text = "撤退。",
					function getResult( _event )
					{
						if (this.World.State.getLastLocation() != null)
						{
							this.World.State.getLastLocation().setVisited(false);
						}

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
		local ritualsites = []
		foreach (settlement in ::LocalDavkul.faction().getSettlements()){
			if (settlement.m.TypeID == "location.cultist_minor_ritual_site"){
				ritualsites.push(settlement)
			}
		}
		foreach (i, sett in ritualsites)
		{
			_vars.push([
			"direction" + i,
			this.Const.Strings.Direction8[this.World.State.getPlayer().getTile().getDirection8To(sett.getTile())]
			]);
		}

	}

	function onDetermineStartScreen()
	{

		local ritualsites = ::LocalDavkul.faction().m.Flags.get("RitualSitesBeat")
		if (::LocalDavkul.Debug) ::LocalDavkul.log("RitualSitesBeat " + ritualsites, "mod_cultists")
		if (ritualsites == 1 ) return "one_visited"
		else if (ritualsites == 0) return "A"
		else return "two_visited"
	}

	function onClear()
	{
	}

});
