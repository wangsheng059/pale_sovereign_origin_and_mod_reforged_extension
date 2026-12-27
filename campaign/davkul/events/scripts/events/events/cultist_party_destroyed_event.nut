this.cultist_party_destroyed_event <- this.inherit("scripts/events/event", {
	m = {
			SlavesFreed = 0,
			Reward = 0,
			DudeBackground = "",
			DudeName = null,
			Dude = null
		},
	function create()
	{
		this.m.ID = "event.party.cultist_destroyed";
		this.m.Title = "战斗之后";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_53.png[/img]{唯一幸存的祭品从被击倒的地方苏醒过来。他很感激你救了他，把从自己财物中找回的所有克朗都给了你。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "很高兴能帮上忙。",
					function getResult( _event )
					{
						this.World.Assets.addMoney(_event.m.Reward)
						_event.clearVars()
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + _event.m.Reward + "[/color]克朗"
				});
			}

		});

		this.m.Screens.push({
			ID = "B",
			Text = "[img]gfx/ui/events/event_53.png[/img]{幸存的祭品们从被击倒的地方苏醒过来。他们很感激你救了他们，把从自己财物中找回的所有克朗都给了你。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "很高兴能帮上忙。",
					function getResult( _event )
					{
						this.World.Assets.addMoney(_event.m.Reward);
						_event.clearVars()
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + _event.m.Reward + "[/color]克朗"
				});
			}

		});

		this.m.Screens.push({
			ID = "one_volunteer",
			Text = "[img]gfx/ui/events/event_53.png[/img]{唯一幸存的祭品从被击倒的地方苏醒过来。他很感激你救了他，把剩下的钱币都给了你。此外，他还希望加入你的佣兵团。他以前是一名%background%。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "当然，你可以跟我们一起走。",
					function getResult( _event )
					{
						this.World.getPlayerRoster().add(_event.m.Dude);
						_event.m.Dude.onHired();
						this.World.Assets.addMoney(_event.m.Reward);
						_event.clearVars()
						return 0;
					}
				},
				{
					Text = "你得自己想办法了。",
					function getResult( _event )
					{
						_event.clearVars()
						return 0;
					}
				}
			],
			function start( _event )
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + _event.m.Reward + "[/color]克朗"
				});

				local roster = this.World.getTemporaryRoster();
				_event.m.Dude = roster.create("scripts/entity/tactical/player");
				_event.m.Dude.setStartValuesEx([
					_event.m.DudeBackground
				]);
				this.Characters.push(_event.m.Dude.getImagePath());
			}

		});


		this.m.Screens.push({
			ID = "two_volunteer",
			Text = "[img]gfx/ui/events/event_53.png[/img]{幸存的祭品们从被击倒的地方苏醒过来。他们很感激你救了他们，把从自己财物中找回的所有克朗都给了你。此外，其中一人希望加入你的佣兵团。他以前是一名%background%。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "当然，你可以跟我们一起走。",
					function getResult( _event )
					{
						this.World.getPlayerRoster().add(_event.m.Dude);
						_event.m.Dude.onHired();
						this.World.Assets.addMoney(_event.m.Reward);

						_event.clearVars()
						return 0;
					}
				},
				{
					Text = "你得自己想办法了。",
					function getResult( _event )
					{
						_event.clearVars()
						return 0;
					}
				}
			],
			function start( _event )
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + _event.m.Reward + "[/color]克朗"
				});

				local roster = this.World.getTemporaryRoster();
				_event.m.Dude = roster.create("scripts/entity/tactical/player");
				_event.m.Dude.setStartValuesEx([
					_event.m.DudeBackground
				]);
				this.Characters.push(_event.m.Dude.getImagePath());
			}

		});
	}

	function onUpdateScore()
	{
	}

	function onPrepare()
	{
		if (::LocalDavkul.Debug) ::LocalDavkul.log("Preparing slaves event: " + this.m.SlavesFreed, "mod_cultists")
		this.m.Reward = 0
		for (local x = 0; x < this.m.SlavesFreed; x++) this.m.Reward += this.Math.rand(50, 150)

		local cheapBackgrounds =
		[
			["apprentice_background","学徒"],
			["beggar_background","乞丐"],
			["bowyer_background","弓匠"],
			["brawler_background","格斗家"],
			["butcher_background","屠夫"],
			["caravan_hand_background","商队帮工"],
			["daytaler_background","临时工"],
			["deserter_background","逃兵"],
			["eunuch_background","阉人"],
			["farmhand_background","雇农"],
			["fisherman_background","渔夫"],
			["flagellant_background","自笞者"],
			["gambler_background","赌徒"],
			["gravedigger_background","掘墓人"],
			["graverobber_background","盗墓贼"],
			["historian_background","历史学家"],
			["houndmaster_background","驯犬师"],
			["juggler_background","杂耍者"],
			["killer_on_the_run_background","在逃杀人犯"],
			["lumberjack_background","伐木工"],
			["mason_background","石匠"],
			["messenger_background","信使"],
			["militia_background","民兵"],
			["miller_background","碾磨工"],
			["miner_background","矿工"],
			["minstrel_background","吟游诗人"],
			["monk_background","僧侣"],
			["nomad_background","游牧民"],
			["peddler_background","小贩"],
			["poacher_background","偷猎者"],
			["raider_background","掠袭者"],
			["ratcatcher_background","捕鼠者"],
			["refugee_background","难民"],
			["servant_background","仆人"],
			["shepherd_background","牧羊人"],
			["tailor_background","裁缝"],
			["thief_background","盗贼"],
			["vagabond_background","流浪汉"],

		]
		local mediumBackgrounds =
		[
			["bastard_background","私生子"],
			["beast_hunter_background","野兽杀手"],
			["hunter_background","猎人"],
			["pimp_background","皮条客"],
			["wildman_background","野人"],
			["witchhunter_background","女巫猎人"]
		]
		local premiumBackgrounds = [
			["adventurous_noble_background","冒险贵族"],
			["assassin_background","刺客"],
			["assassin_southern_background","刺客"],
			["gladiator_background","角斗士"],
			["hedge_knight_background","流浪骑士"],
			["sellsword_background","佣兵"],
			["squire_background","扈从"],
			["swordmaster_background","剑术大师"],
			["disowned_noble_background","废嗣贵族"],
			["retired_soldier_background","退役士兵"],
		]
		local background;
		local rng =this.Math.rand(0, 100)
		if (rng < 3) {
		    background = ::LocalDavkul.pick(premiumBackgrounds)
		}
		else if(rng < 15){
			background =::LocalDavkul.pick(mediumBackgrounds)
		}
		else{
			background =::LocalDavkul.pick(cheapBackgrounds)
		}

		this.m.DudeBackground = background[0]
		this.m.DudeName = background[1]
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"background",
			this.m.DudeName
		]);
	}

	function onDetermineStartScreen()
	{
		local volunteer = (this.Math.rand(0, 100) < (this.m.SlavesFreed * 2.5)) && (this.World.getPlayerRoster().getSize() < this.World.Assets.getBrothersMax())

		if (this.m.SlavesFreed == 1){
			if (volunteer) return "one_volunteer"
			return "A";
		}
		else{
			if (volunteer) return "two_volunteer"
			return "B"
		}
	}
	function clearVars()
	{
		this.m.SlavesFreed = 0
		this.m.Reward = 0
		this.m.DudeBackground = ""
		this.m.DudeName = null
		::LocalDavkul.releaseRecruit(this.m.Dude);
		this.m.Dude = null;
	}

	function onClear()
	{
		this.m.DudeBackground = ""
		this.m.DudeName = null
		::LocalDavkul.releaseRecruit(this.m.Dude);
		this.m.Dude = null;
	}

});
