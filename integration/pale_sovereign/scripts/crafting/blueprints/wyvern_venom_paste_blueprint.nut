// Taxidermist Blueprint #10: (1x wyvern_venom_gland + 1x ash_vulture_feathers + 250 crowns)
this.wyvern_venom_paste_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.wyvern_venom_paste";
        this.m.PreviewCraftable = ::new("scripts/items/misc/wyvern_venom_paste_item");
        this.m.Cost = 250;
        local ingredients = [
            {
                Script = "scripts/items/misc/wyvern_venom_gland_item",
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
        _stash.add(::new("scripts/items/misc/wyvern_venom_paste_item"));
    }
});
