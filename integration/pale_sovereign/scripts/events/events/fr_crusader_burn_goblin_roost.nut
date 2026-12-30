this.fr_crusader_burn_goblin_roost <- ::inherit("pale_sovereign/classes/fh_world_event", {
    m={},
    function create()
    {
        this.m.FH_Key="E10";
        this.m.ID="event.fr_crusader_burn_goblin_roost";
        this.fh_world_event.create();
        this.m.IsSpecial=true;
        this.m.Cooldown=0;
    }
});
