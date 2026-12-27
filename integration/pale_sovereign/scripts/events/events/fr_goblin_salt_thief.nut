this.fr_goblin_salt_thief <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="E3";
        this.m.ID="event.fr_goblin_salt_thief";
        this.fh_world_event.create();
    }
});
