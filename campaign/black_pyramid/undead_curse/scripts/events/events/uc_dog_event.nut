// «Пёс против»: боевой пёс воет на мертвеца всю ночь.
this.uc_dog_event <- this.inherit("scripts/events/event", {
	m = { Undead = null, Dog = null, Meat = null },

	function create()
	{
		this.m.ID = "event.uc_dog";
		this.m.Title = ::UndeadCurse.L("The Dog Objects", "Пёс против", "狗不乐意");
		this.m.Cooldown = 50.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{For the third night running, the company's dog howls at %undead%. Hackles raised, tail tucked — and a howl that fills the whole forest. Nobody sleeps.\n\n%undead% sits by the fire and pretends it has nothing to do with him. The dog looks ready to lunge at any moment...}", "[img]gfx/ui/events/event_26.png[/img]{Третью ночь подряд пёс отряда воет на %undead%. Шерсть дыбом, хвост поджат — и вой на весь лес. Никто не спит.\n\n%undead% сидит у костра и делает вид, что его это не касается. Пёс вот-вот бросится на него...}", "[img]gfx/ui/events/event_26.png[/img]{已经连续第三个夜晚，佣兵团的狗都在冲着%undead%嚎叫。它浑身炸毛、夹着尾巴，嚎声响彻整片森林，谁也睡不着。\n\n%undead%坐在篝火旁，假装这一切与自己无关。那条狗随时都像要扑上去一样……}"),
			Image = "", List = [], Characters = [],
			Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Undead.getImagePath());
				this.Options = [{ Text = ::UndeadCurse.L("Give the dog to the peasants in the nearest village.", "Отдать пса крестьянам в ближайшей деревне.", "把狗送给最近村庄的农民。"), function getResult( _event ) { return "GiveAway"; } }];
				if (_event.m.Meat != null)   // только если в обозе есть мясо
					this.Options.push({ Text = ::UndeadCurse.L("“Bribe the dog with meat.”", "«Подкупи пса мясом.»", "“用肉贿赂这条狗。”"), function getResult( _event ) { return "Bribe"; } });
				this.Options.push({ Text = ::UndeadCurse.L("“They'll get used to it.”", "«Привыкнут.»", "“他们会习惯的。”"), function getResult( _event ) { return "Endure"; } });
			}
		});

		this.m.Screens.push({
			ID = "GiveAway",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The dog is led out of camp and handed over to the peasants. It looks back the whole way, searching for %undead%.}", "[img]gfx/ui/events/event_26.png[/img]{Пса уводят из лагеря и отдают крестьянам. Он оглядывается всю дорогу, ищет взглядом %undead%.}", "[img]gfx/ui/events/event_26.png[/img]{狗被牵出营地，交给了农民。一路上，它始终回头张望，似乎还在寻找%undead%的身影。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Silence at last.", "Наконец тишина.", "终于安静了。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local dog = _event.m.Dog;
				this.List.push({ id = 10, icon = "ui/items/" + dog.Item.getIcon(), text = ::UndeadCurse.L("Given away: ", "Отдан: ", "已送走：") + dog.Item.getName() });
				if (dog.Bro != null) dog.Bro.getItems().unequip(dog.Item);
				else ::World.Assets.getStash().remove(dog.Item);
			}
		});

		this.m.Screens.push({
			ID = "Bribe",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{For a week %undead% feeds the dog meat from the stores — the best cuts he can find. At first the dog growls, then it takes the meat warily, and after a while it starts wagging its tail. Now it follows %undead% everywhere and sleeps at his feet.\n\nThe company's cook counts the supplies and grumbles, but everyone sleeps soundly.}", "[img]gfx/ui/events/event_26.png[/img]{%undead% неделю подкармливает пса мясом из обоза — лучшими кусками, какие только находит. Пёс сначала рычит, потом осторожно берёт, а через некоторое время виляет хвостом. Теперь он ходит за %undead% по пятам и спит у его ног.\n\nПовар отряда пересчитывает припасы и ворчит, но все спят спокойно.}", "[img]gfx/ui/events/event_26.png[/img]{整整一周，%undead%都从辎重里拿肉喂狗，而且专挑能找到的最好部位。起初狗还会低吼，后来它开始谨慎地接过肉；又过了一阵，它终于摇起了尾巴。现在它走到哪儿都跟着%undead%，晚上还睡在他的脚边。\n\n佣兵团的厨子清点着物资，嘴里不停抱怨，但总算人人都能睡个安稳觉了。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("A friendship needs tending.", "Дружбу нужно поддерживать.", "友谊需要用心维系。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local item = _event.m.Meat;
				local name = item.getName();
				local lost = 10;
				try
				{
					local amount = item.getAmount();
					lost = ::Math.min(10, amount);
					if (amount <= 10) ::World.Assets.getStash().remove(item);
					else item.setAmount(amount - 10);
				}
				catch (err) { ::World.Assets.getStash().remove(item); }
				this.List.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = ::UndeadCurse.L("Fed to the dog: ", "Скормлено псу: ", "喂给狗的肉：") + name + " (" + lost + ")" });
				_event.m.Undead.improveMood(1.0, ::UndeadCurse.L("Made friends with the dog", "Подружился с псом", "和狗交上了朋友"));
				this.List.push(::UndeadCurse.moodLine(_event.m.Undead));
			}
		});

		this.m.Screens.push({
			ID = "Endure",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{They don't get used to it. The dog howls without letup, and the whole company greets each morning with red eyes.}", "[img]gfx/ui/events/event_26.png[/img]{Не привыкают. Пёс воет не унимаясь, и все в отряде встречают новое утро с красными глазами.}", "[img]gfx/ui/events/event_26.png[/img]{他们根本没有习惯。那条狗不知疲倦地嚎叫，整个佣兵团每天早晨都顶着一双双通红的眼睛起床。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("They'll get used to it eventually.", "Когда-нибудь привыкнут.", "他们总有一天会习惯的。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, -0.5, ::UndeadCurse.L("The dog howled all night", "Пёс выл всю ночь", "那条狗嚎了一整夜"), 4);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local undead = ::UndeadCurse.getFormBros();
		if (undead.len() == 0) return;
		local dog = ::UndeadCurse.findWardog();
		if (dog == null) return;
		this.m.Undead = ::MSU.Array.rand(undead);
		this.m.Dog = dog;
		this.m.Score = 6;
	}

	function onPrepare()
	{
		if (this.m.Undead == null) this.onUpdateScore();
		this.m.Meat = ::UndeadCurse.findStashItem(::UndeadCurse.Const.MeatItems);
	}
	function onPrepareVariables( _vars ) { _vars.push(["undead", this.m.Undead.getName()]); }
	function onClear() { this.m.Undead = null; this.m.Dog = null; this.m.Meat = null; }
});
