// «Пропавшая кость»: бродячий пёс утащил у скелета бедренную кость.
this.uc_skel_bone_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, Digger = null, Meat = null },

	function create()
	{
		this.m.ID = "event.uc_skel_bone";
		this.m.Title = ::UndeadCurse.L("The Missing Bone", "Пропавшая кость", "失踪的骨头");
		this.m.Cooldown = 50.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{In the morning the camp is woken by a clatter. %skeleton% is floundering helplessly on the ground. It seems a stray dog made off with his thighbone in the night.\n\nThe dog sits at the edge of the woods with the bone in its teeth, wagging its tail expectantly. It seems to be enjoying this game very much.}", "[img]gfx/ui/events/event_26.png[/img]{Утром лагерь будит грохот. %skeleton% беспомощно барахтается на земле. Похоже, ночью бродячий пёс утащил у него бедренную кость.\n\nПёс сидит на опушке, держит кость в зубах и выжидательно виляет хвостом. Кажется, ему очень нравится эта игра.}", "清晨，一阵哐当声惊醒了整个营地。%skeleton%无助地在地上挣扎。看来昨晚有条流浪狗叼走了他的股骨。\n\n那条狗坐在树林边缘，嘴里叼着骨头，满怀期待地摇着尾巴。它显然很享受这场游戏。"),
			Image = "", List = [], Characters = [], Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Skeleton.getImagePath());
				this.Options = [{ Text = ::UndeadCurse.L("“After it!”", "«Догоняй!»", "“追上去！”"), function getResult( _event ) { return "Chase"; } }];
				if (_event.m.Meat != null)
					this.Options.push({ Text = ::UndeadCurse.L("Trade the dog a piece of meat for the bone.", "Выменять кость у пса на кусок мяса.", "拿一块肉跟狗换回骨头。"), function getResult( _event ) { return "Trade"; } });
				if (_event.m.Digger != null)
					this.Options.push({ Text = ::UndeadCurse.L("“%digger%, you're a gravedigger. Find him a replacement.”", "«%digger%, ты же могильщик. Найди ему замену».", "“%digger%，你是掘墓人。给他找根替代品。”"), function getResult( _event ) { return "Digger"; } });
			}
		});

		this.m.Screens.push({
			ID = "Chase",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%skeleton% gives chase on one leg. The dog is delighted. They run twice around the camp before the skeleton slams into a wagon at full tilt.\n\nIn the end the dog drops the bone on its own — apparently it has had its fun. %skeleton% puts himself back together.}", "[img]gfx/ui/events/event_26.png[/img]{%skeleton% бросается в погоню на одной ноге. Пёс в восторге. Они дважды оббегают лагерь, после чего скелет на полном ходу врезается в повозку.\n\nКость пёс в итоге бросает сам — видимо, наигрался. %skeleton% собирает себя обратно.}", "%skeleton%单腿蹦着追了上去。狗高兴极了。他们绕着营地跑了两圈，最后骷髅全速撞上了一辆马车。\n\n最终，狗自己放下了骨头——看来它已经玩够了。%skeleton%把自己重新拼好。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("At least the bone's back where it belongs.", "Зато кость на месте.", "至少骨头回到了该在的地方。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local injury = _event.m.Skeleton.addInjury(::Const.Injury.BluntBody);
				if (injury != null) this.List.push({ id = 10, icon = injury.getIcon(), text = _event.m.Skeleton.getName() + ::UndeadCurse.L(" gains ", " получает ", "受到了") + injury.getNameOnly() });
			}
		});

		this.m.Screens.push({
			ID = "Trade",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The dog values a piece of meat above a bone. The trade is fair: the dog carries off the meat, %skeleton% slots the bone back into place and stretches his leg with dignity.}", "[img]gfx/ui/events/event_26.png[/img]{Кусок мяса пёс оценивает выше кости. Обмен проходит честно: пёс уносит мясо, %skeleton% вставляет кость на место и с достоинством разминает ногу.}", "在狗眼里，一块肉比一根骨头更有价值。这笔交易很公平：狗叼走肉，%skeleton%把骨头装回原位，然后颇有尊严地伸了伸腿。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("The deal of the century.", "Сделка века.", "世纪交易。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local item = _event.m.Meat;
				local name = item.getName();
				try { local a = item.getAmount(); if (a <= 5) ::World.Assets.getStash().remove(item); else item.setAmount(a - 5); }
				catch (err) { ::World.Assets.getStash().remove(item); }
				this.List.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = ::UndeadCurse.L("Given to the dog: ", "Отдано псу: ", "交给狗的肉：") + name });
			}
		});

		this.m.Screens.push({
			ID = "Digger",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%digger% heads off to the nearest graveyard and returns by midday with a thighbone — someone else's, slightly longer than the original. %skeleton% fits it into place.\n\nNow he limps a little and seems to bow with every step. “It gives me a certain charm!” %skeleton% declares.}", "[img]gfx/ui/events/event_26.png[/img]{%digger% уходит на ближайшее кладбище и к обеду возвращается с бедренной костью — чужой, чуть длиннее родной. %skeleton% прилаживает её на место.\n\nТеперь он слегка прихрамывает и при каждом шаге будто кланяется. «Это придаёт мне особый шарм!», — заявляет %skeleton%.}", "%digger%前往最近的墓地，中午时带回一根股骨——那是别人的骨头，而且比原来稍长一些。%skeleton%把它装了回去。\n\n现在他走路有点跛，每走一步都像在鞠躬。“这让我更有魅力了！”%skeleton%宣称。"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Fits like a glove. Practically.", "Как влитая. Практически.", "简直严丝合缝。差不多吧。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				_event.m.Digger.improveMood(1.0, ::UndeadCurse.L("Made himself useful to the company", "Был полезен отряду", "为佣兵团派上了用场"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Digger));
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local skels = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
		if (skels.len() == 0) return;
		this.m.Skeleton = ::MSU.Array.rand(skels);
		this.m.Score = 5;
	}

	function onPrepare()
	{
		if (this.m.Skeleton == null) this.onUpdateScore();
		this.m.Meat = ::UndeadCurse.findStashItem(::UndeadCurse.Const.MeatItems);
		local d = ::UndeadCurse.getBrosWithBackground(["background.gravedigger"]);
		this.m.Digger = d.len() == 0 ? null : ::MSU.Array.rand(d);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Skeleton.getName()]);
		_vars.push(["digger", this.m.Digger != null ? this.m.Digger.getName() : ""]);
	}

	function onClear() { this.m.Skeleton = null; this.m.Digger = null; this.m.Meat = null; }
});
