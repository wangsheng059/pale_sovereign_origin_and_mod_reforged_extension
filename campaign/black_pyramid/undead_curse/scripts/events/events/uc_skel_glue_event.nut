// «Столярная медицина»: брат «лечит» раны скелета клеем и гвоздями.
this.uc_skel_glue_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, Healer = null, Injury = null },
	function create()
	{
		this.m.ID = "event.uc_skel_glue";
		this.m.Title = ::UndeadCurse.L("Carpenter's Medicine", "Столярная медицина", "木匠的疗法");
		this.m.Cooldown = 40.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%healer% decides that since %skeleton% is part of the company now, he should be treated like everyone else. He lays out bandages, salve and a needle and thread by the fire — and for five minutes stares knowingly at %injury%.\n\nThen he puts the bandages away. Puts the salve away. Puts the needle away. And fetches a pot of carpenter's glue, a hammer and a handful of nails from the wagon.\n\n“I'm no healer,” he admits. “But I did fix stools back when I was a boy.”}", "[img]gfx/ui/events/event_26.png[/img]{%healer% решает, что раз уж %skeleton% теперь в отряде, то и лечить его надо как всех. Он раскладывает у костра бинты, мазь и иглу с ниткой — и минут пять с умным видом смотрит на %injury%.\n\nПотом убирает бинты. Убирает мазь. Убирает иглу. И достаёт из обоза горшок столярного клея, молоток и пригоршню гвоздей.\n\n«Лекарь из меня никакой, — признаётся он. — А вот табуретки я когда-то в детстве чинил».}", "[img]gfx/ui/events/event_26.png[/img]{既然%skeleton%已经加入队伍，%healer%觉得也该像对待其他人一样给他治伤。他在篝火旁摆好绷带、药膏、针线，盯着%injury%装模作样地研究了五分钟。\n\n随后，他收起绷带，收起药膏，收起针线，转而从马车里拿出一罐木工胶、一把锤子和一把钉子。\n\n“我不是什么医生，”他承认道，“不过我小时候修过凳子。”}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Then fix him...”", "«Значит, чини...»", "“那就把他修好……”"), function getResult( _event ) { return "Fix"; } },
				{ Text = ::UndeadCurse.L("“Put the hammer down.”", "«Отложи молоток.»", "“把锤子放下。”"), function getResult( _event ) { return "Stop"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Healer.getImagePath());
				this.Characters.push(_event.m.Skeleton.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "Fix",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{For half an hour the camp listens to the hammering and %skeleton%'s strangled commentary. When it's all done, %skeleton% carefully bends and straightens the mended spot. It holds. Three nail heads stick out, along with a dribble of glue.\n\n“Good as new,” %healer% announces, wiping his hands on his trousers. %skeleton% thoughtfully taps a nail with a knuckle.}", "[img]gfx/ui/events/event_26.png[/img]{Полчаса лагерь слушает стук молотка и сдавленные комментарии %skeleton%. Когда всё закончено, %skeleton% осторожно сгибает и разгибает починенное место. Держится. Торчат три шляпки гвоздей и подтёк клея.\n\n«Как новый», — объявляет %healer%, вытирая руки о штаны. %skeleton% задумчиво стучит по гвоздю костяшкой пальца.}", "[img]gfx/ui/events/event_26.png[/img]{半个小时里，营地里的人听着锤子的敲击声，以及%skeleton%憋屈而含混的抱怨。终于弄完后，%skeleton%小心地弯曲、伸直修补过的部位。还挺结实。三颗钉子头露在外面，旁边还挂着一缕胶水。\n\n“跟新的一样，”%healer%一边说，一边把手擦在裤子上。%skeleton%若有所思地用指关节敲了敲一颗钉子。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Carpentry is medicine too.", "Столярка — тоже медицина.", "木工活也是一种医疗。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local name = _event.m.Injury.getName();
				_event.m.Skeleton.getSkills().removeByID(_event.m.Injury.getID());
				this.List.push({ id = 10, icon = _event.m.Injury.getIcon(), text = _event.m.Skeleton.getName() + ::UndeadCurse.L(" no longer suffers from: ", " больше не страдает от травмы: ", "不再受到以下伤势影响：") + name });
				_event.m.Healer.improveMood(1.0, ::UndeadCurse.L("Fixed up a skeleton", "Починил скелета", "修好了一个骷髅"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Healer));
			}
		});

		this.m.Screens.push({
			ID = "Stop",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%healer% puts the hammer away, disappointed. %skeleton% shrugs indifferently.}", "[img]gfx/ui/events/event_26.png[/img]{%healer% разочарованно убирает молоток. %skeleton% равнодушно пожимает плечами.}", "[img]gfx/ui/events/event_26.png[/img]{%healer%失望地收起锤子。%skeleton%无所谓地耸耸肩。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("It'll mend on its own.", "Само срастётся.", "它自己会长好的。"), function getResult( _event ) { return 0; } }],
			function start( _event ) {}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		foreach (skel in ::UndeadCurse.getFormBros("uc_form_skeleton_effect"))
		{
			local injuries = skel.getSkills().query(::Const.SkillType.TemporaryInjury);
			if (injuries.len() == 0) continue;
			local living = ::UndeadCurse.getLivingBros(skel);
			if (living.len() == 0) return;
			this.m.Skeleton = skel;
			this.m.Injury = ::MSU.Array.rand(injuries);
			this.m.Healer = ::MSU.Array.rand(living);
			this.m.Score = 6;
			return;
		}
	}
	function onPrepare() { if (this.m.Skeleton == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["healer", this.m.Healer.getName()]);
		_vars.push(["injury", this.m.Injury != null ? "«" + this.m.Injury.getName() + "»" : ::UndeadCurse.L("the injury", "травму", "这处伤势")]);
	}
	function onClear() { this.m.Skeleton = null; this.m.Healer = null; this.m.Injury = null; }
});
