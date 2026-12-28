// Lair defender scouting & famed item tooltip display with non-mutating MSU toggles.
::mods_registerMod("Lair_Info_Compilation", 1.1);
::Hooks.registerJS("ui/mods/local_lair_tooltip.js");

::mods_queue("Lair_Info_Compilation", null, function()
{
	::mods_hookBaseClass("entity/world/location", function(o)
	{
		while (!("getTooltip" in o)) o = o[o.SuperName];
		local getTooltip = o.getTooltip;
		o.getTooltip = function()
		{
			local scoutOn = !("LocalInterface" in ::getroottable()) || ::LocalInterface.get("UI_LairScout", true);
			local namedOn = !("LocalInterface" in ::getroottable()) || ::LocalInterface.get("UI_LairNamed", true);

			local prevShowing = this.m.IsShowingDefenders;
			if (scoutOn && !prevShowing)
				this.m.IsShowingDefenders = true;

			local tooltip = null;
			try
			{
				tooltip = getTooltip();
			}
			catch (e)
			{
				this.m.IsShowingDefenders = prevShowing;
				throw e;
			}
			this.m.IsShowingDefenders = prevShowing;

			if (tooltip == null || tooltip.len() == 0) return tooltip;
			local lair = this.isLocationType(this.Const.World.LocationType.Lair);
			if (lair && tooltip[0] != null) tooltip[0].localLair <- true;
			if (!namedOn) return tooltip;

			if (lair && !this.isLocationType(this.Const.World.LocationType.Unique))
			{
				local tile = this.getTile(), nearestSettlement = 9000;
				foreach (s in this.World.EntityManager.getSettlements())
				{
					local d = tile.getDistanceTo(s.getTile());
					if (d < nearestSettlement) nearestSettlement = d;
				}

				local chance = this.Math.min(100, this.Math.round((nearestSettlement * 4 + this.m.Resources) * 0.2 - 37));
				if (chance > 0)
					tooltip.append({ id = 123, type = "description", text = "红装生成概率 " + chance + "%" });
			}

			if (!this.getLoot().isEmpty())
			{
				local i = 0;
				foreach (item in this.getLoot().getItems())
				{
					if (item != null && item.isItemType(this.Const.Items.ItemType.Named))
					{
						tooltip.push({
							id = 200 + i,
							type = "title",
							icon = "ui/items/" + item.getIcon(),
							text = "[color=" + this.Const.UI.Color.NegativeEventValue + "]" + item.getName() + "[/color]"
						});
						i = i + 1;
					}
				}
			}
			return tooltip;
		};
	});
});
