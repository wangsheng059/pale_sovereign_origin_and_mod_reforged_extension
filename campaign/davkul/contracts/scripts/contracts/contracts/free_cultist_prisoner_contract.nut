this.free_cultist_prisoner_contract <- this.inherit("scripts/contracts/contract", {
	m = {
		Destination = null,
		Target = null,
		CultistLair = null,
		StartVillage = null,
		NobleName = null
	},

	function create()
	{
		this.contract.create();
		this.m.Type = "contract.free_cultist_prisoner";
		this.m.Name = "解救囚犯";
		this.m.TimeOut = this.Time.getVirtualTimeF() + this.World.getTime().SecondsPerDay * 7.0;
	}

	function onImportIntro()
	{
		this.importNobleIntro();
	}

	function setDifficultyBasedOnSize()
	{
		local size = this.m.CultistLair.m.Size
		if (size == 2) return this.Math.rand(95, 105) * 0.01
		else return this.Math.rand(115, 135) * 0.01
	}

	function setDestination( _faction )
	{
		local lair = ::LocalDavkul.pick(::LocalDavkul.prisonLairs(_faction));
		if (lair == null) return false;
		this.m.CultistLair = this.WeakTableRef(lair);
		this.m.DifficultyMult = this.setDifficultyBasedOnSize();
		return true;
	}

	function start()
	{
		if (!::LocalDavkul.live(this.m.CultistLair) || ::LocalDavkul.faction() == null)
		{
			this.m.IsValid = false;
			// No template expansion for a withdrawn offer. Its origin can be gone.
			this.m.ActiveScreen = clone this.getScreen("NoCamp");
			this.m.ActiveScreen.Contract <- this;
			this.m.ActiveScreen.Options = [clone this.m.ActiveScreen.Options[0]];
			this.m.ActiveScreen.Options[0].Contract <- this;
			return;
		}
		local closestDist = 999
		foreach (village in this.World.EntityManager.getSettlements()){
			if (!::LocalDavkul.live(village)) continue;
			if (!::LocalDavkul.live(this.m.StartVillage) || village.getTile().getDistanceTo(this.m.CultistLair.getTile()) <= closestDist){
				this.m.StartVillage = this.WeakTableRef(village);
				closestDist = village.getTile().getDistanceTo(this.m.CultistLair.getTile())
			}
		}
		if (!::LocalDavkul.live(this.m.StartVillage)) this.m.StartVillage = this.m.CultistLair.m.TargetSettlement;
		local legendary = ::LocalDavkul.faction().getLegendary();
		if (legendary != null) this.m.Destination = this.WeakTableRef(legendary);
		else
		{
			local dist = 0
			local chosen;
			// BUGFIX: was `this.getCultists.getSettlements()` — missing
			// parens on getCultists made it dereference the function object
			// itself instead of calling it, which crashed silently inside
			// contract start() and left m.Destination unset. The contract
			// then showed up in the log but had no map marker.
			foreach(loc in ::LocalDavkul.faction().getSettlements()){
				if(::LocalDavkul.live(loc) && loc.getID() != this.m.CultistLair.getID() && loc.getTile().getDistanceTo(this.m.StartVillage.getTile()) > dist){
					dist = loc.getTile().getDistanceTo(this.m.StartVillage.getTile())
					chosen = loc
				}
			}
			if (chosen != null) this.m.Destination = this.WeakTableRef(chosen);
		}
		this.m.Payment.Pool = 500 * this.m.CultistLair.getSize() * this.getPaymentMult() * this.Math.pow(this.getDifficultyMult(), this.Const.World.Assets.ContractRewardPOW) * this.getReputationToPaymentMult();
		local r = this.Math.rand(1, 2);

		if (r == 1)
		{
			this.m.Payment.Completion = 0.75;
			this.m.Payment.Advance = 0.25;
		}
		else if (r == 2)
		{
			this.m.Payment.Completion = 1.0;
		}
		this.m.NobleName <- this.Const.Strings.NobleTitles[this.Math.rand(0, this.Const.Strings.NobleTitles.len() - 1)] + " " + this.Const.Strings.CharacterNames[this.Math.rand(0, this.Const.Strings.CharacterNames.len() - 1)]
		this.m.Flags.set("NobleName", this.m.NobleName)
		this.contract.start();
	}

	function createStates()
	{
		this.m.States.push({
			ID = "Offer",
			function start()
			{
				this.Contract.m.BulletpointsObjectives = [
					"从位于%startVillage%以%startDirection%的据点中救出囚犯"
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
				local turnedCultist = this.Math.rand(0, 100) <= 15
				if (turnedCultist && this.Contract.m.CultistLair.getSize() == 3){
					this.Flags.set("TurnedCultist", true);
				}

				local target = this.Contract.m.CultistLair
				target.clearTroops();
				target.m.Flags.set("ContractLocation", true)
				local resources = (80 + this.Contract.m.CultistLair.getSize() * 40) * this.Contract.getScaledDifficultyMult() * this.Contract.getDifficultyMult()
				this.Contract.addUnitsToEntity(target, this.Const.World.Spawn.CultistDefenders, resources);
				target.setLootScaleBasedOnResources(target.getResources()  * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult());

				this.World.Assets.addMoney(this.Contract.m.Payment.getInAdvance());
				this.Contract.setScreen("Overview");
				this.World.Contracts.setActiveContract(this.Contract);
			}

		});
		this.m.States.push({
			ID = "Running",
			function start()
			{
				// BUGFIX: was `!= null || !.isNull()` -- with || the second
				// condition is reached ONLY when lair *is* null, and then it
				// calls isNull() on a null reference -> crash. The
				// state silently failed and the map marker on the lair was
				// never made visible, leaving the player with an active
				// contract but no destination on the world map.
				if (::LocalDavkul.live(this.Contract.m.CultistLair))
				{
					this.World.uncoverFogOfWar(this.Contract.m.CultistLair.getTile().Pos, 500.0);
					this.Contract.m.CultistLair.getSprite("selection").Visible = true;
					if(this.Flags.get("TurnedCultist")){
						this.Contract.m.CultistLair.setOnEnterCallback(this.onTurnedCultist.bindenv(this))
					}
				}
			}


			function update()
			{
				if (!::LocalDavkul.live(this.Contract.m.CultistLair))
				{
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					if(this.Flags.get("TurnedCultist")){
						this.Contract.setScreen("Battlesite2");
					}
					else{
						this.Contract.setScreen("Battlesite1");
					}
					this.World.Contracts.showActiveContract();
				}
			}
			function onTurnedCultist(_dest){
				this.Contract.setScreen("TurnedCultist");
				this.World.Contracts.showActiveContract();
			}
		});

		this.m.States.push({
			ID = "Pursuit",
			function start()
			{
				// BUGFIX: guard against m.Target being null/freed on save load.
				// Before, an unguarded getSprite() crashed start() and left
				// the band marker un-highlighted on the world map.
				if (!::LocalDavkul.live(this.Contract.m.Target) || !::LocalDavkul.live(this.Contract.m.Destination))
				{
					// Target lost mid-pursuit — skip straight to the resolution.
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					this.Contract.setScreen("TalkingToTheSurvivors");
					this.World.Contracts.showActiveContract();
					return;
				}
				local dir = this.Const.Strings.Direction8[this.World.State.getPlayer().getTile().getDirection8To(this.Contract.m.Destination.getTile())]
				this.Contract.m.Target.getSprite("selection").Visible = true;
				this.Contract.m.BulletpointsObjectives = [
					"追上那支队伍，其去向：" + dir
				];
			}

			function update()
			{
				if (!::LocalDavkul.live(this.Contract.m.Target) || !::LocalDavkul.live(this.Contract.m.Destination))
				{
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					this.Contract.setScreen("TalkingToTheSurvivors");
					this.World.Contracts.showActiveContract();
				}
				else if (this.Contract.isEntityAt(this.Contract.m.Target, this.Contract.m.Destination))
				{
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					this.Contract.m.Target.getController().addOrderInFront(this.new("scripts/ai/world/orders/despawn_order"));
					this.Contract.setScreen("Failure1");
					this.World.Contracts.showActiveContract();
				}
			}
		});

		this.m.States.push({
			ID = "Return",
			function start()
			{
				this.Contract.m.BulletpointsObjectives = [
					"带着获救的囚犯返回" + this.Contract.m.Home.getName()
				];
				if (this.Flags.get("FailedToGetNoble")){
					this.Contract.m.BulletpointsObjectives = [
						"返回" + this.Contract.m.Home.getName() + "并作出解释。"
					];
				}
				this.Contract.m.Home.getSprite("selection").Visible = true;
			}

			function update()
			{
				if (!::LocalDavkul.live(this.Contract.m.Home)) return;
				if (this.Contract.isPlayerAt(this.Contract.m.Home))
				{
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					if (this.Flags.get("TurnedCultist"))
					{
					   	this.Contract.setScreen("SuccessTurnedCultist");
						this.World.Contracts.showActiveContract();
					}
					else if(this.Flags.get("FailedToGetNoble"))
					{
						this.Contract.setScreen("BanditsTookNoblemen");
						this.World.Contracts.showActiveContract();
					}
					else {
					   	this.Contract.setScreen("Success1");
						this.World.Contracts.showActiveContract();
					}

					return;
				}
				if (this.Flags.get("BanditAmbush") &&this.Time.getVirtualTime() > this.Flags.get("BanditAmbushTime") + this.World.getTime().SecondsPerDay*0.7
					&& this.World.State.getPlayer().getTile().getDistanceTo(this.Contract.m.Home.getTile()) < 10){
					if (!::LocalDavkul.canResolve(this.Contract)) return;
					this.Flags.set("BanditAmbush", false)
					this.Contract.setScreen("BanditAmbush")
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
			Text = "囚犯已被转移，雇主取消了这份委托。",
			Image = "", List = [],
			Options = [{ Text = "明白了。", function getResult() { this.World.Contracts.removeContract(this.Contract); return 0; } }]
		});
		this.m.Screens.push({
			ID = "Task",
			Title = "谈判",
			Text = "[img]gfx/ui/events/event_45.png[/img]{你走进房间，忐忑不安的%employer%一把抓住你的肩膀，把你拖到一张地图桌前。%SPEECH_ON%%nobleman%出发去%startVillage%附近调查邪教徒作乱的传闻。他本该两天前就回来的，我担心发生了最坏的事。我需要你去%startVillage%搜寻那些邪教徒。必要的话，把他们的巢穴夷为平地，再把%nobleman%带回来。你若为我办成此事，必有重赏。%SPEECH_OFF%}",
			Image = "",
			List = [],
			ShowEmployer = true,
			ShowDifficulty = true,
			Options = [
				{
					Text = "{我们谈谈钱吧。 | 只要报酬合适，什么都办得到。}",
					function getResult()
					{
						return "Negotiation";
					}

				},
				{
					Text = "{这不值得。 | 别处更需要我们。}",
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
			ID = "Battlesite1",
			Title = "在战场上……",
			Text = "[img]gfx/ui/events/event_22.png[/img]{击败巢穴的守卫后，你的手下四处搜寻那位贵族囚犯的踪迹。他们发现了许多可怜受害者的骇人残骸，却没有任何贵族最近死在这里的迹象。突然，%randombrother%朝你喊道：他发现了一大群人的脚印，他们最近向%endDirection%方的荒野出发了！",
			Image = "",
			List = [],
			Options = [
				{
					Text = "我们出发吧！",
					function getResult()
					{
						local playerTile = this.World.State.getPlayer().getTile();

						//get pivot point that'´s between player and legendary
						if (!::LocalDavkul.live(this.Contract.m.Destination) || ::LocalDavkul.faction() == null) return "TalkingToTheSurvivors";
						local destTile = this.Contract.m.Destination.getTile()
						local destX = playerTile.SquareCoords.X + (destTile.SquareCoords.X - playerTile.SquareCoords.X) /10
						local destY = playerTile.SquareCoords.Y + (destTile.SquareCoords.Y - playerTile.SquareCoords.Y) /10
						local pivotPoint = this.World.getTileSquare(destX, destY)
						local tile = this.Contract.getTileToSpawnLocation(pivotPoint, 0, 4, [this.Const.World.TerrainType.Mountains], true, true, true);


						if (tile == null) return "TalkingToTheSurvivors";
						local party = ::LocalDavkul.faction().spawnEntity(tile, "邪教徒队伍", false, this.Const.World.Spawn.CultistRoamers, 200 * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult());
						if (party == null) return "TalkingToTheSurvivors";
						party.setDescription("一队押送着囚犯的邪教徒。");
						party.setFootprintType(this.Const.World.FootprintsType.Orcs);
						this.Contract.m.UnitsSpawned.push(party.getID());
						party.getLoot().ArmorParts = this.Math.rand(0, 40);
						party.getLoot().Ammo = this.Math.rand(0, 40);
						party.addToInventory("supplies/strange_meat_item");
						party.addToInventory("supplies/strange_meat_item");
						party.addToInventory("supplies/strange_meat_item");
						this.Contract.m.Target = this.WeakTableRef(party);
						party.setAttackableByAI(false);
						party.setFootprintSizeOverride(0.75);
						party.m.BaseMovementSpeed = 75
						local c = party.getController();
						c.getBehavior(this.Const.World.AI.Behavior.ID.Flee).setEnabled(false);
						c.getBehavior(this.Const.World.AI.Behavior.ID.Attack).setEnabled(false);
						local move = this.new("scripts/ai/world/orders/move_noRoads_order");
						move.setDestination(this.Contract.m.Destination.getTile());
						c.addOrder(move);

						this.Const.World.Common.addFootprintsFromTo(playerTile, this.Contract.m.Target.getTile(), this.Const.OrcFootprints, this.Const.World.FootprintsType.Orcs, 0.75, 10.0);
						this.Contract.setState("Pursuit");
						return 0;
					}

				}
			]
		});
		this.m.Screens.push({
			ID = "Battlesite2",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_22.png[/img]{%nobleman%已经没什么可救的了。你收殓起他的遗骸，准备返回%startVillage%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "回去找雇主吧。",
					function getResult()
					{
						this.Contract.setState("Return");
						return 0;
					}

				}
			]
		});
		this.m.Screens.push({
			ID = "TurnedCultist",
			Title = "你接近巢穴时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]{你小心翼翼地靠近那座巨大的巢穴。邪教徒们聚集在中央祭坛周围，祭坛上隐约可见一个人影。那一定是%nobleman%！\n 你还没来得及决定如何应对，祭坛上的人影就开始站起身来。你隐约能辨认出一位贵族的面容，但那张脸已扭曲成一副痛苦而狂喜的面具。他猛地转过头，目光直直地锁住了你。	%SPEECH_ON%是谁胆敢打断我最神圣的时刻？我已被达库尔接纳，被选中在这一世亵渎吾主的敌人。为你的冒犯承担后果吧！%SPEECH_OFF%	一名爪牙递给他一把邪恶的武器，其余邪教徒也纷纷备好了武器。}",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = false,
			Options = [
				{
					Text = "拿起武器！",
					function getResult()
					{
						if (!::LocalDavkul.live(this.Contract.m.CultistLair)) return "Battlesite2";
						this.Math.seedRandom(this.Contract.m.CultistLair.getID())
						local boss =
						{
							ID = this.Const.EntityType.Cultist_Defiler,
							Variant = 3,
							Strength = 40,
							Cost = 40,
							Row = 1,
							Script = "scripts/entity/tactical/cultist/mod_cultist_defiler",
							NameList = [this.Contract.m.NobleName + "·堕落者"],
							TitleList = null
						}
						if (!this.Flags.get("DavkulDefilerAdded"))
						{
							this.Const.World.Common.addTroop(this.Contract.m.CultistLair, {Type = boss}, false, 100);
							this.Flags.set("DavkulDefilerAdded", true);
						}
						local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						properties.CombatID = "TurnedCultist";
						properties.Music = this.Const.Music.CultistTracks;
						properties.PlayerDeploymentType = this.Const.Tactical.DeploymentType.Line;
						properties.EnemyDeploymentType = this.Const.Tactical.DeploymentType.Line;

						this.World.Contracts.startScriptedCombat(properties, false, true, true);
						return 0;
					}

				}
			],
			function start()
			{
			}

		});
		this.m.Screens.push({
			ID = "Success1",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_04.png[/img]{%employer%把你迎进房间，%nobleman%跟在你身后。他们热切地互相问候。你的雇主过了好一会儿才想起你还在。%SPEECH_ON%干得好，佣兵。是%reward_completion%克朗，对吧？%SPEECH_OFF%}",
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
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(this.Const.World.Assets.RelationNobleContractSuccess, "从邪教徒手中救出了贵族囚犯");
						this.World.Contracts.finishActiveContract();

						return 0;
					}

				}
			],
			function start()
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + this.Contract.m.Payment.getOnCompletion() + "[/color]克朗"
				});
			}

		});

		this.m.Screens.push({
			ID = "SuccessTurnedCultist",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_04.png[/img]{%employer%看着你带着%nobleman%的尸体走来。你讲述了在巢穴中的经历，%employer%听着，神情愈发沮丧。%SPEECH_ON%我怎么也想不到……这些邪教徒竟能蛊惑最好的人。不过，你完成了委托。拿上你的%reward_completion%克朗，走吧。%SPEECH_OFF%}",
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
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(this.Const.World.Assets.RelationNobleContractSuccess, "处决了堕入邪教的贵族");
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" + this.Contract.m.Payment.getOnCompletion() + "[/color]克朗"
				});
			}

		});

		this.m.Screens.push({
			ID = "Failure1",
			Title = "与此同时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]%randombrother%走到你面前。%SPEECH_ON%长官，我觉得我们追不上他们了……结束了。%SPEECH_OFF%",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "我们失败了。",
					function getResult()
					{
						this.Flags.set("FailedToGetNoble", true)
						this.Contract.setState("Return");
						return 0
					}

				}
			],
		});
		this.m.Screens.push({
			ID = "BanditAmbush",
			Title = "与此同时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]突然间，你发现自己被一群手持武器、面目凶悍的人包围了。你的手下完全措手不及，急忙拿起装备。伏击者的首领走到你面前：%SPEECH_ON%缩在你身后的，可是尊贵的%nobleman%大人？这混蛋下令袭击了我的表兄，我要他的脑袋！你是乖乖把他交出来，还是要我派弟兄们去抢？%SPEECH_OFF%。",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "我接受。",
					function getResult()
					{
						return "BanditOfferAccepted"
					}

				},
				{
					Text = "我们费了好大劲才救回这个人。你有别的提议吗？",
					function getResult()
					{
						if(this.Math.rand(1, 2) == 1){
							return "BanditsOfferMoney"
						}
						else return "BanditsAttack"
					}

				},
				{
					Text = "除非从我的尸体上踏过去。",
					function getResult()
					{
						local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						properties.CombatID = "Contract";
						properties.Music = this.Const.Music.BanditTracks;
						properties.IsAutoAssigningBases = false;
						properties.Entities = [];
						this.Const.World.Common.addUnitsToCombat(properties.Entities, this.Const.World.Spawn.BanditRaiders, this.Math.rand(250, 350) * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult(), this.World.FactionManager.getFactionOfType(this.Const.FactionType.Bandits).getID());
						this.World.State.startScriptedCombat(properties, false, false, true);
					}

				}
			],
		});
		this.m.Screens.push({
			ID = "BanditsOfferMoney",
			Title = "与此同时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]%SPEECH_ON%三千克朗，这是我的出价。我表兄虽说是亲戚，但我也没多喜欢他。%SPEECH_OFF%",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "我接受你的出价。",
					function getResult()
					{

						return "BanditOfferAcceptedMoney"
					}

				},
				{
					Text = "去你的。弟兄们，拿起武器！",
					function getResult()
					{
						local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						properties.CombatID = "Contract";
						properties.Music = this.Const.Music.BanditTracks;
						properties.IsAutoAssigningBases = false;
						properties.Entities = [];
						this.Const.World.Common.addUnitsToCombat(properties.Entities, this.Const.World.Spawn.BanditRaiders, this.Math.rand(250, 350) * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult(), this.World.FactionManager.getFactionOfType(this.Const.FactionType.Bandits).getID());
						this.World.State.startScriptedCombat(properties, false, false, true);
					}

				}
			],
		});
		this.m.Screens.push({
			ID = "BanditOfferAcceptedMoney",
			Title = "与此同时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]你不顾那位贵族的哭喊和哀求，把他交给了强盗。有些手下对这个决定显得不太自在，但你向他们保证，换作是那位贵族，他也会这么做。现在，该怎么跟雇主编这个故事呢……",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "王土之上，世事便是如此。",
					function getResult()
					{
						this.Flags.set("FailedToGetNoble", true)
						this.Flags.set("BanditOfferAccepted", true)
						return 0
					}

				}
			],
			function start()
			{
				this.World.Assets.addMoney(3000);
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" +  "3000" + "[/color]克朗"
				});
			}
		});
		this.m.Screens.push({
			ID = "BanditOfferAccepted",
			Title = "与此同时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]你不顾那位贵族的哭喊和哀求，把他交给了强盗。有些手下对这个决定显得不太自在，但你向他们保证，换作是那位贵族，他也会这么做。现在，该怎么跟雇主编这个故事呢……",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "王土之上，世事便是如此。",
					function getResult()
					{
						this.Flags.set("FailedToGetNoble", true)
						this.Flags.set("BanditOfferAccepted", true)
						return 0
					}

				}
			],
		});

		this.m.Screens.push({
			ID = "BanditsAttack",
			Title = "与此同时……",
			Text = "[img]gfx/ui/events/event_04.png[/img]%SPEECH_ON%瞧瞧他，讨价还价起来跟那个自命不凡的%nobleman%一个样。我早知道佣兵都是走狗，但这回可真是下贱到新境界了。上！%SPEECH_OFF%",
			Image = "",
			Characters = [],
			List = [],
			ShowEmployer = true,
			Options = [
				{
					Text = "弟兄们，拿起武器！",
					function getResult()
					{
						local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
						properties.CombatID = "Contract";
						properties.Music = this.Const.Music.BanditTracks;
						properties.IsAutoAssigningBases = false;
						properties.Entities = [];
						this.Const.World.Common.addUnitsToCombat(properties.Entities, this.Const.World.Spawn.BanditRaiders, this.Math.rand(300, 400) * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult(), this.World.FactionManager.getFactionOfType(this.Const.FactionType.Bandits).getID());
						this.World.State.startScriptedCombat(properties, false, false, true);
					}

				}
			],
		});
		this.m.Screens.push({
			ID = "TalkingToTheSurvivors",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]{邪教徒被击败后，你释放了他们的囚犯。你在其中找到了那位贵族，他虽然狼狈不堪，却出人意料地还活着。}",
			Image = "",
			List = [],
			Options = [
				{
					Text = "我们拿到了想要的东西。该返回%townname%了！",
					function getResult()
					{
						this.Contract.setState("Return");
						local ambush = this.Math.rand(0, 100)
						if (::LocalDavkul.Debug) {
						    ambush = 0
						}
						if(ambush < 10){
							this.Flags.set("BanditAmbush", true)
							this.Flags.set("BanditAmbushTime", this.Time.getVirtualTime())
						}
						return 0;
					}

				}
			]
		});
		this.m.Screens.push({
			ID = "BanditsTookNoblemen",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]{你一脸沮丧地走进雇主的办公室。你解释说你找到并摧毁了邪教徒的巢穴，但暂时没提那位失踪的贵族。%SPEECH_ON%发生了什么？%nobleman%在哪儿？%SPEECH_OFF%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "他被人从邪教徒巢穴中带走了，我们没能把他救回来。",
					function getResult()
					{
						local odds = 80
						local rng = this.Math.rand(0, 100)
						local soldNobleman = this.Flags.get("BanditOfferAccepted") ? true:false;
						if (soldNobleman) odds -= 30
						if (this.World.Assets.getMoralReputation() >= 80) odds += 10
						if (rng < odds) return "FailureWeak"
						return  soldNobleman? "FailureAndLied" : "FailureMedium"
					}

				},
				{
					Text = "他在一次强盗伏击中丧生了。",
					function getResult()
					{
						local odds = 60
						local rng = this.Math.rand(0, 100)
						local soldNobleman = this.Flags.get("BanditOfferAccepted") ? true:false;
						if (soldNobleman) odds -= 30
						if (this.World.Assets.getMoralReputation() >= 80) odds += 10
						if (rng < odds) return "FailureWeak"
						return  "FailureMedium"
					}

				},
				{
					Text = "我们把他卖了一大笔克朗。",
					function getResult()
					{
						local odds = 40
						local soldNobleman = this.Flags.get("BanditOfferAccepted") ? true:false;
						if (soldNobleman) odds -= 30
						if (this.World.Assets.getMoralReputation() >= 80) odds += 10
						if (this.Math.rand(0, 100) < odds) return "EmployerThinksJoke"
						return "FailureAndAdmitted";
					}

				},
			]
		});
		this.m.Screens.push({
			ID = "FailureWeak",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]你的雇主叹了口气。%SPEECH_ON%真是太不幸了。你得明白，你没有按雇佣约定完成委托，我不能给你全额报酬。拿上这些克朗，以后好好干。%SPEECH_OFF%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "情况本可能更糟。",
					function getResult()
					{
						this.World.Assets.addBusinessReputation(this.Const.World.Assets.ReputationOnContractSuccess);
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(this.Math.floor(this.Const.World.Assets.RelationNobleContractSuccess/2), "摧毁了一处大型邪教徒巢穴");
						this.World.Assets.addMoney(this.Math.floor(this.Contract.m.Payment.getOnCompletion()/2));
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" +  this.Math.floor(this.Contract.m.Payment.getOnCompletion()/2) + "[/color]克朗"
				});
			}
		});
		this.m.Screens.push({
			ID = "FailureMedium",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]你的雇主明显恼火起来。%SPEECH_ON%我雇你可不是为了这个！我才不在乎世界另一头有什么丑陋的怪物，我要的是把%nobleman%带回来！滚出去。%SPEECH_OFF%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "忘恩负义的混蛋。",
					function getResult()
					{
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
			}
		});
		this.m.Screens.push({
			ID = "FailureAndLied",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]你的雇主眯起眼睛，房间里的轻松气氛荡然无存。%SPEECH_ON%是吗？那为什么我刚收到报告，说有人在离这儿不远的一棵树上发现了%nobleman%被残忍肢解的尸体？滚出我的视线，你这个满口谎言的恶棍！%SPEECH_OFF%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "这主意真糟糕。",
					function getResult()
					{
						this.World.Assets.addBusinessReputation(this.Const.World.Assets.ReputationOnContractFail);
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(-30, "把一位贵族卖给了强盗。");
						this.World.Assets.addMoralReputation(-5);
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你的声望降低了30点，势力：" + this.World.FactionManager.getFaction(this.Contract.getFaction()).getName()
				});
			}
		});
		this.m.Screens.push({
			ID = "FailureAndAdmitted",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]你的雇主用拳头猛砸桌子。%SPEECH_ON%无赖！叛徒！人渣！滚出我的视线，滚出我的领地，永远别再回来！%SPEECH_OFF%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "我们最好快跑，伙计们。",
					function getResult()
					{
						this.World.Assets.addBusinessReputation(this.Const.World.Assets.ReputationOnContractFail);
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(-100, "把一位贵族卖给了强盗。");
						this.World.Assets.addMoralReputation(-10);
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = this.World.FactionManager.getFaction(this.Contract.getFaction()).getName()  + "现在与你敌对。"
				});
			}
		});
		this.m.Screens.push({
			ID = "EmployerThinksJoke",
			Title = "你回来后……",
			Text = "[img]gfx/ui/events/event_53.png[/img]你咧嘴一笑，说道：%SPEECH_ON%我们把他卖了一大笔克朗。%SPEECH_OFF%你的雇主看着你，满脸难以置信，随即爆发出一阵捧腹大笑。%SPEECH_ON%哈，真是胆大包天！好吧，我想当时也没别的办法。拿上你的克朗，下次干得好点。%SPEECH_OFF%",
			Image = "",
			List = [],
			Options = [
				{
					Text = "真不敢相信这都能行。",
					function getResult()
					{
						this.World.Assets.addBusinessReputation(this.Const.World.Assets.ReputationOnContractSuccess);
						this.World.Assets.addMoney(this.Contract.m.Payment.getOnCompletion());
						this.World.FactionManager.getFaction(this.Contract.getFaction()).addPlayerRelation(this.Const.World.Assets.RelationNobleContractSuccess, "从邪教徒手中救出了贵族囚犯");
						this.World.Contracts.finishActiveContract();
						return 0;
					}

				}
			],
			function start()
			{
				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = "你获得了[color=" + this.Const.UI.Color.PositiveEventValue + "]" +  this.Contract.m.Payment.Completion + "[/color]克朗"
				});
			}
		});


	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"startDirection",
			!::LocalDavkul.live(this.m.CultistLair) || !::LocalDavkul.live(this.m.StartVillage) ? "" : this.Const.Strings.Direction8[this.m.StartVillage.getTile().getDirection8To(this.m.CultistLair.getTile())]
		]);
		_vars.push([
			"endDirection",
			// BUGFIX: was missing .isNull() / .isAlive() checks (the
			// startDirection line above already had them). A weak ref to
			// Destination can survive == null but still be a dead handle,
			// crashing getTile().
			!::LocalDavkul.live(this.m.Destination) ? "" : this.Const.Strings.Direction8[this.World.State.getPlayer().getTile().getDirection8To(this.m.Destination.getTile())]
		]);
		_vars.push([
			"startVillage",
			!::LocalDavkul.live(this.m.StartVillage) ? "" : this.m.StartVillage.getName()
		]);
		_vars.push([
			"nobleman",
			this.m.NobleName
		]);
	}


	function onClear()
	{
		if (!this.m.IsActive) return;
		if (::LocalDavkul.live(this.m.CultistLair))
		{
			this.m.CultistLair.getFlags().set("ContractLocation", false);
			this.m.CultistLair.getSprite("selection").Visible = false;
			if (this.m.Flags.get("TurnedCultist")) this.m.CultistLair.setOnEnterCallback(null);
		}
		if (::LocalDavkul.live(this.m.Home)) this.m.Home.getSprite("selection").Visible = false;
		if (::LocalDavkul.live(this.m.Target)) this.m.Target.getSprite("selection").Visible = false;
	}

	function onIsValid()
	{
		if (this.m.IsActive) return ::LocalDavkul.live(this.m.Home);
		if (!::LocalDavkul.live(this.m.CultistLair) || this.m.CultistLair.getFlags().get("ContractLocation")) return false;
		local cultists = ::LocalDavkul.faction();
		if (cultists == null || cultists.getLegendary() == null) return false;
		foreach (lair in cultists.getLairs()) if (lair.m.Size == 3) return true;
		return false;
	}

	function onSerialize( _out )
	{
		if (::LocalDavkul.live(this.m.Destination))
		{
			_out.writeU32(this.m.Destination.getID());
		}
		else
		{
			_out.writeU32(0);
		}
		if (::LocalDavkul.live(this.m.CultistLair))
		{
			_out.writeU32(this.m.CultistLair.getID());
		}
		else
		{
			_out.writeU32(0);
		}
		if (::LocalDavkul.live(this.m.StartVillage))
		{
			_out.writeU32(this.m.StartVillage.getID());
		}
		else
		{
			_out.writeU32(0);
		}
		if (::LocalDavkul.live(this.m.Target))
		{
			_out.writeU32(this.m.Target.getID());
		}
		else
		{
			_out.writeU32(0);
		}

		this.contract.onSerialize(_out);
	}

	function onDeserialize( _in )
	{
		// Keep the four existing U32 fields in their original order.
		this.m.Destination = ::LocalDavkul.resolve(_in.readU32());
		this.m.CultistLair = ::LocalDavkul.resolve(_in.readU32());
		this.m.StartVillage = ::LocalDavkul.resolve(_in.readU32());
		this.m.Target = ::LocalDavkul.resolve(_in.readU32());
		this.contract.onDeserialize(_in);
		//save compatible
		this.m.NobleName = this.m.Flags.get("NobleName")
		// if flag not set
		if (this.m.NobleName == false){
			this.m.NobleName = this.Const.Strings.NobleTitles[this.Math.rand(0, this.Const.Strings.NobleTitles.len() - 1)] + " " + this.Const.Strings.CharacterNames[this.Math.rand(0, this.Const.Strings.CharacterNames.len() - 1)]
			this.m.Flags.set("NobleName", this.m.NobleName)
		}
	}

});
