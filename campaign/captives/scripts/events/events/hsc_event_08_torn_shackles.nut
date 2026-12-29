// 事件 8：裂枷嗜杀 / The Torn Shackle
// 冷却 20 天；队内存在同时拥有冠军特质与「撕肉者」的兄弟。
this.hsc_event_08_torn_shackles <- this.inherit("scripts/events/event", {
	m = {
		Bro = null,
		CanCleanse = false,
		Cleanser = null
	},

	function create()
	{
		this.m.ID = "event.hsc_torn_shackles";
		this.m.Title = "裂枷嗜杀";
		this.m.Cooldown = 20.0 * this.World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [],

			function start( _event )
			{
				_event.prepare();

				local bro = _event.m.Bro;
				local L = ::HumanSlaveCapture.L;

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				this.Text = L("[img]gfx/ui/events/event_87.png[/img]{那个在地下死斗里活下来的冠军兄弟，最近越来越难控制。\n\n昨夜他又一次在睡梦中抓住身边兄弟的喉咙，被惊醒后茫然地看着自己沾血的手。天亮时他把手洗了三遍，指甲缝里还是红的。\n\n今天他找到你，眼神清醒了一瞬：「头儿……这东西在吃我。要么你帮我把它挖出来，要么……别让我再靠近任何人。」\n\n他说完就不说话了，好像已经把能说的话都用完了。}",
					"[img]gfx/ui/events/event_87.png[/img]{The champion who came out of the Eightfold Path alive has been getting harder to hold.\n\nLast night he had a brother by the throat in his sleep again. When they woke him he stared at his own bloody hands and didn't understand them. In the morning he washed them three times and there was still red under the nails.\n\nToday he finds you. For one moment his eyes are clear: \"Chief... this thing is eating me. Either you dig it out of me, or... don't let me near anyone again.\"\n\nThen he stops talking, as if he'd used up everything he had to say.}");

				if (::HumanSlaveCapture.canAfford(800))
				{
					this.Options.push({
						Text = L("重金求医（800 克朗）。", "Pay for a surgeon (800 crowns)."),
						function getResult( _event )
						{
							return "Doctor";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]重金求医（800 克朗，金币不足）。[/color]", "[color=#8a8a8a]Pay for a surgeon (800 crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				if (_event.m.CanCleanse)
				{
					this.Options.push({
						Text = L("宗教净化（需要队伍里有僧侣、狂信徒或誓约者）。", "Religious cleansing (requires a monk, zealot or oathkeeper in the company)."),
						function getResult( _event )
						{
							return "Cleanse";
						}
					});
				}

				this.Options.push({
					Text = L("把他送去修道院。", "Send him to a monastery."),
					function getResult( _event )
					{
						return "Monastery";
					}
				});

				this.Options.push({
					Text = L("不理他。", "Ignore it."),
					function getResult( _event )
					{
						return "Ignore";
					}
				});
                ::HumanSlaveCapture.oldOptions(8,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);

		// 重金求医
		this.m.Screens.push({
			ID = "Doctor",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				::HumanSlaveCapture.payMoney(800);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]800[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]800[/color] crowns")
				});

				if (::Math.rand(1, 100) <= 65)
				{
					this.Text = L("[img]gfx/ui/events/event_87.png[/img]{医生是从南边来的，据说给角斗场处理过比这更糟的东西。他看了很久，最后说：「不是病，是习惯。习惯可以改。」\n\n他用了七天，每天只做一件事：让" + bro.getName() + "在清醒的时候把手放在别人喉咙上，然后收回来。第七天，那只手收回来的时候没有发抖。\n\n从那以后他出刀还是会笑，只是笑完会先看一眼身边的人是谁。}",
						"[img]gfx/ui/events/event_87.png[/img]{The surgeon comes from the south; they say he handled worse things in the arena. He looks for a long time and finally says: \"It isn't a sickness. It's a habit. Habits can be changed.\"\n\nHe takes seven days. Each day he does one thing: has " + bro.getName() + " put his hand on someone's throat while awake, then take it back. On the seventh day the hand comes back without shaking.\n\nHe still smiles when he cuts. He just looks first, to see who's beside him.}");

					::HumanSlaveCapture.removeSkill(bro, "trait.hsc_flesh_tearer");

					this.List.push({
						id = 10,
						icon = "ui/traits/trait_icon_51.png",
						text = L(bro.getName() + " 失去了特质「撕肉者」", bro.getName() + " loses the \"Flesh Tearer\" trait")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_87.png[/img]{医生收了钱，用一整套铜具在他脑袋上钻了个孔。\n\n手术之后他醒了，但左半边脸不太听使唤，说话会漏风。医生说是正常的，「里面有些东西被碰坏了，但重要的是那些声音走了。」\n\n你问他那些声音走了吗。他想了很久，说：「还在。只是现在它们说话很慢。」}",
						"[img]gfx/ui/events/event_87.png[/img]{The surgeon takes the money and drills a hole in his skull with a set of copper tools.\n\nAfterwards he wakes, but the left side of his face won't obey him and his words come out with gaps. The surgeon says that's normal: \"Some things inside got knocked about, but the important part is the voices are gone.\"\n\nYou ask whether they're gone. He thinks for a long time and says: \"They're still there. They just talk slower now.\"}");

					if (::HumanSlaveCapture.hasInjury(bro, "injury.brain_damage"))
					{
						local added = ::HumanSlaveCapture.addTempInjuries(bro, ::Math.rand(1, 2));

						this.List.push({
							id = 10,
							icon = "ui/icons/health.png",
							text = L(bro.getName() + " 原本就有脑损伤，又多了 " + added + " 个临时伤", bro.getName() + " already had Brain Damage, and takes " + added + " more temporary injuries")
						});
					}
					else
					{
						::HumanSlaveCapture.addBrainDamage(bro);

						this.List.push({
							id = 10,
							icon = "ui/icons/health.png",
							text = L(bro.getName() + " 获得了永久伤「脑损伤」", bro.getName() + " gains the permanent injury \"Brain Damage\"")
						});
					}
				}
			}
		});

		// 宗教净化
		this.m.Screens.push({
			ID = "Cleanse",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local cleanser = _event.m.Cleanser;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				if (cleanser != null)
				{
					try { this.Characters.push(cleanser.getImagePath()); } catch (e) {}
				}

				local who = cleanser == null ? L("队里的信徒", "the faithful man in the company") : cleanser.getName();

				if (::Math.rand(1, 100) <= 70)
				{
					this.Text = L("[img]gfx/ui/events/event_87.png[/img]{" + who + "没有用香，也没有用圣水。他只做了一件事：让" + bro.getName() + "跪下来，把手放在他头上，然后念了整整一夜的经文。\n\n天亮时，那个人的手不再抖了。他说耳朵里空了，空得让他想哭。\n\n这不是奇迹，只是一夜的耐心。但这一夜之后，他再没有在睡梦里抓过谁的喉咙。}",
						"[img]gfx/ui/events/event_87.png[/img]{" + who + " uses no incense and no holy water. He does one thing: has " + bro.getName() + " kneel, lays a hand on his head, and recites through the whole night.\n\nAt dawn the man's hands aren't shaking. He says his ears are empty — so empty it makes him want to cry.\n\nIt isn't a miracle. It's one night of patience. But after that night he never grabs anyone's throat in his sleep again.}");

					::HumanSlaveCapture.removeSkill(bro, "trait.hsc_flesh_tearer");

					this.List.push({
						id = 10,
						icon = "ui/traits/trait_icon_51.png",
						text = L(bro.getName() + " 失去了特质「撕肉者」", bro.getName() + " loses the \"Flesh Tearer\" trait")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_87.png[/img]{" + who + "念了一夜，声音到最后都哑了。" + bro.getName() + "跪在那里，一开始很安静，后来开始反驳，反驳的是那些听不见的东西。\n\n天亮时他站起来，走了两步，忽然跪下去吐了。经文没有把声音赶走，只是把它们吵醒了。\n\n营地里的兄弟们一整天都没敢靠近他。}",
						"[img]gfx/ui/events/event_87.png[/img]{" + who + " recites all night, until his voice is gone. " + bro.getName() + " kneels there, quiet at first, then starts arguing — arguing with something nobody else can hear.\n\nAt dawn he stands, takes two steps, and doubles over vomiting. The words didn't drive the voices out. They just woke them up.\n\nThe brothers keep their distance all day.}");

					::HumanSlaveCapture.changeCompanyMood(-5, L("净化仪式失败了", "the purification failed"));
					::HumanSlaveCapture.addFatigued(bro, 3);

					this.List.push({
						id = 10,
						icon = "ui/icons/morale.png",
						text = L("全队士气 [color=" + this.Const.UI.Color.NegativeEventValue + "]-5[/color]", "Company morale [color=" + this.Const.UI.Color.NegativeEventValue + "]-5[/color]")
					});

					this.List.push({
						id = 10,
						icon = "ui/icons/fatigue.png",
						text = L(bro.getName() + " 获得了状态「精疲力竭」（3 天）", bro.getName() + " gains \"Exhausted\" (3 days)")
					});
				}
			}
		});

		// 送修道院
		this.m.Screens.push({
			ID = "Monastery",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local bro = _event.m.Bro;
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				try { this.Characters.push(bro.getImagePath()); } catch (e) {}

				this.Text = L("[img]gfx/ui/events/event_87.png[/img]{修道院的墙比上次那家更厚。院长听完，只问了一句：「他自己愿意吗？」" + bro.getName() + "说愿意。\n\n进门前他解下刀，放在门槛外，摆得很正。他说这把刀跟了他太久，不想让它也进去。\n\n铁门关上之后，兄弟们站在原地听了很久。里面开始唱经，声音很平，一点也不像在打架。}",
					"[img]gfx/ui/events/event_87.png[/img]{The walls are thicker than the last monastery. The abbot hears it out and asks only one question: \"Does he want this?\" " + bro.getName() + " says yes.\n\nAt the door he unbuckles his knife and leaves it outside the threshold, squared up. He says the blade has been with him too long, and he doesn't want it going in with him.\n\nAfter the iron door closes, the brothers stand there listening for a while. Inside, the chanting starts. It's flat. It doesn't sound like fighting at all.}");

				try
				{
					::World.getPlayerRoster().remove(bro);
				}
				catch (e)
				{
				}

				::HumanSlaveCapture.gainMoney(8888);

				this.List.push({
					id = 10,
					icon = "ui/icons/warning.png",
					text = L(bro.getName() + " 留在了修道院", bro.getName() + " stayed at the monastery")
				});

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("得到了 [color=" + this.Const.UI.Color.PositiveEventValue + "]8888[/color] 克朗", "Received [color=" + this.Const.UI.Color.PositiveEventValue + "]8888[/color] crowns")
				});

				::HumanSlaveCapture.changeCompanyMood(8, L("把失控的冠军送进了修道院", "sent the unhinged champion to a monastery"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color]")
				});

				if (::HumanSlaveCapture.changeTownRelation(3, L("把失控的兄弟送进修道院", "sent the unhinged brother to a monastery")))
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]")
					});
				}
			}
		});

		// 无视
		this.m.Screens.push({
			ID = "Ignore",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "继续前进。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("继续前进。", "Move on.");

				this.Text = L("[img]gfx/ui/events/event_87.png[/img]{你什么也没答应，只说让他先回去睡。\n\n他没有再问，转身走了。当天夜里，营地里有三个人被从铺位上拖起来，等值夜的赶到时，地上已经有两摊血。\n\n天亮时他坐在营地外面，背对着所有人，肩膀一动一动。没有人过去。}",
					"[img]gfx/ui/events/event_87.png[/img]{You promise nothing. You tell him to get some sleep.\n\nHe doesn't ask again. He turns and goes. That night three men are dragged off their bedrolls, and by the time the watch gets there two pools of blood are already on the ground.\n\nAt dawn he sits outside the camp with his back to everyone, shoulders moving. No one goes to him.}");

				local victims = ::HumanSlaveCapture.getAliveBrothers();
				local count = ::Math.rand(1, 3);
				local hurt = 0;

				while (hurt < count && victims.len() > 0)
				{
					local idx = ::Math.rand(0, victims.len() - 1);
					local victim = victims[idx];
					victims.remove(idx);

					local added = ::HumanSlaveCapture.addTempInjuries(victim, 2);

					if (added <= 0) continue;

					hurt++;

					this.List.push({
						id = 10,
						icon = "ui/icons/health.png",
						text = L(victim.getName() + " 在夜里被袭击，获得了 " + added + " 个临时伤", victim.getName() + " was attacked in the night and takes " + added + " temporary injuries")
					});
				}
			}
		});

		// 金币不足
		this.m.Screens.push({
			ID = "NoMoney",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "再想想。",
					function getResult( _event )
					{
						return 0;
					}
				}
			],

			function start( _event )
			{
				local L = ::HumanSlaveCapture.L;

				this.Options[0].Text = L("再想想。", "Think about it.");

				this.Text = L("[img]gfx/ui/events/event_87.png[/img]{你翻了翻钱袋，不够请一位愿意动这种手术的医生。\n\n他看懂了你的表情，点点头，说：「那我离大家远一点。」然后走了。}",
					"[img]gfx/ui/events/event_87.png[/img]{You go through the purse. Not enough to pay a surgeon willing to do that kind of work.\n\nHe reads your face, nods, and says: \"Then I'll keep my distance.\" Then he goes.}");
			}
		});
	},

	function prepare()
	{
		this.m.Bro = null;
		this.m.Cleanser = null;
		this.m.CanCleanse = false;

		foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("trait.hsc_flesh_tearer"))
		{
			if (!::HumanSlaveCapture.safeHasSkill(bro, "racial.champion")) continue;

			this.m.Bro = bro;
			break;
		}

		local cleansers = ::HumanSlaveCapture.getBrothersWithBackground([
			"monk",
			"priest",
			"flagellant",
			"oath",
			"paladin",
			"cultist"
		]);

		if (cleansers.len() > 0)
		{
			this.m.CanCleanse = true;
			this.m.Cleanser = cleansers[::Math.rand(0, cleansers.len() - 1)];
		}

		if (this.m.Bro == null)
		{
			local all = ::HumanSlaveCapture.getAliveBrothers();

			if (all.len() > 0) this.m.Bro = all[::Math.rand(0, all.len() - 1)];
		}
	},

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (::HumanSlaveCapture == null) return;
		this.m.Title = ::HumanSlaveCapture.L("裂枷嗜杀", "The Torn Shackle");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("trait.hsc_flesh_tearer"))
		{
			if (!::HumanSlaveCapture.safeHasSkill(bro, "racial.champion")) continue;

			this.m.Score = 30;
			return;
		}
	},

	function onClear()
	{
		this.m.Bro = null;
		this.m.Cleanser = null;
		this.m.CanCleanse = false;
	}
});
