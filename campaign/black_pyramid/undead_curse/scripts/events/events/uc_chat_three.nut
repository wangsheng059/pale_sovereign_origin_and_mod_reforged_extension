// Разговор нежити: «О той стороне».
this.uc_chat_three <- this.inherit("scripts/events/event", {
	m = { A = null, B = null, C = null, L = null },
	function create()
	{
		this.m.ID = "event.uc_chat_three";
		this.m.Title = ::UndeadCurse.L("The Other Side", "О той стороне", "彼岸");
		this.m.Cooldown = 90.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{Deep in the night, while the living sleep, the three dead men sit by the dying fire.\n\n%skeleton%: “Cold. That's what I remember. Not pain — cold. As if you're being lowered into a well and the water keeps rising.”\n%necro%: “I remember thirst. Even before I died. As if it came before death and was waiting for me.”\n%mummy%: “Darkness. And voices. Someone was calling me. I couldn't make out who — so I followed the voice. And here I am.”\n\nA long silence.\n\n%skeleton%: “What do you think — will we... go back there? Someday?”\n\nNo one answers.\n\nIn the dark behind the tents, %living%, who stepped out to relieve himself, stands perfectly still and listens. Then, very quietly, trying not to snap a twig, he goes back to his bedroll. In the morning he says nothing about it.}", "[img]gfx/ui/events/event_26.png[/img]{Глубокой ночью, когда живые спят, трое мертвецов сидят у догорающего костра.\n\n%skeleton%: «Холод. Вот что я помню. Не боль — холод. Будто тебя опускают в колодец, и вода всё выше».\n%necro%: «А я помню жажду. Ещё до того, как умер. Будто она пришла раньше смерти и ждала меня».\n%mummy%: «Темнота. И голоса. Кто-то звал меня. Но я не разобрал, кто, — и пошёл на голос. И вот, я здесь».\n\nДолго молчат.\n\n%skeleton%: «Как думаете, мы... вернёмся туда? Когда-нибудь?»\n\nНикто не отвечает.\n\nВ темноте за палатками %living%, вышедший по нужде, стоит неподвижно и слушает. Потом очень тихо, стараясь не хрустнуть ветками, уходит обратно к своей лежанке. Утром он ни о чём не рассказывает.}", "深夜，活人都已入睡，三个死者围坐在即将熄灭的篝火旁。\n\n%skeleton%：“冷。我记得的就是寒冷，不是疼痛，而是冷。仿佛有人把你慢慢放进一口井里，水面不断上涨……”\n%necro%：“我记得的是渴。甚至在我死之前就已经如此，仿佛这种渴望先于死亡到来，一直在那里等着我。”\n%mummy%：“黑暗，还有声音。有人在呼唤我。我听不出那是谁，于是就循着声音走了过来。然后……我就在这里了。”\n\n一阵漫长的沉默。\n\n%skeleton%：“你们觉得……我们还会回到那里吗？总有一天？”\n\n没有人回答。\n\n帐篷后方的黑暗里，%living%刚出去方便，恰好听到了这一切。他僵在原地，一动不动地听着。随后，他小心翼翼地避开树枝，悄无声息地回到自己的铺位。第二天早上，他对此只字未提。"),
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
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{In the morning %living% looks at the dead men differently somehow. Longer than usual. They pretend not to notice.}", "[img]gfx/ui/events/event_26.png[/img]{Утром %living% смотрит на мертвецов как-то иначе. Дольше обычного. Те делают вид, что не замечают.}", "清晨，%living%看着那几个死者的眼神似乎有些不同了，目光停留得比平时更久。他们假装没有察觉。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续赶路。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.L.worsenMood(0.5, ::UndeadCurse.L("Overheard the dead talking about death", "Подслушал разговор мертвецов о смерти", "无意间听到死者谈论死亡"));
				this.List.push(::UndeadCurse.moodLine(_event.m.L));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local s = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
		local n = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local m = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		if (s.len() == 0 || n.len() == 0 || m.len() == 0) return;
		this.m.A = ::MSU.Array.rand(s);
		this.m.B = ::MSU.Array.rand(n);
		this.m.C = ::MSU.Array.rand(m);
		this.m.L = ::UndeadCurse.pickRandom(::UndeadCurse.getLivingBros());
		if (this.m.L == null) return;
		this.m.Score = 4;
	}

	function onPrepare() { if (this.m.A == null) this.onUpdateScore(); }

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.A.getName()]);
		_vars.push(["necro", this.m.B.getName()]);
		_vars.push(["mummy", this.m.C.getName()]);
		_vars.push(["living", this.m.L.getName()]);
	}

	function onClear() { this.m.A = null; this.m.B = null; this.m.C = null; this.m.L = null; }
});
