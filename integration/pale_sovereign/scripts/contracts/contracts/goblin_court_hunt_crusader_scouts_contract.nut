this.goblin_court_hunt_crusader_scouts_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="G2";
        this.fh_commission.create();
    }
});
