this.moonkissed_event <- this.inherit("scripts/events/event", {
	m = {
		Dude = null
	},
	function create()
	{
		this.m.ID = "event.moonkissed";
		this.m.Title = "一路上……";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_33.png[/img]夜幕低垂，月亮从云层中缓缓探出脸来，银白色的光芒洒落在大地上，投下斑驳的影子。就在你准备扎营时，%randombrother% 从侦查中回来了。从他的表情就能看出，他带来的不是好消息。%SPEECH_ON%头人，有一伙武装到牙齿的南方人在附近扎营。他们装备精良，看来不好惹。说不定是冲着咱们来的，也可能只是碰巧路过。不过想打他们个措手不及，大概没什么机会。 %SPEECH_OFF%你沉吟片刻。这些南方人不是容易对付的对手，但如果放着不管，或许会成为后患。",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "这些人就是威胁，我们得先下手为强。",
					function getResult( _event )
					{

						local p = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos(), true);
						p.CombatID = "KrumSkald";
						p.Music = this.Const.Music.UndeadTracks;

						p.Entities = [];
						local faction = this.World.FactionManager.getFactionOfType(this.Const.FactionType.Bandits).getID();
						this.Const.World.Common.addUnitsToCombat(p.Entities, this.Const.World.Spawn.Mercenaries, 0.8* this.Math.rand(90, 110) * _event.getReputationToDifficultyLightMult(), faction);


						_event.registerToShowAfterCombat("Victory", null);
						this.World.State.startScriptedCombat(p, false, false, true);

						return 0;
					}

				},
				{
					Text = "现在不宜硬碰硬。",
					function getResult( _event )
					{
						this.World.getTemporaryRoster().clear();
						_event.m.Dude = null;
						return "Avoid";
					}

				}
			],
			function start( _event )
			{
				local roster = this.World.getTemporaryRoster();
				_event.m.Dude = roster.create("scripts/entity/tactical/player");
				_event.m.Dude.setStartValuesEx([
					"wildman_skald_background"
				]);


				local actor = _event.m.Dude;

				_event.m.Dude.getBackground().m.RawDescription = "{%name% 长年生活在山地与丘陵之中，经常从那里出发，袭击所谓的 \'文明之地\' 。他常谈及月光与赐福，像是疯子般喋喋不休。可当他投入夜间战斗时，举止却令人不寒而栗 ── 疤痕累累的野人躯体偏偏带着近乎舞蹈般的步伐在战场上穿梭自如，刀锋所过之处，留下的尽是鲜血与倒下的身影。";
				_event.m.Dude.getBackground().buildDescription(true);

				foreach( trait in this.Const.CharacterTraits ) {
					_event.m.Dude.getSkills().removeByID(trait[0]);
				}

				_event.m.Dude.setName("克鲁姆");	// Krumr
				_event.m.Dude.setTitle("月神的挚爱");


				//_event.m.Dude.getSkills().add(this.new("scripts/skills/traits/brute_trait"));
				_event.m.Dude.getSkills().add(this.new("scripts/skills/traits/moonkissed_trait"));


				//::NorthMod.Utils.guaranteedTalents(_event.m.Dude, this.Const.Attributes.Bravery, 2);

				if(::NorthMod.Mod.ModSettings.getSetting("PredefinedBros").getValue())
				{
					local b = _event.m.Dude.getBaseProperties();
					b.Hitpoints = 65;
					b.Bravery = 45;
					b.Stamina = 100;
					b.MeleeSkill = 57;
					b.RangedSkill = 33;
					b.MeleeDefense = 1;
					b.RangedDefense = 0;
					b.Initiative = 105;


					_event.m.Dude.m.PerkPoints = 3;
					_event.m.Dude.m.LevelUps = 3;
					_event.m.Dude.m.Level = 4;


					_event.m.Dude.m.Talents = [];
					local talents = _event.m.Dude.getTalents();
					talents.resize(this.Const.Attributes.COUNT, 0);
					talents[this.Const.Attributes.MeleeSkill] = 1;
					talents[this.Const.Attributes.MeleeDefense] = 1;
					talents[this.Const.Attributes.Hitpoints] = 2;
					_event.m.Dude.m.Attributes = [];
					_event.m.Dude.fillAttributeLevelUpValues(this.Const.XP.MaxLevelWithPerkpoints - 1);
					_event.m.Dude.m.XP = this.Const.LevelXP[_event.m.Dude.m.Level-1];


				}



				_event.m.Dude.getSkills().update();


				local items = _event.m.Dude.getItems();

				items.unequip(items.getItemAtSlot(this.Const.ItemSlot.Mainhand));
				items.unequip(items.getItemAtSlot(this.Const.ItemSlot.Offhand));
				local shamshir = this.new("scripts/items/weapons/named/moonblade");
				items.equip(shamshir);






				//this.Characters.push(_event.m.Dude.getImagePath());
			}

		});
		this.m.Screens.push({
			ID = "Victory",
			Text = "[img]gfx/ui/events/event_33.png[/img]{你望着遍地尸骸与鲜血：躯干被利刃整齐劈开，断肢散落满地，碎裂的骨头切口光滑平整。就在这时，一个人从黑暗中走来，奇怪的是脚步轻盈而有节奏，每一步都自然地绕过地上的尸骸与血泊 ── 他几乎赤裸，腰间只缠着破布，满身疤痕与涂抹的战纹，手中低垂着一柄弦月般的弯刀；骨白的握柄与哑金护手在冷光下微微发亮，刃锋仍滴着血。%SPEECH_ON%你们干得好，真他娘的漂亮活儿！%SPEECH_OFF%他语气热情，就像是老朋友重逢。你问他为什么会在这，他笑着说是来处理这些南方人的。他补充道，贵族时不时会派人来找他。%SPEECH_ON%不过他们派来的人从来没能回去，因为他们不受月亮的祝福。不像你们啊，兄弟们。%SPEECH_OFF%你开始怀疑这人脑子有点问题，却听他接着说：%SPEECH_ON%反正你们帮我把该做的事都做了，现在我也没什么事可做了。不如我加入你们怎样？只要我们同行，月亮会双倍赐福于我们。我叫 %skald%。%SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "行啊，我们正好缺个疯子。"
					function getResult( _event )
					{
						this.World.getPlayerRoster().add(_event.m.Dude);
						this.World.getTemporaryRoster().clear();
						_event.m.Dude.onHired();
						if(_event.m.Dude.getSkills().hasSkill("trait.skald"))
						{
							this.logInfo("is skald");
						}
						else
						{
							this.logInfo("no skald");
						}
						if(_event.m.Dude.getSkills().hasSkill("trait.moonkissed"))
						{
							this.logInfo("is moonkissed");
						}
						else
						{
							this.logInfo("no moonkissed");
						}
						_event.m.Dude = null;
						return 0;
					}

				},
				{
					Text = "我们不需要你。",
					function getResult( _event )
					{
						this.World.getTemporaryRoster().clear();
						_event.m.Dude = null;
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Dude.getImagePath());
			}
		});
		this.m.Screens.push({
			ID = "Avoid",
			Text = "[img]gfx/ui/events/event_33.png[/img]{你决定避开那些南方人，但仍下令全员保持警惕。不久后，%randombrother% 找到你。%SPEECH_ON%那些南方人都死了，全死了，一个不剩。%SPEECH_OFF%你问他是怎么回事，他描述了一场屠杀现场：头骨劈开、肋骨断裂、四肢四散，血染遍地。你问有没有看到凶手，他摇摇头。%SPEECH_ON%没什么线索……但我好像听见远处有人在唱歌，唱的，是关于月亮的歌。 %SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "怪事一桩。",
					function getResult( _event )
					{
						this.World.getTemporaryRoster().clear();
						_event.m.Dude = null;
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
		logInfo("update score: " + this.m.ID);
		if (!this.Const.DLC.Wildmen)
		{
			return;
		}

		if (!this.World.Flags.get("NorthExpansionActive") )
		{
			return;
		}
		if (this.World.getPlayerRoster().getSize() >= this.World.Assets.getBrothersMax())
		{
			return;
		}

		if(this.World.Flags.get("NorthExpansionCivilLevel") != 1) {
			return;
		}

		if(this.World.getTime().IsDaytime)
		{
			return;
		}
		if(this.World.getTime().Days < 20)
		{
			return;
		}


		local currentTile = this.World.State.getPlayer().getTile();
		local multiplier = 1;
		if (currentTile.Type == this.Const.World.TerrainType.Mountains)
		{
			multiplier = multiplier*2;
		}

		if (this.World.Ambitions.hasActiveAmbition() && this.World.Ambitions.getActiveAmbition().getID() == "ambition.roster_of_12")
		{
			multiplier = multiplier*4;
		}
		this.m.Score = 20 * multiplier;
		logInfo("updated score: " + this.m.ID + " - " + this.m.Score);

	}

	function onPrepareVariables( _vars )
	{
		if (this.m.Dude != null)
		{
			_vars.push([
				"skald",
				this.m.Dude.getNameOnly()
			]);
		}

	}

	function onClear()
	{
		this.m.Dude = null;
	}

});
