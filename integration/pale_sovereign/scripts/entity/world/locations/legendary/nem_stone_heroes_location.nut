
this.nem_stone_heroes_location <- this.inherit("scripts/entity/world/location", {
	m = {},

	function getDescription()
	{
		return "北方最深处的石堆。据说第一位北方之王就葬在这里，他的骨血化进了这些石头。每一代自封为王的野蛮人都会带着最精锐的勇士守在此地，等待一个能击败他们的人。";
	}

	function create()
	{
		this.location.create();
		this.m.TypeID = "location.nem_stone_heroes";
		this.m.LocationType = this.Const.World.LocationType.Lair;
		this.m.CombatLocation.Template[0] = "tactical.barbarian_camp";
		this.m.CombatLocation.Fortification = this.Const.Tactical.FortificationType.None;
		this.m.CombatLocation.CutDownTrees = true;
		this.m.IsDespawningDefenders = false;
		this.m.OnEnter = "event.nem_stone_heroes_challenge";
		this.setDefenderSpawnList(this.Const.World.Spawn.BarbarianKing);
		this.m.Resources = 400;
		this.m.NamedWeaponsList = this.Const.Items.NamedBarbarianWeapons;
		this.m.NamedArmorsList = this.Const.Items.NamedBarbarianArmors;
		this.m.NamedHelmetsList = this.Const.Items.NamedBarbarianHelmets;
	}

	function onEnter()
	{
		this.m.IsVisited = false;
		return this.location.onEnter();
	}

	function onSpawned()
	{
		this.m.Name = "石之英雄";
		this.location.onSpawned();
	}

	function onInit()
	{
		this.location.onInit();

		local body = this.addSprite("body");
		local isOnSnow = this.getTile().Type == this.Const.World.TerrainType.Snow;

		for( local i = 0; i != 6; i = ++i )
		{
			if (this.getTile().hasNextTile(i) && this.getTile().getNextTile(i).Type == this.Const.World.TerrainType.Snow)
			{
				isOnSnow = true;
				break;
			}
		}

		if (isOnSnow)
		{
			body.setBrush("world_wildmen_03_snow");
		}
		else
		{
			body.setBrush("world_wildmen_03");
		}
	}

	function onCombatWon()
	{
		this.location.onCombatWon();

		if (this.World.Flags.get("NEM_StoneHeroesCleared") == true)
		{
			return;
		}

		this.m.Name = "石之英雄（已征服）";
		this.m.IsVisited = false;
		this.World.Flags.set("NEM_StoneHeroesCleared", true);
		this.World.Flags.set("NEM_StoneHeroesRewardPending", true);
		::NorthMod.Fixes.PendingStoneHeroesReward = true;
		this.logInfo("石之英雄：野蛮人之王已被击败，排队弹出奖励选择");
	}

	function onDropLootForPlayer( _lootTable )
	{
		this.location.onDropLootForPlayer(_lootTable);
		this.dropMoney(this.Math.rand(400, 700), _lootTable);
		this.dropArmorParts(this.Math.rand(30, 50), _lootTable);
		this.dropMedicine(this.Math.rand(5, 10), _lootTable);
		this.dropFood(this.Math.rand(4, 8), [
			"bread_item",
			"beer_item",
			"dried_fruits_item",
			"smoked_ham_item",
			"mead_item",
			"cured_venison_item"
		], _lootTable);
	}
});
