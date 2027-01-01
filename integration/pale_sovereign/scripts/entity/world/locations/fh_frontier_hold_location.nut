this.fh_frontier_hold_location <- ::inherit("scripts/entity/world/locations/fh_frontier_supply_location", {
    m = {},
    function create()
    {
        this.fh_frontier_supply_location.create();
        this.m.TypeID = "location.fh_frontier_hold";
        this.m.Name = "部族大营";
        this.m.CombatLocation.Template[0] = "tactical.fh_tribal_palisade";
        this.m.CombatLocation.Fortification = ::Const.Tactical.FortificationType.Palisade;
        this.m.CombatLocation.CutDownTrees = true;
        this.m.CombatLocation.AdditionalRadius = 5;
        this.m.Resources = 450;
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
    // Hostile strongholds have no OnEnter event; returning true from isEnterable() causes arrival to stall instead of opening CombatDialog.
    function isEnterable() { return false; }
});
