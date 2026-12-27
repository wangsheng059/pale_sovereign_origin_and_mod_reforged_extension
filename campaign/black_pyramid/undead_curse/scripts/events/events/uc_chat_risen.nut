// Разговор нежити: «Что там».
this.uc_chat_risen <- this.inherit("scripts/events/event", {
	m = { A = null, B = null, C = null, L = null },
	function create()
	{
		this.m.ID = "event.uc_chat_risen";
		this.m.Title = ::UndeadCurse.L("What Lies Beyond", "Что там", "彼岸有什么");
		this.m.Cooldown = 90.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%risen% waits for a moment when no one is by the fire but %raiser%.\n\n“You were there too,” says %risen%. “Before me. What did you see on the other side? Because I don't remember anything...”\n\n%raiser% stares into the fire for a long time. So long that %risen% decides he didn't hear. He asks again.\n\nThere is no answer.\n\n%raiser% rises, silently lays a bony hand on his shoulder, gives a brief nod — and walks off into the dark, to his place by the tents.}", "[img]gfx/ui/events/event_26.png[/img]{%risen% выбирает момент, когда у костра нет никого, кроме %raiser%.\n\n«Ты ведь тоже был там, — говорит %risen%. — Раньше меня. Что ты видел по ту сторону? А то я ничего не помню...»\n\n%raiser% долго смотрит в огонь. Так долго, что %risen% решает: тот не расслышал. И повторяет вопрос.\n\nОтвета нет.\n\n%raiser% поднимается, молча кладёт костлявую ладонь ему на плечо, кратко кивает — и уходит в темноту, к своему месту у палаток.}", "[img]gfx/ui/events/event_26.png[/img]{%risen%等到篝火旁只剩下%raiser%时，才终于开口。\n\n“你也去过那里，”%risen%说道，“而且比我更早。你在彼岸看到了什么？我什么都不记得了……”\n\n%raiser%久久凝视着火焰。时间长到%risen%以为他根本没听见，于是又问了一遍。\n\n没有回答。\n\n%raiser%站起身，默默把一只骨手放在他的肩上，简短地点了点头，随后走入黑暗，回到帐篷旁自己的位置。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续前进。"), function getResult( _event ) { return "R0"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.A.getImagePath());
				this.Characters.push(_event.m.B.getImagePath());
			}
		});
		this.m.Screens.push({
			ID = "R0",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%risen% stays by the fire. Alone.}", "[img]gfx/ui/events/event_26.png[/img]{%risen% остаётся у костра. Один.}", "[img]gfx/ui/events/event_26.png[/img]{%risen%独自留在篝火旁。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续前进。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.A.improveMood(0.25, ::UndeadCurse.L("Understood there was no point in asking", "Понял, что спрашивать нет смысла", "明白了，继续追问也没有意义"));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (!bro.getFlags().has("uc.RaiserName")) continue;
			local raiserName = bro.getFlags().get("uc.RaiserName");
			foreach (r in ::UndeadCurse.getFormBros("uc_form_skeleton_effect"))
			{
				if (r.getName() != raiserName || r.getID() == bro.getID()) continue;
				this.m.A = bro;
				this.m.B = r;
				this.m.L = ::UndeadCurse.pickRandom(::UndeadCurse.getLivingBros());
				if (this.m.L == null) this.m.L = r;
				this.m.Score = 5;
				return;
			}
		}
	}

	function onPrepare() { if (this.m.A == null) this.onUpdateScore(); }

	function onPrepareVariables( _vars )
	{
		_vars.push(["risen", this.m.A.getName()]);
		_vars.push(["raiser", this.m.B.getName()]);
	}

	function onClear() { this.m.A = null; this.m.B = null; this.m.C = null; this.m.L = null; }
});
