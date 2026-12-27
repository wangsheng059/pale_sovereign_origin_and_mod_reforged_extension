this.fr_goblin_court_slay_overseer <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="C2";
        this.m.ID="event.fr_goblin_court_slay_overseer";
        this.fh_world_event.create();
    }
});
