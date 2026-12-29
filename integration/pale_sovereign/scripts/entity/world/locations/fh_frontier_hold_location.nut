this.fh_frontier_hold_location <- ::inherit("scripts/entity/world/locations/fh_frontier_supply_location", {
    m = {},
    function create()
    {
        this.fh_frontier_supply_location.create();
        this.m.TypeID = "location.fh_frontier_hold";
        this.m.Name = "部族大营";
        this.m.IsAttackable = true;
        this.m.IsShowingDefenders = true;
        this.m.LocationType = ::Const.World.LocationType.Lair | ::Const.World.LocationType.Unique;
    }
    function onBeforeCombatStarted()
    {
        local F=::PaleSovereign.FH, h=F.of(this);
        if (h!=null) F.refreshLocation(h);
        this.location.onBeforeCombatStarted();
    }
    function isEnterable() { return this.m.IsAttackable; }
});
