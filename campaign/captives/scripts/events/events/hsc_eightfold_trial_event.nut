// ============================================================================
//  八重试炼 —— 恐虐八重之道 / The Eightfold Trial
//
//  触发条件：
//    * 仓库中至少有 8 名“被俘的奴隶”
//    * 其中至少有 1 名冠军俘虏
//    * 队内至少有 1 名没有冠军特质的兄弟
//
//  拒绝：战斗背景的兄弟不满；随机 1~8 名俘虏叛乱逃跑
//  接受：从 6 名最高等级、无冠军特质的兄弟中最多选 3 人，
//        与 8 名全副武装、士气自信的俘虏死斗
//        胜利：对俘虏造成伤害最高的参战兄弟获得冠军特质（恐虐赐福）
//        无论胜负，参战的 8 名俘虏都会消失
// ============================================================================

this.hsc_eightfold_trial_event <- this.inherit("scripts/events/event", {
	m = {
		Captives = [],
		Eligible = [],
		Selected = []
	},

	function create()
	{
		this.m.ID = "event.hsc_eightfold_trial";
		this.m.Title = "八重试炼";
		this.m.Cooldown = 10.0 * this.World.getTime().SecondsPerDay;

		// ---------------------------------------------------------------
		//  开场
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "A",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{血神恐虐的八重之道在营地外回荡：一重鲜血，二重颅骨，三重战争，四重怒火，五重荣誉，六重力量，七重屠戮，八重试炼。\n\n八名俘虏被铁链串在一起，跪在泥地里。他们本该是货物、是奴隶、是换取克朗的筹码——但此刻，他们眼中燃烧着不属于囚徒的火焰。你听见血神在虚空中低语：用八条命，检验你最强的战士。\n\n%companyname% 的兄弟们都看向你。有人握紧了武器，有人舔了舔嘴唇。}",
					"[img]gfx/ui/events/event_50.png[/img]{The eightfold path of Khorne, the Blood God, echoes beyond the camp: one for blood, two for skulls, three for war, four for fury, five for honour, six for strength, seven for slaughter, eight for the trial.\n\nEight captives are chained together, kneeling in the mud. They should be cargo, slaves, coin waiting to be spent — but there's a fire in their eyes that doesn't belong to prisoners. You hear the Blood God whispering out of the empty air: eight lives, to test your strongest.\n\nThe brothers of %companyname% look to you. One tightens his grip on his weapon. One licks his lips.}");

				this.Options = [
					{
						Text = L("让血神见证。", "Let the Blood God witness."),
						function getResult( _event )
						{
							return "Select1";
						}
					},
					{
						Text = L("这不是我们的战争。", "This is not our war."),
						function getResult( _event )
						{
							return "Refuse";
						}
					}
				];

				_event.prepare();

				if (_event.m.Captives.len() < 8 || _event.m.Eligible.len() == 0)
				{
					this.Options = [
						{
							Text = L("条件不足，试炼无法开始。", "Conditions unmet — the trial cannot begin."),
							function getResult( _event )
							{
								return 0;
							}
						}
					];
				}
			}
		});

		// ---------------------------------------------------------------
		//  选择第一人
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "Select1",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{血神要看的是最强的战士，而不是人海。你可以在战团中挑选最多三人，与八名俘虏进行死斗。\n\n先选出第一位。}",
					"[img]gfx/ui/events/event_50.png[/img]{The Blood God wants the strongest, not a crowd. You may pick up to three from the company to fight the eight captives to the death.\n\nChoose the first.}");

				this.Options = [];

				foreach (bro in _event.m.Eligible)
				{
					_event.addBroOption(this, bro, "Select2");
				}
			}
		});

		// ---------------------------------------------------------------
		//  选择第二人
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "Select2",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{第一位战士已经出列。血神还没有满足——你可以再选一位，或者就让这一人独自面对八名俘虏。}",
					"[img]gfx/ui/events/event_50.png[/img]{The first has stepped forward. The Blood God is not satisfied — name another, or let this one face all eight alone.}");

				this.Options = [];

				foreach (bro in _event.m.Eligible)
				{
					if (_event.isSelected(bro)) continue;

					_event.addBroOption(this, bro, "Select3");
				}

				this.Options.push({
					Text = L("就带这些人，开始试炼。", "These will do. Begin the trial."),
					function getResult( _event )
					{
						return "Confirm";
					}
				});
			}
		});

		// ---------------------------------------------------------------
		//  选择第三人
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "Select3",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{血神在等待。你还可以再选最后一位战士加入这场死斗，也可以就此收手。}",
					"[img]gfx/ui/events/event_50.png[/img]{The Blood God waits. You may name one last fighter for the death-match, or stop here.}");

				this.Options = [];

				foreach (bro in _event.m.Eligible)
				{
					if (_event.isSelected(bro)) continue;

					_event.addBroOption(this, bro, "Confirm");
				}

				this.Options.push({
					Text = L("就带这些人，开始试炼。", "These will do. Begin the trial."),
					function getResult( _event )
					{
						return "Confirm";
					}
				});
			}
		});

		// ---------------------------------------------------------------
		//  确认
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "Confirm",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "开始八重试炼。",
					function getResult( _event )
					{
						_event.startTrial();
						return 0;
					}
				},
				{
					Text = "再考虑一下。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("开始八重试炼。", "Begin the Eightfold Trial.");
				this.Options[1].Text = L("再考虑一下。", "Think again.");

				local names = "";

				foreach (bro in _event.m.Selected)
				{
					if (names != "") names += L("、", ", ");
					names += bro.getName();
				}

				local captiveNames = "";

				foreach (item in _event.m.Captives)
				{
					if (captiveNames != "") captiveNames += L("、", ", ");
					captiveNames += item.getName();
				}

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{出战：" + names + "。\n\n对手：" + captiveNames + "。\n\n这是一场死斗。血神不会接受投降，也没有战利品。八名俘虏必须死，或者逃跑——而你的人，要么带着恐虐的赐福回来，要么永远留在泥地里。}",
					"[img]gfx/ui/events/event_50.png[/img]{Fighting: " + names + ".\n\nAgainst: " + captiveNames + ".\n\nThis is a fight to the death. The Blood God accepts no surrender and offers no spoils. Eight captives must die, or run — and your men either come back with Khorne's blessing, or stay in the mud.}");
			}
		});

		// ---------------------------------------------------------------
		//  拒绝
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "Refuse",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "随他们去吧。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("随他们去吧。", "Let them go.");

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{你拒绝了试炼。血神没有愤怒，只是沉默——比愤怒更让人不安。\n\n以战斗为生的兄弟明显感到不满，有人低声咒骂，有人别过脸去。当天夜里，锁链断裂的声音从仓库方向传来：俘虏们趁乱逃散了。}",
					"[img]gfx/ui/events/event_50.png[/img]{You refuse the trial. The Blood God doesn't rage. He goes silent — which is worse.\n\nThe men who live by the blade are plainly unhappy. Someone curses under his breath. Someone turns his face away. That night the sound of breaking chains comes from the storehouse: the captives scattered in the confusion.");

				local result = _event.refuseTrial();

				foreach (bro in result.Unhappy)
				{
					local mood = 0;

					try { mood = bro.getMoodState(); } catch (e) { mood = 0; }

					this.List.push({
						id = 10,
						icon = this.Const.MoodStateIcon[mood],
						text = bro.getName() + this.Const.MoodStateEvent[mood]
					});
				}

				foreach (item in result.Escaped)
				{
					this.List.push({
						id = 10,
						icon = "ui/items/misc/hsc_captive.png",
						text = L(item.getName() + " 挣脱锁链逃走了", item.getName() + " broke free and escaped")
					});
				}
			}
		});

		// ---------------------------------------------------------------
		//  胜利
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "HSC_TrialVictory",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "血神满意了。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("血神满意了。", "The Blood God is satisfied.");

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{最后一名俘虏倒下了。八具尸体围成一圈，血渗进泥土，像某种古老的符文。\n\n空气突然变得滚烫。你听见颅骨王座在远方轰鸣，血神满意地咆哮——他认可了这场屠杀。一名兄弟的眼中燃起赤红的光，那是恐虐的赐福。}",
					"[img]gfx/ui/events/event_50.png[/img]{The last captive goes down. Eight bodies lie in a rough circle, blood soaking into the earth like some old script.\n\nThe air turns hot. You hear the Skull Throne grinding somewhere far off, and the Blood God roars his approval — the slaughter is accepted. Red light kindles in one brother's eyes. That is Khorne's blessing.");

				local winner = ::HumanSlaveCapture.finishTrial(true);

				if (winner != null)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/leveled_up.png",
						text = L(winner.getName() + " 获得了恐虐的赐福（冠军特性）", winner.getName() + " receives Khorne's blessing (the Champion trait)")
					});
				}

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("8 名参战俘虏全部消失", "All 8 captives who fought are gone")
				});
			}
		});

		// ---------------------------------------------------------------
		//  失败
		// ---------------------------------------------------------------
		this.m.Screens.push({
			ID = "HSC_TrialDefeat",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "至少他们自由了。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("至少他们自由了。", "At least they are free.");

				this.Text = L("[img]gfx/ui/events/event_50.png[/img]{试炼失败了。八名俘虏有的倒在泥里，有的趁乱逃进了黑夜——他们再也不会回到仓库里了。\n\n血神没有赐福，只留下风穿过空荡的营地。以战斗为生的兄弟沉默地擦拭武器，没有人说话。}",
					"[img]gfx/ui/events/event_50.png[/img]{The trial fails. Some of the eight lie in the mud; the rest slipped into the dark — none of them will ever return to the storehouse.\n\nNo blessing comes. Only wind moving through an empty camp. The fighting men wipe their weapons in silence. No one speaks.");

				::HumanSlaveCapture.finishTrial(false);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("8 名参战俘虏全部消失", "All 8 captives who fought are gone")
				});
			}
		});
	},

	// ---------------------------------------------------------------------
	//  触发判定
	// ---------------------------------------------------------------------
	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("八重试炼", "The Eightfold Trial");
		if (!::HumanSlaveCapture.canTriggerTrial()) return;

		this.m.Score = 100;
	},

	// ---------------------------------------------------------------------
	//  准备数据
	// ---------------------------------------------------------------------
	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.getTrialCaptives(::HumanSlaveCapture.Config.TrialCaptiveCount);
		this.m.Eligible = ::HumanSlaveCapture.getEligibleBrosForTrial();
		this.m.Selected = [];
	},

	function isSelected( _bro )
	{
		foreach (b in this.m.Selected)
		{
			if (b == _bro) return true;
		}

		return false;
	},

	// 动态添加“派某兄弟出战”的选项
	function addBroOption( _screen, _bro, _next )
	{
		local bro = _bro;
		local next = _next;

		_screen.Options.push({
			Text = ::HumanSlaveCapture.L("派 " + bro.getName() + "（" + bro.getLevel() + "级）出战", "Send " + bro.getName() + " (Level " + bro.getLevel() + ")"),
			function getResult( _event )
			{
				_event.m.Selected.push(bro);
				return next;
			}
		});
	},

	// ---------------------------------------------------------------------
	//  拒绝的后果
	// ---------------------------------------------------------------------
	function refuseTrial()
	{
		local unhappy = [];

		try
		{
			foreach (bro in this.World.getPlayerRoster().getAll())
			{
				if (bro == null) continue;
				if (!::HumanSlaveCapture.isCombatBackground(bro)) continue;

				try { bro.worsenMood(1.5, "拒绝八重试炼"); } catch (e) {}

				unhappy.push(bro);
			}
		}
		catch (e)
		{
			::logError("[HSC] refuseTrial mood failed: " + e);
		}

		local escaped = [];

		try
		{
			local captives = ::HumanSlaveCapture.getStashCaptives();
			local count = ::Math.min(captives.len(), ::Math.rand(1, 8));
			local pool = [];

			foreach (item in captives) pool.push(item);

			local stash = this.World.Assets.getStash();

			for (local i = 0; i < count && pool.len() > 0; i++)
			{
				local idx = ::Math.rand(0, pool.len() - 1);
				local item = pool[idx];
				pool.remove(idx);

				try { stash.remove(item); } catch (e) {}

				escaped.push(item);
			}
		}
		catch (e)
		{
			::logError("[HSC] refuseTrial escape failed: " + e);
		}

		return {
			Unhappy = unhappy,
			Escaped = escaped
		};
	},

	// ---------------------------------------------------------------------
	//  开始战斗
	// ---------------------------------------------------------------------
	function startTrial()
	{
		try
		{
			if (this.m.Selected.len() < 1) return false;

			local count = ::HumanSlaveCapture.Config.TrialCaptiveCount;
			local captives = ::HumanSlaveCapture.getTrialCaptives(count);

			if (captives.len() < count) return false;

			local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
			properties.CombatID = "hsc_eightfold_trial";
			properties.Entities = [];
			properties.Music = this.Const.Music.NobleTracks;
			properties.IsUsingSetPlayers = true;
			properties.IsFleeingProhibited = true;
			properties.IsLootingProhibited = true;
			properties.IsWithoutAmbience = true;

			foreach (bro in this.m.Selected)
			{
				properties.Players.push(bro);
			}

			local index = 0;
			local enemyDefs = [];

			foreach (item in captives)
			{
				local unit = ::HumanSlaveCapture.createTrialEnemy(item, index, enemyDefs);

				if (unit != null) properties.Entities.push(unit);

				index++;
			}

			// 至少要保证 8 个生成定义
			if (properties.Entities.len() < count)
			{
				::logError("[HSC] Trial generated only " + properties.Entities.len() + " entries, expected " + count);
			}

			properties.BeforeDeploymentCallback = function ()
			{
				::HumanSlaveCapture.setupTrialBattle(false);
			};

			::HumanSlaveCapture.beginTrial(this.m.Selected, captives, enemyDefs);

			this.registerToShowAfterCombat("HSC_TrialVictory", "HSC_TrialDefeat");

			this.World.State.startScriptedCombat(properties, false, false, false);

			return true;
		}
		catch (e)
		{
			::logError("[HSC] startTrial failed: " + e);
			::HumanSlaveCapture.abortTrial();
			return false;
		}
	}
});
