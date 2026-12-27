this.fr_noble_signet_in_alley <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="E6";
        this.m.ID="event.fr_noble_signet_in_alley";
        this.fh_world_event.create();
    }
});
