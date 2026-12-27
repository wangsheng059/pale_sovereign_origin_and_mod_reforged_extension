// «Прочти меня»: историк расшифровывает каракули, которые мумия сама нацарапала углём на своих пеленах.
this.uc_mummy_read_event <- this.inherit("scripts/events/event", {
	m = { Mummy = null, Historian = null },
	function create()
	{
		this.m.ID = "event.uc_mummy_read";
		this.m.Title = ::UndeadCurse.L("Read Me", "Прочти меня", "读我");
		this.m.Cooldown = 90.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%mummy%'s shrouds are covered in charcoal scrawls: lines, symbols, squiggles. He wrote them himself — in the first nights after the change, when he realized he no longer needed sleep and didn't know what to do with himself. The handwriting is so bad that not a single word can be made out.\n\nFor a week %historian% follows him around with a wax tablet, squinting at the wrappings. At last he announces by the fire that he has deciphered the writing. The company holds its breath: the last words of the cursed? A confession? A secret brought back from the other side?\n\nFor some reason, %mummy% looks embarrassed.}", "[img]gfx/ui/events/event_26.png[/img]{Пелены %mummy% сплошь исчёрканы углём: какие-то строчки, символы, закорючки. Писал он сам — в первые ночи после превращения, когда понял что больше не нуждается в сне, и не знал, куда себя деть. Почерк такой, что нельзя разобрать ни слова.\n\nНеделю %historian% ходит за ним по пятам с восковой табличкой и щурится на бинты. Наконец объявляет у костра, что расшифровал письмена. Отряд замирает: последние слова проклятого? Исповедь? Тайна, которую он принёс с той стороны?\n\n%mummy% почему-то смущён.}", "[img]gfx/ui/events/event_26.png[/img]{%mummy%的裹尸布上满是炭笔涂鸦：线条、符号和乱七八糟的曲线。这些都是他自己写的——就在转变后的最初几个夜晚，他发现自己不再需要睡眠，却不知道该如何打发时间。字迹潦草得根本认不出一个词。\n\n整整一周，%historian%都拿着蜡板跟在他身后，眯着眼研究那些绷带。终于，他在篝火旁宣布自己已经破译了这些文字。全队屏息以待：这是被诅咒者的遗言？一份忏悔？还是从彼岸带回来的秘密？\n\n不知为何，%mummy%看起来有些尴尬。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Read it out loud!”", "«Читай вслух!»", "“大声念出来！”"), function getResult( _event ) { return "Read"; } },
				{ Text = ::UndeadCurse.L("“Don't. That's his business.”", "«Не надо. Это его дело».", "“别念了。这是他的私事。”"), function getResult( _event ) { return "Spare"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Historian.getImagePath());
				this.Characters.push(_event.m.Mummy.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "Read",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%historian% clears his throat and reads with feeling, stumbling over the spelling mistakes:\n\n“My Marta at the wel,\nwhen she sees my *** she laffs like hell.\nAnd Helga at the inn\nhas evrything a man wants, and then sum...”\n\nIt gets worse. Much worse. There's a verse about the miller's wife, the cobbler's widow and somebody's sister, all with dreadful rhymes and even more dreadful grammar.\n\nThe company weeps with laughter. %mummy% gets up and silently walks off into the dark. “That was private,” comes a voice from the shadows.}", "[img]gfx/ui/events/event_26.png[/img]{%historian% откашливается и с выражением, спотыкаясь на ошибках, читает:\n\n«Моя Марта у колодца,\nкак *** увидит — так смеётся.\nА у Хельги из трактира\nвсё что надо есть, всё мило...»\n\nДальше хуже. Гораздо хуже. Там есть и про мельничиху, и про вдову сапожника, и про чью-то сестру, и всё с ужасными рифмами и ещё более ужасной грамматикой.\n\nОтряд рыдает от смеха. %mummy% встаёт и молча уходит в темноту. «Это было личное», — доносится оттуда.}", "[img]gfx/ui/events/event_26.png[/img]{%historian%清了清嗓子，饱含感情地朗读起来，只是念到拼写错误时不时卡壳：\n\n“井边有个玛塔姑娘，\n看见我的***就笑得疯狂。\n旅店里的海尔加，\n样样齐全，叫人心花怒放……”\n\n接下来的内容更糟，简直糟透了。诗里还写了磨坊主的妻子、鞋匠的寡妇，以及某人的姐妹；押韵糟糕透顶，语法更是不堪入目。\n\n全队笑得前仰后合。%mummy%站起身，一言不发地走进黑暗。阴影中传来他的声音：“那是我的隐私。”}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("The secret of immortality, revealed.", "Тайна бессмертия раскрыта.", "长生不老的秘密，终于揭晓。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Historian.improveMood(1.5, ::UndeadCurse.L("Deciphered a mummy's scrawls", "Расшифровал каракули мумии", "破译了木乃伊的涂鸦"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Historian));
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(_event.m.Historian), this, 0.25, ::UndeadCurse.L("Laughed at a mummy's verses", "Смеялся над стишками мумии", "嘲笑木乃伊的诗作"), 3);
				_event.m.Mummy.worsenMood(1.0, ::UndeadCurse.L("His private writings were read in public", "Его личные записи прочли публично", "他的私人作品被当众念了出来"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
			}
		});

		this.m.Screens.push({
			ID = "Spare",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%historian% puts his tablet away, disappointed. Later, when everyone is asleep, %mummy% sits down beside you at the fire and is silent for a long while. Then he says: “Thank you. Those were... my poems.” And after a pause he adds: “Bad ones.”}", "[img]gfx/ui/events/event_26.png[/img]{%historian% разочарованно прячет табличку. %mummy% позже, когда все уснули, подсаживается к тебе у костра и долго молчит. Потом говорит: «Спасибо. Там были... мои стихи». И, помолчав, добавляет: «Плохие».}", "[img]gfx/ui/events/event_26.png[/img]{%historian%失望地收起蜡板。后来，等大家都睡着了，%mummy%来到你身旁，在篝火边坐下，沉默了很久。随后他说：“谢谢你。那些……是我写的诗。”停顿片刻后，他又补充道：“写得很差的诗。”}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Everyone has their secrets.", "У каждого свои тайны.", "每个人都有自己的秘密。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Mummy.improveMood(1.0, ::UndeadCurse.L("The captain kept his secret", "Капитан сберёг его тайну", "队长替他保守了秘密"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
				_event.m.Historian.worsenMood(0.5, ::UndeadCurse.L("Wasn't allowed to read the scrawls", "Не дали прочесть каракули", "没能获准阅读那些涂鸦"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Historian));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local mummies = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		local historians = ::UndeadCurse.getBrosWithBackground(["background.historian"]);
		if (mummies.len() == 0 || historians.len() == 0) return;
		this.m.Mummy = ::MSU.Array.rand(mummies);
		this.m.Historian = ::MSU.Array.rand(historians);
		this.m.Score = 6;
	}
	function onPrepare() { if (this.m.Mummy == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["mummy", this.m.Mummy.getName()]);
		_vars.push(["historian", this.m.Historian.getName()]);
	}
	function onClear() { this.m.Mummy = null; this.m.Historian = null; }
});
