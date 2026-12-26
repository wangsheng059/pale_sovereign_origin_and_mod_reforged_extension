// Alternate Reforged Blueprint #13: x1 using (2x frost_raven_feathers + 1x sulfurous_rocks + 1x serpent_skin + 250 crowns)
this.rf_warmth_potion_raven_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.rf_warmth_potion_raven";
        this.m.PreviewCraftable = ::new("scripts/items/accessory/rf_warmth_potion_item");
        this.m.Cost = 250;
        local ingredients = [
            {
                Script = "scripts/items/misc/frost_raven_feathers_item",
                Num = 2
            },
            {
                Script = "scripts/items/misc/sulfurous_rocks_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/serpent_skin_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/accessory/rf_warmth_potion_item"));
    }
});
