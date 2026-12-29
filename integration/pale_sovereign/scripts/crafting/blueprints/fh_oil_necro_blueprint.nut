this.fh_oil_necro_blueprint <- ::inherit("scripts/crafting/blueprint",{
    m={},
    function create()
    {
        this.blueprint.create();
        this.m.ID="blueprint.fh_oil_necro";
        this.m.PreviewCraftable=::new("scripts/items/misc/fh_oil_necro");
        this.m.Cost=160;
        this.init([{Script="scripts/items/misc/ancient_obelisk_shard",Num=1}]);
    }
    function onCraft(_stash)
    {
        if (!::Elemental.enabled()) { _stash.add(::new("scripts/items/misc/poison_gland_item"));return; }
        _stash.add(::new("scripts/items/misc/fh_oil_necro"));
    }
});
