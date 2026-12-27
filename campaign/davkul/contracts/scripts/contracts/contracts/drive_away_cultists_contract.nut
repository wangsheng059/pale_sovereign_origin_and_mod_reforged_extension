//contract by village to destroy the closeby cultist base
this.drive_away_cultists_contract <- this.inherit("scripts/contracts/contract", {
	m = {
		Destination = null,
		DestinationName = "",
		Dude = null,
		Reward = 0,
		OriginalReward = 0,
		Difficulty = 1.0
	},
	function create()
	{
		this.contract.create();
		this.m.Type = "contract.drive_away_cultists";
		this.m.Name = "驱逐邪教徒";
		this.m.TimeOut = this.Time.getVirtualTimeF() + this.World.getTime().SecondsPerDay * 7.0;
	}


	function setDifficultyBasedOnSize()
	{
		local size = this.m.Destination.m.Size
		if (size == 1) return this.Math.rand(70, 85) * 0.01
		else if (size == 2) return this.Math.rand(95, 105) * 0.01
		else return this.Math.rand(115, 135) * 0.01
	}

	function setDestination()
	{
		local lair = ::LocalDavkul.findLair(this.m.Home);
		if (lair == null) return false;
		if (!::LocalDavkul.live(this.m.Destination) || this.m.Destination.getID() != lair.getID())
		{
			this.m.Destination = this.WeakTableRef(lair);
			this.m.DifficultyMult = this.setDifficultyBasedOnSize();
		}
		this.m.DestinationName = lair.getName();
		return true;
	}

	function generateName()
	{
		local vars = [
			[
				"randomname",
				this.Const.Strings.CharacterNames[this.Math.rand(0, this.Const.Strings.CharacterNames.len() - 1)]
			],
			[
				"randomtown",
				this.Const.World.LocationNames.VillageWestern[this.Math.rand(0, this.Const.World.LocationNames.VillageWestern.len() - 1)]
			]
		];
		return this.buildTextFromTemplate(this.Const.Strings.BanditLeaderNames[this.Math.rand(0, this.Const.Strings.BanditLeaderNames.len() - 1)], vars);
	}

	function onImportIntro()
	{
		this.importSettlementIntro();
	}

	function start()
	{
		if (!this.setDestination())
		{
			this.m.IsValid = false;
			// No template expansion for a withdrawn offer. Its origin can be gone.
			this.m.ActiveScreen = clone this.getScreen("NoCamp");
			this.m.ActiveScreen.Contract <- this;
			this.m.ActiveScreen.Options = [clone this.m.ActiveScreen.Options[0]];
			this.m.ActiveScreen.Options[0].Contract <- this;
			return;
		}
		this.m.Payment.Pool = (500 + (this.m.Destination.getSize()-1) * 200) * this.getPaymentMult() * this.Math.pow(this.getDifficultyMult(), this.Const.World.Assets.ContractRewardPOW) * this.getReputationToPaymentMult();

		if (this.Math.rand(1, 100) <= 33)
		{
			this.m.Payment.Completion = 0.75;
			this.m.Payment.Advance = 0.25;
		}
		else
		{
			this.m.Payment.Completion = 1.0;
		}

		this.contract.start();
	}

	function createStates()
	{
		this.m.States.push({
			ID = "Offer",
			function start()
			{
				this.Contract.m.BulletpointsObjectives = [
					"驱逐" + this.Contract.m.DestinationName + "的邪教徒（位于%origin%以%direction%）"
				];

				if (this.Math.rand(1, 100) <= this.Const.Contracts.Settings.IntroChance)
				{
					this.Contract.setScreen("Intro");
				}
				else
				{
					this.Contract.setScreen("Task");
				}
			}

			function end()
			{
				this.World.Assets.addMoney(this.Contract.m.Payment.getInAdvance());
				this.Contract.m.Destination.clearTroops();
				this.Contract.m.Destination.m.Flags.set("ContractLocation", true)
				this.Contract.m.Destination.setLastSpawnTimeToNow();
				::LocalDavkul.faction().recomputeFanatics(this.Const.World.Spawn.CultistDefenders)
				local resources = (90 + (this.Contract.m.Destination.getSize() - 1)  * 20) * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult();
				if (::LocalDavkul.Debug) ::LocalDavkul.log(format("COntract camp resources : %f scaled dif mult : %f", resources.tofloat(), this.Contract.getScaledDifficultyMult().tofloat()), "mod_cultists");

				this.Contract.addUnitsToEntity(this.Contract.m.Destination, this.Const.World.Spawn.CultistDefenders, resources);
				this.Contract.m.Destination.setLootScaleBasedOnResources(resources);
				this.Contract.m.Destination.setDiscovered(true);
				this.World.uncoverFogOfWar(this.Contract.m.Destination.getTile().Pos, 500.0);

				local currentTile = this.World.State.getPlayer().getTile();
				//scale barbchance with how far north you are
				local barbChance = this.Math.floor(30  * (currentTile.SquareCoords.Y / this.World.getMapSize().Y) * (currentTile.SquareCoords.Y / this.World.getMapSize().Y))
				if (barbChance <= 5) barbChance = 0
				if (::LocalDavkul.Debug) ::LocalDavkul.log("barb chance " + barbChance, "mod_cultists")
				if (::LocalDavkul.Debug) barbChance = 100

				if (this.Math.rand(0, 100) < barbChance)
				{
					this.Flags.set("IsBarbarian", true);
					if (::LocalDavkul.Debug) ::LocalDavkul.log("barb set", "mod_cultists")
				}
				this.Contract.setScreen("Overview");
				this.World.Contracts.setActiveContract(this.Contract);

			}

		});
		this.m.States.push({
			ID = "Running",
			function start()
			{
				if (::LocalDavkul.live(this.Contract.m.Destination))
				{
					this.Contract.m.Destination.getSprite("selection").Visible = true;
					this.Contract.m.Destination.setOnCombatWithPlayerCallback(this.onDestinationAttacked.bindenv(this));
				}
			}

			function update()
			{
				if (!::LocalDavkul.live(this.Contract.m.Destination))
				{
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					if (this.World.getPlayerRoster().getSize() < this.World.Assets.getBrothersMax())
					{
						this.Contract.setScreen("Volunteer1");
						this.World.Contracts.showActiveContract();
					}

					this.Contract.setState("Return");
				}
			}

			function onDestinationAttacked( _dest, _isPlayerAttacking = true )
			{
				if (this.Flags.get("IsBarbarian"))
				{
					if (!this.Flags.get("IsAttackDialogTriggered"))
					{
						if (::LocalDavkul.Debug) ::LocalDavkul.log("into barb", "mod_cultists")
						this.Flags.set("IsAttackDialogTriggered", true);
						this.Contract.setScreen("Barbarian");
						this.World.Contracts.showActiveContract();
					}
					else if (this.Flags.get("BarbsHelping"))
					{
						local barbNum = 2 + this.Contract.m.Destination.m.Size
						local p = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						p.CombatID = "BarbariansHelp";
						p.IsAutoAssigningBases = false;
						for (local i = 0; i < 4; i++) {
							local unit = clone this.Const.World.Spawn.Troops.BarbarianMarauder
							unit.Faction <- this.Const.Faction.PlayerAnimals;
							unit.Name <- ""
							p.Entities.push(unit)
						}
						this.World.Contracts.startScriptedCombat(p, true, true, true);

					}
					else{
						this.World.Contracts.showCombatDialog();
					}
				}
				else {
				    this.World.Contracts.showCombatDialog();
				}
			}

		});

		this.m.States.push({
			ID = "Return",
			function start()
			{
				this.Contract.m.BulletpointsObjectives = [
					"返回" + this.Contract.m.Home.getName()
				];
				this.Contract.m.Home.getSprite("selection").Visible = true;
			}

			function update()
			{
				if (::LocalDavkul.live(this.Contract.m.Home) && this.Contract.isPlayerAt(this.Contract.m.Home) && ::LocalDavkul.canResolve(this.Contract))
				{

					this.Contract.setScreen("Success1");

					this.World.Contracts.showActiveContract();
				}
			}

		});
	}

	function createScreens()
	{
		this.importScreens(this.Const.Contracts.NegotiationDefault);
		this.importScreens(this.Const.Contracts.Overview);
		this.m.Screens.push({
			ID = "NoCamp", Title = "委托已撤回",
			Text = "据点已经消失，村民不再需要你去驱逐邪教徒。",
			Image = "", List = [],
			Options = [{ Text = "明白了。", function getResult() { this.World.Contracts.removeContract(this.Contract); return 0; } }]
		});
		this.m.Screens.push({
			ID = "Task",
			Title = "谈判",
			Text = "[img]gfx/ui/events/event_20.png[/img]{%employer%愤怒地摇着头。%SPEECH_ON%邪教徒最近开始四处袭掠、抓人，必须阻止他们！我派了个小伙子，%randomname%的儿子，去找他们——几天后，几个猎人在一处像是仪式献祭的现场发现了他——那可怜的家伙就这么完了。猎人们追上并杀了凶手，只活捉了一个，审问之后……我们终于知道邪教徒藏在哪儿了。%SPEECH_OFF%%employer%往后一靠，两根拇指来回打转，陷入沉思。%SPEECH_ON%我手下没人，但我有克朗——我往你这边塞点钱，你往他们那边塞把剑，怎么样？%SPEECH_OFF% | %employer%倒了一杯酒，盯着杯子看了一会儿，又添了些。对方似乎一口就喝干了，然后打着嗝说出了消息。%SPEECH_ON%邪教徒杀了%randomname%和他全家。把他们剁成碎块，按某种疯狂的图案撒满了整个农场。这种疯狂必须结束。我想你也猜得到，我要你解决掉这些邪教徒。我已经派了一半人手去找他们的营地，现在我准备花上一半……一些克朗，请你去把他们杀光。有兴趣吗？%SPEECH_OFF% | %employer%正望着窗外，一根手指沿着酒杯边缘打转，权衡着心中所想。%SPEECH_ON%邪教徒一直在掳走住在镇子边缘的人。他们趁夜而来——我是说那些邪教徒——割断守夜人的喉咙，带走他们看上的俘虏。我知道镇上随便哪个人对你来说都不重要，但大家都吓坏了，有人已经在考虑搬走。\n\n所以前几天我派了个斥候顺着足迹出镇，现在他已经告诉了我那些邪教徒的确切位置。你也能猜到，我腾不出人手去对付这些恶徒，但克朗……克朗我可不缺。要是我往你手里塞点铜板，你愿意往这些邪教徒身上捅把钢刀吗？%SPEECH_OFF% | %employer%叹了口气，像是厌倦了这些麻烦，又像是要开始一段早已说过无数遍的对话。%SPEECH_ON%%randomname%，这里一位颇有分量的人物，说邪教徒绑走了他的女儿们。他非常害怕她们会遭遇什么。幸好这人颇有家财，很容易就追查到了这些邪教徒的下落。要是我付你一笔像样的报酬，你能多卖力地把你的剑捅进一两个邪教徒的身体？%SPEECH_OFF% | %employer%坐进一张足够两个人舒舒服服坐下的大椅子里，手里来回把玩着一只酒杯。%SPEECH_ON%邪教徒已经骚扰我们好几个星期了，就在昨天，他们还想放火烧掉镇外的一座农场，并带走了住在那里的人。你能相信吗？谁会干这种事？幸好我们找到了这些恶徒的藏身处。所以……对，我看到你的表情了。这活儿很简单，佣兵：我们要你去把那里的邪教徒杀得一个不剩。愿意跟我们合作吗？%SPEECH_OFF% | 你刚在屋里落座，%employer%就喝干一杯眼镜蛇酒，把杯子扔出了窗外。你听见它在很远、很远的地方发出空洞的叮当声。对方转向你。%SPEECH_ON%我在路上走着，邪教徒一拥而上围住我的马车，把我雇的人全抓走了，货物却原封不动地丢在路边！我差点没能逃出来，一想到他们会对我的工人做什么，我就整夜睡不着。我总看见他们空洞的兜帽……那双从眼洞里直勾勾盯着人的死眼……我相信那是某种圣战，他们要活人献祭。好吧，现在我也准备献上一份祭品——献给你，佣兵。只要你去把这些邪教徒屠个干净，我一定付你一大笔钱。你怎么说？%SPEECH_OFF% | 你正要坐下，%employer%就朝你扔来一卷羊皮纸。你接住时它刚好展开。你开始读，%employer%却直接抢先说出了消息。%SPEECH_ON%来自%randomtown%的商人们一致同意，在我们的邪教徒问题解决之前，不再光顾%townname%。事情的来龙去脉很简单，我想你也清楚邪教徒的手段，这些该死的恶徒一直在道路上作乱，劫掠商队，把商人和普通村民一并拖走。\n\n我很清楚他们在哪儿，只是需要一个有胆量、渴望荣耀——或者金子！——的人去杀了他们。所以你怎么说，佣兵？开个价，我们可以谈。%SPEECH_OFF% | 你向%employer%打招呼时，对方浑身发抖，几乎气得口吐白沫——也可能只是喝得烂醉。%SPEECH_ON%这座好镇子的居民都在挨饿。为什么？因为邪教徒切断了补给线，还总是趁夜溜进来抓人！光坐着可没法保护自己……所以……我要通过杀光他们来保护自己。%SPEECH_OFF%对方摇晃了一下，仿佛整个人要摔到桌上。他稳住身子，接着说道。%SPEECH_ON%我要你去杀了这些邪教徒，这还用说。你只需要点个头……然后——嗝——开个价。%SPEECH_OFF% | %employer%神情凝重地望着地面。对方展开一卷羊皮纸，上面画着一张脸。%SPEECH_ON%这是%randomname%，我们前几天抓到的一个邪教徒。他以前领着一伙亡命徒，日夜骚扰、劫掠我们镇子。问题是，他现在信了某种教，不再图钱，而是图血。那该怎么办？当然是把他们全杀了。这正是我要你做的，佣兵。有兴趣吗？%SPEECH_OFF% | 你正找地方坐，%employer%转向了你。%SPEECH_ON%嘿，佣兵，你有多久没用邪恶残忍之徒的血来解你那把剑的渴了？%SPEECH_OFF%他收起了讽刺的语气，你琢磨着自己这下得站着了。%SPEECH_ON%我们%townname%在和本地一伙嗜血的邪教徒僵持，而且正处下风。说是本地，是因为他们的小鼠窝离这儿不远。显然，我觉得解决办法就是雇一些装备精良的人，比如你这支好汉组成的小佣兵团。怎么样，这勾起你的兴趣了吗，佣兵？还是说我得去找些更硬气的人来干这活儿？%SPEECH_OFF%}",
			Image = "",
			List = [],
			ShowEmployer = true,
			ShowDifficulty = true,
			Options = [
				{
					Text = "{我们说的是多少克朗？ | %townname%准备为他们的安全付多少钱？ | 我们谈谈钱吧。}",
					function getResult()
					{
						return "Negotiation";
					}

				},
				{
					Text = "{没兴趣。 | 我们有更重要的事要处理。 | 祝你好运，但我们不掺和这件事。}",
					function getResult()
					{
						this.World.Contracts.removeContract(this.Contract);
						return 0;
					}

				}
			],
			function start()
			{
			}

		});


		this.m.Screens.push({
			ID = "Barbarian",
			Title = "在巢穴附近",
			Text = "[img]gfx/ui/events/event_54.png[/img]{你悄悄摸到树林边缘，向下方一处低谷望去，只见那里一片忙碌，邪教徒们正在加固营地。你右手边有动静，一支野蛮人小股侦察队仿佛凭空出现，悄悄进入了视野。%SPEECH_ON%王派我们来协助你铲除这远古的邪恶，如果你愿意接纳我们的话。%SPEECH_OFF%}",
			Image = "",
			List = [],
			Options = [
				{
					Text = "我们很乐意与你们并肩作战！",
					function getResult()
					{
					    this.Flags.set("BarbsHelping", true)
						this.Contract.getActiveState().onDestinationAttacked(this.Contract.m.Destination);
					}

				},
			    {
			        Text = "在暗中观战，再向王汇报战斗结果。",
					function getResult()
					{
						this.Contract.getActiveState().onDestinationAttacked(this.Contract.m.Destination);
					}
                }
			],
			function start( )
			{
			}
		});



		this.m.Screens.push({
			ID = "Volunteer1",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_22.png[/img]{就在战斗结束、四下逐渐安静之际，一个邪教徒从营地里朝你走来。你举剑准备砍倒他，他却扔掉了手中的砍刀和兜帽，扑倒在你脚下。%SPEECH_ON%饶命！我跟这些狂徒不是一伙的！这些邪教徒伏击了我们自己的教派，把我抓了来。我们是达库尔的革新信徒，遵循的是新的教义，摒弃活人献祭，改为折磨动物。求求你，让我加入你们，一起对抗这些异端吧！	%SPEECH_OFF%",
			Image = "",
			Characters = [],
			List = [],
			Options = [
				{
					Text = "那你就加入我们吧。",
					function getResult()
					{
						return "Volunteer2";
					}

				},
				{
					Text = "滚远点。",
					function getResult()
					{
						return "Volunteer3";
					}

				}
			],
			function start()
			{
				local roster = this.World.getTemporaryRoster();
				this.Contract.m.Dude = roster.create("scripts/entity/tactical/player");
				this.Contract.m.Dude.setStartValuesEx([
					"cultist_background"
				]);
				if (this.Contract.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand) != null)
				{
					this.Contract.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand).removeSelf();
				}

				this.Characters.push(this.Contract.m.Dude.getImagePath());
			}

		});
		this.m.Screens.push({
			ID = "Volunteer2",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_22.png[/img]{这人加入了你的队伍，融入了兄弟们之中，对一群拿钱杀人的家伙来说，他们对他还算热情。新来的人说他什么武器都会用，但你觉得他最擅长什么还得由你来定。 | 你招手让他过来，这名俘虏笑得合不拢嘴。几个兄弟问该给他什么武器，你耸耸肩，打算亲自看看该怎么武装这个人。}",
			Image = "",
			Characters = [],
			List = [],
			Options = [
				{
					Text = "我们来看看给你配把什么武器。",
					function getResult()
					{
						return 0;
					}

				}
			],
			function start()
			{
				this.Characters.push(this.Contract.m.Dude.getImagePath());
				this.World.getPlayerRoster().add(this.Contract.m.Dude);
				::LocalDavkul.releaseRecruit(this.Contract.m.Dude);
				this.Contract.m.Dude.onHired();
				this.Contract.m.Dude = null;
			}

		});
		this.m.Screens.push({
			ID = "Volunteer3",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_22.png[/img]{你摇了摇头。那人皱起眉头。%SPEECH_ON%你确定吗？我可是很擅长……%SPEECH_OFF%你打断了他。%SPEECH_ON%我确定。还有，别去招惹那些动物。%SPEECH_OFF%}",
			Image = "",
			Characters = [],
			List = [],
			Options = [
				{
					Text = "走吧。",
					function getResult()
					{
						return 0;
					}

				}
			],
			function start()
			{
				this.Characters.push(this.Contract.m.Dude.getImagePath());
				::LocalDavkul.releaseRecruit(this.Contract.m.Dude);
				this.Contract.m.Dude = null;
			}

		});
		this.m.Screens.push({
			ID = "Success1",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_04.png[/img]{你回到%townname%，与%employer%交谈。这趟旅程的经过很简单：你杀了邪教徒，救出了剩下还活着的俘虏。对方点点头，勉强笑了笑，按约定交付了报酬。%SPEECH_ON%干得好，伙计们。那些邪教徒给我们添了不少麻烦。%SPEECH_OFF% | 你到达%employer%家门口时，对方为你开了门。他手里拿着一个钱袋，举了起来。%SPEECH_ON%你回来了，想必那些邪教徒都死了吧？%SPEECH_OFF%你点点头。雇主把钱袋朝你扔来。你说你也可能是在撒谎。%employer%耸了耸肩。%SPEECH_ON%也有可能，但谁要是咬了喂他的手，消息总是传得很快。干得好，佣兵。当然，要是你撒了谎，我会去找你的。%SPEECH_OFF% | 你走进%employer%的房间，把一只装着人头的袋子放在桌上，对方咧嘴笑了。%SPEECH_ON%你不必弄脏我的好东西来证明你完成了任务，佣兵。我早就收到了你成功的消息——这片土地上的鸟儿飞得可真快，不是吗？你的报酬在角落里。%SPEECH_OFF% | 你汇报完毕，%employer%用手帕擦了擦额头。%SPEECH_ON%真的？他们全死了？天哪……你根本不知道你帮我卸下了多重的担子，佣兵。根本想象不到！这是你的克朗，说好的。%SPEECH_OFF%对方把一个钱袋放在桌上，你迅速收下。一分不少，正如所约。 | %employer%抿了一口酒，点了点头。%SPEECH_ON%你知道，我对你们这种人没什么好感，但你干得不错，佣兵。你还没到，%randomname%就向我报告说，所有邪教徒都被杀了。照他的描述，干得可真漂亮。所以嘛……%SPEECH_OFF%对方把一个钱袋甩到桌上。%SPEECH_ON%这是一笔漂亮的报酬，说好的。%SPEECH_OFF% | %employer%靠在椅背上，双手交叠放在腿上。%SPEECH_ON%很多人看不惯佣兵，我想是因为你们这帮人一时兴起就会杀人、毁掉整座村子，不过我承认，你干得不错。%SPEECH_OFF%对方朝房间一角点了点头，那里放着一只未开封的木箱。%SPEECH_ON%全在里面，你要数一数我也不会介意。%SPEECH_OFF%你确实数了，一分不少。 | %employer%的桌上铺满了脏兮兮、摊开的羊皮纸。对方正对着它们露出温暖的微笑，仿佛在对着一堆财宝哼歌。%SPEECH_ON%贸易协议！到处都是贸易协议！快乐的农夫！快乐的家庭！人人都很快乐！啊，当我真好。当然，当你也很好，佣兵，因为你的口袋刚刚变沉了一点！%SPEECH_OFF%那人朝你扔来一个小钱袋，接着又是一个，又一个。%SPEECH_ON%我本可以用个大点的袋子付钱，但我就是喜欢这么干。%SPEECH_OFF%对方又俏皮地扔来一袋，你若无其事地接住，那副毫不觉得好笑的从容，正属于一个剑上还沾着新鲜血迹的人。}",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "这些克朗是我们应得的。",
					function getResult()
					{
						this.World.Assets.addBusinessReputation(this.Const.World.Assets.ReputationOnContractSuccess);
						this.World.Assets.addMoney(this.Contract.m.Payment.getOnCompletion());
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(this.Const.World.Assets.RelationCivilianContractSuccess, "摧毁了一处邪教徒营地");
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
				this.Contract.m.Reward = this.Contract.m.Payment.getOnCompletion();
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + this.Contract.m.Reward + "[/color]克朗"
				});
			}

		});
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"reward",
			this.m.Reward
		]);
		_vars.push([
			"original_reward",
			this.m.OriginalReward
		]);
		_vars.push([
			"totalenemy",
			::LocalDavkul.live(this.m.Destination) ? this.beautifyNumber(this.m.Destination.getTroops().len()) : 0
		]);
		_vars.push([
			"direction",
			!::LocalDavkul.live(this.m.Destination) || !::LocalDavkul.live(this.m.Home) ? "" : this.Const.Strings.Direction8[this.m.Home.getTile().getDirection8To(this.m.Destination.getTile())]
		]);
	}

	function onClear()
	{
		if (this.m.IsActive)
		{
			if (::LocalDavkul.live(this.m.Destination))
			{
				this.m.Destination.m.Flags.set("ContractLocation", false)
				this.m.Destination.getSprite("selection").Visible = false;
				this.m.Destination.setOnCombatWithPlayerCallback(null);
			}

			if (::LocalDavkul.live(this.m.Home)) this.m.Home.getSprite("selection").Visible = false;
			::LocalDavkul.releaseRecruit(this.m.Dude);
			this.m.Dude = null;
		}
	}

	function onIsValid()
	{
		if (this.m.IsActive) return ::LocalDavkul.live(this.m.Home);
		return this.m.IsStarted ? ::LocalDavkul.live(this.m.Destination) : this.setDestination();
	}

	function onSerialize( _out )
	{
		_out.writeI32(0);

		if (::LocalDavkul.live(this.m.Destination))
		{
			_out.writeU32(this.m.Destination.getID());
		}
		else
		{
			_out.writeU32(0);
		}

		this.contract.onSerialize(_out);
	}

	function onDeserialize( _in )
	{
		_in.readI32();
		this.m.Destination = ::LocalDavkul.resolve(_in.readU32());
		if (::LocalDavkul.live(this.m.Destination)) this.m.DestinationName = this.m.Destination.getName();

		this.contract.onDeserialize(_in);
	}

});
