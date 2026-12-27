// Разговор нежити: «Чья кость».
this.uc_chat_two_skel <- this.inherit("scripts/events/event", {
	m = { A = null, B = null, C = null, L = null },
	function create()
	{
		this.m.ID = "event.uc_chat_two_skel";
		this.m.Title = ::UndeadCurse.L("Whose Bone", "Чья кость", "这是谁的骨头？");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{A bone lies by the fire. Long, smooth, clearly ownerless.\n\n%skel1%: “Looks like mine. Flew off in yesterday's fight.”\n%skel2%: “Why would it be yours? All your bones are in place. It's mine.”\n%skel1%: “What, are yours not in place?”\n%skel2% (counting himself): “...Seems they are. But it's still mine. I can feel it.”\n\nThe bone passes from hand to hand. %skel1% holds it against his leg — a bit short. %skel2% holds it against his arm — a bit long. They argue over whom it suits better.\n\n%living% walks up, silently takes the bone and tosses it into the pot.\n\n“It's left over from last night's supper,” he says. “Mutton.”}", "[img]gfx/ui/events/event_26.png[/img]{У костра лежит кость. Длинная, гладкая, явно бесхозная.\n\n%skel1%: «Похоже, моя. Вчера в бою отлетела».\n%skel2%: «С чего бы твоя? У тебя все кости на месте. Она моя».\n%skel1%: «А у тебя что, не на месте?»\n%skel2% (пересчитывая себя): «...Вроде на месте. Но она всё равно моя. Я чувствую».\n\nКость переходит из рук в руки. %skel1% прикладывает её к ноге — коротковата. %skel2% прикладывает к руке — длинновата. Они спорят, кому она идёт больше.\n\nПодошедший %living%, молча забирает кость и бросает в котёл.\n\n«Это со вчерашнего ужина осталась, — говорит он. — Баранья».}", "篝火旁躺着一根骨头。又长又光滑，显然没人认领。\n\n%skel1%：“看着像我的。昨天打架时飞出去的。”\n%skel2%：“凭什么说是你的？你的骨头明明都在身上。这是我的。”\n%skel1%：“怎么，你的骨头不齐全吗？”\n%skel2%（低头数了数自己）：“……好像是齐的。但它还是我的。我能感觉出来。”\n\n骨头在两人手里传来传去。%skel1%把它放在腿边比了比——短了点。%skel2%把它贴在手臂上——又长了点。他们争论着到底谁更适合这根骨头。\n\n%living%走过来，一言不发地拿起骨头，扔进锅里。\n\n“这是昨晚吃剩的，”他说，“羊肉骨头。”}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续赶路。"), function getResult( _event ) { return "R0"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.A.getImagePath());
				this.Characters.push(_event.m.B.getImagePath());
			}
		});
		this.m.Screens.push({
			ID = "R0",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The skeletons stare into the pot for a long time. Then at each other. They part ways without a word.}", "[img]gfx/ui/events/event_26.png[/img]{Скелеты долго смотрят в котёл. Потом друг на друга. Они расходятся, не сказав ни слова.}", "两个骷髅盯着锅看了很久，随后又彼此对视。他们一言不发地各自散去。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续赶路。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, 0.25, ::UndeadCurse.L("Listened to the dead squabbling", "Слушал перебранку мертвецов", "听死人争吵了半天"), 3);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local a = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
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
		_vars.push(["skel1", this.m.A.getName()]);
		_vars.push(["skel2", this.m.B.getName()]);
		_vars.push(["living", this.m.L.getName()]);
	}

	function onClear() { this.m.A = null; this.m.B = null; this.m.C = null; this.m.L = null; }
});
