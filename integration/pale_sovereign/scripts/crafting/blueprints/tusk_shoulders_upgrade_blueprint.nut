this.tusk_shoulders_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint",{
    m={},
    function create()
    {
        this.blueprint.create();
        this.m.ID="blueprint.tusk_shoulders_upgrade";
        this.m.PreviewCraftable=::new("scripts/items/armor_upgrades/tusk_shoulders_upgrade");
        this.m.Cost=520;
        this.init([{Script="scripts/items/misc/mammoth_tusk",Num=1}]);
    }
    function onCraft(_stash)
    {
        _stash.add(::new("scripts/items/armor_upgrades/tusk_shoulders_upgrade"));
    }
});
