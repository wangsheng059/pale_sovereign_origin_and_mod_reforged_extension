// Alternate Reforged Blueprint #12: x2 using (2x frost_raven_feathers + 1x petrified_scream + 1x glistening_scales + 50 crowns)
this.rf_grave_chill_bomb_raven_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.rf_grave_chill_bomb_raven";
        this.m.PreviewCraftable = ::new("scripts/items/tools/rf_grave_chill_bomb_item");
        this.m.Cost = 50;
        local ingredients = [
            {
                Script = "scripts/items/misc/frost_raven_feathers_item",
                Num = 2
            },
            {
                Script = "scripts/items/misc/petrified_scream_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/glistening_scales_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function getName()
    {
        return this.blueprint.getName() + " (x2)";
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/tools/rf_grave_chill_bomb_item"));
        _stash.add(::new("scripts/items/tools/rf_grave_chill_bomb_item"));
    }
});
