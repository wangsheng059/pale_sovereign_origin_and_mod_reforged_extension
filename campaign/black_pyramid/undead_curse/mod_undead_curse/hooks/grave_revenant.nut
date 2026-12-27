// ============================================================
// Undead Curse × Legacy: Graves — бой с восставшим из разграбленной могилы.
//
// Legacy решает, кто встаёт (50% на каждое тело в могиле), и зовёт
// ::LegacyGraves.PlunderFightHandler. Здесь — экран «Он встаёт», бой и итоги:
//   победа — снаряжение в луте, тела больше нет, поднять через AEON нельзя;
//   проигрыш/бегство/отступление до боя — павший возвращается в могилу со
//   снаряжением; позже его можно поднять через диск AEON или разрыть снова.
// Подключается из load.nut только при установленном Legacy.
// ============================================================

::UndeadCurse.RevenantCtx <- null;   // { Grave, Entries } текущего боя

::UndeadCurse.RevenantScript <- "scripts/entity/tactical/enemies/uc_grave_revenant";

::UndeadCurse.revenantNames <- function( _entries )
{
	local names = [];
	foreach (e in _entries) names.push(e.Name);
	local s = "";
	foreach (i, n in names)
	{
		if (i > 0) s += (i == names.len() - 1) ? ::UndeadCurse.L(" and ", " и ", "和") : ", ";
		s += n;
	}
	return s;
};

// Павшие возвращаются в могилу: снаряжение остаётся в записи (отвязываем от тела
// восставшего, чтобы его можно было снова надеть или забрать).
::UndeadCurse.returnRevenantsToGrave <- function( _entries )
{
	foreach (e in _entries)
		foreach (it in e.Gear) ::LegacyGraves.detachItem(it);
};

::UndeadCurse.startRevenantFight <- function( _event, _entries )
{
	local props = ::World.State.getLocalCombatProperties(::World.State.getPlayer().getPos());
	props.CombatID = "UCGraveRevenant";
	props.Music = ::Const.Music.UndeadTracks;
	props.Entities = [];

	local faction = ::World.FactionManager.getFactionOfType(::Const.FactionType.Undead).getID();
	local troopID = ("RR_SkeletonWarrior" in ::Const.EntityType) ? ::Const.EntityType.RR_SkeletonWarrior : ::Const.EntityType.SkeletonMedium;

	foreach (e in _entries)
	{
		props.Entities.push({
			ID = troopID,
			Variant = 0,
			Row = 0,
			Script = ::UndeadCurse.RevenantScript,
			Faction = faction,
			Name = e.Name,                     // его имя над ним
			Tag = e,
			Callback = function( _entity, _tag ) { _entity.uc_setupFromGrave(_tag); }
		});
	}

	_event.registerToShowAfterCombat("uc_revenant_victory", "uc_revenant_defeat");
	::World.State.startScriptedCombat(props, false, false, true);
};

if (("LegacyGraves" in ::getroottable()) && ("PlunderFightHandler" in ::LegacyGraves) && ("RiteScreens" in ::LegacyGraves))
{
	::LegacyGraves.PlunderFightHandler = function( _event, _grave, _entries )
	{
		::UndeadCurse.RevenantCtx = { Grave = _grave, Entries = _entries };
		return "uc_revenant_rise";
	};

	// Он встаёт.
	::LegacyGraves.RiteScreens.push({
		ID = "uc_revenant_rise",
		Text = "",
		Image = "",
		List = [],
		Characters = [],
		Options = [],
		function start( _event )
		{
			this.Characters = [];
			local ctx = ::UndeadCurse.RevenantCtx;
			local entries = ctx != null ? ctx.Entries : [];
			local names = ::UndeadCurse.revenantNames(entries);
			local many = entries.len() > 1;
			this.Text = _event.img() + (many
				? ::UndeadCurse.L(
					"A shovel strikes something hard — and the earth moves on its own. Bones climb out of the pit, wrapped in rotten leather and rust-eaten steel. You know these helmets. You know these swords. " + names + " stand before the company, and the empty sockets look straight at you.",
					"Лопата упирается во что-то твёрдое — и земля начинает шевелиться сама. Из ямы лезут кости в прогнившей коже и изъеденной ржавчиной стали. Эти шлемы вам знакомы. Эти мечи вам знакомы. " + names + " стоят перед отрядом, и пустые глазницы смотрят прямо на вас.",
					"铲子碰到了什么硬物——大地自己动了起来。白骨从坑里爬出，裹着腐烂的皮革和被锈蚀啃噬的钢铁。你认得这些头盔，认得这些剑。" + names + "站在战团面前，空洞的眼窝直直地盯着你们。")
				: ::UndeadCurse.L(
					"A shovel strikes something hard — and the earth moves on its own. Bones climb out of the pit, wrapped in rotten leather and rust-eaten steel. You know this helmet. You know this sword. " + names + " stands before the company, and the empty sockets look straight at you.",
					"Лопата упирается во что-то твёрдое — и земля начинает шевелиться сама. Из ямы лезут кости в прогнившей коже и изъеденной ржавчиной стали. Этот шлем вам знаком. Этот меч вам знаком. " + names + " стоит перед отрядом, и пустые глазницы смотрят прямо на вас.",
					"铲子碰到了什么硬物——大地自己动了起来。白骨从坑里爬出，裹着腐烂的皮革和被锈蚀啃噬的钢铁。你认得这顶头盔，认得这把剑。" + names + "站在战团面前，空洞的眼窝直直地盯着你们。"));
			// Настроение и то, что забрали тихо (другие тела братской могилы).
			this.List = _event.m.PlunderList;
			this.Options = [
				{
					Text = many ? ::UndeadCurse.L("Put them back in the ground!", "Уложить их обратно в землю!", "把他们重新埋回土里！")
					            : ::UndeadCurse.L("Put him back in the ground!", "Уложить его обратно в землю!", "把他重新埋回土里！"),
					function getResult( _event )
					{
						local ctx = ::UndeadCurse.RevenantCtx;
						if (ctx == null) return 0;
						::UndeadCurse.startRevenantFight(_event, ctx.Entries);
						return 0;
					}
				},
				{
					Text = ::UndeadCurse.L("Fall back! Leave the dead be!", "Отходим! Оставьте мёртвых в покое!", "撤退！别去惊扰死者！"),
					function getResult( _event )
					{
						local ctx = ::UndeadCurse.RevenantCtx;
						if (ctx != null) ::UndeadCurse.returnRevenantsToGrave(ctx.Entries);
						::UndeadCurse.RevenantCtx = null;
						return "uc_revenant_retreat";
					}
				}
			];
		}
	});

	::LegacyGraves.RiteScreens.push({
		ID = "uc_revenant_victory",
		Text = "",
		Image = "",
		List = [],
		Characters = [],
		Options = [],
		function start( _event )
		{
			this.List = [];
			this.Characters = [];
			local ctx = ::UndeadCurse.RevenantCtx;
			local entries = ctx != null ? ctx.Entries : [];
			foreach (e in entries)
			{
				// снаряжение уже в луте боя
				e.Gear = [];
				e.Plundered = true;
				e.BodyState = 2;     // тела больше нет
				e.Sheet = null;      // поднять через AEON нельзя
			}
			local many = entries.len() > 1;
			this.Text = _event.img() + (many
				? ::UndeadCurse.L(
					"The last skull cracks under a boot. The bones lie still now, for good. What they carried is yours again — and nobody says aloud what everyone is thinking.",
					"Последний череп трескается под сапогом. Теперь кости лежат смирно — насовсем. То, что они носили, снова ваше, и никто не говорит вслух того, о чём думают все.",
					"最后一颗头骨在靴底下碎裂。白骨终于安静下来，这回是永远。它们带着的东西重新归你们所有——没有人把心里所想说出口。")
				: ::UndeadCurse.L(
					"The skull cracks under a boot. The bones lie still now, for good. What he carried is yours again — and nobody says aloud what everyone is thinking.",
					"Череп трескается под сапогом. Теперь кости лежат смирно — насовсем. То, что он носил, снова ваше, и никто не говорит вслух того, о чём думают все.",
					"头骨在靴底下碎裂。白骨终于安静下来，这回是永远。他带着的东西重新归你们所有——没有人把心里所想说出口。"));
			::UndeadCurse.RevenantCtx = null;
			this.Options = [{
				Text = ::UndeadCurse.L("Rest now. For real this time.", "Покойся. Теперь уже по-настоящему.", "安息吧。这一次是真的。"),
				function getResult( _event ) { return 0; }
			}];
		}
	});

	::LegacyGraves.RiteScreens.push({
		ID = "uc_revenant_defeat",
		Text = "",
		Image = "",
		List = [],
		Characters = [],
		Options = [],
		function start( _event )
		{
			this.List = [];
			this.Characters = [];
			local ctx = ::UndeadCurse.RevenantCtx;
			if (ctx != null) ::UndeadCurse.returnRevenantsToGrave(ctx.Entries);
			::UndeadCurse.RevenantCtx = null;
			this.Text = _event.img() + ::UndeadCurse.L(
				"When the company finally breaks away, the dead do not follow. They walk back to the pit and lie down in it, as if nothing happened, together with everything they carried. The earth closes over them by itself.",
				"Когда отряд наконец отрывается, мёртвые не преследуют. Они возвращаются к яме и ложатся в неё, будто ничего не было, — вместе со всем, что на них было. Земля смыкается над ними сама.",
				"战团终于脱身时，死者并没有追来。它们走回坑边躺了下去，仿佛什么都没发生过，连同身上的一切。泥土自行合拢，将它们掩埋。");
			this.Options = [{
				Text = ::UndeadCurse.L("We'll be back.", "Мы ещё вернёмся.", "我们还会回来的。"),
				function getResult( _event ) { return 0; }
			}];
		}
	});

	::LegacyGraves.RiteScreens.push({
		ID = "uc_revenant_retreat",
		Text = "",
		Image = "",
		List = [],
		Characters = [],
		Options = [],
		function start( _event )
		{
			this.List = [];
			this.Characters = [];
			this.Text = _event.img() + ::UndeadCurse.L(
				"The company backs away. The dead stand at the edge of the pit for a long while, then lie back down. The earth closes over them by itself.",
				"Отряд пятится назад. Мёртвые долго стоят у края ямы, потом ложатся обратно. Земля смыкается над ними сама.",
				"战团向后退去。死者在坑边站了许久，然后重新躺下。泥土自行合拢，将它们掩埋。");
			this.Options = [{
				Text = ::UndeadCurse.L("Let's go.", "Уходим.", "走吧。"),
				function getResult( _event ) { return 0; }
			}];
		}
	});
}
