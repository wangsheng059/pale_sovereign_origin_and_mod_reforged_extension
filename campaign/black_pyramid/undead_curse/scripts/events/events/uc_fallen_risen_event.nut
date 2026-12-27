// «Вернувшийся»: павший брат, поднятый скелетом, после боя приходит в себя уже скелетом.
this.uc_fallen_risen_event <- this.inherit("scripts/events/event", {
	m = { Bro = null, Raiser = "", Joker = null },

	function create()
	{
		this.m.ID = "event.uc_fallen_risen";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("The Returned", "Вернувшийся", "归来者");

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_22.png[/img]{After the battle %fallen% sits on the ground among the bodies for a long time. Now he looks like a skeleton.\n\n“I remember the battle,” he says, his voice hollow, as if from under the earth. “I remember the blow. A terrible pain that made everything go dark. The sounds began to fade. And after that I remember nothing. Was that death?”\n\nHe lifts his skull and looks at %raiser%. The other answers with a knowing nod — the nod of a skeleton who has already been through the same.\n\n%joker% chuckles nervously: “Well, there you go. Now the company has more than one skeleton. At least now we know how skeletons breed.”}", "[img]gfx/ui/events/event_22.png[/img]{После боя %fallen% долго сидит на земле среди тел. Теперь он выглядит как скелет.\n\n«Я помню битву, — говорит он, и голос его звучит глухо, словно из-под земли. — Помню удар. Страшную боль, от которой потемнело в глазах. Звуки стали стихать. А после я ничего не помню. Это была смерть?»\n\nОн поднимает череп и смотрит на %raiser%. Тот отвечает ему понимающим кивком — кивком скелета, который уже прошёл через подобное.\n\n%joker% нервно хмыкает: «Ну вот. Теперь в отряде не один скелет. Зато мы знаем, как размножаются скелеты».}", "[img]gfx/ui/events/event_22.png[/img]{战斗结束后，%fallen%在尸体之间坐了很久。如今，他看起来已经成了一具骷髅。\n\n“我记得那场战斗，”他说道，声音空洞，仿佛从地底传来。“我记得那一击。那种可怕的疼痛让我眼前一黑。声音渐渐远去。之后的事，我就什么也不记得了。那就是死亡吗？”\n\n他抬起头骨，看向%raiser%。对方心领神会地点了点头——那是一具经历过同样遭遇的骷髅才会做出的回应。\n\n%joker%紧张地干笑起来：“好吧，事情就是这样。现在咱们队里不止一具骷髅了。至少，我们总算知道骷髅是怎么繁衍的了。”}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“It's strange. But welcome back. Good to have you with us.”", "«Это странно. Но с возвращением. Хорошо, что ты с нами».", "“这事确实离奇。不过，欢迎回来。能有你在队里真好。”"), function getResult( _event ) { return 0; } },
				{ Text = ::UndeadCurse.L("“Just don't go raising everyone you come across.”", "«Только не вздумайте поднимать всех подряд».", "“只要别见一个就把人复活成骷髅就行。”"), function getResult( _event ) { return 0; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Bro.getImagePath());
				_event.m.Bro.improveMood(1.0, ::UndeadCurse.L("Came back from the other side", "Вернулся с того света", "从鬼门关走了一遭"));
				this.List.push({ id = 10, icon = ::Const.MoodStateIcon[_event.m.Bro.getMoodState()],
					text = _event.m.Bro.getName() + ::Const.MoodStateEvent[_event.m.Bro.getMoodState()] });
			}
		});
	}

	function findBro()
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
			if (bro.getFlags().has("uc.RisenFromDeath")) return bro;
		return null;
	}

	function isValid() { return this.findBro() != null; }

	function onPrepare()
	{
		this.m.Bro = this.findBro();
		if (this.m.Bro == null) return;
		local flags = this.m.Bro.getFlags();
		flags.remove("uc.RisenFromDeath");
		this.m.Raiser = flags.has("uc.RaisedBy") ? flags.get("uc.RaisedBy") : ::UndeadCurse.L("the skeleton", "скелет", "那具骷髅");
		if (flags.has("uc.RaisedBy")) flags.remove("uc.RaisedBy");

		local living = [];
		foreach (b in ::World.getPlayerRoster().getAll())
			if (b.getID() != this.m.Bro.getID() && !b.getSkills().hasSkill("effects.uc_form")) living.push(b);
		this.m.Joker = living.len() == 0 ? null : ::MSU.Array.rand(living);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["fallen", this.m.Bro != null ? this.m.Bro.getName() : ""]);
		_vars.push(["raiser", this.m.Raiser]);
		_vars.push(["joker", this.m.Joker != null ? this.m.Joker.getName() : ::UndeadCurse.L("Someone by the fire", "Кто-то у костра", "火堆旁的某个人")]);
	}

	function onClear() { this.m.Bro = null; this.m.Raiser = ""; this.m.Joker = null; }
});
