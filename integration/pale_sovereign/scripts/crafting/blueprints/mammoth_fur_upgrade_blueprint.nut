this.mammoth_fur_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint",{
    m={},
    function create()
    {
        this.blueprint.create();
        this.m.ID="blueprint.mammoth_fur_upgrade";
        this.m.PreviewCraftable=::new("scripts/items/armor_upgrades/mammoth_fur_upgrade");
        this.m.Cost=380;
        this.init([{Script="scripts/items/misc/mammoth_hide",Num=1}]);
    }
    function onCraft(_stash)
    {
        _stash.add(::new("scripts/items/armor_upgrades/mammoth_fur_upgrade"));
    }
});
