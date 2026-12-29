// 事件 4：伤口会说话 / The Wound Speaks
// 冷却 30 天；队内存在「脑损伤」且没有「疯狂」特质的兄弟。
this.hsc_event_04_wounds_have_voices <- this.inherit("scripts/events/event", {
	m = {
		Bro = null
	},

	function create()
	{
		this.m.ID = "event.hsc_wounds_have_voices";
		this.m.Title = "伤口会说话";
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

				this.Text = L("[img]gfx/ui/events/event_34.png[/img]{" + bro.getName() + "站在军需官面前，手里握着一把削肉的刀。刀尖离那人的喉咙不到一掌宽。\n\n「你少给了我三天。」他说。军需官一动不敢动，说账上明明记得清楚。" + bro.getName() + "把刀又往前送了半寸，说账在他脑子里，三天前就该补的那个数，他记得比谁都清楚。\n\n没有人敢上前。他脑袋上那道伤早就长好了，痂掉了，骨头却没长回去。有些时候他和你说笑，语气跟从前一样；有些时候，他会听见我们听不见的声音。}",
					"[img]gfx/ui/events/event_34.png[/img]{" + bro.getName() + " stands in front of the quartermaster with a boning knife in his hand. The point is a hand's width from the man's throat.\n\n\"You shorted me three days.\" The quartermaster doesn't dare move. He says the ledger is clear. " + bro.getName() + " pushes the knife half an inch further and says the accounts are in his head, and he remembers the number owed three days ago better than anyone.\n\nNo one steps in. The wound on his skull healed long ago — the scab came off, the bone didn't grow back. Some days he jokes with you and his voice is the way it always was. Other days he hears things the rest of us don't.}");

				if (::HumanSlaveCapture.canAfford(500))
				{
					this.Options.push({
						Text = L("找医生（500 克朗）。", "Find a surgeon (500 crowns)."),
						function getResult( _event )
						{
							return "Doctor";
						}
					});
				}
				else
				{
					this.Options.push({
						Text = L("[color=#8a8a8a]找医生（500 克朗，金币不足）。[/color]", "[color=#8a8a8a]Find a surgeon (500 crowns — not enough money).[/color]"),
						function getResult( _event )
						{
							return "NoMoney";
						}
					});
				}

				this.Options.push({
					Text = L("把他关起来。", "Lock him up."),
					function getResult( _event )
					{
						return "LockUp";
					}
				});

				this.Options.push({
					Text = L("处决他。", "Execute him."),
					function getResult( _event )
					{
						return "Execute";
					}
				});

				this.Options.push({
					Text = L("赌一把：让伤口说话（决心判定，难度 75）。", "Take the gamble: let the wound speak (Resolve check, difficulty 75)."),
					function getResult( _event )
					{
						return "Gamble";
					}
				});
                ::HumanSlaveCapture.oldOptions(4,this,_event);
			}
		});
        ::HumanSlaveCapture.provideResolution(this);

		// 找医生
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

				::HumanSlaveCapture.payMoney(500);

				this.List.push({
					id = 10,
					icon = "ui/icons/asset_money.png",
					text = L("支付了 [color=" + this.Const.UI.Color.NegativeEventValue + "]500[/color] 克朗", "Paid [color=" + this.Const.UI.Color.NegativeEventValue + "]500[/color] crowns")
				});

				if (::Math.rand(1, 2) == 1)
				{
					this.Text = L("[img]gfx/ui/events/event_34.png[/img]{医生在他脑袋上摸了摸，说淤血压着的地方已经发黑，「能开，但不保证里面还是原来那个人。」\n\n你让医生动手。他咬着皮带，一声没吭。切开之后，医生从里面取出几块发黑的东西，说这就是那些声音。\n\n缝合之后他睡了整整一天。醒来第一句话是问军需官还在不在，第二句话是道歉。}",
						"[img]gfx/ui/events/event_34.png[/img]{The surgeon feels around his skull and says the blood under the bone has gone black. \"I can open it. I can't promise the man inside will still be the one you know.\"\n\nYou tell him to do it. " + bro.getName() + " bites down on a strap and doesn't make a sound. The surgeon lifts out a few black pieces and says those were the voices.\n\nHe sleeps for a full day. When he wakes, his first question is whether the quartermaster is still here. His second is an apology.}");

					if (::HumanSlaveCapture.removeInjury(bro, "injury.brain_damage") == false)
					{
						this.List.push({
							id = 10,
							icon = "ui/icons/warning.png",
							text = L("手术没有奏效", "The surgery did not help")
						});
					}
					else
					{
						this.List.push({
							id = 10,
							icon = "ui/icons/health.png",
							text = L(bro.getName() + " 的「脑损伤」被移除了", bro.getName() + "'s \"Brain Damage\" is removed")
						});
					}
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_34.png[/img]{医生摸了一遍，把刀放回桌上，说这活儿他不接：「开下去，他今天就得死在这里。不开，他还能替你们打几场。」\n\n他收了钱的另一半，给" + bro.getName() + "缝了几针。接下来的几天，那人一直按着脑袋，说里面更吵了。}",
						"[img]gfx/ui/events/event_34.png[/img]{The surgeon feels once around his skull and puts the knife back on the table. He won't do it: \"Open him up and he dies here today. Leave it and he fights a few more battles for you.\"\n\nHe takes the rest of his fee and sews " + bro.getName() + " up. For days afterwards the man keeps pressing at his skull, saying it's louder in there now.}");

					local added = ::HumanSlaveCapture.addTempInjuries(bro, ::Math.rand(1, 2));

					if (added > 0)
					{
						this.List.push({
							id = 10,
							icon = "ui/icons/health.png",
							text = L(bro.getName() + " 获得了 " + added + " 个临时伤", bro.getName() + " gains " + added + " temporary injuries")
						});
					}
				}
			}
		});

		// 关禁闭
		this.m.Screens.push({
			ID = "LockUp",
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

				this.Text = L("[img]gfx/ui/events/event_34.png[/img]{你让人把他的刀卸了，锁进马车后面的铁笼——平时装猎犬的那个。他没有反抗，只是看着你，眼神清醒了一瞬，说：「关吧。别让我靠近人。」\n\n三天后放出来，他瘦了一圈，说里面安静。没有人问他安静到什么程度。}",
					"[img]gfx/ui/events/event_34.png[/img]{You have his knife taken and him locked in the iron cage behind the wagon — the one usually kept for the hounds. He doesn't resist. He looks at you, clear for a moment, and says: \"Lock it. Don't let me near anyone.\"\n\nThree days later he comes out thinner and says it was quiet in there. No one asks how quiet.}");

				::HumanSlaveCapture.changeMood(bro, -15, L("被关进了狗笼", "locked in a cage"));

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L(bro.getName() + " 的心情恶化了", bro.getName() + "'s mood worsens")
				});
			}
		});

		// 处决
		this.m.Screens.push({
			ID = "Execute",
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

				this.Text = L("[img]gfx/ui/events/event_57.png[/img]{你让他把刀放下。他看了看手里的刀，又看了看你，忽然笑了一下，说：「对，这样才对。」\n\n他跪在自己挖的坑边，没有要人说情。刀落下之后，营地里没有人说话，很久都没有。\n\n那天夜里，有人听见仓库那边有响动，起来看了两次，什么也没有。}",
					"[img]gfx/ui/events/event_57.png[/img]{You tell him to put the knife down. He looks at it, then at you, and suddenly smiles. \"Right,\" he says. \"That's the way.\"\n\nHe kneels at the edge of the grave he dug himself and doesn't ask anyone to speak for him. After the blade falls, no one in the camp says anything for a long while.\n\nThat night someone hears a noise from the storehouse and gets up twice to check. There's nothing there.}");

				try
				{
					::World.getPlayerRoster().remove(bro);
				}
				catch (e)
				{
				}

				::HumanSlaveCapture.changeCompanyMood(-15, L("战团处决了自己人", "the company executed one of its own"));

				this.List.push({
					id = 10,
					icon = "ui/icons/warning.png",
					text = L(bro.getName() + " 被处决了", bro.getName() + " was executed")
				});

				this.List.push({
					id = 10,
					icon = "ui/icons/morale.png",
					text = L("全队士气 [color=" + this.Const.UI.Color.NegativeEventValue + "]-15[/color]", "Company morale [color=" + this.Const.UI.Color.NegativeEventValue + "]-15[/color]")
				});

				if (::Math.rand(1, 100) <= 30)
				{
					foreach (other in ::HumanSlaveCapture.getAliveBrothers())
					{
						if (other == null) continue;

						if (::HumanSlaveCapture.addAfraid(other))
						{
							this.List.push({
								id = 10,
								icon = "ui/traits/trait_icon_41.png",
								text = L(other.getName() + " 变得「害怕」", other.getName() + " becomes \"Afraid\"")
							});
						}
					}
				}
			}
		});

		// 赌一把
		this.m.Screens.push({
			ID = "Gamble",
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

				if (::HumanSlaveCapture.resolveCheck(bro, 75))
				{
					this.Text = L("[img]gfx/ui/events/event_34.png[/img]{你把他带到营地外的空地，让他一个人坐着，把刀放在脚边，说：「你想说什么就说，说完就回来。」\n\n他坐了一整夜。天亮时他回来了，眼睛很红，但脚步很稳。他说他知道那些声音是什么了，也知道它们想让他做什么。\n\n从那以后，他还是会听见，只是不再被牵着走。}",
						"[img]gfx/ui/events/event_34.png[/img]{You take him out past the camp and leave him sitting alone with the knife at his feet. \"Say what it wants to say,\" you tell him. \"Then come back.\"\n\nHe sits there all night. At dawn he walks back in, eyes red, stride steady. He says he knows what the voices are now, and what they want him to do.\n\nHe still hears them. He just isn't led by them anymore.}");

					::HumanSlaveCapture.addMadTrait(bro);
                    local insight=::HumanSlaveCapture.woundReward(bro);
                    if (insight!="") this.Text+="\n\n"+insight;

					this.List.push({
						id = 10,
						icon = "ui/traits/trait_icon_76.png",
						text = L(bro.getName() + " 获得了特质「疯狂」", bro.getName() + " gains the \"Mad\" trait")
					});
				}
				else
				{
					this.Text = L("[img]gfx/ui/events/event_34.png[/img]{你把他带到营地外，让他一个人坐着。半夜里他忽然站起来，抓着刀向仓库走，被值夜的按在地上。\n\n混乱中有人被打断了骨头，有人被自己的刀划开了手。天亮时他自己坐下来，把刀交出来，说对不起——然后开始小声地跟空气争辩。}",
						"[img]gfx/ui/events/event_34.png[/img]{You take him out past the camp and leave him alone. In the middle of the night he stands up and walks toward the storehouse with the knife. The watch puts him on the ground.\n\nIn the confusion someone's ribs crack and someone's hand opens on his own blade. By dawn he sits down, hands over the knife, says he's sorry — and then starts arguing quietly with the air.}");

					local victims = ::HumanSlaveCapture.getAliveBrothers();

					if (victims.len() > 0)
					{
						local victim = victims[::Math.rand(0, victims.len() - 1)];
						local added = ::HumanSlaveCapture.addTempInjuries(victim, 3);

						this.List.push({
							id = 10,
							icon = "ui/icons/health.png",
							text = L(victim.getName() + " 获得了 " + added + " 个临时伤", victim.getName() + " gains " + added + " temporary injuries")
						});
					}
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

				this.Text = L("[img]gfx/ui/events/event_34.png[/img]{你伸手摸钱袋，摸到的分量不够请一位医生。\n\n那人的刀还举着，屋子里没有人敢动。}",
					"[img]gfx/ui/events/event_34.png[/img]{You reach for the purse. There isn't enough in it to pay a surgeon.\n\nThe knife is still up. Nobody in the room dares move.}");
			}
		});
	},

	function prepare()
	{
		this.m.Bro = null;

		foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("injury.brain_damage"))
		{
			if (::HumanSlaveCapture.safeHasSkill(bro, "trait.mad")) continue;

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
		this.m.Title = ::HumanSlaveCapture.L("伤口会说话", "The Wound Speaks");
		if (!::HumanSlaveCapture.canRunStoryEvents()) return;

		foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("injury.brain_damage"))
		{
			if (::HumanSlaveCapture.safeHasSkill(bro, "trait.mad")) continue;

			this.m.Score = 30;
			return;
		}
	},

	function onClear()
	{
		this.m.Bro = null;
	}
});
