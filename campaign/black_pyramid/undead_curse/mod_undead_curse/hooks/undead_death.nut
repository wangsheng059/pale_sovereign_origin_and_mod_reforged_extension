// Смерть некросаванта и мумии-брата — как у ванильного вампира (vampire.onDeath; мумия Black Pyramid наследует его):
// рассыпаются, на клетке остаётся кучка костей «bust_skeleton_vampire_dead» с осыпанием земли.
// Ванильный human.onDeath кладёт на клетку «<тело>_dead» без проверки, а у тел вампира и мумии таких картинок нет
// (decal = null → ошибка → смерть не доходит до конца, мертвец «остаётся стоять»). Поэтому перед смертью подставляем
// скелетные кисти, у которых «_dead» есть, а получившийся человеческий труп сразу заменяем кучкой костей.
// Всё остальное (заглушка павшего, статистика, труп для подъёма) делает обычный player.onDeath. Скелет — без изменений.
::UndeadCurse.MH.hook("scripts/entity/tactical/player", function(q) {
	q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
	{
		local flags = this.getFlags();
		local form = (this.getSkills().hasSkill("effects.uc_form") && flags.has(::UndeadCurse.Const.FlagForm)) ? flags.get(::UndeadCurse.Const.FlagForm) : "";
		local swap = form == "uc_form_necrosavant_effect" || form == "uc_form_mummy_effect";
		if (swap)
		{
			if (form == "uc_form_necrosavant_effect") this.m.BloodType = ::Const.BloodType.Ash;
			this.getSprite("body").setBrush("bust_skeleton_body_01");
			this.getSprite("head").setBrush("bust_skeleton_head");
			foreach (name in ["tattoo_head", "tattoo_body"])
				if (this.hasSprite(name)) this.getSprite(name).resetBrush();
		}

		__original(_killer, _skill, _tile, _fatalityType);

		if (!swap || _tile == null) return;
		try
		{
			_tile.clear(::Const.Tactical.DetailFlag.Corpse);
			local decal = _tile.spawnDetail("bust_skeleton_vampire_dead", ::Const.Tactical.DetailFlag.Corpse, ::Math.rand(0, 100) < 50, false);
			if (decal != null) { decal.Scale = 0.9; decal.setBrightness(0.9); }
			this.spawnTerrainDropdownEffect(_tile);
		}
		catch (err) { ::logWarning("[UC] смерть нежити: " + err); }
	}
});

// Мини-босс (чемпион) запоминает на трупе своё имя — поднятый из него скелет будет носить его.
::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
	{
		__original(_killer, _skill, _tile, _fatalityType);
		if (!this.m.IsMiniboss || _tile == null) return;
		local corpse = _tile.Properties.get("Corpse");
		// 修复：没有尸体的单位（如幽灵）这里拿到的是 false 而不是 null，原来会在下一行 "in" 时报 indexing bool with string 并致命崩溃。
		if (corpse == null || typeof corpse != "table") return;
		if ("UC_ChampionName" in corpse) corpse.UC_ChampionName = this.getName(); else corpse.UC_ChampionName <- this.getName();
	}
});
