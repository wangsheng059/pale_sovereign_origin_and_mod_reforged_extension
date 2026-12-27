// Зов зиккурата: «настоящий» скелет просит 10 000 крон и 20 дней, чтобы отправиться
// искать некое место. Валидно, пока зиккурата нет, поход не идёт и есть деньги/скелет.
this.uc_seek_ziggurat_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null },

	function create()
	{
		this.m.ID = "event.uc_seek_ziggurat";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("A Pull in the Dark", "Зов во тьме", "黑暗中的召唤");

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L(
				"[img]gfx/ui/events/event_26.png[/img]{%skeleton% comes to you when the fire has burned low, and is silent for a long while. He seems to struggle for words. You ask what troubles him.\n\n\"Once, back when I still lived, I found a strange disc. You know, I carried it with me everywhere. Meant to sell it, or throw it away. But somehow I grew used to the thing. Wore it like a talisman. Now I understand — that trinket is tied to a place. That place... it calls to me. There is something there... a seat, or a door — I do not know what. I feel I must find it. Give me ten thousand crowns and twenty days. Do not follow. I will leave the disc with you — I do not know what to do with it, but I feel it matters. I will return — I promise.\"}",
				"[img]gfx/ui/events/event_26.png[/img]{%skeleton% подходит к тебе, когда костёр уже прогорел, и долго молчит. Кажется, ему тяжело подбирать слова. Вы спрашиваете, что его беспокоит.\n\n«Однажды, ещё при жизни, я нашёл странный диск. Знаешь, я всё время таскал его с собой. Думал продать или выбросить. Но потом как-то привык к этой штуке. Носил её вместо талисмана. Теперь я понимаю, что эта вещица связана с одним местом. Это место... Оно зовёт меня. Там нечто... престол, или дверь — не знаю, что это. Я чувствую, что должен найти его. Дай мне десять тысяч крон и двадцать дней. Не ходи следом. Диск я оставлю тебе — не знаю, что с ним делать, но чувствую, что он важен. Я вернусь — обещаю.»}",
				"[img]gfx/ui/events/event_26.png[/img]{%skeleton%在篝火燃得只剩余烬时走到你身边，沉默了很久，似乎难以措辞。你问他有什么心事。\n\n“很久以前，我还活着的时候，捡到过一枚奇怪的石盘。你知道的，我走到哪儿都带着它。本想卖掉，或者扔了。可不知怎么就习惯了这玩意儿，像护身符一样戴着。现在我明白了——这小玩意儿跟某个地方有关联。那个地方……它在召唤我。那里有些东西……一个王座，或者一扇门——我说不清是什么。我觉得我必须找到它。给我一万克朗和二十天。别跟着我。石盘留给你——我不知道该拿它怎么办，但我感觉它很重要。我会回来的——我保证。”}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("\"Here is the gold. I give you twenty days — not one more. I trust you.\"", "«Вот деньги. Даю тебе двадцать дней — и ни днём больше. Я тебе доверяю.»", "“这是钱。我给你二十天——一天都不能多。我信任你。”"),
					function getResult( _event ) { ::UndeadCurse.startSeek(_event.m.Skeleton); return 0; }
				},
				{
					Text = ::UndeadCurse.L("\"We cannot spare ten thousand. Too dear for the company.\"", "«Нам не потянуть десять тысяч. Слишком дорого для отряда.»", "“我们拿不出一万。对战团来说太贵了。”"),
					function getResult( _event ) { ::UndeadCurse.softRefuseSeek(); return 0; }
				},
				{
					Text = ::UndeadCurse.L("\"No. You are needed here.\"", "«Нет. Ты нужен в отряде.»", "“不行。队伍需要你。”"),
					function getResult( _event ) { ::UndeadCurse.refuseSeekForever(); return 0; }
				}
			],
			function start( _event )
			{
				if (_event.m.Skeleton != null) this.Characters.push(_event.m.Skeleton.getImagePath());
			}
		});
	}

	function isValid() { return ::UndeadCurse.isSeekEligible(); }

	function onPrepare() { this.m.Skeleton = ::UndeadCurse.getRaiserInParty(); }

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton != null ? this.m.Skeleton.getName() : ::UndeadCurse.L("The skeleton", "Скелет", "骷髅")]);
	}
});
