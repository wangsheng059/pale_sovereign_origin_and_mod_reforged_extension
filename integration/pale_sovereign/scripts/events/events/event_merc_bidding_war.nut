this.event_merc_bidding_war <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="C10";
        this.m.ID="event.event_merc_bidding_war";
        this.fh_world_event.create();
    }
});
