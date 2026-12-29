this.free_thrall_event <- this.inherit("scripts/events/event", {
	m = {
		LastCombatID = 0,
		Dude = null
	},
	function create()
	{
		this.m.ID = "event.free_thrall";
		this.m.Title = "战斗之后……";
		this.m.Cooldown = 10 * this.World.getTime().SecondsPerDay;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_139.png[/img]{%thrall%，一名为你效力的奴隶，以稳健的步伐与冷静的眼神走来。他越是靠近，从他的步伐决然与眼神中的坚定中，你便能感受到此刻话语的重量。%SPEECH_ON%酋长，我为你而战，为你流血，为你杀敌。如果你问我，我做得还算不差。以诸神与祖灵为证，我已经足够资格，不该再被称为奴隶。若你赐我自由，我仍会追随你，但将以一名自由之人之身。%SPEECH_OFF%他话音未落，人群中便陷入一片静默。其他战士暂停了手边的工作，目光投向你与 %thrall%，眼中满是敬意与好奇。他们了解 %thrall% 的价值，也见识过他战斗的勇气与忠诚。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "是的。你赢得了你的自由。",
					function getResult( _event )
					{
						return "GrantFreedom";
					}

				},
				{
					Text = "不行。你仍是奴隶。",
					function getResult( _event )
					{
						return "RejectFreedom";
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Dude.getImagePath());
			}

		});
		this.m.Screens.push({
			ID = "GrantFreedom",
			Text = "[img]gfx/ui/events/event_139.png[/img]{你点头表示同意。%SPEECH_ON%嗯，%thrall%。你的勇气与忠诚配得上今天这份荣耀。从现在开始，你是一名自由人。%SPEECH_OFF%一片欢呼从战士群中爆出，他们齐声喝彩。%thrall% 挺起胸膛，脸上露出骄傲与释怀的神情。他伸出手臂与你行战士之握，握得坚实而坚定。%SPEECH_ON%谢谢你，酋长。我会战得更卖力，现在，我是个自由人了。%SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "正该如此。"
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Dude.getImagePath());

				_event.m.Dude.getSkills().removeByID("trait.thrall");
				this.List.push({
					id = 10,
					icon = "ui/traits/trait_icon_thrall.png",
					text = _event.m.Dude.getName() + " 已不再是奴隶"
				});

				//improve mood
				_event.m.Dude.improveMood(2.0, "他争取自由的请求如愿以偿");
				this.List.push({
					id = 10,
					icon = this.Const.MoodStateIcon[_event.m.Dude.getMoodState()],
					text = _event.m.Dude.getName() + this.Const.MoodStateEvent[_event.m.Dude.getMoodState()]
				});
				local roster = this.World.getPlayerRoster().getAll();
				foreach (bro in roster)
				{
					if (bro == _event.m.Dude || bro.getBackground().getID() != "background.barbarian")
					{
						continue;
					}
					else
					{
						bro.improveMood(1.0, "为 " + _event.m.Dude.getName() + " 获得自由而感到高兴");
					}

					if (bro.getMoodState() < this.Const.MoodState.Neutral)
					{
						this.List.push({
							id = 10,
							icon = this.Const.MoodStateIcon[bro.getMoodState()],
							text = bro.getName() + this.Const.MoodStateEvent[bro.getMoodState()]
						});
					}
				}
			}
		});
		this.m.Screens.push({
			ID = "RejectFreedom",
			Text = "[img]gfx/ui/events/event_139.png[/img]{全队陷入沉寂，原本的喜悦氛围瞬间被紧张取代。%thrall% 表情沉下，眼中闪过失望与愤怒。周围的战士们面面相觑，显然对 %thrall% 抱有敬意，低声议论著你的决定。%SPEECH_ON%我为你而战，为你流血，为你杀敌。我希望能以自由之人之名，继续这一切。%SPEECH_OFF%你的决定依然坚定，但不满的气氛清晰可感。有些人摇头，但尚未有人胆敢当面质疑你──至少目前没有。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "这就是现实。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Dude.getImagePath());

				//worsen mood
				_event.m.Dude.worsenMood(5.0, "他争取自由的请求被驳回了");
				this.List.push({
					id = 10,
					icon = this.Const.MoodStateIcon[_event.m.Dude.getMoodState()],
					text = _event.m.Dude.getName() + this.Const.MoodStateEvent[_event.m.Dude.getMoodState()]
				});
				local roster = this.World.getPlayerRoster().getAll();
				foreach (bro in roster)
				{
					if (bro == _event.m.Dude || bro.getBackground().getID() != "background.barbarian")
					{
						continue;
					}
					else
					{
						bro.worsenMood(2.0, "因为 " + _event.m.Dude.getName() + " 的请求被拒绝而感到愤怒");
					}

					if (bro.getMoodState() < this.Const.MoodState.Neutral)
					{
						this.List.push({
							id = 10,
							icon = this.Const.MoodStateIcon[bro.getMoodState()],
							text = bro.getName() + this.Const.MoodStateEvent[bro.getMoodState()]
						});
					}
				}
			}
		});
	}

	function isValid()
	{
		if (!this.Const.DLC.Wildmen)
		{
			return false;
		}

		if (!this.World.Flags.get("NorthExpansionActive") )
		{
			return false;
		}

		if (this.World.Statistics.getFlags().getAsInt("LastCombatID") <= this.m.LastCombatID)
		{
			return false;
		}

		if (this.Time.getVirtualTimeF() - this.World.Events.getLastBattleTime() > 5.0)
		{
			return false;
		}
		local brothers = this.World.getPlayerRoster().getAll();
		local candidates = [];
		foreach( bro in brothers )
		{
			local stats = bro.getLifetimeStats();
			local flags = bro.getFlags();

			if (bro.getSkills().hasSkill("trait.thrall") && (stats.Kills >= 50 || flags.getAsInt("Nem_DuelReavers") > 0))
			{
				candidates.push(bro);
			}

		}

		if (candidates.len() == 0)
		{
			return false;
		}

		this.m.Dude = candidates[this.Math.rand(0, candidates.len() - 1)];

		this.m.LastCombatID = this.World.Statistics.getFlags().get("LastCombatID");
		return true;

	}


	function onPrepare()
	{
		logInfo("prepare: " + this.m.ID);
		local brothers = this.World.getPlayerRoster().getAll();
		local candidates = [];
		foreach( bro in brothers )
		{
			local stats = bro.getLifetimeStats();
			local flags = bro.getFlags();

			if (bro.getSkills().hasSkill("trait.thrall") && (stats.Kills >= 50 || flags.getAsInt("Nem_DuelReavers") > 0))
			{
				candidates.push(bro);
			}

		}

		if (candidates.len() == 0)
		{
			return;
		}

		this.m.Dude = candidates[this.Math.rand(0, candidates.len() - 1)];

	}

	function onPrepareVariables( _vars )
	{
		if (this.m.Dude != null)
		{
			_vars.push([
				"thrall",
				this.m.Dude.getNameOnly()
			]);
		}

	}

	function onClear()
	{
		this.m.Dude = null;
	}

});
