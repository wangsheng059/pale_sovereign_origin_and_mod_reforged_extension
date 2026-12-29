::NorthMod.Utils <-{

	function stringSplit(sourceString, delimiter)
	{
		local leftover = sourceString;
		local results = [];
		while(true)
		{
			local index = leftover.find(delimiter);
			if (index == null) {
				results.push(leftover);
				break;
			}
			local leftSide = leftover.slice(0, index);
			results.push(leftSide);
			leftover = leftover.slice(index + delimiter.len());
		}
		return results;
	}

	function stringReplace( sourceString, textToReplace, replacementText )
	{
		local strings = this.stringSplit(sourceString, textToReplace);
		local result = strings[0];
		if(strings.len() == 1)
		{
			return result;
		}

		for (local i = 1; i < strings.len(); i++) {
			 result += replacementText + strings[i];

		}
		return result;
	}

	function scorePicker(scores)
	{
		this.logInfo("executing score picker");
		local totalScore = 0;
		for (local i = 0; i < scores.len(); i++)
		{
			totalScore += scores[i];
		}

		if (totalScore > 0)
		{
			local r = this.Math.rand(1, totalScore);
			this.logInfo("score picked:" + r + ":" +totalScore);
			for (local i = 0; i < scores.len(); i++) {
				this.logInfo("scores[" + i + "](" + r +") <= "+ scores[i]);
				if (scores[i] > 0 && r <= scores[i])
				{
					return i;
				}
				r = r - scores[i];
			}
		}
		return null;
	}

	function guaranteedTalents(bro, talent, number)
	{

		local talents = bro.getTalents();
		if (talents[talent] > 0 && talents[talent] < number )
		{
			this.logInfo("setting talent: " + talent + "to " + number);
			talents[talent] = number;
		}
		else if (talents[talent] == 0) {
			local count = 0;
			local min = 10;
			local minTalent = null;
			for (local i = 0; i < talents.len(); i++) {
				if (talents[i] > 0) {
					count++;
					if (talents[i] < min && i != this.Const.Attributes.MeleeDefense && i != this.Const.Attributes.MeleeSkill) {
						min = talents[i];
						minTalent = i;
					}
				}

			}
			if(count < 3) {
				talents[talent] = number;
			} else {
				talents[minTalent] = 0;
				talents[talent] = number;
			}
		}



		bro.m.Attributes = [];
		bro.fillAttributeLevelUpValues(this.Const.XP.MaxLevelWithPerkpoints - 1);
	}

	function barbarianNameOnly()
	{
		return ::NorthMod.Const.BarbarianNames[this.Math.rand(0, ::NorthMod.Const.BarbarianNames.len()-1)];
	}

	function barbarianTitle()
	{
		return ::NorthMod.Const.BarbarianTitles[this.Math.rand(0, ::NorthMod.Const.BarbarianTitles.len()-1)];
	}

	function barbarianNameAndTitle()
	{
		return this.barbarianNameOnly() + " " + this.barbarianTitle();
	}

	function chosenTitle()
	{
		local titles = null;
		try { titles = ::NorthMod.Const.ChosenTitles; } catch (e) { titles = null; }
		if (titles == null || titles.len() == 0)
		{
			return this.barbarianTitle();
		}
		return titles[this.Math.rand(0, titles.len()-1)];
	}

	function aliveEntitiesByIds(_ids)
	{
		if (_ids == null || _ids.len() == 0) return [];
		local entities = [];
		foreach (id in _ids)
		{
			local e = this.World.getEntityByID(id);
			if (e != null && !e.isNull() && e.isAlive())
			{
				entities.push(this.WeakTableRef(e));
			}
		}
		return entities;
	}

	function duelRosterSort(roster)
	{
		roster.sort(function ( _a, _b )
		{

			if (_a.getSkills().getSkillByID("trait.player") && _b.getSkills().getSkillByID("trait.player"))
			{
				return 0;
			}

			if (_a.getSkills().getSkillByID("trait.player"))
			{
				return -1;
			}
			if (_b.getSkills().getSkillByID("trait.player"))
			{
				return 1;
			}


			if (_a.getSkills().getSkillByID("trait.champion") && _b.getSkills().getSkillByID("trait.champion"))
			{
				return 0;
			}

			if (_a.getSkills().getSkillByID("trait.champion"))
			{
				return -1;
			}
			if (_b.getSkills().getSkillByID("trait.champion"))
			{
				return 1;
			}

			if (_a.getXP() > _b.getXP())
			{
				return -1;
			}
			else if (_a.getXP() < _b.getXP())
			{
				return 1;
			}

			return 0;
		});
	}

	function duelDeployment(properties)
	{
		local size = this.Tactical.getMapSize();
		local x = (size.X / 2) - 3;
		local y = size.Y / 2;
		local tile = this.Tactical.getTileSquare(x, y);

		local e = properties.Players[0];
		this.Tactical.addEntityToMap(e, tile.Coords.X, tile.Coords.Y);
		if (!this.World.getTime().IsDaytime && e.getBaseProperties().IsAffectedByNight)
		{
			e.getSkills().add(this.new("scripts/skills/special/night_effect"));
		}
	}

	function duelCleanMap()
	{
		local size = this.Tactical.getMapSize();
		for( local x = 0; x < size.X; x = ++x )
		{
			for( local y = 0; y < size.Y; y = ++y )
			{
				local tile = this.Tactical.getTileSquare(x, y);
				tile.Level = 0;
				tile.removeObject();
			}
		}
		local centerTile = this.Tactical.getTileSquare(size.X / 2, size.Y / 2);
		centerTile.Level = 1;
		if (centerTile.Type == this.Const.Tactical.TerrainType.Swamp)
		{
			centerTile.Type = this.Const.Tactical.TerrainType.RoughGround;
			centerTile.Subtype = this.Const.Tactical.TerrainSubtype.MoistEarth;
			centerTile.BlendPriority = this.Const.Tactical.TileBlendPriority.Swamp2;
			centerTile.IsBadTerrain = false;
			centerTile.setBrush("tile_swamp_02");
		}


	}

	function duelPlaceActors()
	{
		local size = this.Tactical.getMapSize();
		local radius = 5;
		local center = {
			X = size.X / 2,
			Y = size.Y / 2
		};
		local centerTile = this.Tactical.getTileSquare(center.X, center.Y);

		for( local x = 0; x < size.X; x = ++x )
		{
			for( local y = 0; y < size.Y; y = ++y )
			{
				local tile = this.Tactical.getTileSquare(x, y);
				local d = centerTile.getDistanceTo(tile);
				if (d == radius)
				{
					local o = tile.spawnObject("entity/tactical/objects/duel_spectator");
					if(o == null)
					{
						this.logInfo("no spectator");
					}
					else if (tile.Coords.X > center.X)
					{
						o.setFlipped(true);
					}
				}

			}
		}
	}


	function createBonusSkillTooltip(_skill, _bonusValue = 0, _id = 10)
	{
		foreach(s in ::NorthMod.Const.Skills)
		{
			if(s.property == _skill || s.name == _skill)
			{
				local _text;
				if (_bonusValue >= 0)
				{
					_text = "[color=" + this.Const.UI.Color.PositiveValue + "]+";
				}
				else
				{
					_text = "[color=" + this.Const.UI.Color.NegativeValue + "]-";
				}
				_text += this.Math.abs(_bonusValue) + "[/color] " + s.name;
				return {
					id = _id,
					type = "text",
					icon = s.icon,
					text = _text
				}
			}
		}
		return null;
	}

}
