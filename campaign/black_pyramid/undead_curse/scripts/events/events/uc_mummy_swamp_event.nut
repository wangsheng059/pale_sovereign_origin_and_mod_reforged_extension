// «Носилки»: мумия боится болотной сырости, её несут на носилках.
this.uc_mummy_swamp_event <- this.inherit("scripts/events/event", {
	m = { Mummy = null, Bearer1 = null, Bearer2 = null },
	function create()
	{
		this.m.ID = "event.uc_mummy_swamp";
		this.m.Title = ::UndeadCurse.L("The Litter", "Носилки", "担架");
		this.m.Cooldown = 40.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_09.png[/img]{At the edge of the swamp %mummy% stops dead. “Damp,” he explains in horror, “is death to wrappings. They'll get soggy. They'll grow mold. They'll start to smell.”\n\nIn the end a litter is rigged from two poles and a cloak. %mummy% reclines on it, arms crossed over his chest like a pharaoh. %bearer1% and %bearer2% haul the litter through the bog, knee-deep in mud.\n\n“A thousand devils,” %bearer1% puffs. “You're dead. What difference does it make to you?”\n“A great deal of difference,” %mummy% replies grandly from the litter. “And do stop jostling, please.”}", "[img]gfx/ui/events/event_09.png[/img]{На краю болота %mummy% встаёт как вкопанный. «Сырость» — объясняет он с ужасом, — «это смерть для бинтов. Отсыреют. Покроются плесенью. Начнут пахнуть.»\n\nВ итоге из двух жердей и плаща сооружают носилки. %mummy% возлежит на них, скрестив руки на груди, подобно фараону. %bearer1% и %bearer2% тащат носилки через трясину по колено в грязи.\n\n«Тысяча чертей, — пыхтит %bearer1%. — Ты же мёртвый. Тебе какая разница?»\n«Разница большая, — величественно отзывается с носилок %mummy%. — И не трясите, пожалуйста».}", "[img]gfx/ui/events/event_09.png[/img]{沼泽边缘，%mummy%突然停住脚步。他惊恐地解释道：“潮湿对裹尸布来说就是死刑。布会受潮、发霉，最后还会发臭。”\n\n最后，众人用两根木杆和一件斗篷搭起担架。%mummy%躺了上去，双臂交叉放在胸前，活像一位法老。%bearer1%和%bearer2%膝盖深陷泥浆，艰难地拖着担架穿过沼泽。\n\n“见鬼！”%bearer1%喘着粗气说，“你都死了，这还有什么区别？”\n“区别可大了。”%mummy%躺在担架上，威严地回答，“还有，请别晃来晃去。”}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Carry him gently.”", "«Несите бережно».", "“轻点抬他。”"), function getResult( _event ) { return "Carry"; } },
				{ Text = ::UndeadCurse.L("“He can walk. He won't fall apart.”", "«Пусть идёт сам. Не развалится».", "“让他自己走。他又不会散架。”"), function getResult( _event ) { return "Walk"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Mummy.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Carry",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_09.png[/img]{The swamp is behind you. %mummy% steps off the litter dry, clean and very pleased with himself. %bearer1% and %bearer2% wring out their foot wraps and mutter promises to “accidentally” drop him into the deepest bog hole next time.}", "[img]gfx/ui/events/event_09.png[/img]{Болото остаётся позади. %mummy% сходит с носилок сухим, чистым и очень довольным. %bearer1% и %bearer2% выжимают портянки и вполголоса обещают в следующий раз «случайно» уронить его в самый глубокий бочаг.}", "[img]gfx/ui/events/event_09.png[/img]{你们终于走出了沼泽。%mummy%从担架上下来时依旧干爽整洁，对自己的坚持十分满意。%bearer1%和%bearer2%拧干绑腿，低声发誓下次一定要“失手”把他扔进最深的泥潭。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Dry means intact.", "Сухой — значит, целый.", "干爽才能完好无损。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Mummy.improveMood(0.5, ::UndeadCurse.L("Was carried through a swamp on a litter", "Пронесли через болото на носилках", "被人用担架抬着穿过沼泽"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
				foreach (b in [_event.m.Bearer1, _event.m.Bearer2])
				{
					b.worsenMood(0.75, ::UndeadCurse.L("Hauled a mummy through a swamp", "Тащил мумию через болото", "拖着木乃伊穿过沼泽"));
					this.List.push(::UndeadCurse.moodLine(b));
				}
			}
		});

		this.m.Screens.push({
			ID = "Walk",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_09.png[/img]{%mummy% wades through the bog on his own, letting out a quiet, suffering sigh with every step. By the end his wrappings are soaked with slime, and he reeks so badly that %bearer1% suggests walking upwind of him.}", "[img]gfx/ui/events/event_09.png[/img]{%mummy% бредёт через трясину сам, при каждом шаге издавая тихий страдальческий вздох. К концу пути бинты пропитаны тиной, а от мумии несёт так, что %bearer1% предлагает идти с подветренной стороны.}", "[img]gfx/ui/events/event_09.png[/img]{%mummy% самостоятельно蹚过泥沼，每走一步都发出轻微而痛苦的叹息。路程结束时，它的裹尸布已被黏液浸透，身上的恶臭浓烈到让%bearer1%提议走在它的上风处。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("He'll dry out.", "Высохнет.", "他会自己晾干的。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local added = ::UndeadCurse.addRot(_event.m.Mummy, 5);
				if (added > 0) this.List.push({ id = 10, icon = "ui/icons/days_wounded.png", text = _event.m.Mummy.getName() + ::UndeadCurse.L(" got soaked: [color=", " отсырел: [color=", "被浸湿了：[color=") + ::Const.UI.Color.NegativeValue + "]+" + added + ::UndeadCurse.L("[/color] Rot", "[/color] Тлена", "[/color]腐朽") });
				_event.m.Mummy.worsenMood(1.0, ::UndeadCurse.L("Got soaked in a swamp", "Отсырел в болоте", "在沼泽里浸湿了"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		if (::World.State.getPlayer().getTile().Type != ::Const.World.TerrainType.Swamp) return;
		local mummies = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		if (mummies.len() == 0) return;
		this.m.Mummy = ::MSU.Array.rand(mummies);
		local living = ::UndeadCurse.getLivingBros(this.m.Mummy);
		if (living.len() < 2) return;
		local i = ::Math.rand(0, living.len() - 1);
		this.m.Bearer1 = living[i];
		living.remove(i);
		this.m.Bearer2 = ::MSU.Array.rand(living);
		this.m.Score = 8;
	}
	function onPrepare() { if (this.m.Mummy == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["mummy", this.m.Mummy.getName()]);
		_vars.push(["bearer1", this.m.Bearer1.getName()]);
		_vars.push(["bearer2", this.m.Bearer2.getName()]);
	}
	function onClear() { this.m.Mummy = null; this.m.Bearer1 = null; this.m.Bearer2 = null; }
});
