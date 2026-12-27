this.black_pyramid_location <- this.inherit("scripts/entity/world/location", {
	m = {},

	function getDescription()
	{
		return "一座神秘的黑石阶梯金字塔从沙漠中耸立而出。它的石块在阳光下微微闪着光。";
	}

	function create()
	{
		this.location.create();
		this.m.TypeID = "location.black_pyramid";
		this.m.LocationType = this.Const.World.LocationType.Unique;
		this.m.IsShowingDefenders = false;
		this.m.IsShowingBanner = false;
		this.m.IsAttackable = false;
		this.m.VisibilityMult = 0.8;
		this.m.Resources = 0;
		this.m.OnEnter = "event.location.black_pyramid_enter";
	}

	function onSpawned()
	{
		this.m.Name = "黑色金字塔";
		this.location.onSpawned();
	}

	function onDiscovered()
	{
		this.location.onDiscovered();
		this.World.Flags.increment("LegendaryLocationsDiscovered", 1);

		if (this.World.Flags.get("LegendaryLocationsDiscovered") >= 10)
		{
			this.updateAchievement("FamedExplorer", 1, 1);
		}
	}

	function onInit()
	{
		this.location.onInit();
		local body = this.addSprite("body");
		body.setBrush("world_legendary_black_pyramid");
	}

});
