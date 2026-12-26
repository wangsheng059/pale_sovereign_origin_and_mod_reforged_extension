// Taxidermist Blueprint #5: (2x ash_vulture_feathers + 250 crowns)
this.ash_vulture_cloak_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.ash_vulture_cloak_upgrade";
        this.m.PreviewCraftable = ::new("scripts/items/armor_upgrades/ash_vulture_cloak_upgrade");
        this.m.Cost = 250;
        local ingredients = [
            {
                Script = "scripts/items/misc/ash_vulture_feathers_item",
                Num = 2
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/armor_upgrades/ash_vulture_cloak_upgrade"));
    }
});
