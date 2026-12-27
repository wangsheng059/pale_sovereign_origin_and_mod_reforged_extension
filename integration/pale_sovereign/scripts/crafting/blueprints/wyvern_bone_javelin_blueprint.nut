// Taxidermist Blueprint #12: Wyvern Bone Javelin (1x wyvern_scales + 1x wyvern_venom_gland + 350 crowns)
this.wyvern_bone_javelin_blueprint <- ::inherit("scripts/crafting/blueprint", {
    m = {},

    function create()
    {
        this.blueprint.create();
        this.m.ID = "blueprint.wyvern_bone_javelin";
        this.m.PreviewCraftable = ::new("scripts/items/weapons/wyvern_bone_javelin");
        this.m.Cost = 350;
        local ingredients = [
            {
                Script = "scripts/items/misc/wyvern_scales_item",
                Num = 1
            },
            {
                Script = "scripts/items/misc/wyvern_venom_gland_item",
                Num = 1
            }
        ];
        this.init(ingredients);
    }

    function onCraft( _stash )
    {
        _stash.add(::new("scripts/items/weapons/wyvern_bone_javelin"));
    }
});
