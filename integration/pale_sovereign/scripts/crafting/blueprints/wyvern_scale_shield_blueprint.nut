// Taxidermist Blueprint #6: (1x wyvern_scales + 1x gargoyle_obsidian + 500 crowns)
this.wyvern_scale_shield_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.wyvern_scale_shield";
        this.m.PreviewCraftable = ::new("scripts/items/shields/wyvern_scale_shield");
        this.m.Cost = 500;
        local ingredients = [
            {
                Script = "scripts/items/misc/wyvern_scales_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/gargoyle_obsidian_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/shields/wyvern_scale_shield"));
    }
});
