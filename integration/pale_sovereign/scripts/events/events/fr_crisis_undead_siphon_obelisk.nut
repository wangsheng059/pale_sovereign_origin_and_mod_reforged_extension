this.fr_crisis_undead_siphon_obelisk <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="C9";
        this.m.ID="event.fr_crisis_undead_siphon_obelisk";
        this.fh_world_event.create();
    }
});
