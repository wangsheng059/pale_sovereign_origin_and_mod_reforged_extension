// Taxidermist Blueprint #8: (2x gryphon_talons + 1x frost_raven_feathers + 450 crowns)
this.gryphon_talon_trophy_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.gryphon_talon_trophy";
        this.m.PreviewCraftable = ::new("scripts/items/accessory/gryphon_talon_trophy_item");
        this.m.Cost = 450;
        local ingredients = [
            {
                Script = "scripts/items/misc/gryphon_talons_item",
                Num = 2
            },
            {
                Script = "scripts/items/misc/frost_raven_feathers_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/accessory/gryphon_talon_trophy_item"));
    }
});
