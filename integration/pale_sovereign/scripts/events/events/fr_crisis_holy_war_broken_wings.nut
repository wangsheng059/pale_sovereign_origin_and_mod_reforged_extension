this.fr_crisis_holy_war_broken_wings <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="E11";
        this.m.ID="event.fr_crisis_holy_war_broken_wings";
        this.fh_world_event.create();
    }
});
