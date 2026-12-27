// «Ксилофон»: деревенские дети играют на рёбрах скелета.
this.uc_skel_xylophone_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, Minstrel = null, Town = null, Coins = 0 },

	function create()
	{
		this.m.ID = "event.uc_skel_xylophone";
		this.m.Title = ::UndeadCurse.L("Xylophone", "Ксилофон", "肋骨木琴");
		this.m.Cooldown = 50.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{On the outskirts of %town%, a gaggle of children gathers around %skeleton%. At first they're afraid and watch him from a distance. Then one little boy, the bravest, edges closer. Before long he's tapping a stick on one of %skeleton%'s ribs.\n\nDing!\n\nHalf an hour later the children are merrily playing the skeleton's ribs like a xylophone. %skeleton% stands perfectly still and seems not to know what to do with himself.%minstrel_text%}", "[img]gfx/ui/events/event_26.png[/img]{У околицы %town% вокруг %skeleton% собирается стайка ребятишек. Сначала они боятся и смотрят на него издали. Потом один малец, самый смелый, подходит ближе. Через некоторое время он уже стучит палочкой по ребру %skeleton%.\n\nДинь!\n\nЧерез полчаса дети уже вовсю наигрывают на рёбрах скелета, как на ксилофоне. %skeleton% стоит смирно и, кажется, не знает, что ему делать.%minstrel_text%}", "[img]gfx/ui/events/event_26.png[/img]{在%town%郊外，一群孩子围到了%skeleton%身边。起初他们有些害怕，只敢远远地看着他。随后，最勇敢的那个小男孩慢慢靠近。不久，他就拿着一根小棍敲起了%skeleton%的肋骨。\n\n叮！\n\n半小时后，孩子们已经兴高采烈地把骷髅的肋骨当作木琴演奏。%skeleton%一动不动地站着，似乎完全不知道该怎么办。%minstrel_text%}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Why not! Let's put on a concert.”", "«А чего! Устроим концерт»", "“为什么不呢！咱们来办场音乐会。”"), function getResult( _event ) { return "Concert"; } },
				{ Text = ::UndeadCurse.L("“Off with you, scat!”", "«А ну, брысь отсюда!»", "“走开！快滚！”"), function getResult( _event ) { return "Shoo"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Skeleton.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Concert",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{By evening half the village has gathered by the camp. %concert_text% People laugh, clap and toss coins into a hat that someone thoughtfully placed at %skeleton%'s feet.\n\n%skeleton% bows — carefully, so as not to crack.}", "[img]gfx/ui/events/event_26.png[/img]{К вечеру у лагеря собирается полдеревни. %concert_text% Люди смеются, хлопают и бросают монеты в шапку, которую кто-то предусмотрительно положил к ногам %skeleton%.\n\n%skeleton% кланяется — осторожно, чтобы не хрустеть.}", "[img]gfx/ui/events/event_26.png[/img]{到了傍晚，半个村子的人都聚集在营地旁。%concert_text%人们欢笑、鼓掌，还把硬币扔进一顶帽子里——有人贴心地把它放在了%skeleton%的脚边。\n\n%skeleton%小心翼翼地鞠了一躬，生怕自己散架。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Bravo!", "Браво!", "好！精彩！"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::World.Assets.addMoney(_event.m.Coins);
				this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = ::UndeadCurse.L("You gain [color=", "Получено [color=", "你获得[color=") + ::Const.UI.Color.PositiveValue + "]" + _event.m.Coins + ::UndeadCurse.L("[/color] crowns", "[/color] крон", "[/color]克朗") });
				_event.m.Skeleton.improveMood(1.0, ::UndeadCurse.L("Played a concert for the village", "Сыграл концерт для деревни", "为村民演奏了一场音乐会"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Skeleton));
				if (_event.m.Minstrel != null)
				{
					_event.m.Minstrel.improveMood(1.0, ::UndeadCurse.L("The best concert of his life", "Лучший концерт в жизни", "他一生中最棒的一场演出"));
					this.List.push(::UndeadCurse.moodLine(_event.m.Minstrel));
				}
			}
		});

		this.m.Screens.push({
			ID = "Shoo",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The children scatter, squealing. %skeleton% follows them with his empty sockets and stands motionless for a long time — the skeleton almost looks sad.}", "[img]gfx/ui/events/event_26.png[/img]{Дети разбегаются с визгом. %skeleton% провожает их взглядом пустых глазниц и долго стоит неподвижно — кажется, скелет выглядит грустным.}", "[img]gfx/ui/events/event_26.png[/img]{孩子们尖叫着四散逃开。%skeleton%用空洞的眼窝目送他们离去，随后久久一动不动地站着——这副骷髅模样看起来几乎有些悲伤。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("War is no place for games.", "Война — не место для игр.", "战场不是玩闹的地方。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Skeleton.worsenMood(0.5, ::UndeadCurse.L("The children were chased off", "Детей прогнали", "孩子们被赶走了"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Skeleton));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local skels = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
		if (skels.len() == 0) return;
		local town = ::UndeadCurse.getNearbySettlement(6, @(s) !s.isMilitary());
		if (town == null) return;
		this.m.Skeleton = ::MSU.Array.rand(skels);
		this.m.Town = town;
		this.m.Score = 5;
	}

	function onPrepare()
	{
		if (this.m.Skeleton == null) this.onUpdateScore();
		local m = ::UndeadCurse.getBrosWithBackground(["background.minstrel"]);
		this.m.Minstrel = m.len() == 0 ? null : ::MSU.Array.rand(m);
		this.m.Coins = this.m.Minstrel != null ? ::Math.rand(40, 90) : ::Math.rand(15, 40);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("the village", "деревни", "村庄")]);
		_vars.push(["minstrel_text", this.m.Minstrel != null ? "\n\n" + this.m.Minstrel.getName() + ::UndeadCurse.L(" listens, grins and takes out his lute.", " прислушивается, ухмыляется и достаёт лютню.", "听着，咧嘴一笑，拿出了自己的鲁特琴。") : ""]);
		_vars.push(["concert_text", this.m.Minstrel != null ? this.m.Minstrel.getName() + ::UndeadCurse.L(" plays the tune on his lute while the children beat out the rhythm on the ribs.", " ведёт мелодию на лютне, дети отбивают ритм на рёбрах.", "用鲁特琴演奏曲调，孩子们则敲击肋骨打着节拍。") : ::UndeadCurse.L("The children beat a lively rhythm out on the ribs.", "Дети отбивают на рёбрах зажигательный ритм.", "孩子们在肋骨上敲出欢快的节奏。")]);
	}

	function onClear() { this.m.Skeleton = null; this.m.Minstrel = null; this.m.Town = null; }
});
