this.fr_noble_citadel_break_goblin_tide <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="C4";
        this.m.ID="event.fr_noble_citadel_break_goblin_tide";
        this.fh_world_event.create();
    }
});
