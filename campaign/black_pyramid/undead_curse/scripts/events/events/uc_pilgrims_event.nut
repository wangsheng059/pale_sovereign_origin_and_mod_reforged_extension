// «Паломники»: крестьяне принимают мертвеца за святые мощи.
this.uc_pilgrims_event <- this.inherit("scripts/events/event", {
	m = { Undead = null, Pious = null, Town = null, Coins = 0 },

	function create()
	{
		this.m.ID = "event.uc_pilgrims";
		this.m.Title = ::UndeadCurse.L("Pilgrims", "Паломники", "朝圣者");
		this.m.Cooldown = 50.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Not far from %town%, peasants come to the camp — old men, women with babes in arms, a lame boy. They fall to their knees before %undead%.\n\n“Holy relics,” an old woman whispers. “Walking ones. We were told such a miracle could happen.” They lay coins, bread and dried flowers before the dead man.\n\n%undead% looks back at you helplessly.}", "[img]gfx/ui/events/event_26.png[/img]{Неподалёку от %town% к лагерю приходят крестьяне — старики, бабы с младенцами, хромой мальчишка. Они опускаются на колени перед %undead%.\n\n«Святые мощи, — шепчет старуха. — Ходячие. Нам говорили, что бывает такое чудо». Перед мертвецом складывают монеты, хлеб, засушенные цветы.\n\n%undead% беспомощно оглядывается на тебя.}", "[img]gfx/ui/events/event_26.png[/img]{离%town%不远处，一群农民来到营地——有老人、抱着婴儿的妇人，还有一个跛脚男孩。他们纷纷跪倒在%undead%面前。\n\n“圣物啊，”一位老妇人低声说道，“会行走的圣物。有人告诉我们，这样的奇迹真的会发生。”他们把硬币、面包和干花放在死者面前。\n\n%undead%无助地回头望向你。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Go on, bless them. The coins won't collect themselves.”", "«Благословляй людей, чего так. Монеты сами себя не соберут».", "“去吧，给他们祝福。钱可不会自己跑进咱们口袋。”"), function getResult( _event ) { return "Bless"; } },
				{ Text = ::UndeadCurse.L("“These aren't relics. Go home, all of you.”", "«Это не мощи. Расходитесь по домам».", "“这不是什么圣物。你们都回家去吧。”"), function getResult( _event ) { return "Send"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Undead.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Bless",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%undead% hesitates, then rises to his full, dead height. The peasants freeze.\n\nHe walks along their line and lays a palm on each bowed head — the old woman's grey crown, the young mother's bonnet, the lame boy's tousled hair. His voice is hollow, as if from under the earth:\n\n“Live while you can. Cherish those beside you. And do not hurry to where I came from — it is cold and dark there, and no one is waiting.”\n\nThe peasants weep with joy. The coins, bread and flowers are left by the fire and carefully carried to the stash.%pious_text%}", "[img]gfx/ui/events/event_26.png[/img]{%undead% медлит, потом поднимается во весь свой мёртвый рост. Крестьяне замирают.\n\nОн проходит вдоль их ряда и кладёт ладонь на каждую склонённую голову — на седую макушку старухи, на чепец молодой матери, на вихры хромого мальчишки. Голос его звучит глухо, словно из-под земли:\n\n«Живите, пока живётся. Берегите тех, кто рядом. И не спешите туда, откуда я пришёл, — там холодно, темно, и никто не ждёт».\n\nКрестьяне плачут от счастья. Монеты, хлеб и цветы остаются у костра, и их бережно уносят в обоз.%pious_text%}", "[img]gfx/ui/events/event_26.png[/img]{%undead%犹豫了一下，随后挺直身躯，展现出那具高大的亡者之躯。农民们顿时僵住了。\n\n他沿着人群缓缓走过，将手掌轻轻放在每一颗低垂的头上——老妇人灰白的头顶、年轻母亲的头巾，以及跛脚男孩乱蓬蓬的头发。他的声音空洞低沉，仿佛来自地底：\n\n“趁还能活着的时候，好好活下去。珍惜身边的人。也别急着来我去过的地方——那里寒冷又黑暗，没有人在等你。”\n\n农民们喜极而泣。他们留下的硬币、面包和鲜花被放在篝火旁，随后小心地收进了行囊。%pious_text%}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A miracle is a miracle.", "Чудо есть чудо.", "奇迹终究是奇迹。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::World.Assets.addMoney(_event.m.Coins);
				this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = ::UndeadCurse.L("You gain [color=", "Получено [color=", "你获得 [color=") + ::Const.UI.Color.PositiveValue + "]" + _event.m.Coins + ::UndeadCurse.L("[/color] crowns", "[/color] крон", "[/color]枚克朗") });
				if (_event.m.Pious != null)
				{
					_event.m.Pious.worsenMood(1.5, ::UndeadCurse.L("The company peddles fake relics", "Отряд промышляет поддельными мощами", "队伍拿假圣物招摇撞骗"));
					this.List.push(::UndeadCurse.moodLine(_event.m.Pious));
				}
			}
		});

		this.m.Screens.push({
			ID = "Send",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{“These aren't relics,” you say. “This is our brother. A cursed brother. He has no need of your coins, and you have no need of his blessing. Go home.”\n\nThe peasants get up, muttering and making signs against evil, and trail back to the road. When they have all vanished over the hill, the lame boy peeks out from behind a bush. He waves to %undead% — and runs off to catch up with the others.\n\n%undead% shyly waves back.}", "[img]gfx/ui/events/event_26.png[/img]{«Это не мощи, — говоришь ты. — Это наш брат. Проклятый брат. Ему не нужны ваши монеты, и вам не нужно его благословение. Расходитесь по домам».\n\nКрестьяне поднимаются, бормоча и крестясь, и тянутся обратно к дороге. Когда все уже скрылись за холмом, из-за куста выглядывает хромой мальчишка. Он машет %undead% рукой — и убегает догонять своих.\n\n%undead% робко машет в ответ.}", "[img]gfx/ui/events/event_26.png[/img]{“这不是什么圣物，”你说道，“这是我们的兄弟，一个遭到诅咒的兄弟。他不需要你们的钱财，你们也不需要他的祝福。回家去吧。”\n\n农民们站起身，嘴里嘟囔着，做出驱邪的手势，慢慢沿着道路离去。等他们全都消失在山丘另一侧后，那个跛脚男孩从灌木后探出头来。他朝%undead%挥了挥手，随后跑着追赶其他人。\n\n%undead%也羞涩地挥手回应。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("It's the honest thing to do.", "Так будет честнее.", "这样做才问心无愧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				if (_event.m.Pious != null)
				{
					_event.m.Pious.improveMood(0.5, ::UndeadCurse.L("The captain didn't deceive the pilgrims", "Капитан не стал обманывать паломников", "队长没有欺骗朝圣者"));
					this.List.push(::UndeadCurse.moodLine(_event.m.Pious));
				}
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local undead = ::UndeadCurse.getFormBros();
		if (undead.len() == 0) return;
		local town = ::UndeadCurse.getNearbySettlement(6, @(s) !s.isMilitary());
		if (town == null) return;
		this.m.Undead = ::MSU.Array.rand(undead);
		this.m.Town = town;
		this.m.Score = 5;
	}

	function onPrepare()
	{
		if (this.m.Undead == null) this.onUpdateScore();
		this.m.Coins = ::Math.rand(40, 120);
		local pious = ::UndeadCurse.getBrosWithBackground(["background.monk", "background.flagellant", "background.pilgrim"]);
		this.m.Pious = pious.len() == 0 ? null : ::MSU.Array.rand(pious);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["undead", this.m.Undead.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("the village", "деревни", "村庄")]);
		_vars.push(["pious_text", this.m.Pious != null ? "\n\n" + this.m.Pious.getName() + ::UndeadCurse.L(" watches all of this with open disapproval.", " смотрит на всё это очень недобро.", "对此全程表示明显的不满。") : ""]);
	}

	function onClear() { this.m.Undead = null; this.m.Pious = null; this.m.Town = null; }
});
