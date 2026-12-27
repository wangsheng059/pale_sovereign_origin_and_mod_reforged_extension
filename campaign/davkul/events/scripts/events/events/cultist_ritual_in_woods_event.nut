this.cultist_ritual_in_woods_event <- this.inherit("scripts/events/event", {
	m = {
		Cultist = null
	},
	function create()
	{
		this.m.ID = "event.ritual_woods";
		this.m.Title = "在途中……";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_33.png[/img]穿过一片黑暗的森林时，你听见茂密的灌木丛中某处传来低语和吟唱。突然，一声尖叫划破夜空，吟唱戛然而止。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "我们去看看。",
					function getResult( _event )
					{
						return "Arrival";
					}

				},
				{
					Text = "赶紧离开这鬼地方。",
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
		this.m.Screens.push({
			ID = "Arrival",
			Text = "[img]gfx/ui/events/event_140.png[/img]你命令佣兵团悄悄前进。最终，你们来到了案发现场。一群邪教徒围在一位贵族的尸体旁，正在把他切成碎块。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "趁他们分神，干掉他们！",
					function getResult( _event )
					{
						return "Attack1";
					}

				},
				{
					Text = "先包围他们，再发动进攻。",
					function getResult( _event )
					{
						return "Attack2";
					}

				},
				{
					Text = "该走了。马上。",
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
		this.m.Screens.push({
			ID = "Attack1",
			Text = "[img]gfx/ui/events/event_140.png[/img]你下令进攻。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "拿起武器！",
					function getResult( _event )
					{
						local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						#properties.CombatID = "Event";
						properties.Music = this.Const.Music.CivilianTracks;
						properties.IsAutoAssigningBases = false;
						properties.Entities = [];
						properties.PlayerDeploymentType = this.Const.Tactical.DeploymentType.LineBack;
						properties.EnemyDeploymentType = this.Const.Tactical.DeploymentType.Center;

						this.Const.World.Common.addUnitsToCombat(properties.Entities, this.Const.World.Spawn.CultistRoamers, 150*_event.getReputationToDifficultyLightMult(), this.World.FactionManager.getFactionOfType(this.Const.FactionType.Cultists).getID());
						_event.registerToShowAfterCombat( "Victory", "Defeat" )


						this.World.State.startScriptedCombat(properties, false, false, true);
						return 0;
					}

				}
			],
			function start( _event )
			{
			}

		});
		this.m.Screens.push({
			ID = "Attack2",
			Text = "[img]gfx/ui/events/event_140.png[/img]你的手下悄无声息地包抄了敌军。几分钟后，你高声下达了进攻命令。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "拿起武器！",
					function getResult( _event )
					{
						local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						#properties.CombatID = "Event";
						properties.Music = this.Const.Music.CivilianTracks;
						properties.IsAutoAssigningBases = false;
						properties.Entities = [];
						properties.PlayerDeploymentType = this.Const.Tactical.DeploymentType.Circle;
						properties.EnemyDeploymentType = this.Const.Tactical.DeploymentType.Center;

						this.Const.World.Common.addUnitsToCombat(properties.Entities, this.Const.World.Spawn.CultistRoamers, 150*_event.getReputationToDifficultyLightMult(), this.World.FactionManager.getFactionOfType(this.Const.FactionType.Cultists).getID());

						_event.registerToShowAfterCombat( "Victory", "Defeat" )
						this.World.State.startScriptedCombat(properties, false, false, false);
						return 0;
					}

				}
			],
			function start( _event )
			{
			}

		});
		this.m.Screens.push({
			ID = "Victory",
			Text = "[img]gfx/ui/events/event_140.png[/img]你的手下砍倒了那些邪教徒。他们的受害者已经无法挽救，但至少手下们从他的尸体上搜刮到了一些值钱的东西。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "我们为你报仇了，贵族大人。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local loot =
				[
					"scripts/items/loot/signet_ring_item",
					"scripts/items/loot/valuable_furs_item",
					"scripts/items/armor/linen_tunic"
				]
				foreach (script in loot){
					local item = this.new(script)
					this.World.Assets.getStash().add(this.new(item));
					this.List.push({
						id = 10,
						icon = "ui/items/" + item.getIcon(),
						text = "你获得了" + item.getName()
					});

				}

			}

		});
		this.m.Screens.push({
			ID = "Defeat",
			Text = "[img]gfx/ui/events/event_140.png[/img]事实证明，邪教徒对你的佣兵团来说太强了。你在灌木丛中狼狈撤退时，心里明白你倒下的兄弟们将会遭遇和那位贵族一样的命运。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "真是一场耻辱的惨败。",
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
		if (this.World.getTime().IsDaytime)
		{
			return;
		}

		local currentTile = this.World.State.getPlayer().getTile();

		if (currentTile.Type != this.Const.World.TerrainType.Forest && currentTile.Type != this.Const.World.TerrainType.LeaveForest && currentTile.Type != this.Const.World.TerrainType.AutumnForest)
		{
			return;
		}

		this.m.Score = 100;
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{

	}

	function onClear()
	{

	}

});

