this.goblin_court_shadow_coup_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="G6";
        this.fh_commission.create();
    }
});
