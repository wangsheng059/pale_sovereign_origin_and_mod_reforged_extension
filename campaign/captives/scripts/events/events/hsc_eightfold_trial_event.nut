// ============================================================================
//  地下死斗 —— 死斗场地下死斗 / The Pit Fight
//
//  触发条件：
//    * 仓库中至少有 8 名“被俘的奴隶”
//    * 其中至少有 1 名冠军俘虏
//    * 队内至少有 1 名没有冠军特质的兄弟
//
//  拒绝：战斗背景的兄弟不满；随机 1~8 名俘虏叛乱逃跑
//  接受：从 6 名最高等级、无冠军特质的兄弟中最多选 3 人，
//        与 8 名全副武装、士气自信的俘虏死斗
//        胜利：对俘虏造成伤害最高的参战兄弟获得冠军特质（死斗场赐福）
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
		this.m.Title = "地下死斗";
		this.m.Cooldown = 0.0;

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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"营墙背后的泥坑被火把照得通红。看守一刀割断绳索，把几把旧剑扔在俘虏脚下。一个老兵蹲在坑沿检查泥土，低声说，今夜只收活下来的那个人的赌金。\n\n"+::HumanSlaveCapture.trialTerms()+"参赛者徒步出战，不得带宠物和外援。真实伤亡会保留。";


				this.Options = [
					{
						Text = L("选人入坑。", "Choose the fighters."),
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

				if (_event.m.Captives.len() < ::HumanSlaveCapture.trialCount() || _event.m.Eligible.len() == 0)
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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"木栅栏已经拴好。选出第一个敢跳进泥坑的人。最多三人。";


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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"第一个人踩进烂泥，身后有人接过了他的缰绳。再挑一个人，或就此开战。";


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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"看守把门闩握在手里。还可以再选最后一人。";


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
					Text = "开始地下死斗。",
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

				this.Options[0].Text = L("开始地下死斗。", "Begin the Pit Fight.");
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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"出战者　"+names+"\n对手　"+captiveNames+"\n\n"+::HumanSlaveCapture.trialTerms()+"入坑后无法撤退。参战俘虏无论胜负都不会再回到仓库。";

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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"你让人熄了火把。看守从俘虏中穿过，发现松开的绳索已经被人藏进泥里。";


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
					Text = "让他们上来。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("让他们上来。", "Lift the gate.");

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"最后一个对手倒在栅栏旁。人群沉默了好一阵，才有人把胜者的名字喊出来。染血的旗帜在火光中升起。";


				local winner = ::HumanSlaveCapture.finishTrial(true);

				if (winner != null)
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/leveled_up.png",
						text = L(winner.getName() + " 获得了死斗魁首（冠军特性）", winner.getName() + " receives the pit's blessing (the Champion trait)")
					});
				}

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("参战俘虏均已离开仓库", "All captives who fought are gone")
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

                this.Text="[img]gfx/ui/events/pale/fh_pit.jpg[/img]"+"你的人败了。几名俘虏翻过栅栏，消失在黑夜里，剩下的已经没人能认出。你让军医清点生还者。";


				::HumanSlaveCapture.finishTrial(false);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("参战俘虏均已离开仓库", "All captives who fought are gone")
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
		this.m.Title = ::HumanSlaveCapture.trialName();
		if (!::HumanSlaveCapture.canTriggerTrial()) return;

		this.m.Score = 100;
	},

	// ---------------------------------------------------------------------
	//  准备数据
	// ---------------------------------------------------------------------
	function prepare()
	{
		this.m.Captives = ::HumanSlaveCapture.getTrialCaptives(::HumanSlaveCapture.trialCount());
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

				try { bro.worsenMood(1.5, "拒绝地下死斗"); } catch (e) {}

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

			local count = ::HumanSlaveCapture.trialCount();
			local captives = ::HumanSlaveCapture.getTrialCaptives(count);

			if (captives.len() < count || !::HumanSlaveCapture.canTriggerTrial()) return false;

			local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
			properties.CombatID = "hsc_eightfold_trial";
			properties.Entities = [];
			properties.Music = this.Const.Music.NobleTracks;
			properties.IsUsingSetPlayers = true;
        properties.FH_FootDuel <- true;
        properties.Players=[];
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

			if (!::HumanSlaveCapture.prepareFoot(this.m.Selected,"hsc_pit")) return false;
            ::HumanSlaveCapture.beginTrial(this.m.Selected, captives, enemyDefs);

			this.registerToShowAfterCombat("HSC_TrialVictory", "HSC_TrialDefeat");

			if (!this.World.State.startScriptedCombat(properties,false,false,false))
            {
                ::HumanSlaveCapture.abortTrial();
                return false;
            }
            ::HumanSlaveCapture.trialCommit();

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
