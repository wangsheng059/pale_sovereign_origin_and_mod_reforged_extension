// «Цирюльник»: цирюльник бреет некросаванта и не видит его в зеркале.
this.uc_necro_barber_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Town = null },
	function create()
	{
		this.m.ID = "event.uc_necro_barber";
		this.m.Title = ::UndeadCurse.L("The Barber", "Цирюльник", "理发师");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{In %town%, %necro% decides to tidy himself up and visits a barber. The man seats his guest, strops his razor, sets a mirror in front of him — and the razor freezes in midair.\n\nThe mirror shows an empty chair. An empty chair, a sheet draped over nothing, and shaving foam hanging in the air where a cheek ought to be.\n\nVery, very slowly, the barber shifts his gaze from the mirror to his customer. The customer smiles politely. When he smiles, his fangs show.}", "[img]gfx/ui/events/event_26.png[/img]{В %town% %necro% решает привести себя в порядок и заходит к цирюльнику. Тот усаживает гостя, правит бритву, ставит перед ним зеркало — и бритва замирает в воздухе.\n\nВ зеркале — пустое кресло. Пустое кресло, простыня, наброшенная на пустоту, и пена для бритья, висящая в воздухе там, где должна быть щека.\n\nЦирюльник медленно-медленно переводит взгляд с зеркала на клиента. Клиент вежливо улыбается. При улыбке у него проступают клыки.}", "在%town%，%necro%决定收拾一下仪容，走进一家理发店。理发师请客人坐下，磨好剃刀，将镜子摆到他面前——随后，剃刀僵在半空。\n\n镜子里是一张空椅子。椅子上搭着一块布，仿佛盖住了什么，却什么也没有；本该贴着脸颊的剃须泡沫，就这样悬在半空。\n\n理发师极其缓慢地从镜中移开目光，望向自己的客人。客人礼貌地笑了笑，而这一笑，露出了尖牙。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("Put a purse on the table. “You saw nothing.”", "Положить на стол кошель. «Ты ничего не видел».", "把钱袋放在桌上。“你什么都没看见。”"), function getResult( _event ) { return "Pay"; } },
				{ Text = ::UndeadCurse.L("“Your mirror's crooked, master. Get on with the shave.”", "«Зеркало у тебя кривое, мастер. Брей давай».", "“师傅，你的镜子歪了。继续刮胡子吧。”"), function getResult( _event ) { return "Mirror"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Necro.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Pay",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{With a shaking hand the barber sweeps the coins into his apron and finishes the shave with a diligence his shop hasn't seen in years. Not a single nick. As you leave he bows to the floor and bolts the door behind you twice.}", "[img]gfx/ui/events/event_26.png[/img]{Цирюльник смахивает монеты в фартук трясущейся рукой и добривает клиента с таким усердием, какого его мастерская не видела годами. Порезов нет ни одного. На прощание он кланяется до пола и запирает за вами дверь на два засова.}", "理发师的手颤抖着把硬币扫进围裙，随后一丝不苟地完成剃须——这家店已经多年没有如此认真地招待过客人。没有留下半点伤口。你们离开时，他深深鞠躬，还在身后把门闩了两道。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A clean shave. And no rumors.", "Гладко выбрит. И никаких слухов.", "剃得干干净净，也没有流言。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local cost = ::Math.min(::World.Assets.getMoney(), 50);
				::World.Assets.addMoney(-cost);
				this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = ::UndeadCurse.L("You spend [color=", "Потрачено [color=", "你花费了[color=") + ::Const.UI.Color.NegativeValue + "]" + cost + ::UndeadCurse.L("[/color] crowns", "[/color] крон", "[/color]克朗") });
				_event.m.Necro.improveMood(0.5, ::UndeadCurse.L("Finally got a shave", "Наконец-то побрился", "总算刮了胡子"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Necro));
			}
		});

		this.m.Screens.push({
			ID = "Mirror",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The barber nods, finishes the shave blind and takes no money. But by evening all of %town% is whispering that a man with no reflection paid the barber a visit. Shopkeepers eye you warily, and the tavern keeper's wife makes a sign against evil as she pours the beer.}", "[img]gfx/ui/events/event_26.png[/img]{Цирюльник кивает, добривает клиента вслепую и не берёт денег. Но уже к вечеру весь %town% шепчется, что к мастеру заходил человек без отражения. В лавках на вас косятся, а хозяйка таверны крестится, наливая пиво.}", "理发师点点头，闭着眼完成了剃须，也没有收钱。但到了傍晚，整个%town%都在窃窃私语：一个没有倒影的人曾来过理发店。店主们警惕地打量着你，酒馆老板娘一边倒酒，一边做出驱邪的手势。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Let them whisper.", "Пусть шепчутся.", "随他们议论去吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.addTownRelation(_event.m.Town, -5, ::UndeadCurse.L("Rumors of a man with no reflection", "Слухи о человеке без отражения", "关于无影之人的流言"));
				this.List.push({ id = 10, icon = "ui/icons/relations.png", text = ::UndeadCurse.L("Relations with ", "Отношения с ", "与") + _event.m.Town.getName() + ::UndeadCurse.L(" have worsened", " ухудшились", "的关系恶化了") });
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local town = ::UndeadCurse.getNearbySettlement(3);
		if (necro.len() == 0 || town == null) return;
		this.m.Necro = ::MSU.Array.rand(necro);
		this.m.Town = town;
		this.m.Score = 5;
	}
	function onPrepare() { if (this.m.Necro == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.Necro.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("town", "городе", "城镇")]);
	}
	function onClear() { this.m.Necro = null; this.m.Town = null; }
});
