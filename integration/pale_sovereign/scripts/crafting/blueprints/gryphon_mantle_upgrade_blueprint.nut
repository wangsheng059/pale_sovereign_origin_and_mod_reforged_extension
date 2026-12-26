// Taxidermist Blueprint #2: (1x gryphon_feathers + 1x eagle_feathers + 400 crowns)
this.gryphon_mantle_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.gryphon_mantle_upgrade";
        this.m.PreviewCraftable = ::new("scripts/items/armor_upgrades/gryphon_mantle_upgrade");
        this.m.Cost = 400;
        local ingredients = [
            {
                Script = "scripts/items/misc/gryphon_feathers_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/eagle_feathers_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/armor_upgrades/gryphon_mantle_upgrade"));
    }
});
