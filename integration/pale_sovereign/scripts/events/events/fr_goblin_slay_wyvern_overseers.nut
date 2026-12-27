this.fr_goblin_slay_wyvern_overseers <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="E4";
        this.m.ID="event.fr_goblin_slay_wyvern_overseers";
        this.fh_world_event.create();
    }
});
