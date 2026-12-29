this.champion_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {
		Duel = false,
		Value = 0
	},
	function create()
	{
		logInfo("creating champion trait");
		this.character_trait.create();
		this.m.ID = "trait.champion";
		this.m.Name = "冠军";
		this.m.Icon = "ui/traits/trait_icon_champion.png";
		this.m.IconMini = "champion_trait_mini";
		this.m.Description = "这个角色是一位著名的冠军，擅长决斗和单人战斗的大师。";
		this.m.Type = this.m.Type;
		this.m.Titles = [];
		this.m.Excluded = [];


		foreach (t in this.Const.CharacterTraits)
		{
			this.m.Excluded.push(t[0]);
		}
		this.m.Excluded.push("trait.destined");
	}

	function getTooltip()
	{
		local t = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 11,
				type = "hint",
				icon = "ui/icons/warning.png",
				text = "该角色在战斗中单独与敌人一对一作战时，会获得更高的近战技能与近战伤害加成"
			}
		];

		local extra = this.m.Duel ? "（在决斗中）" : "（独行）";
		if (this.m.Value > 0)
		{
			t.extend([
				{
					id = 10,
					type = "text",
					icon = "ui/icons/melee_skill.png",
					text = "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.Value + "[/color] 近战技能" + extra
				},
			]);
			t.extend([
				{
					id = 10,
					type = "text",
					icon = "ui/icons/regular_damage.png",
					text = "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.Value + "%[/color] 近战伤害" + extra
				}
			]);
		}
		return t;
	}

	function onUpdate( _properties )
	{
		if (!this.getContainer().getActor().isPlacedOnMap())
		{
			this.m.Duel = false;
			this.m.Value = 0;
			return;
		}
		this.m.Type = this.Const.SkillType.Trait | this.Const.SkillType.StatusEffect;

		local actor = this.getContainer().getActor();
		local myTile = actor.getTile();
		local numAlliesAdjacent = 0;
		local numOpponentsAdjacent = 0;

		// isDuel check
		for (local dir = 0; dir < 6; ++dir)
		{
			if (!myTile.hasNextTile(dir)) continue;

			local tile = myTile.getNextTile(dir);
			if (this.Math.abs(myTile.Level - tile.Level) > 1 || !tile.IsOccupiedByActor) continue;

			local e = tile.getEntity();
			if (e.isAlliedWith(actor))
			{
				++numAlliesAdjacent;
			}
			else
			{
				++numOpponentsAdjacent;
			}
		}

		this.m.Duel = (numOpponentsAdjacent == 1 && numAlliesAdjacent == 0);
		local isAlone = (numAlliesAdjacent == 0);

		if (this.m.Duel)
		{
			_properties.MeleeSkill += 10;
			_properties.MeleeDamageMult *= 1.1;
			this.m.Value = 10;
		}
		else if (isAlone)
		{
			_properties.MeleeSkill += 5;
			_properties.MeleeDamageMult *= 1.05;
			this.m.Value = 5;
		}
		else
		{
			this.m.Type = this.Const.SkillType.Trait;
			this.m.Value = 0;
		}
	}

	function onCombatFinished()
	{
		this.m.Type = this.Const.SkillType.Trait;
	}

});
