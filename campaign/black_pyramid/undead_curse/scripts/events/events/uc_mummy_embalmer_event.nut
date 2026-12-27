// «Бальзамировщик»: южный бальзамировщик предлагает «подновить» мумию.
this.uc_mummy_embalmer_event <- this.inherit("scripts/events/event", {
	m = { Mummy = null, Anatomist = null, Town = null, Price = 0 },
	function create()
	{
		this.m.ID = "event.uc_mummy_embalmer";
		this.m.Title = ::UndeadCurse.L("The Embalmer", "Бальзамировщик", "防腐师");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{At the market in %town%, a wizened old man in a resin-scented apron rushes up to %mummy%. He circles the mummy, clicks his tongue and feels the shrouds.\n\n“Fine work, but neglected,” he laments. “The resin's cracked, the seams have split, and it smells of... well, you know what. I'm an embalmer, my lord. Forty years in the trade. For %price% crowns I'll touch him up — good as the day he was buried.”}", "[img]gfx/ui/events/event_26.png[/img]{На рынке %town% к %mummy% бросается сухонький старичок в пропахшем смолой фартуке. Он обходит мумию кругом, цокает языком и щупает пелены.\n\n«Работа хорошая, но запущенная, — сокрушается он. — Смола потрескалась, швы разошлись, и пахнет... ну, вы сами знаете, чем. Я бальзамировщик, господин. Сорок лет в этом ремесле. За %price% крон подновлю — будет как в день погребения».}", "[img]gfx/ui/events/event_26.png[/img]{在%town%的集市上，一位身穿树脂味围裙、干瘦衰老的男人快步走向%mummy%。他绕着木乃伊转了一圈，啧啧作声，伸手摸了摸裹尸布。\n\n“手艺不错，只是疏于维护。”他惋惜地说，“树脂已经开裂，缝线也崩开了，而且这气味……你知道是什么味道。我是位防腐师，大人，干这行四十年了。只需%price%克朗，我就能替他修整一番，让他恢复到下葬那天的模样。”}"),
			Image = "", List = [], Characters = [], Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Mummy.getImagePath());
				this.Options = [];
				if (::World.Assets.getMoney() >= _event.m.Price)
					this.Options.push({ Text = ::UndeadCurse.L("“Go ahead.”", "«Действуй»", "“那就交给你吧。”"), function getResult( _event ) { return "Pay"; } });
				if (_event.m.Anatomist != null)
					this.Options.push({ Text = ::UndeadCurse.L("“Thanks, we have our own craftsman. %anatomist%, what do you say?”", "«Спасибо, у нас свой мастер. %anatomist%, что скажешь?»", "“多谢，我们自己也有手艺人。%anatomist%，你怎么看？”"), function getResult( _event ) { return "Anatomist"; } });
				this.Options.push({ Text = ::UndeadCurse.L("“Thanks, but no.”", "«Спасибо, не нужно»", "“多谢，不用了。”"), function getResult( _event ) { return "Refuse"; } });
			}
		});

		this.m.Screens.push({
			ID = "Pay",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The old man works his craft on %mummy% until evening: scraping off the old resin, rubbing in new, restitching the seams and renewing the shrouds. By sunset %mummy% looks splendid and smells of fresh incense.}", "[img]gfx/ui/events/event_26.png[/img]{Старичок колдует над %mummy% до вечера: соскребает старую смолу, втирает новую, перешивает швы и обновляет пелены. К закату %mummy% выглядит отлично и пахнет свежим ладаном.}", "[img]gfx/ui/events/event_26.png[/img]{老人一直忙活到傍晚：刮掉%mummy%身上老化的树脂，涂上新的树脂，重新缝合裂开的接缝，并换好裹尸布。日落时分，%mummy%焕然一新，身上还散发着新鲜焚香的气味。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Good as the day he was buried.", "Как в день погребения.", "恢复到下葬那天的模样。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::World.Assets.addMoney(-_event.m.Price);
				this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = ::UndeadCurse.L("You spend [color=", "Потрачено [color=", "你花费了[color=") + ::Const.UI.Color.NegativeValue + "]" + _event.m.Price + ::UndeadCurse.L("[/color] crowns", "[/color] крон", "[/color]克朗") });
				local removed = ::UndeadCurse.reduceRot(_event.m.Mummy, ::UndeadCurse.Const.EmbalmerRotHeal);
				if (removed > 0) this.List.push({ id = 11, icon = "ui/icons/days_wounded.png", text = ::UndeadCurse.L("Removed [color=", "Снято [color=", "移除了[color=") + ::Const.UI.Color.PositiveValue + "]" + removed + ::UndeadCurse.L("[/color] Rot", "[/color] Тлена", "[/color]点腐朽值") });
				_event.m.Mummy.improveMood(1.0, ::UndeadCurse.L("A master touched him up", "Его подновил мастер", "大师替他修整了一番"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Mummy));
			}
		});

		this.m.Screens.push({
			ID = "Anatomist",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%anatomist% takes on the job for free and with tremendous enthusiasm. He works diligently — except that when it's all done, there's one part left over on the table. Small. Unidentifiable.\n\n%anatomist% turns it over thoughtfully in his fingers, then shrugs and pockets it. %mummy% walks a little differently afterward, but no one can say exactly what changed.}", "[img]gfx/ui/events/event_26.png[/img]{%anatomist% берётся за дело бесплатно и с огромным энтузиазмом. Работает он усердно, вот только когда всё закончено, на столе остаётся одна лишняя деталь. Небольшая. Непонятная.\n\n%anatomist% задумчиво вертит её в пальцах, потом пожимает плечами и кладёт в карман. %mummy% после этого ходит чуть-чуть иначе, но никто не может сказать, что именно изменилось.}", "[img]gfx/ui/events/event_26.png[/img]{%anatomist%满怀热情地接下了这份工作，而且分文不取。他干得十分卖力——只是完工后，桌上竟然多出了一块剩余的部件。小小一块，无法辨认。\n\n%anatomist%若有所思地用手指翻看着它，随后耸耸肩，把它塞进了口袋。此后%mummy%的走路姿势似乎有些不同，但没人说得清究竟变了什么。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("If it works, don't touch it.", "Работает — не трогай.", "既然还能用，就别乱动。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local removed = ::UndeadCurse.reduceRot(_event.m.Mummy, ::UndeadCurse.Const.EmbalmerRotHeal);
				if (removed > 0) this.List.push({ id = 11, icon = "ui/icons/days_wounded.png", text = ::UndeadCurse.L("Removed [color=", "Снято [color=", "移除了[color=") + ::Const.UI.Color.PositiveValue + "]" + removed + ::UndeadCurse.L("[/color] Rot", "[/color] Тлена", "[/color]点腐朽值") });
				_event.m.Anatomist.improveMood(1.5, ::UndeadCurse.L("Dissected a real mummy", "Препарировал настоящую мумию", "解剖了一具真正的木乃伊"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Anatomist));
			}
		});

		this.m.Screens.push({
			ID = "Refuse",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The old man spreads his hands and walks off, muttering something unintelligible.}", "[img]gfx/ui/events/event_26.png[/img]{Старичок разводит руками и уходит, бормоча что-то неразборчивое.}", "[img]gfx/ui/events/event_26.png[/img]{老人摊了摊手，嘴里嘟囔着听不清的话，随后转身离开。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("It'll do as it is.", "Сойдёт и так.", "就这样也凑合。"), function getResult( _event ) { return 0; } }],
			function start( _event ) {}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local mummies = ::UndeadCurse.getFormBros("uc_form_mummy_effect");
		local town = ::UndeadCurse.getNearbySettlement(3, @(s) s.isSouthern());
		if (mummies.len() == 0 || town == null) return;
		this.m.Mummy = ::MSU.Array.rand(mummies);
		this.m.Town = town;
		this.m.Score = 5;
	}
	function onPrepare()
	{
		if (this.m.Mummy == null) this.onUpdateScore();
		this.m.Anatomist = ::UndeadCurse.pickRandom(::UndeadCurse.getBrosWithBackground(["background.anatomist"]));
		this.m.Price = ::Math.rand(80, 150);
	}
	function onPrepareVariables( _vars )
	{
		_vars.push(["mummy", this.m.Mummy.getName()]);
		_vars.push(["town", this.m.Town != null ? this.m.Town.getName() : ::UndeadCurse.L("town", "города", "城镇")]);
		_vars.push(["price", "" + this.m.Price]);
		_vars.push(["anatomist", this.m.Anatomist != null ? this.m.Anatomist.getName() : ""]);
	}
	function onClear() { this.m.Mummy = null; this.m.Anatomist = null; this.m.Town = null; }
});
