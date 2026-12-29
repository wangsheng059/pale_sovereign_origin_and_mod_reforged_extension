this.rock_shell_plate_upgrade_blueprint <- ::inherit("scripts/crafting/blueprint",{
    m={},
    function create()
    {
        this.blueprint.create();
        this.m.ID="blueprint.rock_shell_plate_upgrade";
        this.m.PreviewCraftable=::new("scripts/items/armor_upgrades/rock_shell_plate_upgrade");
        this.m.Cost=550;
        this.init([{Script="scripts/items/misc/rock_unhold_core",Num=1}]);
    }
    function onCraft(_stash)
    {
        _stash.add(::new("scripts/items/armor_upgrades/rock_shell_plate_upgrade"));
    }
});
