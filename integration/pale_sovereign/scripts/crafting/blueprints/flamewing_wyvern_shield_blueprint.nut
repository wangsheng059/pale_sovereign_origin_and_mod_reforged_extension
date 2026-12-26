// Taxidermist Blueprint #7: (1x flamewing_wyvern_remains + 1x wyvern_scales + 1000 crowns)
this.flamewing_wyvern_shield_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.flamewing_wyvern_shield";
        this.m.PreviewCraftable = ::new("scripts/items/shields/flamewing_wyvern_shield");
        this.m.Cost = 1000;
        local ingredients = [
            {
                Script = "scripts/items/misc/flamewing_wyvern_remains_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/wyvern_scales_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/shields/flamewing_wyvern_shield"));
    }
});
