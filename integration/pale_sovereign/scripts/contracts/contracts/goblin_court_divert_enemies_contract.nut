this.goblin_court_divert_enemies_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="G5";
        this.fh_commission.create();
    }
});
