// Taxidermist Blueprint #11: (2x vampiric_bat_membrane + 1x eagle_feathers + 250 crowns)
this.night_bat_hawk_elixir_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.night_bat_hawk_elixir";
        this.m.PreviewCraftable = ::new("scripts/items/misc/night_bat_hawk_elixir_item");
        this.m.Cost = 250;
        local ingredients = [
            {
                Script = "scripts/items/misc/vampiric_bat_membrane_item",
                Num = 2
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
        _stash.add(::new("scripts/items/misc/night_bat_hawk_elixir_item"));
    }
});
