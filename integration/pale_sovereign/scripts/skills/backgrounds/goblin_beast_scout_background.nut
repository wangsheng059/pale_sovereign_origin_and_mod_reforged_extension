this.goblin_beast_scout_background <- ::inherit("pale_sovereign/classes/fh_goblin_veteran", {
    m = {},
    function create()
    {
        this.m.FH_Type="goblin_beast_scout";
        this.fh_goblin_veteran.create();
    }
});
