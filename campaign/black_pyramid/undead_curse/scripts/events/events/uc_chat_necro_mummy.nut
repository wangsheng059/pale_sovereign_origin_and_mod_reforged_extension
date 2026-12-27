// Разговор нежити: «Сила привычки».
this.uc_chat_necro_mummy <- this.inherit("scripts/events/event", {
	m = { A = null, B = null, C = null, L = null },
	function create()
	{
		this.m.ID = "event.uc_chat_necro_mummy";
		this.m.Title = ::UndeadCurse.L("Force of Habit", "Сила привычки", "习惯成自然");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{In the middle of the night the camp is woken by muffled coughing. %necro% is on his knees beside the sleeping %mummy%, spitting: scraps of bandage, resin and ancient dust are flying out of his mouth.\n\n%mummy% (sitting up): “You bit me.”\n%necro%: “Sorry. Force of habit. You were lying there so... appetizingly.”\n%mummy%: “I'm embalmed.”\n%necro% (spitting out another bandage): “I gathered that.”\n%mummy%: “Embalmed myself. With whatever resin I could find.”\n%necro%: “What resin was that? It smells absolutely vile.”\n\n%living% rolls over and mutters that he'll never sleep between the two of them again.}", "[img]gfx/ui/events/event_26.png[/img]{Посреди ночи лагерь будит сдавленный кашель. %necro% стоит на коленях возле спящего %mummy% и отплёвывается: изо рта у него летят клочья бинтов, смола и древняя пыль.\n\n%mummy% (садясь): «Ты меня укусил».\n%necro%: «Прости. Привычка. Ты так... аппетитно лежал».\n%mummy%: «Я забальзамирован».\n%necro% (выплёвывая ещё один бинт): «Это я уже понял».\n%mummy%: «Сам себя бальзамировал. Той смолой, что я смог найти».\n%necro%: «Что за смола? Пахнет просто отвратительно».\n\n%living% переворачивается на другой бок и бормочет, что больше никогда не ляжет между ними.}", "[img]gfx/ui/events/event_26.png[/img]{半夜，营地被一阵压抑的咳嗽声惊醒。%necro% 跪在熟睡的 %mummy% 身旁，不停地往外吐东西：碎布条、树脂和古老的尘土从他嘴里飞出来。\n\n%mummy%（坐起身）：“你咬我了。”\n%necro%：“抱歉，习惯使然。你躺在那里，实在是……太诱人了。”\n%mummy%：“我可是经过防腐处理的。”\n%necro%（又吐出一条绷带）：“这我看出来了。”\n%mummy%：“我自己给自己做的防腐处理，用的是能找到的任何树脂。”\n%necro%：“那是什么树脂？气味简直糟透了。”\n\n%living% 翻了个身，嘟囔着自己再也不会睡在这两个家伙中间。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Sleep apart. Both of you.”", "«Спите порознь. Оба».", "“你们两个，分开睡。”"), function getResult( _event ) { return "R0"; } },
				{ Text = ::UndeadCurse.L("Laugh.", "Рассмеяться.", "笑出声。"), function getResult( _event ) { return "R1"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.A.getImagePath());
				this.Characters.push(_event.m.B.getImagePath());
			}
		});
		this.m.Screens.push({
			ID = "R0",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{From that night on, %mummy% sleeps with a stick close at hand.}", "[img]gfx/ui/events/event_26.png[/img]{С этой ночи %mummy% спит, положив рядом палку.}", "[img]gfx/ui/events/event_26.png[/img]{从那天晚上起，%mummy% 睡觉时总把一根棍子放在手边。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续赶路。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{

			}
		});
		this.m.Screens.push({
			ID = "R1",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{In the morning the whole company is discussing what a mummy smells like.}", "[img]gfx/ui/events/event_26.png[/img]{Утром весь отряд обсуждает, чем пахнет мумия.}", "[img]gfx/ui/events/event_26.png[/img]{第二天早上，整个队伍都在讨论木乃伊究竟是什么气味。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续赶路。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, 0.25, ::UndeadCurse.L("Listened to the dead squabbling", "Слушал перебранку мертвецов", "听着死者争吵"), 3);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local a = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local b = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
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
		_vars.push(["mummy", this.m.B.getName()]);
		_vars.push(["living", this.m.L.getName()]);
	}

	function onClear() { this.m.A = null; this.m.B = null; this.m.C = null; this.m.L = null; }
});
