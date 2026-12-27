// «Старая присяга»: приспешник скелета по ночам салютует своему прежнему командиру.
this.uc_skel_oath_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, MinionName = "", Bag = null },

	function create()
	{
		this.m.ID = "event.uc_skel_oath";
		this.m.Title = ::UndeadCurse.L("The Old Oath", "Старая присяга", "旧日誓言");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Every midnight %minion% — one of %skeleton%'s minions — rises, turns somewhere to the east and salutes. %minion% stands like that until dawn.\n\nOne of the men remembers: out east there once stood a garrison where this skeleton served in life. It seems the oath proved stronger than death.}", "[img]gfx/ui/events/event_26.png[/img]{Каждую полночь %minion% — один из приспешников %skeleton% — встаёт, поворачивается куда-то на восток и отдаёт честь. %minion% cтоит так до самого рассвета.\n\nКто-то из братьев вспоминает: там, на востоке, когда-то стоял гарнизон, где этот скелет служил при жизни. Видимо, присяга оказалась сильнее смерти.}", "[img]gfx/ui/events/event_26.png[/img]{每天午夜，%skeleton%的一个骷髅随从%minion%都会起身，转向东方某处敬礼，一直保持这个姿势直到黎明。\n\n一名佣兵想起，东方曾经有一座驻军营地，这具骷髅生前就在那里服役。看来，这份誓言竟比死亡更加牢固。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Retrain him. He serves us now.”", "«Переучи его. Теперь он служит нам».", "“重新训练它。它现在为我们效力。”"), function getResult( _event ) { return "Retrain"; } },
				{ Text = ::UndeadCurse.L("“Let him go. Let him return to his own.”", "«Отпусти его. Пусть идёт к своим».", "“放它走吧，让它回到自己人身边。”"), function getResult( _event ) { return "Release"; } },
				{ Text = ::UndeadCurse.L("“Let him salute. It's rather touching.”", "«Пусть салютует. Это даже трогательно».", "“就让它敬礼吧，还挺感人的。”"), function getResult( _event ) { return "Salute"; } }
			],
			function start( _event ) { this.Characters.push(_event.m.Skeleton.getImagePath()); }
		});

		this.m.Screens.push({
			ID = "Retrain",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{For a week %skeleton% drills %minion%: “Dress ranks! Attention! The captain's over there! Salute the captain!” By the end of the week %minion% salutes you. Clumsily, but from the heart.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton% неделю гоняет %minion% по строевой: «Ровняйсь! Смирно! Капитан там! Честь — капитану!» К концу недели %minion% салютует тебе. Неуклюже, но от души.}", "[img]gfx/ui/events/event_26.png[/img]{整整一周，%skeleton%都在操练%minion%：“向右看齐！立正！队长在那边！向队长敬礼！”一周结束时，%minion%终于会向你敬礼了。动作虽然笨拙，却发自内心。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("At ease.", "Вольно.", "稍息。"), function getResult( _event ) { return 0; } }],
			function start( _event ) {}
		});

		this.m.Screens.push({
			ID = "Release",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%skeleton% silently releases %minion% from his command. The dead man turns and marches off to the east, in perfect step — toward a garrison that is long gone.\n\nNobody laughs.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton% молча снимает с %minion% свою власть. Мертвец разворачивается и уходит на восток, чеканя шаг, — к гарнизону, которого давно нет.\n\nНикто не смеётся.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton%默默解除对%minion%的指挥。那名死者转身向东走去，步伐整齐得无可挑剔——朝着那座早已不复存在的驻军营地。\n\n没有人发笑。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("His service is over.", "Его служба окончена.", "他的服役生涯结束了。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				// Приспешник уходит по сюжету — его мешок исчезает из сумки.
				if (!::MSU.isNull(_event.m.Bag))
				{
					local items = _event.m.Skeleton.getItems();
					if (items.getAllItemsAtSlot(::Const.ItemSlot.Bag).find(_event.m.Bag) != null) items.removeFromBag(_event.m.Bag);
					else ::World.Assets.getStash().remove(_event.m.Bag);
				}
				this.List.push({ id = 10, icon = "skills/perk_600_active.png", text = _event.m.MinionName + ::UndeadCurse.L(" leaves the bag of ", " покидает сумку ", "离开了") + _event.m.Skeleton.getName() });
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, 0.25, ::UndeadCurse.L("A dead man was let go home", "Мертвеца отпустили домой", "一名死者获准回家"), 3);
			}
		});

		this.m.Screens.push({
			ID = "Salute",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%minion% keeps saluting every night. The recruits are frightened at first, but then they get used to it.}", "[img]gfx/ui/events/event_26.png[/img]{%minion% продолжает салютовать по ночам. Новобранцы сперва пугаются, но потом привыкают.}", "[img]gfx/ui/events/event_26.png[/img]{%minion%每晚仍然敬礼。新兵起初吓了一跳，后来也就习惯了。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("It's a tradition.", "Это традиция.", "这是传统。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Skeleton.improveMood(0.5, ::UndeadCurse.L("His minion keeps its oath", "Его приспешник верен присяге", "他的骷髅随从恪守誓言"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Skeleton));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		foreach (skel in ::UndeadCurse.getFormBros("uc_form_skeleton_effect"))
		{
			local bags = ::UndeadCurse.getBagItems(skel);
			if (bags.len() == 0) continue;
			local item = ::MSU.Array.rand(bags);
			this.m.Skeleton = skel;
			this.m.Bag = ::MSU.asWeakTableRef(item);
			this.m.MinionName = item.getMinionName() != "" ? item.getMinionName() : ::UndeadCurse.pickMinionName();
			this.m.Score = 5;
			return;
		}
	}

	function onPrepare() { if (this.m.Skeleton == null) this.onUpdateScore(); }

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["minion", this.m.MinionName]);
	}

	function onClear() { this.m.Skeleton = null; this.m.MinionName = ""; this.m.Bag = null; }
});
