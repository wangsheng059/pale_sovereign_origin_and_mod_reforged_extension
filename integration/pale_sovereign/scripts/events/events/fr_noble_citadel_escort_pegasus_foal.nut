this.fr_noble_citadel_escort_pegasus_foal <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="C3";
        this.m.ID="event.fr_noble_citadel_escort_pegasus_foal";
        this.fh_world_event.create();
    }
});
