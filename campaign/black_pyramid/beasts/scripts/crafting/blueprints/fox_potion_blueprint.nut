this.fox_potion_blueprint <- this.inherit("scripts/crafting/blueprint", {
	m = {},
	function create()
	{
		this.blueprint.create();
		this.m.ID = "blueprint.fox_potion";
		this.m.PreviewCraftable = this.new("scripts/items/misc/anatomist/fox_potion_item");
		this.m.Cost = 8000;
		local ingredients = [
			{
				Script = "scripts/items/loot/valuable_furs_item",
				Num = 1
			},

		        {
				Script = "scripts/items/tools/holy_water_item",
				Num = 1
			},

			{
				Script = "scripts/items/loot/rf_geist_tear_item",
				Num = 4
			},

			{
				Script = "scripts/items/misc/mysterious_herbs_item",
				Num = 1
			},

			{
				Script = "scripts/items/misc/unhold_heart_item",
				Num = 3
			},
			{
				Script = "scripts/items/misc/lindwurm_blood_item",
				Num = 1
			}	
		];
		this.init(ingredients);
	}

	function onCraft( _stash )
	{
		_stash.add(this.new("scripts/items/misc/anatomist/fox_potion_item"));
	}

});
