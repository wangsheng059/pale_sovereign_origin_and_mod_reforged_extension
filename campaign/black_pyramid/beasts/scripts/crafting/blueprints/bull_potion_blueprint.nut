this.bull_potion_blueprint <- this.inherit("scripts/crafting/blueprint", {
	m = {},
	function create()
	{
		this.blueprint.create();
		this.m.ID = "blueprint.bull_potion";
		this.m.PreviewCraftable = this.new("scripts/items/misc/anatomist/bull_potion_item");
		this.m.Cost = 8000;
		local ingredients = [
			{
				Script = "scripts/items/loot/rainbow_scale_item",
				Num = 5
			},
			{
				Script = "scripts/items/misc/happy_powder_item",
				Num = 1
			},	

			{
				Script = "scripts/items/loot/soul_splinter_item",
				Num = 4
			},

			{
				Script = "scripts/items/misc/mysterious_herbs_item",
				Num = 1
			},

			{
				Script = "scripts/items/misc/unhold_heart_item",
				Num = 5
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
		_stash.add(this.new("scripts/items/misc/anatomist/bull_potion_item"));
	}

});
