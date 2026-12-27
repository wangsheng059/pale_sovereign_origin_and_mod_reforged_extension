this.goblin_poisoner_background <- ::inherit("pale_sovereign/classes/fh_goblin_veteran", {
    m = {},
    function create()
    {
        this.m.FH_Type="goblin_poisoner";
        this.fh_goblin_veteran.create();
    }
});
