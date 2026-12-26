// Taxidermist Blueprint #1: (1x wyvern_scales + 1x ash_vulture_feathers + 400 crowns)
this.wyvern_scales_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.wyvern_scales_upgrade";
        this.m.PreviewCraftable = ::new("scripts/items/armor_upgrades/wyvern_scales_upgrade");
        this.m.Cost = 400;
        local ingredients = [
            {
                Script = "scripts/items/misc/wyvern_scales_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/ash_vulture_feathers_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/armor_upgrades/wyvern_scales_upgrade"));
    }
});
