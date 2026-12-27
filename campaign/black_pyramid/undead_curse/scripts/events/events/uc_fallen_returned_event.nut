// Возвращённый брат: павший, поднятый из АЭОН-диска у зиккурата, приходит в себя скелетом.
// Валидно, пока у кого-то в ростере стоит флаг uc.ZigguratReturned (ставит raiseFromDisk).
this.uc_fallen_returned_event <- this.inherit("scripts/events/event", {
	m = { Bro = null },

	function create()
	{
		this.m.ID = "event.uc_fallen_returned";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("The Returned", "Вернувшийся", "归来者");

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L(
				"{%fallen% stands before you, head bowed. He is a skeleton now. For a long while he is silent. Then he speaks, low and barely audible:\n\n\"I remember pain. I remember the dark that took me. Beyond that, nothing. It seems I am with you again. Though I am not sure it is still 'me'.\"\n\nHe lifts his skull and waits for your word.}",
				"{%fallen% стоит перед тобой, опустив голову. Теперь он скелет. Он долго молчит. Потом говорит, тихо и почти неразборчиво:\n\n«Я помню боль. Помню тьму, что охватила меня. Больше я ничего не помню. Кажется, теперь я снова с вами. Хотя не уверен, что это всё ещё \"я\".»\n\nОн поднимает череп и ждёт, что ты скажешь.}",
				"{%fallen%低着头站在你面前。他现在是一具骷髅了。他沉默了很久，然后低声说道，几乎听不清：\n\n“我记得疼痛。记得吞没我的黑暗。除此之外，什么都不记得了。看来我又和你们在一起了。尽管我不确定，这还是不是‘我’。”\n\n他抬起头骨，等待你开口。}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("\"Welcome back. It's good to have you with us.\"", "«С возвращением. Хорошо, что ты с нами.»", "“欢迎回来。有你在真好。”"),
					function getResult( _event ) { return 0; }
				},
				{
					Text = ::UndeadCurse.L("\"That was the strangest thing I have ever seen.\"", "«Это было самое странное, что я видел в жизни.»", "“这是我见过最诡异的事。”"),
					function getResult( _event ) { return 0; }
				}
			],
			function start( _event )
			{
				if (_event.m.Bro != null)
				{
					this.Characters.push(_event.m.Bro.getImagePath());
					_event.m.Bro.improveMood(1.0, ::UndeadCurse.L("Came back from the other side", "Вернулся с того света", "从彼岸归来"));
				}
			}
		});
	}

	function findBro()
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
			if (bro != null && bro.getFlags().has("uc.ZigguratReturned")) return bro;
		return null;
	}

	function isValid() { return this.findBro() != null; }

	function onPrepare()
	{
		this.m.Bro = this.findBro();
		if (this.m.Bro != null) this.m.Bro.getFlags().remove("uc.ZigguratReturned");
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["fallen", this.m.Bro != null ? this.m.Bro.getName() : ""]);
	}
});
