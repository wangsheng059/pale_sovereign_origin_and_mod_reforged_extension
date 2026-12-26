// Taxidermist Blueprint #9: (2x eagle_feathers + 1x vampiric_bat_membrane + 300 crowns)
this.eagle_quiver_of_arrows_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.eagle_quiver_of_arrows";
        this.m.PreviewCraftable = ::new("scripts/items/ammo/eagle_quiver_of_arrows");
        this.m.Cost = 300;
        local ingredients = [
            {
                Script = "scripts/items/misc/eagle_feathers_item",
                Num = 2
            },
            {
                Script = "scripts/items/misc/vampiric_bat_membrane_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/ammo/eagle_quiver_of_arrows"));
    }
});
