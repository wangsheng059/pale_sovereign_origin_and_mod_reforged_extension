this.fr_uc_intercept_crusade_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="uc2";
        this.fh_frontier_commission.create();
    }
});
