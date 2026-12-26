// Taxidermist Blueprint #4: (2x gargoyle_obsidian + 450 crowns)
this.gargoyle_obsidian_plate_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.gargoyle_obsidian_plate_upgrade";
        this.m.PreviewCraftable = ::new("scripts/items/armor_upgrades/gargoyle_obsidian_plate_upgrade");
        this.m.Cost = 450;
        local ingredients = [
            {
                Script = "scripts/items/misc/gargoyle_obsidian_item",
                Num = 2
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/armor_upgrades/gargoyle_obsidian_plate_upgrade"));
    }
});
