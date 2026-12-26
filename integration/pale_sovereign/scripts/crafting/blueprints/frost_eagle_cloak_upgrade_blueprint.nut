// Taxidermist Blueprint #3: (1x frost_eagle_plumes + 1x frost_raven_feathers + 350 crowns)
this.frost_eagle_cloak_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.frost_eagle_cloak_upgrade";
        this.m.PreviewCraftable = ::new("scripts/items/armor_upgrades/frost_eagle_cloak_upgrade");
        this.m.Cost = 350;
        local ingredients = [
            {
                Script = "scripts/items/misc/frost_eagle_plumes_item",
                Num = 1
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
        _stash.add(::new("scripts/items/armor_upgrades/frost_eagle_cloak_upgrade"));
    }
});
