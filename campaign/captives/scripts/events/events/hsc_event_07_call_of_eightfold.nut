// 事件 7：血斗狂躁 / Pit Frenzy
// 冷却 16 天；队内存在拥有冠军特质、且尚未成为「撕肉者」的兄弟。
this.hsc_event_07_call_of_eightfold <- this.inherit("scripts/events/event", {
	m = {
		Bro = null
	},

	function create()
	{
		this.m.ID = "event.hsc_call_of_eightfold";
		this.m.Title = "血斗狂躁";
		this.m.Cooldown = 16.0 * this.World.getTime().SecondsPerDay;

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

				this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你半夜醒来，听见营地边缘有磨刀的声音。\n\n" + bro.getName() + "坐在一块石头上，刀放在膝盖上，一手压着刀背，一手推着磨石。他磨得很慢，很有耐心，像在给什么东西上供。\n\n你走近的时候，他正在低声说话。不是自言自语，是有来有往的那种——他说一句，停一下，好像有人在回应。你站在他身后听了很久，只听见风声和金属的声音。\n\n他忽然抬头，眼睛里映着火，很清醒：「头儿。它说，还差得远。」}",
					"[img]gfx/ui/events/event_82.png[/img]{You wake in the middle of the night to the sound of a blade being sharpened at the edge of camp.\n\n" + bro.getName() + " sits on a stone with the sword across his knees, one hand flat on the spine, the other working the whetstone. He sharpens slowly, patiently, the way a man prepares an offering.\n\nAs you come closer you hear him talking under his breath. Not to himself — there's a give and take to it. He says something, stops, as if waiting for an answer. You stand behind him a long while and hear only wind and metal.\n\nThen he looks up. The fire is in his eyes, and they're clear. \"Chief. It says we're still far from done.\"}");

				this.Options.push({
					Text = L("让他继续。", "Let him continue."),
					function getResult( _event )
					{
						return "LetHim";
					}
				});

				if (::HumanSlaveCapture.canAfford(666))
				{
					this.Options.push({
						Text = L("做一场净化仪式（666 克朗）。", "Hold a cleansing rite (666 crowns)."),
						function getResult( _event )
						{
							return "Ritual";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]做一场净化仪式（666 克朗，金币不足）。[/color]", "[color=#8a8a8a]Hold a cleansing rite (666 crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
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
					Text = L("强行压制。", "Force it down."),
					function getResult( _event )
					{
						return "Suppress";
					}
				});
                ::HumanSlaveCapture.oldOptions(7,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);

		// 让他继续
		this.m.Screens.push({
			ID = "LetHim",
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

				if (::Math.rand(1, 100) <= 88)
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你说了一个字：继续。\n\n他点头，把刀举到火光下看了一眼，然后笑了。那笑容不太像是他自己的。\n\n从那天起，他的刀法变得更直接——不再有试探，不再有退步，只有把东西切开这一个动作。有时候收不住手，会切到不该切的人。}",
						"[img]gfx/ui/events/event_82.png[/img]{You say one word: continue.\n\nHe nods, holds the blade up to the firelight, and smiles. It isn't quite his smile.\n\nFrom that day his sword work gets shorter. No more testing, no more giving ground — just the one motion of opening a man up. Sometimes he can't stop in time, and cuts someone he shouldn't.}");

					::HumanSlaveCapture.addFleshTearer(bro);

					this.List.push({
						id = 10,
						icon = "ui/traits/trait_icon_51.png",
						text = L(bro.getName() + " 获得了特质「撕肉者」", bro.getName() + " gains the \"Flesh Tearer\" trait")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你说了一个字：继续。\n\n他点头，把刀举到火光下看了一眼。那一夜什么也没有发生。第二天他照常出刀，照常骂人，只是再没有在半夜磨过刀。\n\n有些召唤，喊一次不答应，就不再喊了。}",
						"[img]gfx/ui/events/event_82.png[/img]{You say one word: continue.\n\nHe nods and holds the blade up to the firelight. Nothing happens that night. The next day he fights as usual and curses as usual. He just never sharpens his blade at midnight again.\n\nSome calls, unanswered once, are not repeated.}");

					this.List.push({
						id = 10,
						icon = "ui/icons/special.png",
						text = L("什么也没有发生", "Nothing happens")
					});
				}
			}
		});

		// 净化仪式
		this.m.Screens.push({
			ID = "Ritual",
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

				::HumanSlaveCapture.payMoney(666);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]666[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]666[/color] crowns")
				});

				if (::Math.rand(1, 100) <= 50)
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{仪式做了整整一夜。没有神父，只有一个卖护符的老妇人和一堆烧不尽的香。\n\n天亮时" + bro.getName() + "吐出一口黑血，说耳朵里终于安静了。他把刀交给你，说这把刀以后只砍你让他砍的人。\n\n你收下了刀。他的话你信了一半。}",
						"[img]gfx/ui/events/event_82.png[/img]{The rite takes the whole night. There's no priest — only an old woman who sells charms, and a pile of incense that won't burn out.\n\nAt dawn " + bro.getName() + " coughs up something black and says the noise in his ears is finally gone. He gives you his knife and says that from now on it cuts only whom you tell it to.\n\nYou take the knife. You believe half of what he says.}");

					::HumanSlaveCapture.addFleshTearer(bro);

					this.List.push({
						id = 10,
						icon = "ui/traits/trait_icon_51.png",
						text = L(bro.getName() + " 获得了特质「撕肉者」", bro.getName() + " gains the \"Flesh Tearer\" trait")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{仪式做了整整一夜。烟散了以后，什么也没有变。\n\n" + bro.getName() + "坐在灰烬里，抬头看你，说：「它说，那些香不够。」\n\n钱花完了，声音还在。}",
						"[img]gfx/ui/events/event_82.png[/img]{The rite takes the whole night. When the smoke clears, nothing has changed.\n\n" + bro.getName() + " sits in the ashes, looks up at you and says: \"It says there wasn't enough incense.\"\n\nThe money is gone. The voice is not.}");

					this.List.push({
						id = 10,
						icon = "ui/icons/special.png",
						text = L("仪式没有奏效", "The rite did not work")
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

				this.Text = L("[img]gfx/ui/events/event_82.png[/img]{修道院的墙很厚，钟声每天响七次。院长收下钱，看了" + bro.getName() + "一眼，说这里不缺会挥刀的人，缺的是愿意把刀放下的人。\n\n他进去的时候没有回头。铁门关上之后，声音很轻，但听得出来很沉。\n\n兄弟们说这是好事。走出山门的时候，有人回头看了一眼钟楼。}",
					"[img]gfx/ui/events/event_82.png[/img]{The monastery walls are thick, and the bell rings seven times a day. The abbot takes the money, looks at " + bro.getName() + " once and says they have no shortage of men who can swing a blade — what they lack is men willing to put one down.\n\nHe doesn't look back when he goes in. The iron door closes quietly, but it sounds heavy.\n\nThe brothers say it's for the best. Going down the hill, someone looks back at the bell tower.");

				try
				{
					::World.getPlayerRoster().remove(bro);
				}
				catch (e)
				{
				}

				::HumanSlaveCapture.gainMoney(3000);

				this.List.push({
					id = 10,
					icon = "ui/icons/warning.png",
					text = L(bro.getName() + " 被送进了修道院", bro.getName() + " was sent to the monastery")
				});

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("得到了 [color=" + this.Const.UI.Color.PositiveEventValue + "]3000[/color] 克朗", "Received [color=" + this.Const.UI.Color.PositiveEventValue + "]3000[/color] crowns")
				});

				::HumanSlaveCapture.changeCompanyMood(8, L("把危险的兄弟送进了修道院", "sent a dangerous brother to a monastery"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color]", "Company morale [color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color]")
				});

				if (::HumanSlaveCapture.changeTownRelation(3, L("把兄弟送进修道院", "sent a brother to a monastery")))
				{
					this.List.push({
						id = 10,
						icon = "ui/icons/relations.png",
						text = L("本地声望 [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]", "Local relations [color=" + this.Const.UI.Color.PositiveEventValue + "]+3[/color]")
					});
				}
			}
		});

		// 强行压制
		this.m.Screens.push({
			ID = "Suppress",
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

				local roll = ::Math.rand(1, 100);

				if (roll <= 30)
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你让人把他绑在木桩上，饿了他三天，不给刀，也不给水。\n\n第四天他自己开口，说那些声音走了，说他现在能想清楚事情了。他还能说出自己每一场战斗的细节，说得比谁都清楚。\n\n你让人给他松绑。他站起来的时候腿在抖，但眼神很定。这三天没有白费。}",
						"[img]gfx/ui/events/event_82.png[/img]{You have him tied to a post, and for three days give him no blade and no water.\n\nOn the fourth he speaks: the voices are gone, he says, and he can think clearly now. He can even recite every fight he's been in, in more detail than anyone else could.\n\nYou have him cut down. His legs shake when he stands, but his eyes are steady. Those three days were not wasted.}");

					try
					{
						bro.m.PerkPoints = bro.m.PerkPoints + 1;
					}
					catch (e)
					{
						try { bro.m.PerkPoints <- 1; } catch (e2) {}
					}

					this.List.push({
						id = 10,
						icon = "ui/icons/perks.png",
						text = L(bro.getName() + " 获得了 1 点特技点", bro.getName() + " gains 1 perk point")
					});
				}
				else if (roll <= 90)
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你让人把他绑在木桩上，不给刀，也不给水。\n\n第三天他开始笑，一直笑到天亮。松绑之后他站不稳，说话要停两次才能说完一句。\n\n那些声音没有走，只是暂时被压到了更深的地方。}",
						"[img]gfx/ui/events/event_82.png[/img]{You have him tied to a post. No blade. No water.\n\nOn the third day he starts laughing and doesn't stop until dawn. Afterwards he can't stand steadily, and needs two pauses to finish a sentence.\n\nThe voices haven't gone. They've just been pressed deeper.}");

					::HumanSlaveCapture.addFatigued(bro, 3);

					this.List.push({
						id = 10,
						icon = "ui/icons/fatigue.png",
						text = L(bro.getName() + " 获得了状态「精疲力竭」（3 天）", bro.getName() + " gains \"Exhausted\" (3 days)")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你让人把他绑在木桩上，不给刀，也不给水。第四天早上，你走过去的时候，他抬头的眼神不对——太安静了，安静得像没有人住在里面。\n\n他还在呼吸，还会喊你的名字，只是那个让角斗场听过名字的人已经走了。\n\n你让人给他松绑。他去拿了刀，动作很熟，熟得让人害怕。}",
						"[img]gfx/ui/events/event_82.png[/img]{You have him tied to a post. No blade. No water. On the fourth morning you walk over, and the look he lifts to you is wrong — too quiet, as if nobody's living behind it.\n\nHe still breathes. He still says your name. Only the man the pit knew the name of is gone.\n\nYou have him cut down. He goes for his blade, and the way he does it is practiced. Frighteningly so.}");

					::HumanSlaveCapture.removeSkill(bro, "racial.champion");

					this.List.push({
						id = 10,
						icon = "ui/icons/warning.png",
						text = L(bro.getName() + " 失去了冠军特质", bro.getName() + " loses the Champion trait")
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

				this.Text = L("[img]gfx/ui/events/event_82.png[/img]{你翻了翻钱袋。卖护符的老妇人摇了摇头，把香收回了篮子里。\n\n磨刀的声音还在营地边缘响着，一夜没停。}",
					"[img]gfx/ui/events/event_82.png[/img]{You go through the purse. The old woman selling charms shakes her head and puts her incense back in the basket.\n\nThe sharpening goes on at the edge of camp. It doesn't stop all night.}");
			}
		});
	},

	function prepare()
	{
		this.m.Bro = null;

		foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("racial.champion"))
		{
			if (::HumanSlaveCapture.safeHasSkill(bro, "trait.hsc_flesh_tearer")) continue;

			this.m.Bro = bro;
			break;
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
		this.m.Title = ::HumanSlaveCapture.L("血斗狂躁", "Pit Frenzy");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("racial.champion"))
		{
			if (::HumanSlaveCapture.safeHasSkill(bro, "trait.hsc_flesh_tearer")) continue;

			this.m.Score = 30;
			return;
		}
	},

	function onClear()
	{
		this.m.Bro = null;
	}
});
