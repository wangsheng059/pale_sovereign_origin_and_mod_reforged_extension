// Событие заражения. Кризис нежити, брат укушен некросавантом 1–2 дня назад.
this.uc_sanguine_affliction_event <- this.inherit("scripts/events/event", {
	m = {
		Bitten = null,
		Holy = null,   // монах или флагеллянт для ритуала, если есть
	},

	function create()
	{
		this.m.ID = "event.uc_sanguine_affliction";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("A Bite That Will Not Heal", "Укус, который не заживает", "无法愈合的咬伤");

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The fight with the necrosavants is over, but %bitten% still hasn't come back to himself. The bites on his neck and wrist won't close: the edges of the wounds have turned black, and thick, dark blood that smells of earth seeps out of them.\n\nHe sits by the fire, breathing heavily. %bitten% stares into the dying embers as if he were somewhere far away.\n\n“I can hear them, captain,” he whispers. “Out there, in the dark. They're calling me...”}", "[img]gfx/ui/events/event_26.png[/img]{Бой с некросавантами закончился, но %bitten% так и не пришёл в себя. Укусы на его шее и запястье не затягиваются: края раны почернели, и из неё сочится густая тёмная кровь, пахнущая землёй.\n\nОн сидит у костра и тяжело дышит. %bitten% смотрит на догорающие угли, словно находится где-то далеко.\n\n«Я слышу их, капитан, — шепчет он. — Там, в темноте. Они зовут меня...»}", "与血族亡灵的战斗已经结束，但%bitten%仍然神志恍惚。他脖子和手腕上的咬伤迟迟无法愈合：伤口边缘已经发黑，浓稠的暗色血液不断渗出，散发着泥土般的气味。\n\n他坐在篝火旁，呼吸沉重，目光凝视着逐渐熄灭的余烬，仿佛心神早已飘到了远方。\n\n“我能听见他们，队长。”他低声说道，“就在外面的黑暗里。他们在呼唤我……”"),
			Image = "",
			List = [],
			Characters = [],
			Options = [],
			function start( _event )
			{
				this.Characters.push(_event.m.Bitten.getImagePath());
				this.Options = [{
					Text = ::UndeadCurse.L("Try to calm him.", "Попытаться успокоить его.", "试着安抚他。"),
					function getResult( _event ) { return "B"; }
				}];

				if (_event.m.Holy != null)
				{
					this.Options.push({
						Text = ::UndeadCurse.L("%holy% will cauterize the wounds and perform a holy rite.", "%holy% прижжёт раны и проведёт священный ритуал.", "让%holy%灼烧伤口，并举行神圣仪式。"),
						function getResult( _event ) { return "C"; }
					});
				}
				else if (::World.Assets.getMedicine() >= ::UndeadCurse.Const.RitualMedicineCost)
				{
					this.Options.push({
						Text = ::UndeadCurse.L("Cauterize the wounds and perform a rite (", "Прижечь раны и провести ритуал (", "灼烧伤口并举行仪式（") + ::UndeadCurse.Const.RitualMedicineCost + ::UndeadCurse.L(" medicine).", " медикаментов).", "份医疗物资）。"),
						function getResult( _event ) { return "C"; }
					});
				}

				this.Options.push({
					Text = ::UndeadCurse.L("Cast the infected man out of the company.", "Изгнать заражённого из отряда.", "将这名感染者逐出佣兵团。"),
					function getResult( _event ) { return "D"; }
				});
			}
		});

		this.m.Screens.push({
			ID = "B",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{You sit down beside him and think over what has happened. Then you tell him that %companyname% doesn't abandon its own — for better or for worse. %bitten% raises his eyes to you, and for a moment something alien and hungry flares deep within them. He forces it down and nods.\n\nBy morning his breathing has steadied. The wounds still haven't healed, but they no longer bleed. The men eye him sidelong and keep their distance.}", "[img]gfx/ui/events/event_26.png[/img]{Ты садишься рядом. Думаешь над тем, что произошло. После ты говоришь, что отряд %companyname% своих не бросает — к добру или к худу. %bitten% поднимает на тебя глаза, и в их глубине на миг вспыхивает что-то чужое, голодное. Он подавляет это в себе и кивает.\n\nК утру его дыхание выравнивается. Раны так и не зажили, но кровь больше не сочится. Братья косятся на него и стараются держаться подальше.}", "你在他身边坐下，仔细回想着发生的一切。随后你告诉他，%companyname%绝不会抛弃自己的同伴，无论境况好坏。%bitten%抬头看向你，他眼底一度闪过某种陌生而贪婪的光芒，但他强行压下了那股冲动，点了点头。\n\n到了清晨，他的呼吸终于平稳下来。伤口依旧没有愈合，却不再流血。其他人用戒备的目光偷偷打量他，并刻意与他保持距离。"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("We'll see where this leads.", "Посмотрим, что из этого выйдет.", "看看事情最终会变成什么样吧。"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event )
			{
				local bitten = _event.m.Bitten;
				this.Characters.push(bitten.getImagePath());

				local trait = ::new("scripts/skills/traits/uc_sanguine_affliction_trait");
				bitten.getSkills().add(trait);
				local perk = ::Const.Perks.findById("perk.uc_living_dead");
				this.List.push({ id = 10, icon = perk.Icon, text = bitten.getName() + ::UndeadCurse.L(" gains ", " получает ", "获得了") + perk.Name });

				foreach (bro in ::World.getPlayerRoster().getAll())
				{
					if (bro.getID() == bitten.getID()) continue;
					local bg = bro.getBackground().getID();
					if (bg != "background.monk" && bg != "background.paladin") continue;
					bro.worsenMood(1.0, ::UndeadCurse.L("We are keeping a monster among us", "Мы держим среди нас чудовище", "我们竟把怪物留在身边"));
					this.List.push({ id = 10, icon = ::Const.MoodStateIcon[bro.getMoodState()],
						text = bro.getName() + ::Const.MoodStateEvent[bro.getMoodState()] });
				}
			}
		});

		this.m.Screens.push({
			ID = "C",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{The red-hot iron hisses as it touches the blackened edges of the wound. %bitten% screams loud enough to be heard for miles around, then goes limp. Prayers are read over him until dawn.\n\nWhen the sun rises, that hungry gleam is gone from his eyes. Only pain remains — ordinary, human pain.}", "[img]gfx/ui/events/event_26.png[/img]{Раскалённое железо шипит, касаясь почерневших краёв раны. %bitten% кричит так, что слышно на всю округу, а потом обмякает. Над ним читают молитвы до самого рассвета.\n\nКогда солнце встаёт, в его глазах больше нет того голодного блеска. Только боль — обычная, человеческая.}", "烧红的铁器碰到发黑的伤口边缘，发出嘶嘶声。%bitten%发出撕心裂肺的惨叫，声音传出很远，随后便瘫软下来。人们围着他诵读祷文，一直持续到天亮。\n\n太阳升起时，他眼中那种饥渴的光芒已经消失，只剩下痛苦——普通人类的痛苦。"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("The curse has receded.", "Проклятие отступило.", "诅咒已经消退。"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event )
			{
				local bitten = _event.m.Bitten;
				this.Characters.push(bitten.getImagePath());

				if (_event.m.Holy == null)
				{
					::World.Assets.addMedicine(-::UndeadCurse.Const.RitualMedicineCost);
					this.List.push({ id = 10, icon = "ui/icons/asset_medicine.png",
						text = ::UndeadCurse.L("You spend [color=", "Потрачено [color=", "花费[color=") + ::Const.UI.Color.NegativeValue + "]" + ::UndeadCurse.Const.RitualMedicineCost + ::UndeadCurse.L("[/color] medicine", "[/color] медикаментов", "[/color]份医疗物资") });
				}

				local injury = ::Math.rand(1, 100) <= 50 ? bitten.addInjury(::Const.Injury.Burning) : null;
				if (injury != null)
				{
					this.List.push({ id = 10, icon = injury.getIcon(), text = bitten.getName() + ::UndeadCurse.L(" gains ", " получает ", "获得了") + injury.getNameOnly() });
				}
				else
				{
					local lost = ::Math.floor(bitten.getHitpoints() * 0.5);
					bitten.setHitpoints(::Math.max(1, bitten.getHitpoints() - lost));
					this.List.push({ id = 10, icon = "ui/icons/days_wounded.png",
						text = bitten.getName() + ::UndeadCurse.L(" loses [color=", " теряет [color=", "失去[color=") + ::Const.UI.Color.NegativeValue + "]" + lost + ::UndeadCurse.L("[/color] hitpoints", "[/color] здоровья", "[/color]点生命值") });
				}
			}
		});

		this.m.Screens.push({
			ID = "D",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{You discuss it among a few of the men. It seems %bitten% is infected, and nothing can be done for him anymore. You look at your people. The decision is made without words.\n\n%bitten% doesn't argue. He silently gathers his things, leaves his weapons by the fire and walks off into the dark, toward whatever is calling him.\n\nNo one watches him go. When his footsteps fade, the fire seems somehow brighter.}", "[img]gfx/ui/events/event_26.png[/img]{Вы обсуждаете это в своём маленьком кругу. Похоже, %bitten% заражён, и ему уже никак не помочь. Вы смотрите на своих людей. Решение принято без слов.\n\n%bitten% не спорит. Он молча собирает свои вещи, оставляет у костра оружие и уходит в темноту, туда, откуда его зовут.\n\nНикто не смотрит ему вслед. Когда шаги затихают, у костра становится как будто светлее.}", "你和几名队员私下商量此事。看来%bitten%已经受到感染，再也无药可救。你环视自己的队伍，所有人都明白了彼此的意思，无须多言，决定就此作出。\n\n%bitten%没有争辩。他默默收拾好自己的东西，把武器留在篝火旁，随后走入黑暗，朝着那个正在呼唤他的未知存在而去。\n\n没有人目送他离开。等他的脚步声渐渐远去，篝火似乎反而变得更明亮了。"),
			Image = "",
			List = [],
			Characters = [],
			Options = [{
				Text = ::UndeadCurse.L("It's better for everyone.", "Так будет лучше для всех.", "这样对所有人都好。"),
				function getResult( _event ) { return 0; }
			}],
			function start( _event )
			{
				local bitten = _event.m.Bitten;
				this.Characters.push(bitten.getImagePath());
				this.List.push({ id = 13, icon = "ui/icons/kills.png", text = bitten.getName() + ::UndeadCurse.L(" leaves the company", " покидает отряд", "离开了佣兵团") });

				bitten.getItems().transferToStash(::World.Assets.getStash());
				// Legacy (рейтинг бойцов): причина ухода — «Изгнан как заражённый», а не просто «Ушёл».
				// Legacy читает ::CareerStats.PendingDeparture в своём хуке roster.remove(). Без Legacy — ничего.
				try { if ("CareerStats" in ::getroottable() && "PendingDeparture" in ::CareerStats) ::CareerStats.PendingDeparture = "Banished"; } catch (err) {}
				::World.getPlayerRoster().remove(bitten);

				foreach (bro in ::World.getPlayerRoster().getAll())
					bro.improveMood(0.5, ::UndeadCurse.L("The company is rid of the taint", "Отряд избавился от скверны", "佣兵团终于摆脱了这份污秽"));
				this.List.push({ id = 10, icon = "ui/icons/special.png", text = ::UndeadCurse.L("The company breathed a sigh of relief", "Отряд вздохнул с облегчением", "全队终于松了一口气") });
			}
		});
	}

	function findBitten()
	{
		local today = ::World.getTime().Days;
		local candidates = [];
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (::LocalBlackPyramid.isPaleBrother(bro)) continue;
			local flags = bro.getFlags();
			if (!flags.has(::UndeadCurse.Const.FlagBittenDay)) continue;
			if (bro.getSkills().hasSkill("trait.uc_sanguine_affliction"))
			{
				if (::UndeadCurse.Const.DebugCurseLog)
					::logInfo("[UC curse] findBitten: " + bro.getName() + " уже заражён (trait) -> пропуск");
				continue;
			}
			// В тот же день (0) или на следующий, если бой перевалил за полночь.
			local days = today - flags.getAsInt(::UndeadCurse.Const.FlagBittenDay);
			if (days < 0 || days > 1)
			{
				if (::UndeadCurse.Const.DebugCurseLog)
					::logInfo("[UC curse] findBitten: " + bro.getName() + " укус был " + days + " дн. назад (окно 0-1) -> пропуск");
				continue;
			}
			// Рану на бойце БОЛЬШЕ НЕ требуем. Флаг укуса (FlagBittenDay) ставится только при
			// реальной травме от вампира, а временная травма часто заживает за день — из-за
			// чего прежняя проверка hasFreshWound рубила кандидата и событие не приходило.
			// День укуса (0-1) — достаточное и надёжное условие.
			if (::UndeadCurse.Const.DebugCurseLog)
				::logInfo("[UC curse] findBitten: КАНДИДАТ " + bro.getName() + " (укус " + days
					+ " дн. назад; рана-ещё-на-месте=" + this.hasFreshWound(bro) + " — не требуется)");
			candidates.push(bro);
		}
		if (::UndeadCurse.Const.DebugCurseLog)
			::logInfo("[UC curse] findBitten: подходящих кандидатов = " + candidates.len());
		return candidates.len() == 0 ? null : ::MSU.Array.rand(candidates);
	}

	// Гейт редкости: одно событие заражения за кризис нежити, сколько бы ни было укусов.
	// Флаг снимается, когда кризис заканчивается, — следующий кризис снова даёт шанс.
	// Свежая рана от вампира: временная травма ещё на брате или он выжил с новым увечьем.
	function hasFreshWound( _bro )
	{
		local flags = _bro.getFlags();
		if (flags.has(::UndeadCurse.Const.FlagBiteInjury) && _bro.getSkills().hasSkill(flags.get(::UndeadCurse.Const.FlagBiteInjury)))
			return true;
		if (flags.has(::UndeadCurse.Const.FlagBitePermCount)
			&& _bro.getSkills().query(::Const.SkillType.PermanentInjury).len() > flags.getAsInt(::UndeadCurse.Const.FlagBitePermCount))
			return true;
		return false;
	}

	function isValid()
	{
		if (!::World.FactionManager.isUndeadScourge())
		{
			// Не логируем: проверяется постоянно вне кризиса, забьёт log.html.
			if (::World.Flags.has(::UndeadCurse.Const.FlagCrisisInfectionUsed))
				::World.Flags.remove(::UndeadCurse.Const.FlagCrisisInfectionUsed);
			return false;
		}
		if (::World.Flags.has(::UndeadCurse.Const.FlagCrisisInfectionUsed))
		{
			if (::UndeadCurse.Const.DebugCurseLog)
				::logInfo("[UC curse] isValid=НЕТ: заражение уже разыграно в этом кризисе (FlagCrisisInfectionUsed)");
			return false;
		}
		local b = this.findBitten();
		if (::UndeadCurse.Const.DebugCurseLog)
			::logInfo("[UC curse] isValid=" + (b != null ? ("ДА -> кандидат " + b.getName()) : "НЕТ: укушенных в окне 0-1 дн. нет"));
		return b != null;
	}

	function onPrepare()
	{
		// Назначенное событие (через 18–25 ч после боя): брат уже выбран, проверки
		// раны и кризиса были сразу после боя. Иначе (отладочная клавиша) — как раньше.
		if (::UndeadCurse.CurseDueBro != null)
			this.m.Bitten = ::UndeadCurse.CurseDueBro;
		else
			this.m.Bitten = this.findBitten();
		if (this.m.Bitten == null) return;
		// Один укус — одно событие, чем бы оно ни кончилось.
		this.m.Bitten.getFlags().remove(::UndeadCurse.Const.FlagBittenDay);
		if (this.m.Bitten.getFlags().has(::UndeadCurse.Const.FlagBiteInjury)) this.m.Bitten.getFlags().remove(::UndeadCurse.Const.FlagBiteInjury);
		if (this.m.Bitten.getFlags().has(::UndeadCurse.Const.FlagBitePermCount)) this.m.Bitten.getFlags().remove(::UndeadCurse.Const.FlagBitePermCount);
		::World.Flags.set(::UndeadCurse.Const.FlagCrisisInfectionUsed, true);

		local holy = [];
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (bro.getID() == this.m.Bitten.getID()) continue;
			local bg = bro.getBackground().getID();
			if (bg == "background.monk" || bg == "background.flagellant") holy.push(bro);
		}
		this.m.Holy = holy.len() == 0 ? null : ::MSU.Array.rand(holy);
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["bitten", this.m.Bitten != null ? this.m.Bitten.getName() : ""]);
		_vars.push(["holy", this.m.Holy != null ? this.m.Holy.getName() : ""]);
	}

	function onClear()
	{
		this.m.Bitten = null;
		this.m.Holy = null;
	}
});
