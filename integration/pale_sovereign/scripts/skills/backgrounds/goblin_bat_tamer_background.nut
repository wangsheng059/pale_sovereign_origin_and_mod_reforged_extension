this.goblin_bat_tamer_background <- ::inherit("pale_sovereign/classes/fh_goblin_veteran", {
    m = {},
    function create()
    {
        this.m.FH_Type="goblin_bat_tamer";
        this.fh_goblin_veteran.create();
    }
});
