this.goblin_court_slay_overseer_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C2";
        this.fh_commission.create();
    }
});
