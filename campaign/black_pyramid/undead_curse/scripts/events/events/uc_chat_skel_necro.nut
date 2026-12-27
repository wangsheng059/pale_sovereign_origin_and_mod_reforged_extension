// Разговор нежити: «О голоде».
this.uc_chat_skel_necro <- this.inherit("scripts/events/event", {
	m = { A = null, B = null, C = null, L = null },
	function create()
	{
		this.m.ID = "event.uc_chat_skel_necro";
		this.m.Title = ::UndeadCurse.L("On Hunger", "О голоде", "饥饿");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% sits by the fire next to %skeleton%, hugging his knees and staring into the flames with hungry eyes.\n\n%necro%: “Three days without blood...”\n%skeleton%: “I've started to forget what that's like...”\n%necro%: “It's when there's an emptiness inside you. One that demands to be filled.”\n%skeleton% looks down thoughtfully, straight through his own ribs at the grass. “It's empty inside me...”\n%necro%: “I see someone living and all I can think about is how to...”\n%skeleton%: “When I see someone living, I don't feel a thing.”\n%necro%: “You don't eat. You don't drink. What's that like, living like that?”\n%skeleton% (with dignity): “It's fine. It's a strange thing, a skeleton's life. But you know, I like it.”\n\n%necro% slowly turns his gaze to %living%. %living% slowly edges away.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% сидит у костра рядом со %skeleton%, обхватив колени, и смотрит на огонь голодными глазами.\n\n%necro%: «Третий день без крови...».\n%skeleton%: «Я начал забывать, что это такое...»\n%necro%: «Это когда внутри тебя пустота. Что требует заполнения».\n%skeleton% задумчиво смотрит вниз, сквозь собственные рёбра, прямо на траву. «Внутри меня — пусто...»\n%necro%: «Вот вижу живого и думаю только о том, как бы...»\n%skeleton%: «Когда я как вижу живого, так ничего не чувствую».\n%necro%: «Ты вот не ешь. Не пьёшь. Как оно, так жить?»\n%skeleton% (с достоинством): «Да нормально. Странная она, жизнь скелетов. Но знаешь, мне нравится».\n\n%necro% медленно переводит взгляд на %living%. %living% медленно отодвигается подальше.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% 抱着膝盖坐在篝火旁，紧盯着火焰，眼中满是饥渴。\n\n%necro%：「三天没喝血了……」\n%skeleton%：「我都快忘了那是什么滋味……」\n%necro%：「那是一种从内心涌起的空虚，一种非得填满不可的空虚。」\n%skeleton% 若有所思地低下头，透过自己的肋骨望向草地。「可我体内空空如也……」\n%necro%：「我一看到活人，脑子里就只剩下怎么才能……」\n%skeleton%：「我看见活人时，心里一点感觉都没有。」\n%necro%：「你不用吃饭，也不用喝水。这样活着到底是什么感觉？」\n%skeleton%（一本正经地）：「挺好的。骷髅的生活确实奇怪，不过嘛，我还挺喜欢的。」\n\n%necro% 慢慢把目光转向 %living%。%living% 也慢慢地挪远了一点。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“%necro%, get a grip on yourself.”", "«%necro%, держи себя в руках».", "「%necro%，冷静一点，控制住自己。」"), function getResult( _event ) { return "R0"; } },
				{ Text = ::UndeadCurse.L("Give %necro% some spare medicine.", "Выдать %necro% лишние медикаменты.", "给 %necro% 一些多余的药品。"), function getResult( _event ) { return "R1"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.A.getImagePath());
				this.Characters.push(_event.m.B.getImagePath());
			}
		});
		this.m.Screens.push({
			ID = "R0",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% sighs and turns back to the fire. %skeleton% pats him on the shoulder with a bony hand: “Chin up, brother.”}", "[img]gfx/ui/events/event_26.png[/img]{%necro% вздыхает и отворачивается к огню. %skeleton% хлопает его по плечу костлявой ладонью: «Не грусти, брат».}", "[img]gfx/ui/events/event_26.png[/img]{%necro% 叹了口气，转身继续望着篝火。%skeleton% 用骨手拍了拍他的肩膀：「振作点，兄弟。」}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续前进。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{

			}
		});
		this.m.Screens.push({
			ID = "R1",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% greedily takes the vial. %skeleton% watches with genuine interest and seems a little sorry that he can't try it.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% жадно принимает пузырёк. %skeleton% наблюдает с искренним интересом и, кажется, немного жалеет, что не может попробовать.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% 贪婪地接过药瓶。%skeleton% 饶有兴致地看着，似乎有些遗憾自己无法尝上一口。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续前进。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local lost = ::Math.min(::World.Assets.getMedicine(), 3);
				if (lost > 0) { ::World.Assets.addMedicine(-lost); this.List.push({ id = 10, icon = "ui/icons/asset_medicine.png", text = ::UndeadCurse.L("You spend [color=", "Потрачено [color=", "消耗了[color=") + ::Const.UI.Color.NegativeValue + "]" + lost + ::UndeadCurse.L("[/color] medicine", "[/color] медикаментов", "[/color]份药品") }); }
				_event.m.A.improveMood(1.0, ::UndeadCurse.L("Sated his hunger", "Утолил голод", "暂时满足了他的饥渴"));
				this.List.push(::UndeadCurse.moodLine(_event.m.A));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local a = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local b = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
		if (a.len() == 0 || b.len() == 0) return;
		this.m.A = ::MSU.Array.rand(a);
		local firstID = this.m.A.getID();
		b = b.filter(@(_, _x) _x.getID() != firstID);
		if (b.len() == 0) return;
		this.m.B = ::MSU.Array.rand(b);
		this.m.L = ::UndeadCurse.pickRandom(::UndeadCurse.getLivingBros());
		if (this.m.L == null) return;
		this.m.Score = 5;
	}

	function onPrepare() { if (this.m.A == null) this.onUpdateScore(); }

	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.A.getName()]);
		_vars.push(["skeleton", this.m.B.getName()]);
		_vars.push(["living", this.m.L.getName()]);
	}

	function onClear() { this.m.A = null; this.m.B = null; this.m.C = null; this.m.L = null; }
});
