this.goblin_court_break_orc_wings_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="G1";
        this.fh_commission.create();
    }
});
