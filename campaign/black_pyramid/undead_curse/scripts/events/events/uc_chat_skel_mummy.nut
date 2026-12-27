// Разговор нежити: «Старые кости».
this.uc_chat_skel_mummy <- this.inherit("scripts/events/event", {
	m = { A = null, B = null, C = null, L = null },
	function create()
	{
		this.m.ID = "event.uc_chat_skel_mummy";
		this.m.Title = ::UndeadCurse.L("Old Bones", "Старые кости", "老骨头");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{By the fire, %skeleton% works his shoulder with a creak.\n\n%skeleton%: “Saints preserve us, my joints creak worse than the gates of a besieged castle.”\n%mummy%: “Nothing of mine creaks.”\n%skeleton%: “No, but you stink of resin.”\n%mummy%: “Resin and linen. A noble scent. You don't even have a smell left.”\n%skeleton%: “But I'm light. You try charging in those rags of yours.”\n%mummy%: “I don't need to run. The enemy comes to me.”\n%skeleton%: “Ha! You come unwound in a fight like a weaver's ball of yarn. Don't think I've forgotten picking your underpants off the bushes after the last battle.”\n%mummy%: “Those weren't underpants. Those were funeral shrouds. Sacred ones, I'll have you know.”\n%skeleton%: “Sacred underpants, then.”\n%mummy%: “You... you rib rack! Grow some meat on you before you open your mouth... And how do you even talk without a tongue?”\n%skeleton%: “There's a trick to it... Hold your tongue, mummy! I'll have you know I shed blood for my homeland! Well — I shed it until it ran out completely. And then there was nothing left to shed.”\n\n%living% chokes on his stew.}", "[img]gfx/ui/events/event_26.png[/img]{У костра %skeleton% со скрипом разминает плечо.\n\n%skeleton%: «Святые угодники, мои суставы скрипят хуже, чем ворота осаждённого замка».\n%mummy%: «А у меня вот ничего не скрипит».\n%skeleton%: «Зато от тебя воняет смолой».\n%mummy%: «Смолой и бинтами. Благородный запах. А от тебя даже запаха не осталось».\n%skeleton%: «Зато я лёгкий. Попробуй-ка в своём тряпье побеги в атаку».\n%mummy%: «А мне не нужно бегать. Враги сами ко мне приходят».\n%skeleton%: «Ха! Да ты в бою разматываешься, как клубок у ткача. Что я не помню, как после прошлого боя снимал с кустов твои подштанники».\n%mummy%: «Это были не подштанники. Это погребальные пелены. Священные, между прочим».\n%skeleton%: «Священные подштанники, значит».\n%mummy%: «Ты... вешалка для рёбер! Нарасти хоть кусок мяса, прежде чем что-то говорить... И как вообще ты говоришь что-то без языка?».\n%skeleton%: «Есть один фокус... Попридержи язык, мумия! Я, между прочим, за родину кровь проливал! Ну, то есть проливал, пока она не закончилась полностью. И проливать стало уже нечего».\n\n%living% давится похлёбкой.}", "[img]gfx/ui/events/event_26.png[/img]{篝火旁，%skeleton%咔咔作响地活动着肩膀。\n\n%skeleton%：「圣灵保佑，我这关节响得比被围城堡的大门还厉害。」\n%mummy%：「我的关节可一点也不响。」\n%skeleton%：「可你身上有股树脂味。」\n%mummy%：「树脂和亚麻布的味道，多么高贵。你连气味都没剩下了。」\n%skeleton%：「至少我轻便。你倒是穿着那堆破布冲锋试试。」\n%mummy%：「我不需要跑，敌人自会来找我。」\n%skeleton%：「哈！你一打起来就像织工手里的毛线团，散得到处都是。别以为我忘了上次战斗后，还得把你挂在灌木上的裤衩捡回来。」\n%mummy%：「那不是裤衩，是裹尸布！而且是神圣的裹尸布。」\n%skeleton%：「哦，神圣的裤衩。」\n%mummy%：「你这副排骨架子！长点肉再开口说话……还有，你没有舌头到底是怎么说话的？」\n%skeleton%：「这可是有诀窍的……闭上你的嘴，木乃伊！我当年可是为祖国流过血的！嗯，直到血全流光了为止。后来就没什么可流的了。」\n\n%living%被炖汤呛得直咳嗽。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“Enough chatter, both of you.”", "«Хватит болтать, оба».", "「你们两个都别吵了。」"), function getResult( _event ) { return "R0"; } },
				{ Text = ::UndeadCurse.L("Throw another log on the fire and keep listening.", "Подкинуть дров в костёр и слушать дальше.", "再添一根柴，继续听他们斗嘴。"), function getResult( _event ) { return "R1"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.A.getImagePath());
				this.Characters.push(_event.m.B.getImagePath());
			}
		});
		this.m.Screens.push({
			ID = "R0",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The dead go off to opposite ends of the camp, muttering under their breath. You can hear %skeleton% creaking in the dark.}", "[img]gfx/ui/events/event_26.png[/img]{Мертвецы расходятся по разным концам лагеря, бормоча что-то себе под нос. Слышно, как %skeleton% скрипит в темноте.}", "[img]gfx/ui/events/event_26.png[/img]{两个亡者嘟囔着走向营地两端。黑暗中仍能听见%skeleton%全身吱呀作响。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{

			}
		});
		this.m.Screens.push({
			ID = "R1",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The squabble drags on deep into the night. Half the company gathers around and places bets. No winner is ever declared, but %living% says he'll remember the words “sacred underpants” for the rest of his life.}", "[img]gfx/ui/events/event_26.png[/img]{Перебранка тянется до глубокой ночи. Половина отряда собирается вокруг и делает ставки. Победителя так и не выявили, но %living% говорит, что фразу «священные подштанники» он запомнит до конца жизни.}", "[img]gfx/ui/events/event_26.png[/img]{争吵一直持续到深夜。半数队员围过来下注。最终谁也没能分出胜负，但%living%表示，这辈子都忘不了「神圣的裤衩」这几个字。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("Moving on.", "Дальше.", "继续。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				::UndeadCurse.moodAll(::UndeadCurse.getLivingBros(), this, 0.25, ::UndeadCurse.L("Lost sleep listening to the dead squabble", "Не выспался, слушая перебранку мертвецов", "听亡者争吵，害得大家没睡好觉"), 3);
			}
		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local a = ::UndeadCurse.getFormBros("uc_form_skeleton_effect");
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
		_vars.push(["skeleton", this.m.A.getName()]);
		_vars.push(["mummy", this.m.B.getName()]);
		_vars.push(["living", this.m.L.getName()]);
	}

	function onClear() { this.m.A = null; this.m.B = null; this.m.C = null; this.m.L = null; }
});
